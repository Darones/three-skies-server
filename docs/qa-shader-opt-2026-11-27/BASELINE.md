# BASELINE — shader-link cost, «Небесные осколки» (three-skies)

- **Date:** 2026-11-27
- **Build:** label `20261127_164430` (deploy commit `3f23ea2` in `origin/main`, per `AGENTS.md` «Сборка 27.11.2026 (день, 16:47 MSK)»).
- **PCK SHA256:** `15E29D919B66655DEE5B21F47F3CCD974FB15AF303196D64FCD6FB8E591E26E0`
- **PCK size:** 27 872 184 bytes (`index_20261127_164430.pck`, verified served byte-for-byte and re-hashed locally).
- **Machine:** Windows; hardwareConcurrency 28; deviceMemory 32 GB.
- **Chrome:** `Google Chrome 158.0.8127.88`.
- **glRenderer:** `ANGLE (AMD, Radeon RX 570 Series (0x000067DF) Direct3D11 vs_5_0 ps_5_0, D3D11)` — the known-slow ANGLE-D3D11 path.
- **Source:** frozen copy of the deployed build served at `http://127.0.0.1:8123/` (Python http.server, port 8123).

## Table

| tag | viewport/quality | links | link block s | unique variants | worst ms | USE_RADIANCE_MAP n | DO_SIDE_CHECK n | USE_INSTANCING n | LIGHT_RIM_USED n | ALPHA_SCISSOR_USED n |
|---|---|---|---|---|---|---|---|---|---|---|
| base-844-r1 | 844×390 / mobile low | 206 | 68.44 | 107 | 2570.3 | 110 | 70 | 52 | 6 | 6 |
| base-844-r2 | 844×390 / mobile low | 206 | 67.24 | 108 | 2481.5 | 111 | 71 | 52 | 6 | 6 |
| base-1440-r1 | 1440×734 / desktop | 206 | 67.73 | 108 | 2508.7 | 111 | 71 | 52 | 6 | 6 |

`link block s` = `shader.linkBlockMs / 1000` (sum of blocking `getProgramParameter(LINK_STATUS)`).
`blocks >30 ms`: 131 / 132 / 132.

## Run-to-run spread

- Two identical 844×390 runs: link block 68.44 s vs 67.24 s → **±0.9%** around ~67.8 s; worst single link 2570.3 ms vs 2481.5 ms (~3.6%); unique variants 107 vs 108. All within the ±10% noise band.
- Desktop 1440×734 vs mobile 844×390: link block 67.73 s vs 67.24–68.44 s (**<1.5% delta**) — viewport/quality has no measurable effect on shader-link cost; the same 206 programs are linked either way.
- Interpretation: run-to-run difference of ±10% is noise; any optimization must show **>15%** reduction in `link block s` (or a large drop in program count) to count as a win.

## Worst 5 blocks (per run)

### base-844-r1
1. 2570.3 ms — `APPLY_TONEMAPPING,BASE_PASS,DIFFUSE_BURLEY,DISABLE_REFLECTION_PROBE,FRAGMENT_CODE_USED,LIGHT_RIM_USED,MATERIAL_UNIFORMS_USED,MAX_VIEWS,NORMAL_USED,REFLECTION_AMBIENT_ENVIRONMENT,SPECULAR_SCHLICK_GGX,TONEMAPPER_REINHARD,USE_INSTANCING,USE_RADIANCE_MAP,UV_USED,VERTEX_CODE_USED`
2. 2436.5 ms — same, no `USE_INSTANCING`
3. 2337.2 ms — `ALPHA_SCISSOR_USED` + `DO_SIDE_CHECK` + `USE_INSTANCING` + `USE_RADIANCE_MAP`
4. 2326.8 ms — `ALPHA_SCISSOR_USED` + `DO_SIDE_CHECK` + `USE_RADIANCE_MAP`
5. 2323.9 ms — `USE_INSTANCING` + `USE_RADIANCE_MAP`

### base-844-r2
1. 2481.5 ms — `...LIGHT_RIM_USED...USE_INSTANCING,USE_RADIANCE_MAP...`
2. 2469.7 ms — same, no `USE_INSTANCING`
3. 2286.2 ms — `DO_SIDE_CHECK` + `TANGENT_USED` + `USE_RADIANCE_MAP`
4. 2259.2 ms — `DISABLE_VELOCITY,MATERIAL_UNIFORMS_USED,MAX_VIEWS,PROCESS_CODE_USED,START_CODE_USED,USERDATA1_USED`
5. 2257.5 ms — `DO_SIDE_CHECK` + `TANGENT_USED` + `USE_INSTANCING` + `USE_RADIANCE_MAP`

### base-1440-r1
1. 2508.7 ms — `...LIGHT_RIM_USED...USE_RADIANCE_MAP...`
2. 2458.5 ms — `...USE_INSTANCING,USE_RADIANCE_MAP...`
3. 2328.3 ms — `ALPHA_SCISSOR_USED` + `DO_SIDE_CHECK` + `USE_RADIANCE_MAP`
4. 2313.8 ms — `DO_SIDE_CHECK` + `USE_INSTANCING` + `USE_RADIANCE_MAP`
5. 2305.5 ms — `ALPHA_SCISSOR_USED` + `DO_SIDE_CHECK` + `USE_RADIANCE_MAP`

## Console errors (other than the known Screen-space AA warning)

In all three runs the console shows exactly two other lines:

1. `ERROR: Parse JSON failed. Error at line 0: Unknown error getting token` (`core/io/json.cpp:629`) — fired once, ~right after `[Platform] id=standalone` + `[NET]` startup. First-run/empty `user://` JSON (save/config) on a fresh Chrome profile; pre-existing and benign, unrelated to shader linking.
2. `WARNING: [WarmupFlow] прогрев прерван по бюджету 28 с` — warmup truncated at the 28 s budget (matches `[WarmupFlow] pacing total=… truncated=true`). Expected by design.

No `exceptionThrown`, no `unhandledrejection`, no other `error`-level messages were recorded.

## Tutorial warmup completion

All three runs reached the tutorial and completed the warmup before the run ended:

- base-844-r1: `[Tutorial] warmup done ms=2184`; `[WarmupFlow] pacing total=42.79s … truncated=true`
- base-844-r2: `[Tutorial] warmup done ms=2267`; `[WarmupFlow] pacing total=42.07s … truncated=true`
- base-1440-r1: `[Tutorial] warmup done ms=2450`; `[WarmupFlow] pacing total=42.30s … truncated=true`

## Artifacts (untracked, under `docs/qa-shader-opt-2026-11-27/base/`)

- `docs/qa-shader-opt-2026-11-27/base/base-844-r1.json` + `base-844-r1-boot.png` + `base-844-r1-run.png`
- `docs/qa-shader-opt-2026-11-27/base/base-844-r2.json` + `base-844-r2-boot.png` + `base-844-r2-run.png`
- `docs/qa-shader-opt-2026-11-27/base/base-1440-r1.json` + `base-1440-r1-boot.png` + `base-1440-r1-run.png`
