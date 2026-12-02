import argparse
import re
import shutil
import subprocess
import time
from pathlib import Path

from glyph_guard import scan as scan_ui_glyphs
from patch_chunk_loader import patch as patch_chunk_loader
from vk_perf_web_export_patch import patch_web_shell

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "project.godot"
BACKUP = ROOT / "project.godot.web_backup"
OUT_DIR = ROOT / "build" / "web"
SERVER_WEB = ROOT / "server" / "web"
PRESET_NAME = "Web Standalone"
PLATFORM_SHELLS = ("web-vk", "web-ok")
RESET_SCRIPT = (
    '<script>\n'
    "\t\t(function(){try{if(new URLSearchParams(location.search).has('reset'))"
    "{localStorage.removeItem('three_skies_player_id');"
    "localStorage.removeItem('three_skies_nickname');}}catch(e){}})();\n"
    "\t\t</script>\n"
    "\t\t"
)


def set_method(text: str, method: str) -> str:
    lines = text.splitlines(keepends=True)
    out: list[str] = []
    section = ""
    in_rendering = False
    seen = {"renderer/rendering_method": False, "renderer/rendering_method.mobile": False}

    def flush_missing() -> None:
        for key, present in seen.items():
            if not present:
                out.append(f'{key}="{method}"\n')

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_rendering:
                flush_missing()
            section = stripped[1:-1]
            in_rendering = section == "rendering"
            out.append(line)
            continue
        if in_rendering:
            for key in seen:
                if stripped.startswith(key + "="):
                    eol = "\r\n" if line.endswith("\r\n") else "\n"
                    indent = line[: len(line) - len(line.lstrip())]
                    out.append(f'{indent}{key}="{method}"{eol}')
                    seen[key] = True
                    break
            else:
                out.append(line)
            continue
        out.append(line)
    if in_rendering:
        flush_missing()
    return "".join(out)


PACK_CACHE_BYPASS = "cache: 'no-store'"
PACK_CACHE_REVALIDATE = "cache: 'no-cache'"


def verify_pack_cache() -> None:
    """Fail the export if the PCK loader bypasses the HTTP cache again.

    The pack keeps the name index.pck across deploys, so `cache: 'no-store'`
    made every launch download all ~49 MB again. `cache: 'no-cache'` lets the
    browser revalidate each range: the server sends a strong ETag per file and
    answers 304 while the pack is unchanged (no body), 200/206 after a
    redeploy. See patch_chunk_loader.py and staticGameHandlerWithFallback.
    """
    for path in (OUT_DIR / "index.html", SERVER_WEB / "index.html"):
        if not path.exists():
            continue
        html = path.read_text(encoding="utf-8")
        if PACK_CACHE_BYPASS in html:
            raise SystemExit(
                f"{path}: PCK loader still bypasses the cache ({PACK_CACHE_BYPASS})"
            )
        if PACK_CACHE_REVALIDATE in html:
            print("PACK_CACHE revalidate", path.relative_to(ROOT))
        else:
            print("PACK_CACHE skipped", path.relative_to(ROOT))


def bust_pck() -> None:
    pck = OUT_DIR / "index.pck"
    if not pck.exists():
        print("PCK_BUST skipped")
        return
    stamp = time.strftime("%Y%m%d_%H%M%S")
    new_name = f"index_{stamp}.pck"
    pck.rename(OUT_DIR / new_name)
    html_path = OUT_DIR / "index.html"
    html = html_path.read_text(encoding="utf-8")
    html = html.replace('"index.pck":', f'"{new_name}":')
    html = html.replace(
        '"executable":"index",',
        f'"executable":"index","mainPack":"{new_name}",',
    )
    html_path.write_text(html, encoding="utf-8", newline="")
    print("PCK_BUST", new_name)


def patch_vk_bridge() -> None:
    # The single build serves VK and OK as well as standalone, so its shell
    # always ships VK Bridge. Adapter selection happens at runtime in
    # scripts/platform/platform.gd.
    bridge_src = ROOT / "tools" / "vk-bridge.min.js"
    if not bridge_src.exists():
        print("VK_BRIDGE skipped")
        return
    shutil.copy2(bridge_src, OUT_DIR / "vk-bridge.min.js")
    html_path = OUT_DIR / "index.html"
    html = html_path.read_text(encoding="utf-8")
    if "vk-bridge.min.js" in html:
        return
    needle = '<script src="index.js"></script>'
    if needle not in html:
        print("VK_BRIDGE index.js script not found")
        return
    block = (
        '<script src="vk-bridge.min.js"></script>\n'
        "\t\t<script>\n"
        "\t\t\twindow.__tsVKInit = window.vkBridge\n"
        "\t\t\t\t? window.vkBridge.send('VKWebAppInit').catch(function () {})\n"
        "\t\t\t\t: Promise.resolve();\n"
        "\t\t</script>\n"
        "\t\t"
    )
    html = html.replace(needle, block + needle, 1)
    html_path.write_text(html, encoding="utf-8", newline="")
    print("VK_BRIDGE patched")


def patch_reset_script() -> None:
    html_path = OUT_DIR / "index.html"
    html = html_path.read_text(encoding="utf-8")
    if "three_skies_player_id');localStorage.removeItem('three_skies_nickname')" in html:
        return
    needle = '<script src="vk-bridge.min.js"></script>'
    if needle not in html:
        return
    html = html.replace(needle, RESET_SCRIPT + needle, 1)
    html_path.write_text(html, encoding="utf-8", newline="")
    print("RESET_SCRIPT patched")


PIKABU_MARKER = "TS_PIKABU_SHELL_V1"
# The single build serves standalone, VK, OK and Pikabu. The shell decides the
# platform at runtime and loads the Pikabu SDK only on pikabu.ru, so the VK/OK
# path keeps its own bridge and no extra global ever appears elsewhere.
PIKABU_BLOCK_RE = re.compile(
    r"[ \t]*<!--\s*TS_PIKABU_SHELL_V1:start\b.*?<!--\s*TS_PIKABU_SHELL_V1:end\s*-->[ \t]*\r?\n?",
    re.S,
)
PIKABU_NEEDLE = '<script src="index.js"></script>'
PIKABU_SCRIPT = r"""		<!-- TS_PIKABU_SHELL_V1:start
		     Platform detection and the Pikabu Games SDK runner. PLATFORM is
		     "pikabu", "vk", "ok" or "none"; the SDK is fetched only on
		     pikabu.ru and every async answer leaves through a window.__pkb*
		     callback that the platform bridge installs. PkbRunner exists on
		     every platform as a stub with is_ready = false, so GDScript can
		     read it without a typeof guard. Advertising is split in two
		     formats: showAd() = fullscreen (__pkbAdResult) and
		     showRewardedAd() = rewarded (__pkbRewardedResult). Generated by
		     tools/web_export.py. -->
		<script>
		(function () {
			'use strict';

			var SDK_URL = 'https://games.pikabu.ru/sdk/sdk.js';
			// PkbSDK.init() waits for the platform handshake (postMessage from the
			// parent frame); it never settles on a page opened outside the platform,
			// so every method falls back to an empty answer after this timeout.
			var SDK_TIMEOUT_MS = 15000;
			// The shop must not sit on a blank price row: getProducts waits this
			// long for the handshake and then answers "not ready", which
			// bridge_pikabu.gd retries once before it falls back to its own prices.
			var PRODUCTS_WAIT_MS = 8000;
			// A hung ad promise must not leave the game paused forever. The
			// fullscreen screen enforces a 120 s cooldown on its own, so the
			// watchdog sits above it and only covers a promise that never
			// settles; rewarded ads get the same budget.
			var AD_TIMEOUT_MS = 130000;
			var AD_REWARDED_TIMEOUT_MS = 130000;
			// Consuming a purchase deletes it from the player's list, so the SDK
			// docs require it only after the backend confirmed the grant.
			// bridge_pikabu.gd calls PkbRunner.consume(id) at that point; this
			// stays off for the normal server-confirmed flow.
			var AUTO_CONSUME = false;

			function warn(message, detail) {
				try {
					if (!window.console || !window.console.warn) return;
					if (detail === undefined) window.console.warn('[PkbRunner] ' + message);
					else window.console.warn('[PkbRunner] ' + message, detail);
				} catch (e) {}
			}

			function report(name) {
				var args = Array.prototype.slice.call(arguments, 1);
				try {
					var fn = window[name];
					if (typeof fn === 'function') fn.apply(null, args);
				} catch (e) {}
			}

			// One line per purchase outcome, so a failed payment on the platform
			// can be read from the browser console instead of guessed from the
			// panel text. The reason is the SDK's own code (USER_UNAUTHORIZED,
			// INVALID_PRODUCT_ID, UI_BUSY, IN_PROGRESS, USER_CANCELLED, UNKNOWN).
			function logPurchase(success, id, reason) {
				try {
					if (!window.console || !window.console.log) return;
					if (success) {
						window.console.log('[PKB] purchase ok', id);
					} else {
						window.console.log('[PKB] purchase product=', id, 'reason=', reason);
					}
				} catch (e) {}
			}

			// GDScript bridge_pikabu.gd reads both: success/productId/reason and
			// the signed data of a completed purchase.
			function reportPurchase(success, id, reason, signedData) {
				logPurchase(success, id, reason);
				report('__pkbPurchase', success, id, reason || '', signedData || '');
			}

			function hostOf(url) {
				try {
					return String(new URL(url).hostname || '').toLowerCase();
				} catch (e) {
					return '';
				}
			}

			function isPikabuHost(host) {
				return host === 'pikabu.ru' || /\.pikabu\.ru$/.test(host);
			}

			function detectPlatform() {
				var host = String(window.location.hostname || '').toLowerCase();
				var rawReferrer = String(document.referrer || '');
				var referrer = hostOf(rawReferrer) || rawReferrer.toLowerCase();
				// Pikabu wins: the game is served from a pikabu.ru page or its
				// Studio test link, and its SDK must not be loaded anywhere else.
				if (isPikabuHost(host) || isPikabuHost(referrer)) return 'pikabu';
				// The VK/OK rules mirror scripts/platform/platform.gd: OK is
				// checked first because it also launches through VK Bridge.
				var launch = (String(window.location.search || '') + '&' +
					String(window.location.hash || '')).toLowerCase();
				if (launch.indexOf('vk_client=ok') !== -1 ||
						launch.indexOf('ok_client') !== -1 ||
						launch.indexOf('platform=ok') !== -1 ||
						launch.indexOf('local_access_token=') !== -1) {
					return 'ok';
				}
				if (/(^|\.)ok\.ru([\/:?#]|$)/.test(referrer)) return 'ok';
				if (launch.indexOf('vk_user_id=') !== -1 ||
						launch.indexOf('vk_app_id=') !== -1 ||
						launch.indexOf('vk_ts=') !== -1 ||
						launch.indexOf('vk_platform=') !== -1) {
					return 'vk';
				}
				return 'none';
			}

			var PLATFORM = detectPlatform();
			window.PLATFORM = PLATFORM;
			try {
				document.documentElement.setAttribute('data-platform', PLATFORM);
			} catch (e) {}

			var sdk = null;
			var sdkInit = null;
			var sdkWait = null;
			// Why the last init round did not finish: shown in the console and
			// read by bridge_pikabu.gd when the catalog comes back empty.
			var sdkError = '';
			var lastProductsError = '';
			var player = { id: '', name: '', avatar: '', isAuthorized: false };
			// purchaseId is never passed to GDScript: __pkbPurchase carries the
			// productId, so consume(id) accepts either id and maps it here.
			var pendingByProduct = {};
			var pendingByPurchase = {};
			var consumedPurchases = {};
			var gameStartedSent = false;

			function emptyPlayer() {
				return { id: '', name: '', avatar: '', isAuthorized: false };
			}

			function syncPlayer(source) {
				var data = source || (sdk && sdk.player) || null;
				if (!data) return player;
				player = {
					id: String(data.id == null ? '' : data.id),
					name: String(data.name == null ? '' : data.name),
					avatar: String(data.avatar == null ? '' : data.avatar),
					isAuthorized: !!data.isAuthorized
				};
				return player;
			}

			function loadSdkScript() {
				return new Promise(function (resolve, reject) {
					if (typeof window.PkbSDK !== 'undefined') {
						resolve();
						return;
					}
					var script = document.createElement('script');
					script.src = SDK_URL;
					script.async = true;
					script.onload = function () { resolve(); };
					script.onerror = function () { reject(new Error('pkb_sdk_load_failed')); };
					(document.head || document.body).appendChild(script);
				});
			}

			function subscribe() {
				if (!sdk || typeof sdk.on !== 'function') return;
				try {
					sdk.on('userAuthorized', function (authorized) {
						// Refresh first: __pkbAuthorized makes GDScript re-read
						// getPlayer() and the new account id must already be there.
						syncPlayer(authorized || null);
						report('__pkbAuthorized');
					});
					sdk.on('storageSaveError', function (reason) {
						warn('storage save error', reason);
					});
				} catch (e) {
					warn('subscribe failed', e);
				}
			}

			// The one real init chain: the SDK script, then PkbSDK.init() exactly
			// once per page (calling it twice throws "already initialized"). It is
			// cached for the whole page life, so a late handshake still lands.
			function beginSdk() {
				if (sdkInit) return sdkInit;
				sdkInit = loadSdkScript().then(function () {
					if (!window.PkbSDK || typeof window.PkbSDK.init !== 'function') {
						throw new Error('pkb_sdk_missing');
					}
					return window.PkbSDK.init();
				}).then(function (instance) {
					sdk = instance;
					window.__pkbSdk = sdk;
					sdkError = '';
					syncPlayer();
					subscribe();
					report('__pkbReady');
					return instance;
				}).catch(function (error) {
					sdkError = error && error.message ? String(error.message) : String(error);
					warn('SDK init failed', sdkError);
					return null;
				});
				return sdkInit;
			}

			// Waits for the handshake with a timeout that is not permanent: a page
			// opened outside the platform answers "not ready" in SDK_TIMEOUT_MS, the
			// next call starts a fresh wait on the same init promise, so readiness
			// recovers the moment PkbSDK.init() resolves instead of freezing false.
			function startSdk() {
				if (sdk) return Promise.resolve(sdk);
				// A script that never loaded is worth one more fetch; an init that
				// is still pending is only ever awaited, never called again.
				if (sdkError === 'pkb_sdk_load_failed' || sdkError === 'pkb_sdk_missing') {
					sdkInit = null;
				}
				if (sdkWait) return sdkWait;
				var init = beginSdk();
				var guard = new Promise(function (resolve) {
					setTimeout(function () {
						if (!sdk) sdkError = 'sdk_timeout';
						resolve(null);
					}, SDK_TIMEOUT_MS);
				});
				var wait = Promise.race([init, guard]);
				sdkWait = wait;
				wait.then(function (value) {
					if (value === null && !sdk && sdkWait === wait) sdkWait = null;
				});
				return wait;
			}

			// Optional budget: the shop asks with PRODUCTS_WAIT_MS so a missing
			// handshake is reported in seconds instead of after the full timeout.
			function whenReady(budgetMs) {
				if (PLATFORM !== 'pikabu') return Promise.resolve(null);
				if (sdk) return Promise.resolve(sdk);
				var ready = startSdk();
				if (!budgetMs) return ready.then(function (value) { return value || sdk; });
				var budget = new Promise(function (resolve) {
					setTimeout(function () { resolve(null); }, budgetMs);
				});
				return Promise.race([ready, budget]).then(function (value) {
					return value || sdk;
				});
			}

			// The SDK promise and the watchdog race for the same answer, so the
			// caller disarms the timer as soon as it replies. Without it a
			// backgrounded tab (JS timers stop) or an ad that never settles
			// leaves the game waiting on a callback that never comes.
			function adWatchdog(onTimeout, ms) {
				var timer = null;
				try {
					timer = setTimeout(onTimeout, ms);
				} catch (e) {
					return function () {};
				}
				return function () {
					if (timer === null) return;
					try { clearTimeout(timer); } catch (e) {}
					timer = null;
				};
			}

			// The SDK documents `{id, name, price, currencyCode, formattedPrice}`,
			// price in kopecks, and getProducts needs no authorization: a guest
			// profile gets the catalog too. The names are still normalised, because
			// one renamed field used to empty the whole shop row silently.
			function firstString(source, keys) {
				for (var i = 0; i < keys.length; i++) {
					var value = source[keys[i]];
					if (value !== undefined && value !== null && String(value) !== '') {
						return String(value);
					}
				}
				return '';
			}

			function firstNumber(source, keys) {
				for (var i = 0; i < keys.length; i++) {
					var raw = source[keys[i]];
					var value = typeof raw === 'number' ? raw : parseInt(String(raw), 10);
					if (isFinite(value) && value > 0) return value;
				}
				return 0;
			}

			function normaliseProducts(source) {
				var list = [];
				for (var i = 0; i < source.length; i++) {
					var raw = source[i];
					if (!raw || typeof raw !== 'object') continue;
					list.push({
						id: firstString(raw, ['id', 'productId', 'product_id', 'sku']),
						name: firstString(raw, ['name', 'title', 'productName']),
						price: firstNumber(raw, ['price', 'priceKopecks', 'amount']),
						currencyCode: firstString(raw, ['currencyCode', 'currency']) || 'RUB',
						formattedPrice: firstString(raw, [
							'formattedPrice', 'priceFormatted', 'formatted', 'displayPrice'
						]),
						type: firstString(raw, ['type', 'productType'])
					});
				}
				return list;
			}

			var runner = {
				// `is_ready` is a live getter (defined below the object): true only
				// after PkbSDK.init() resolved, and it changes on its own when the
				// handshake lands late. A static false was read once and cached by
				// every caller.
				platform: PLATFORM,
				sdk_url: SDK_URL,

				// Re-probes readiness and starts another wait for the handshake, so a
				// late init is picked up without a page reload.
				isReady: function () {
					if (sdk) return true;
					if (PLATFORM === 'pikabu' && !sdk) startSdk();
					return !!sdk;
				},

				// Why the last catalog request was empty: no SDK, an SDK error or a
				// catalog that really has no products. GDScript prints it.
				lastProductsError: function () {
					return String(lastProductsError || sdkError || '');
				},

				// Synchronous by design: GDScript polls it right after
				// __pkbAuthorized, and JavaScriptBridge cannot await cheaply there.
				// An empty id means the SDK has not refreshed sdk.player yet, so
				// the cached (authorized) player wins instead of being wiped.
				getPlayer: function () {
					if (sdk && sdk.player) {
						var fresh = sdk.player;
						if (fresh.id != null && String(fresh.id) !== '') syncPlayer(fresh);
					}
					return {
						id: player.id,
						name: player.name,
						avatar: player.avatar,
						isAuthorized: player.isAuthorized
					};
				},

				save: function (key, json) {
					if (!sdk || !sdk.storage) return false;
					try {
						var text = json == null ? '' : String(json);
						sdk.storage.set(String(key), text === '' ? null : JSON.parse(text));
						return true;
					} catch (e) {
						warn('save failed', e);
						return false;
					}
				},

				load: function (key) {
					if (!sdk || !sdk.storage) return 'null';
					try {
						var value = sdk.storage.get(String(key));
						return JSON.stringify(value === undefined ? null : value);
					} catch (e) {
						warn('load failed', e);
						return 'null';
					}
				},

				// Fullscreen (inter-level) ad: sdk.ads.fullscreen. The screen
				// closes itself after 3 s, the SDK keeps a 120 s cooldown, and
				// show() answers {rendered}. The game pauses before calling, so
				// every path — unsupported, cooldown, rejected promise, hung
				// promise — must still reach __pkbAdResult exactly once.
				showAd: function () {
					var finished = false;
					var disarm = null;

					function finish(shown) {
						if (finished) return false;
						finished = true;
						if (disarm) { disarm(); disarm = null; }
						report('__pkbAdResult', !!shown);
						return !!shown;
					}

					disarm = adWatchdog(function () { finish(false); }, AD_TIMEOUT_MS);

					function run() {
						return whenReady().then(function (ready) {
							var ads = ready && ready.ads ? ready.ads.fullscreen : null;
							if (!ads || typeof ads.show !== 'function') {
								return finish(false);
							}
							var canShow = typeof ads.canShow === 'function' ? ads.canShow() : true;
							return Promise.resolve(canShow).then(function (allowed) {
								if (!allowed) return finish(false);
								return Promise.resolve(ads.show()).then(function (result) {
									return finish(!!(result && result.rendered));
								}, function (error) {
									warn('ad rejected', error);
									return finish(false);
								});
							}, function (error) {
								warn('ad canShow failed', error);
								return finish(false);
							});
						}).catch(function (error) {
							warn('ad failed', error);
							return finish(false);
						});
					}

					try {
						return Promise.resolve(run());
					} catch (error) {
						warn('ad failed', error);
						return Promise.resolve(finish(false));
					}
				},

				// Rewarded ad: sdk.ads.rewarded, shown only on an explicit tap.
				// show() answers {rendered, reward}; reward === true means the
				// player watched to the end, so a closed or skipped ad must not
				// pay. The game does not pause here: GDScript owns the pause and
				// decides what the reward is worth.
				showRewardedAd: function () {
					var finished = false;
					var disarm = null;

					// Answers {rewarded, reason}: one shape everywhere, and
					// bridge_pikabu.gd reads the `rewarded` key.
					function finish(rewarded, reason) {
						if (finished) return { rewarded: false, reason: 'DUPLICATE' };
						finished = true;
						if (disarm) { disarm(); disarm = null; }
						var granted = rewarded === true;
						var code = granted ? '' : String(reason == null ? '' : reason);
						report('__pkbRewardedResult', granted, code);
						return { rewarded: granted, reason: code };
					}

					disarm = adWatchdog(function () {
						finish(false, 'TIMEOUT');
					}, AD_REWARDED_TIMEOUT_MS);

					function run() {
						return whenReady().then(function (ready) {
							var ads = ready && ready.ads ? ready.ads.rewarded : null;
							if (!ads || typeof ads.show !== 'function') {
								return finish(false, 'NOT_SUPPORTED');
							}
							var canShow = typeof ads.canShow === 'function' ? ads.canShow() : true;
							return Promise.resolve(canShow).then(function (allowed) {
								// On the 120 s cooldown or with no fill show()
								// opens nothing, so the reward is refused at once
								// instead of after a black screen.
								if (!allowed) return finish(false, 'NOT_SUPPORTED');
								return Promise.resolve(ads.show()).then(function (result) {
									return finish(
										!!(result && result.reward === true),
										(result && result.reason) || ''
									);
								}, function (error) {
									warn('rewarded ad rejected', error);
									return finish(false, 'UNKNOWN');
								});
							}, function (error) {
								warn('rewarded canShow failed', error);
								return finish(false, 'NOT_SUPPORTED');
							});
						}).catch(function (error) {
							warn('rewarded ad failed', error);
							return finish(false, 'UNKNOWN');
						});
					}

					try {
						return Promise.resolve(run());
					} catch (error) {
						warn('rewarded ad failed', error);
						return Promise.resolve(finish(false, 'UNKNOWN'));
					}
				},

				// Answers one JSON string: an array of {id, name, price, currencyCode,
				// formattedPrice, type}, or "[]" with `lastProductsError` set. The
				// callback is invoked on every path (ready, empty, rejected, hung),
				// so the bridge and the shop panel never wait forever.
				products: function (cbName) {
					lastProductsError = '';
					return whenReady(PRODUCTS_WAIT_MS).then(function (ready) {
						if (!ready) {
							lastProductsError = sdkError
								|| (PLATFORM !== 'pikabu' ? 'not_pikabu' : 'sdk_not_ready');
							warn('products unavailable', lastProductsError);
							return '[]';
						}
						if (!ready.store || typeof ready.store.getProducts !== 'function') {
							lastProductsError = 'no_store';
							warn('products unavailable', lastProductsError);
							return '[]';
						}
						return Promise.resolve(ready.store.getProducts()).then(function (list) {
							var source = Array.isArray(list)
								? list
								: (list && Array.isArray(list.products) ? list.products : []);
							var items = normaliseProducts(source);
							if (!items.length) {
								lastProductsError = source.length ? 'unparsed_catalog' : 'empty_catalog';
							}
							return JSON.stringify(items);
						}, function (error) {
							lastProductsError = 'sdk_error';
							warn('products rejected', error);
							return '[]';
						});
					}).catch(function (error) {
						lastProductsError = 'js_error';
						warn('products failed', error);
						return '[]';
					}).then(function (json) {
						if (cbName && typeof window[cbName] === 'function') {
							try {
								window[cbName](json);
							} catch (e) {
								warn('products callback failed', e);
							}
						}
						return json;
					});
				},

				purchase: function (productId, payload) {
					var id = String(productId == null ? '' : productId);
					return whenReady().then(function (ready) {
						if (!ready || !ready.store || typeof ready.store.purchase !== 'function') {
							reportPurchase(false, id, 'NOT_SUPPORTED', '');
							return false;
						}
						var options = { productId: id };
						if (payload != null && payload !== '') {
							options.developerPayload = String(payload);
						}
						return ready.store.purchase(options).then(function (result) {
							if (!result || !result.success || !result.purchase) {
								reportPurchase(false, id, (result && result.reason) || 'UNKNOWN', '');
								return false;
							}
							var purchase = result.purchase;
							var purchaseId = String(purchase.purchaseId || '');
							var consumable = !!purchase.isConsumable;
							if (purchaseId) {
								var entry = {
									purchaseId: purchaseId,
									productId: id,
									isConsumable: consumable
								};
								pendingByProduct[id] = entry;
								pendingByPurchase[purchaseId] = entry;
							}
							var signed = typeof purchase.getSignedData === 'function'
								? purchase.getSignedData()
								: Promise.resolve('');
							return Promise.resolve(signed).then(function (signedData) {
								reportPurchase(true, id, '', String(signedData || ''));
								if (AUTO_CONSUME && consumable && purchaseId) {
									return runner.consume(id);
								}
								return true;
							}, function (error) {
								warn('signed data failed', error);
								reportPurchase(false, id, 'UNKNOWN', '');
								return false;
							});
						});
					}).catch(function (error) {
						warn('purchase failed', error);
						reportPurchase(false, id, 'UNKNOWN', '');
						return false;
					});
				},

				consume: function (productOrPurchaseId) {
					var id = String(productOrPurchaseId == null ? '' : productOrPurchaseId);
					return whenReady().then(function (ready) {
						if (!ready || !ready.store || typeof ready.store.consumePurchase !== 'function') {
							return false;
						}
						var entry = pendingByProduct[id] || pendingByPurchase[id] || null;
						var purchaseId = entry ? entry.purchaseId : id;
						if (!purchaseId || consumedPurchases[purchaseId]) return false;
						// Non-consumables must stay in the player's purchase list.
						if (entry && !entry.isConsumable) return false;
						return ready.store.consumePurchase(purchaseId).then(function (result) {
							var ok = !!(result && result.success);
							if (ok) {
								// Keep the entry: a repeated call must hit the
								// consumedPurchases guard, not the raw id path.
								consumedPurchases[purchaseId] = true;
							}
							return ok;
						});
					}).catch(function (error) {
						warn('consume failed', error);
						return false;
					});
				},

				// The SDK has no vibration API of its own; the Web API is enough
				// and stays a no-op where the browser refuses it.
				vibrate: function (ms) {
					var duration = parseInt(ms, 10);
					if (!isFinite(duration) || duration <= 0) duration = 30;
					try {
						if (navigator && typeof navigator.vibrate === 'function') {
							return navigator.vibrate(duration);
						}
					} catch (e) {}
					return false;
				},

				// Called by GDScript once the first screen is ready, never right
				// after init: preloader ads are only allowed before this point.
				gameStarted: function () {
					if (gameStartedSent) return true;
					gameStartedSent = true;
					whenReady().then(function (ready) {
						if (!ready || typeof ready.gameStarted !== 'function') return;
						try {
							ready.gameStarted();
						} catch (e) {
							warn('gameStarted failed', e);
						}
					});
					return true;
				},

				signedPlayer: function () {
					return whenReady().then(function (ready) {
						if (!ready || !ready.player || typeof ready.player.getSignedData !== 'function') {
							report('__pkbSigned', '');
							return '';
						}
						return ready.player.getSignedData().then(function (jwt) {
							var token = String(jwt || '');
							report('__pkbSigned', token);
							return token;
						}, function (error) {
							warn('signed player failed', error);
							report('__pkbSigned', '');
							return '';
						});
					}).catch(function (error) {
						warn('signed player failed', error);
						report('__pkbSigned', '');
						return '';
					});
				}
			};

			// Live readiness: true only after PkbSDK.init() resolved, and never a
			// stale value. A page outside the platform keeps it false, which is the
			// truth, while every retry re-arms the wait instead of freezing.
			Object.defineProperty(runner, 'is_ready', {
				enumerable: true,
				get: function () { return !!sdk; }
			});

			window.PkbRunner = runner;

			if (PLATFORM === 'pikabu') {
				// One shared init: PkbSDK.init() must not be called twice.
				startSdk();
			}
		})();
		</script>
		<!-- TS_PIKABU_SHELL_V1:end -->
"""


def patch_pikabu_shell() -> None:
    """Add the platform detector and the Pikabu SDK runner to the export.

    The runner is inert off pikabu.ru: the SDK script is only created inside
    startSdk(), which whenReady() never reaches unless PLATFORM is "pikabu".
    Re-runs replace the marked block instead of stacking a second copy.
    """
    html_path = OUT_DIR / "index.html"
    if not html_path.exists():
        print("PIKABU skipped: no index.html")
        return
    html = html_path.read_text(encoding="utf-8")
    if PIKABU_MARKER in html:
        html = PIKABU_BLOCK_RE.sub("", html)
    if PIKABU_NEEDLE not in html:
        print("PIKABU skipped: index.js script not found")
        return
    html = html.replace(PIKABU_NEEDLE, PIKABU_SCRIPT + PIKABU_NEEDLE, 1)
    html_path.write_text(html, encoding="utf-8", newline="")
    print("PIKABU patched", PIKABU_MARKER)


def patch_splash() -> None:
    splash = ROOT / "ui" / "splash.jpg"
    if not splash.exists():
        print("SPLASH skipped")
        return
    shutil.copy2(splash, OUT_DIR / "index_splash.jpg")
    html_path = OUT_DIR / "index.html"
    html = html_path.read_text(encoding="utf-8")
    html = html.replace('src="index.png"', 'src="index_splash.jpg"')
    html = html.replace("background-color: #242424;", "background-color: #070a12;")
    html = html.replace("background-color: black;", "background-color: #070a12;")
    html_path.write_text(html, encoding="utf-8", newline="")
    (OUT_DIR / "index.png").unlink(missing_ok=True)
    print("SPLASH patched")


LEGAL_MARKER = "SINGLE_PCK_LEGAL_V3"
LEGAL_CSS = """
		/* SINGLE_PCK_LEGAL_V3: the 12+ badge on the initial loader. The legal
		   documents are already provided by the VK/OK cabinet, so the loader
		   carries no consent line and no outbound links. The platform shells
		   (/game-vk/, /game-ok/) are bare redirects and never get this block. */
		#age-rating {
			position: fixed;
			top: 14px;
			right: 20px;
			z-index: 6;
			color: #ffffff;
			font-family: 'Noto Sans', 'Droid Sans', Arial, sans-serif;
			font-size: 22px;
			font-weight: 700;
			line-height: 1;
			text-shadow: 0 1px 3px rgba(0, 0, 0, 0.95), 1px 0 2px rgba(0, 0, 0, 0.9);
			pointer-events: none;
		}
"""

LEGAL_HTML = """		<div id="age-rating">12+</div>
"""
LEGAL_SCRIPT_NEEDLE = "getElementById('age-rating')"

LEGAL_SCRIPT = """		<script>
		(function () {
			function sync() {
				var status = document.getElementById('status');
				var age = document.getElementById('age-rating');
				var hidden = true;
				if (status) {
					hidden = status.hidden || getComputedStyle(status).display === 'none';
				}
				if (age) age.style.display = hidden ? 'none' : '';
			}
			var status = document.getElementById('status');
			if (status && window.MutationObserver) {
				new MutationObserver(sync).observe(status, { attributes: true, attributeFilter: ['style', 'class', 'hidden'] });
			}
			window.setInterval(sync, 100);
			sync();
		})();
		</script>
"""


def patch_legal_overlay() -> None:
    html_path = OUT_DIR / "index.html"
    html = html_path.read_text(encoding="utf-8")
    if LEGAL_MARKER in html:
        # Already v3: only the 12+ badge, no consent line. Re-runs are no-ops.
        return
    if "</style>" not in html:
        print("LEGAL skipped: no style tag")
        return
    html = html.replace("</style>", LEGAL_CSS + "\t\t</style>", 1)
    if '<div id="status">' in html:
        html = html.replace('<div id="status">', LEGAL_HTML + '<div id="status">', 1)
    elif "</body>" in html:
        html = html.replace("</body>", LEGAL_HTML + "\t</body>", 1)
    # Insert the hide/show observer only if the page has no copy yet, so a
    # re-run never stacks a second interval.
    if LEGAL_SCRIPT_NEEDLE not in html and "</body>" in html:
        html = html.replace("</body>", LEGAL_SCRIPT + "\t</body>", 1)
    html_path.write_text(html, encoding="utf-8", newline="")
    print("LEGAL patched v3")


BOOT_SINGLE_BAR_MARKER = "__tsBootSingleBar"

# One progress bar for the whole first entry. Godot reports the wasm download
# through `onProgress` and the Range patch (tools/patch_chunk_loader.py) fetches
# the PCK separately; both wrote the same <progress> with their own max, so the
# bar completed and then restarted for the second file — two bars before the
# lobby. Here both byte counters feed one monotonic bar (capped at 92%), and the
# splash overlay stays opaque over the canvas until the game reports the first
# drawn lobby frame (window.__tsGameReady, scripts/lobby.gd).
BOOT_SINGLE_BAR_SCRIPT = """
		<script>
		/* TS_BOOT_SINGLE_BAR: one loader bar from the first paint to the lobby. */
		(function () {
			var boot = window.__tsBoot || (window.__tsBoot = {
				pck: 0, pckTotal: 0, wasm: 0, wasmTotal: 0, shown: 0, ready: false, seeded: false
			});
			var CAP = 0.92;

			function seed() {
				if (boot.seeded) {
					return;
				}
				boot.seeded = true;
				try {
					if (typeof GODOT_CONFIG === 'undefined') {
						return;
					}
					var sizes = GODOT_CONFIG.fileSizes || {};
					boot.pckTotal = sizes[GODOT_CONFIG.mainPack] || 0;
					boot.wasmTotal = sizes[(GODOT_CONFIG.executable || 'index') + '.wasm'] || 0;
				} catch (err) {}
			}

			window.__tsBootProgress = function (kind, loaded, total) {
				if (boot.ready) {
					return;
				}
				seed();
				var bytes = Number(loaded) || 0;
				var size = Number(total) || 0;
				if (bytes < 0 || size <= 0) {
					return;
				}
				if (kind === 'pck') {
					boot.pckTotal = size;
					boot.pck = Math.max(boot.pck, Math.min(bytes, size));
				} else if (kind === 'wasm') {
					boot.wasmTotal = size;
					boot.wasm = Math.max(boot.wasm, Math.min(bytes, size));
				} else {
					return;
				}
				var totalAll = boot.pckTotal + boot.wasmTotal;
				if (totalAll <= 0) {
					return;
				}
				// Two parallel downloads: the sum of their bytes is the only
				// number that never jumps backwards. The shown value is clamped
				// on top of it (a Content-Range correction can shrink a total),
				// so the bar can never restart half way.
				var ratio = (boot.pck + boot.wasm) / totalAll;
				boot.shown = Math.max(boot.shown, Math.min(1, ratio));
				var bar = document.getElementById('status-progress');
				if (bar) {
					bar.max = 1000;
					bar.value = Math.round(Math.min(boot.shown, CAP) * 1000);
				}
			};

			window.__tsGameReady = function () {
				if (boot.ready) {
					return;
				}
				boot.ready = true;
				boot.pck = boot.pckTotal;
				boot.wasm = boot.wasmTotal;
				boot.shown = 1;
				var bar = document.getElementById('status-progress');
				if (bar) {
					bar.max = 1000;
					bar.value = 1000;
				}
				var overlay = document.getElementById('status');
				if (!overlay) {
					return;
				}
				overlay.style.transition = 'opacity 180ms linear';
				overlay.style.opacity = '0';
				setTimeout(function () {
					overlay.style.display = 'none';
				}, 200);
			};
			window.__tsBootSingleBar = 'patched';
		})();
		</script>
"""

# Exact stock shell fragments of the Godot 4.7 web template (godot.html). The
# replacement keeps the loading bar and the overlay alive past `startGame`:
# removing them there is what showed the second (engine init) pass.
BOOT_STOCK_ONPROGRESS = """			'onProgress': function (current, total) {
				if (current > 0 && total > 0) {
					statusProgress.value = current;
					statusProgress.max = total;
				} else {
					statusProgress.removeAttribute('value');
					statusProgress.removeAttribute('max');
				}
			},"""

BOOT_SINGLE_BAR_ONPROGRESS = """			// TS_BOOT_SINGLE_BAR: the wasm download feeds the same one bar.
			'onProgress': function (current, total) {
				if (current > 0 && total > 0) {
					window.__tsBootProgress('wasm', current, total);
				}
			},"""

BOOT_STOCK_HIDE = """		}).then(() => {
			setStatusMode('hidden');
		}, displayFailureNotice);"""

BOOT_SINGLE_BAR_HIDE = """		}).then(() => {
			// TS_BOOT_SINGLE_BAR: the splash overlay stays on top of the canvas
			// until the lobby reports its first drawn frame
			// (window.__tsGameReady). Hiding it here started the second bar and
			// then showed the bare canvas while the engine initialized.
			setTimeout(function () {
				if (window.__tsGameReady) {
					window.__tsGameReady();
				}
			}, 25000);
		}, displayFailureNotice);"""


def patch_boot_single_bar(path: Path) -> bool:
    html = path.read_text(encoding="utf-8")
    if BOOT_SINGLE_BAR_MARKER in html:
        return False
    needle = '<script src="index.js"></script>'
    if needle not in html:
        raise SystemExit(f"{path}: index.js script tag not found")
    if BOOT_STOCK_ONPROGRESS not in html:
        raise SystemExit(f"{path}: stock onProgress handler not found")
    if BOOT_STOCK_HIDE not in html:
        raise SystemExit(f"{path}: stock status hide not found")
    html = html.replace(needle, needle + BOOT_SINGLE_BAR_SCRIPT, 1)
    html = html.replace(BOOT_STOCK_ONPROGRESS, BOOT_SINGLE_BAR_ONPROGRESS, 1)
    html = html.replace(BOOT_STOCK_HIDE, BOOT_SINGLE_BAR_HIDE, 1)
    path.write_text(html, encoding="utf-8", newline="")
    return True


WEB_META_MARKER = "TS_WEB_META_V1"
WEB_GAME_URL = "https://three-skies-server.relaxdev.ru/game/"
WEB_IMAGE_URL = WEB_GAME_URL + "og-image.jpg"
# Icon files live in ui/ next to logo.png and splash.jpg. The exporter copies
# them under their own names, so /game/favicon.png and friends stay stable.
ICON_ASSETS = (
    "favicon.png",
    "apple-touch-icon.png",
    "favicon.ico",
    "og-image.jpg",
)
META_DESCRIPTION = (
    "«Небесные осколки» — бесплатная командная игра 3v3 за Оболочку: "
    "собирайте небесные осколки, качайте героя и ведите команду к победе. "
    "Играется в браузере на компьютере и телефоне."
)
OG_DESCRIPTION = (
    "Командная игра 3v3 за Оболочку: собирайте небесные осколки и ведите "
    "команду к победе. Бесплатно в браузере."
)
WEB_META_BLOCK = f"""\t\t<!-- {WEB_META_MARKER}:start
\t\t     Language, description, Open Graph and real icons. Written by
\t\t     tools/web_export.py after the export; a re-run replaces this block. -->
\t\t<meta name="description" content="{META_DESCRIPTION}">
\t\t<meta name="theme-color" content="#070a12">
\t\t<meta property="og:site_name" content="Небесные осколки">
\t\t<meta property="og:type" content="website">
\t\t<meta property="og:locale" content="ru_RU">
\t\t<meta property="og:title" content="Небесные осколки">
\t\t<meta property="og:description" content="{OG_DESCRIPTION}">
\t\t<meta property="og:url" content="{WEB_GAME_URL}">
\t\t<meta property="og:image" content="{WEB_IMAGE_URL}">
\t\t<meta property="og:image:type" content="image/jpeg">
\t\t<meta property="og:image:width" content="1200">
\t\t<meta property="og:image:height" content="630">
\t\t<meta property="og:image:alt" content="Небесные осколки: герои 3v3 у небесного осколка">
\t\t<meta name="twitter:card" content="summary_large_image">
\t\t<link rel="icon" type="image/png" sizes="64x64" href="/game/favicon.png">
\t\t<link rel="icon" type="image/x-icon" sizes="32x32" href="/game/favicon.ico">
\t\t<link rel="apple-touch-icon" sizes="180x180" href="/game/apple-touch-icon.png">
\t\t<!-- {WEB_META_MARKER}:end -->
"""
WEB_META_BLOCK_RE = re.compile(
    r"[ \t]*<!--\s*TS_WEB_META_V1:start\b.*?<!--\s*TS_WEB_META_V1:end\s*-->[ \t]*\r?\n?",
    re.S,
)
# Godot exports a placeholder icon pair (index.icon.png / index.apple-touch-icon.png)
# that renders as an empty grey square. Both are dropped when our links go in.
GD_PLACEHOLDER_ICONS_RE = re.compile(
    r"[ \t]*<link\b[^>]*(?:index\.icon\.png|index\.apple-touch-icon\.png)[^>]*>[ \t]*\r?\n?",
    re.I,
)


def _set_html_lang(html: str, lang: str) -> str:
    """Force the <html> language attribute, adding it when the export has none."""
    match = re.search(r"<html\b[^>]*>", html, re.I)
    if not match:
        return html
    tag = match.group(0)
    if re.search(r"\blang\s*=", tag, re.I):
        tag = re.sub(
            r"\blang\s*=\s*([\"'])[^\"']*\1", f'lang="{lang}"', tag, count=1, flags=re.I
        )
    else:
        tag = tag[:-1].rstrip() + f' lang="{lang}">'
    return html[: match.start()] + tag + html[match.end() :]


def patch_meta_and_icons() -> None:
    """Icons, `<html lang="ru">`, description and Open Graph for the export.

    VK/OK moderation and link previews read the head of /game/index.html: it
    used to say lang="en", had no description and showed Godot's empty grey
    placeholder icon. The icons are copied from ui/ as-is, so a rebuild never
    needs Pillow. Runs after export and before prepare_server_web, which is
    what puts the files into server/web. Every step is idempotent: our block
    carries start/end markers and is replaced, never stacked.
    """
    for name in ICON_ASSETS:
        source = ROOT / "ui" / name
        if not source.exists():
            print("META_ICON missing", name)
            continue
        shutil.copy2(source, OUT_DIR / name)

    html_path = OUT_DIR / "index.html"
    if not html_path.exists():
        print("META skipped: no index.html")
        return
    html = html_path.read_text(encoding="utf-8")
    html = _set_html_lang(html, "ru")
    html = GD_PLACEHOLDER_ICONS_RE.sub("", html)
    html = WEB_META_BLOCK_RE.sub("", html)
    close = html.rfind("</head>")
    if close == -1:
        print("META skipped: no </head>")
        html_path.write_text(html, encoding="utf-8", newline="")
        return
    # Insert at the start of the </head> line so the block keeps its indent
    # even when the export puts </head> on a whitespace-only line.
    line_start = html.rfind("\n", 0, close) + 1
    if html[line_start:close].strip():
        line_start, tail = close, ""
    else:
        tail = html[line_start:close]
    html = html[:line_start] + WEB_META_BLOCK + tail + html[close:]
    print("META patched")
    html_path.write_text(html, encoding="utf-8", newline="")


DPR_DESKTOP_MARKER = "TS_DPR_CLAMP_DESKTOP"
DPR_OLD_COMMENT = "/* TS_DPR_CLAMP: phones/VK pay DPR 2.5-4 for a 960x540 HUD. */"
DPR_NEW_COMMENT = (
    "/* TS_DPR_CLAMP_DESKTOP: phones and desktops both cap the canvas backing "
    "store. */"
)
DPR_OLD_BRANCH_RE = re.compile(r"else if \(phone\) \{\s*cap = 1\.5;\s*\}")
DPR_NEW_BRANCH = (
    "else {\n"
    "\t\t\t\t// Phones capped at 1.5 before, desktops had no cap: a DPR 2-3\n"
    "\t\t\t\t// screen drew 4-9x the pixels of a 1280x720 canvas. 1.5 keeps\n"
    "\t\t\t\t// UI text crisp while the WebGL canvas stays near the 3D\n"
    "\t\t\t\t// resolution. ?dpr=native or ?dpr=<1..3> overrides.\n"
    "\t\t\t\tcap = 1.5;\n"
    "\t\t\t}"
)


def patch_dpr_cap_html(path: Path) -> bool:
    """Rewrite the phone-only DPR clamp into a phone+desktop cap."""
    if not path.exists():
        return False
    html = path.read_text(encoding="utf-8")
    if DPR_DESKTOP_MARKER in html:
        return False
    html = html.replace(DPR_OLD_COMMENT, DPR_NEW_COMMENT, 1)
    html, count = DPR_OLD_BRANCH_RE.subn(DPR_NEW_BRANCH, html, count=1)
    if count == 0:
        return False
    path.write_text(html, encoding="utf-8", newline="")
    return True


def patch_quality_shell() -> None:
    """Cap the canvas backing store on desktop as well as on phones.

    The WebGL cost scales with devicePixelRatio squared: 1440x734 CSS at DPR 2
    is 2880x1468, four times the pixels of DPR 1, for a 3D view that is drawn
    near 1280x720 anyway. phones were already capped at 1.5; desktops and
    scaled Windows/Retina screens now are too. `?dpr=native` restores the old
    behaviour for measurements, `?dpr=<1..3>` picks an explicit value.
    """
    for path in (OUT_DIR / "index.html", SERVER_WEB / "index.html"):
        if patch_dpr_cap_html(path):
            print("DPR_CAP", path.relative_to(ROOT))


def copy_editor_page() -> None:
    editor = ROOT / "ui_editor.html"
    if not editor.exists():
        print("EDITOR skipped")
        return
    shutil.copy2(editor, OUT_DIR / "ui_editor.html")
    layout_file = ROOT / "ui_layout.json"
    if layout_file.exists():
        shutil.copy2(layout_file, OUT_DIR / "ui_layout.json")
    web_layout_file = ROOT / "ui_layout_web.json"
    if web_layout_file.exists():
        shutil.copy2(web_layout_file, OUT_DIR / "ui_layout_web.json")
    editor_bg = ROOT / "editor-bg"
    if editor_bg.is_dir():
        target_bg = OUT_DIR / "editor-bg"
        if target_bg.exists():
            shutil.rmtree(target_bg)
        shutil.copytree(editor_bg, target_bg)
    for source_name, target_name in (
        ("Philosopher-Regular.ttf", "philosopher.ttf"),
        ("Philosopher-Bold.ttf", "philosopher_bold.ttf"),
    ):
        source = ROOT / "assets" / "fonts" / source_name
        if source.exists():
            shutil.copy2(source, OUT_DIR / target_name)
    print("EDITOR copied")


def copy_payment_icon() -> None:
    # VK/OK require a non-empty photo_url in the order box. Serve the shard
    # icon from the game server, not raw.githubusercontent (OK CSP blocks it).
    icon = ROOT / "ui" / "icons" / "sky_shard.png"
    if not icon.exists():
        print("PAYMENT_ICON skipped")
        return
    shutil.copy2(icon, OUT_DIR / "shard.png")
    print("PAYMENT_ICON copied")


def prepare_server_web(pack: Path) -> None:
    """Copy the single build into server/web as one index.pck."""
    SERVER_WEB.mkdir(parents=True, exist_ok=True)
    for old in SERVER_WEB.iterdir():
        if old.is_file():
            old.unlink()
        elif old.is_dir():
            shutil.rmtree(old)

    html = (OUT_DIR / "index.html").read_text(encoding="utf-8")
    total = 0
    for source in OUT_DIR.iterdir():
        target = SERVER_WEB / ("index.pck" if source == pack else source.name)
        if source.is_dir():
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(source, target)
            continue
        if not source.is_file():
            continue
        shutil.copy2(source, target)
        total += target.stat().st_size
    html = html.replace(pack.name, "index.pck")
    (SERVER_WEB / "index.html").write_text(html, encoding="utf-8", newline="")
    patch_chunk_loader(SERVER_WEB / "index.html")
    verify_pack_cache()
    print(f"SERVER_WEB {SERVER_WEB} files={len(list(SERVER_WEB.iterdir()))} bytes={total}")
    print(f"PCK {pack.name} -> index.pck")


def _redirect_shell(always_ok: bool) -> str:
    marker = "true" if always_ok else "false"
    return f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Небесные осколки</title>
</head>
<body style="margin:0;background:#070a12;color:#e8ecf5;font-family:system-ui,sans-serif">
<p style="padding:24px">Открываем игру…</p>
<script>
(function () {{
  var search = window.location.search || "";
  var hash = window.location.hash || "";
  var addOK = {marker};
  var fromOK = String(document.referrer || "").indexOf("ok.ru") !== -1;
  if ((addOK || fromOK) && search.indexOf("vk_client=ok") === -1) {{
    search += (search ? "&" : "?") + "vk_client=ok";
  }}
  // Preserve every launcher param, including vk_user_id/sign/vk_ts in the
  // query or the hash. The single build detects VK/OK from them at runtime.
  window.location.replace("/game/" + search + hash);
}})();
</script>
<noscript><p style="padding:24px"><a style="color:#f2c35c" href="/game/">Открыть игру</a></p></noscript>
</body>
</html>
"""


def write_platform_shells() -> None:
    """Write thin redirect shells for the old VK/OK URLs.

    The shells contain no PCK: they only forward to /game/ and preserve the
    launch params. `/game-ok/` always marks itself as OK; `/game-vk/` marks
    itself as OK only when the parent frame is ok.ru, because the OK app uses
    the same URL.
    """
    for name in PLATFORM_SHELLS:
        always_ok = name == "web-ok"
        for root in (ROOT / "build" / name, ROOT / "server" / name):
            if root.exists():
                shutil.rmtree(root)
            root.mkdir(parents=True, exist_ok=True)
            (root / "index.html").write_text(
                _redirect_shell(always_ok), encoding="utf-8", newline=""
            )
        print("SHELL", name, "always_ok=" + str(always_ok))


def check_ui_glyphs() -> None:
    """Refuse to build a PCK whose UI strings need glyphs Philosopher lacks.

    A missing glyph renders as a tofu square in the shipped build and is only
    visible by eye, so the check runs before the export starts.
    """
    problems = scan_ui_glyphs()
    if not problems:
        print("GLYPH_GUARD ok: UI strings only use supported glyphs")
        return
    print(
        "GLYPH_GUARD_FAIL: %d unsupported Philosopher glyph(s); PCK not built"
        % len(problems)
    )
    for problem in problems:
        print("  " + problem.format())
    raise SystemExit(1)


def main() -> None:
    parser = argparse.ArgumentParser(description="Export the single universal web build.")
    parser.add_argument(
        "--platform",
        default="standalone",
        help="kept for compatibility; every value produces the same single build",
    )
    args = parser.parse_args()
    if args.platform != "standalone":
        print("SINGLE_BUILD: --platform", args.platform, "is ignored")
    print("PLATFORM single PRESET", PRESET_NAME, "OUT", OUT_DIR)
    check_ui_glyphs()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if BACKUP.exists():
        BACKUP.unlink()
    shutil.copy2(PROJECT, BACKUP)
    try:
        original = PROJECT.read_text(encoding="utf-8")
        modified = set_method(original, "gl_compatibility")
        if modified == original:
            raise SystemExit("renderer settings were not found")
        PROJECT.write_text(modified, encoding="utf-8", newline="")
        print("RENDERER", [ln.strip() for ln in modified.splitlines() if "rendering_method" in ln])

        for old in OUT_DIR.iterdir():
            if old.is_file():
                old.unlink()
        result = subprocess.run(
            [
                "godot_console",
                "--headless",
                "--path",
                str(ROOT),
                "--export-release",
                PRESET_NAME,
                str(OUT_DIR / "index.html"),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=1800,
        )
        print("EXPORT_EXIT", result.returncode)
        print(result.stdout[-6000:])
        print(result.stderr[-6000:])
        if result.returncode != 0:
            raise SystemExit(result.returncode)
    finally:
        shutil.copy2(BACKUP, PROJECT)
        BACKUP.unlink()
        print("RESTORED project.godot")

    bust_pck()
    patch_chunk_loader(OUT_DIR / "index.html")
    patch_vk_bridge()
    patch_reset_script()
    # Platform detector + Pikabu SDK runner. Must be in place before index.js
    # boots, and before prepare_server_web copies build/web to server/web.
    patch_pikabu_shell()
    patch_splash()
    patch_legal_overlay()
    changed = patch_boot_single_bar(OUT_DIR / "index.html")
    print(("BOOT_SINGLE_BAR patched " if changed else "BOOT_SINGLE_BAR already ") + "TS_BOOT_SINGLE_BAR")
    # Diagnostics + phone DPR cap must be in place before prepare_server_web
    # copies build/web to server/web. The probe is inert without ?perf=1.
    patch_web_shell(OUT_DIR, ROOT)
    copy_editor_page()
    copy_payment_icon()
    # Meta, Open Graph and the real icons must be in place before
    # prepare_server_web copies build/web to server/web.
    patch_meta_and_icons()

    packs = sorted(OUT_DIR.glob("index_*.pck"))
    if len(packs) != 1:
        raise SystemExit(f"expected one index_*.pck in {OUT_DIR}, found {len(packs)}")
    prepare_server_web(packs[0])
    # After the copy: both build/web and server/web get the desktop DPR cap.
    patch_quality_shell()
    write_platform_shells()

    print("FILES")
    total = 0
    for p in sorted(OUT_DIR.iterdir()):
        size = p.stat().st_size
        total += size
        print(f"  {p.name}: {size}")
    print(f"TOTAL {total}")


if __name__ == "__main__":
    main()
