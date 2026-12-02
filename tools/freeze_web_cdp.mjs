// Freeze web probe runner (2026-12-02, diagnostic only). Drives ONE headless
// Chrome page that loads the local freeze build and records what the page
// itself cannot: console lines, a main-thread heartbeat poll, long tasks,
// shader link blocks (Compatibility links programs on the main thread) and a
// HANG verdict when Runtime.evaluate stops answering while frames stall.
//
//   node tools/freeze_web_cdp.mjs --url "http://127.0.0.1:8081/?role=ok" \
//        --tag ok --seconds 210 --out docs/qa-freeze
//
// The freeze probe reads role/pid/class/seconds from the URL; the game's own
// [HB] lines are enabled with &hb=1 (game.gd::_hb_requested).

import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { setTimeout as sleep } from 'node:timers/promises';
import { join, resolve } from 'node:path';

const args = Object.fromEntries(
  process.argv.slice(2).reduce((acc, cur, i, arr) => {
    if (cur.startsWith('--')) acc.push([cur.slice(2), arr[i + 1]?.startsWith('--') ? '1' : arr[i + 1]]);
    return acc;
  }, [])
);

const URL_ = args.url;
const SECONDS = Number(args.seconds || 210);
const TAG = args.tag || 'run';
const OUT = resolve(args.out || 'docs/qa-freeze');
const PORT = Number(args.port || 9600 + Math.floor(Math.random() * 200));
const CHROME = args.chrome || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const HEADED = args.headed === '1';

mkdirSync(OUT, { recursive: true });
const profileDir = join(process.env.TEMP || '.', `freezeweb-${TAG}-${Date.now()}`);

const chrome = spawn(CHROME, [
  ...(HEADED ? [] : ['--headless=new']),
  `--remote-debugging-port=${PORT}`,
  `--user-data-dir=${profileDir}`,
  '--no-first-run',
  '--no-default-browser-check',
  '--disable-features=Translate,OptimizationHints,MediaRouter',
  '--autoplay-policy=no-user-gesture-required',
  '--enable-unsafe-swiftshader',
  '--disable-background-timer-throttling',
  '--disable-renderer-backgrounding',
  '--disable-backgrounding-occluded-windows',
  '--mute-audio',
  '--window-size=1280,720',
  'about:blank',
], { stdio: 'ignore' });

const cleanup = () => {
  try { chrome.kill(); } catch {}
  try { rmSync(profileDir, { recursive: true, force: true }); } catch {}
};
process.on('exit', cleanup);

async function waitVersion() {
  for (let i = 0; i < 150; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/json/version`);
      if (r.ok) return r.json();
    } catch {}
    await sleep(100);
  }
  throw new Error('Chrome CDP did not start');
}

let ws;
let msgId = 0;
const pending = new Map();
const consoleLines = [];
const listeners = [];
let lastEventAt = Date.now();

function send(method, params = {}) {
  const id = ++msgId;
  ws.send(JSON.stringify({ id, method, params }));
  return new Promise((res, rej) => pending.set(id, { res, rej, method }));
}

async function evaluate(expression, awaitPromise = true, timeoutMs = 8000) {
  const call = send('Runtime.evaluate', {
    expression, returnByValue: true, awaitPromise, userGesture: true, timeout: timeoutMs,
  });
  const timeout = sleep(timeoutMs + 2000).then(() => ({ __timeout: true }));
  const r = await Promise.race([call, timeout]);
  if (r.__timeout) throw new Error('CDP_EVAL_TIMEOUT');
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.text + ' ' + (r.exceptionDetails.exception?.description || ''));
  return r.result?.value;
}

const INIT_SCRIPT = `
(() => {
  if (window.__fz) return;
  const P = window.__fz = { t0: performance.now(), longtasks: [], frames: [], shader: { links: 0, linkBlockMs: 0, blocks: [] } };
  window.addEventListener('error', (e) => console.error('PAGE_ERROR ' + String(e.message)));
  window.addEventListener('unhandledrejection', (e) => console.error('PAGE_REJECT ' + String(e.reason)));
  try {
    new PerformanceObserver((list) => {
      for (const e of list.getEntries()) P.longtasks.push({ start: +e.startTime.toFixed(0), dur: +e.duration.toFixed(0) });
    }).observe({ entryTypes: ['longtask'] });
  } catch (e) {}
  const raf = window.requestAnimationFrame.bind(window);
  window.requestAnimationFrame = function (cb) {
    return raf(function (ts) { P.frames.push(ts); if (P.frames.length > 20000) P.frames.splice(0, 10000); return cb(ts); });
  };
  try {
    const G = (window.WebGL2RenderingContext || window.WebGLRenderingContext);
    if (G && G.prototype) {
      const origLink = G.prototype.linkProgram;
      const origGet = G.prototype.getProgramParameter;
      const origSource = G.prototype.shaderSource;
      G.prototype.shaderSource = function (s, src2) { if (typeof src2 === 'string') s.__fzsrc = src2; return origSource.call(this, s, src2); };
      G.prototype.linkProgram = function (p) { P.shader.links++; P.shader._t = performance.now(); P.shader._p = p; return origLink.call(this, p); };
      G.prototype.getProgramParameter = function (p, pname) {
        const t0 = performance.now();
        const r = origGet.call(this, p, pname);
        if (this.LINK_STATUS !== undefined && pname === this.LINK_STATUS) {
          const dt = performance.now() - t0;
          P.shader.linkBlockMs += dt;
          if (dt > 50) {
            let tag = '';
            try {
              const sh = this.getAttachedShaders(p) || [];
              const defs = new Set();
              for (const s of sh) {
                const src = s.__fzsrc || this.getShaderSource(s) || '';
                for (const ln of src.split(String.fromCharCode(10))) {
                  const m = /^#define[ \t]+([A-Za-z0-9_]+)(?:[ \t]+([01]))?[ \t]*$/.exec(ln);
                  if (m && m[2] !== '0') defs.add(m[1]);
                }
                if (src.indexOf('void fragment') !== -1) tag += 'F';
                else if (src.indexOf('void vertex') !== -1) tag += 'V';
              }
              tag += ' ' + [...defs].sort().join(',');
            } catch (e) {}
            P.shader.blocks.push({ ms: +dt.toFixed(0), at: +t0.toFixed(0), tag: tag.slice(0, 500) });
          }
        }
        return r;
      };
    }
  } catch (e) {}
})();
`;

async function main() {
  const version = await waitVersion();
  const t = await fetch(`http://127.0.0.1:${PORT}/json/new?about:blank`, { method: 'PUT' }).then((r) => r.json());
  ws = new WebSocket(t.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
  ws.onmessage = (ev) => {
    const m = JSON.parse(ev.data);
    if (m.id && pending.has(m.id)) {
      const { res, rej, method } = pending.get(m.id);
      pending.delete(m.id);
      m.error ? rej(new Error(method + ': ' + m.error.message)) : res(m.result);
    } else if (m.method) {
      lastEventAt = Date.now();
      if (m.method === 'Runtime.consoleAPICalled') {
        const text = (m.params.args || []).map((a) => a.value ?? a.description ?? a.type).join(' ');
        consoleLines.push({ t: Date.now(), type: m.params.type, text: String(text) });
      } else if (m.method === 'Runtime.exceptionThrown') {
        consoleLines.push({ t: Date.now(), type: 'exception', text: String(m.params.exceptionDetails?.exception?.description || m.params.exceptionDetails?.text || '') });
      } else if (m.method === 'Log.entryAdded') {
        consoleLines.push({ t: Date.now(), type: 'log:' + m.params.entry.level, text: String(m.params.entry.text) });
      }
      for (const l of listeners) l(m);
    }
  };

  await Promise.all([send('Page.enable'), send('Runtime.enable'), send('Log.enable')]);
  await send('Page.addScriptToEvaluateOnNewDocument', { source: INIT_SCRIPT });
  const navStart = Date.now();
  await send('Page.navigate', { url: URL_ });

  const samples = [];
  let hangAt = null;
  let lastTitle = '';
  for (let i = 0; i < SECONDS; i++) {
    await sleep(1000);
    let title = null;
    let frames = null;
    try {
      const r = await evaluate(`({title: document.title, frames: (window.__fz ? window.__fz.frames.length : -1), hidden: document.hidden})`, true, 4000);
      title = r?.title; frames = r?.frames;
      lastTitle = title || lastTitle;
    } catch (e) {
      if (String(e.message).includes('CDP_EVAL_TIMEOUT')) {
        if (hangAt === null) {
          hangAt = { atSec: i, title: lastTitle, consoleTail: consoleLines.slice(-25).map((l) => l.text) };
          consoleLines.push({ t: Date.now(), type: 'probe', text: 'HANG: Runtime.evaluate did not answer while the page stopped ticking' });
        }
      }
    }
    const f0 = samples.length ? samples[samples.length - 1].frames : frames;
    samples.push({ sec: i, title, frames, fps: frames !== null && f0 !== null ? frames - f0 : null });
  }

  let result = null;
  let shader = null;
  let longtasks = [];
  let frames = [];
  try {
    result = await evaluate(`(() => { try { return JSON.parse(localStorage.getItem('freeze_result') || 'null'); } catch (e) { return null; } })()`, true, 4000);
    shader = await evaluate(`window.__fz ? { links: window.__fz.shader.links, linkBlockMs: +window.__fz.shader.linkBlockMs.toFixed(0), blocks: window.__fz.shader.blocks } : null`, true, 4000);
    longtasks = await evaluate(`window.__fz ? window.__fz.longtasks : []`, true, 4000);
    frames = await evaluate(`window.__fz ? window.__fz.frames : []`, true, 4000);
  } catch (e) {
    consoleLines.push({ t: Date.now(), type: 'probe', text: 'FINAL EVAL FAILED: ' + e.message });
  }

  const deltas = [];
  for (let i = 1; i < frames.length; i++) {
    const d = frames[i] - frames[i - 1];
    if (d > 0) deltas.push(d);
  }
  deltas.sort((a, b) => a - b);
  const q = (p) => deltas.length ? +deltas[Math.min(deltas.length - 1, Math.floor(deltas.length * p))].toFixed(0) : null;

  const report = {
    tag: TAG, url: URL_, chrome: version.Browser, bootMs: Date.now() - navStart - SECONDS * 1000,
    result, hang: hangAt,
    fpsSeries: samples.map((s) => s.fps),
    frameDeltas: { n: deltas.length, p50: q(0.5), p95: q(0.95), p99: q(0.99), max: deltas.length ? +deltas[deltas.length - 1].toFixed(0) : null },
    shader, longTasks: longtasks, longTaskTotalMs: longtasks.reduce((a, b) => a + b.dur, 0),
    consoleTail: consoleLines.filter((l) => /\[HB\]|FREEZE|DRAIN|SLOW|HANG|ERROR|NET\] peer|MIGRATE/.test(l.text)).slice(-400),
  };
  writeFileSync(join(OUT, `web_${TAG}.json`), JSON.stringify(report, null, 2));
  writeFileSync(join(OUT, `web_${TAG}.console.log`), consoleLines.map((l) => `${l.type} ${l.text}`).join('\n'));
  console.log(JSON.stringify({
    tag: TAG, result, hang: hangAt ? { atSec: hangAt.atSec, title: hangAt.title } : null,
    frameDeltas: report.frameDeltas, shader: shader ? { links: shader.links, linkBlockMs: shader.linkBlockMs, worst: shader.blocks.sort((a, b) => b.ms - a.ms).slice(0, 5) } : null,
    longTaskTotalMs: report.longTaskTotalMs, fpsMean: samples.filter((s) => s.fps !== null).reduce((a, s) => a + s.fps, 0) / Math.max(1, samples.filter((s) => s.fps !== null).length),
  }, null, 2));
}

main().catch((e) => {
  console.error('RUNNER FAILED', e);
  writeFileSync(join(OUT, `web_${TAG}.json`), JSON.stringify({ tag: TAG, error: String(e), consoleTail: consoleLines.slice(-100) }, null, 2));
  cleanup();
  process.exit(1);
}).then(() => { cleanup(); process.exit(0); });
