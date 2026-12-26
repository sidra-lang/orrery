# `orrery.sdr` — Repository Engineering Guidelines

`orrery.sdr` is a **100% pure-Sidra**, 2D + 2.5D + 3D compatible **AI-Native deterministic game engine**.

## Architectural Iron Laws

1. **Strict Acyclic Three-Layer DAG**:
   ```
   Layer 1 (`src/sim/`)  <--  Layer 2 (`src/argus/`)  <--  Layer 3 (`src/view/`, Phase 2+)
   ```
   - `src/sim/` MUST NEVER import `argus`, `view`, `carafe`, `three`, or any OS IO/clock/global-RNG modules (`sys.io`, `sys.fs`, `sys.time`, `sys.net`, `std.rand`).
   - `src/argus/` reads and drives `src/sim/` deterministically and stays headless (no windowing or GPU dependency in Phase 1).
   - `src/view/` (Phase 2+) consumes read-only render snapshots and audio events from `sim`/`argus`; never mutates simulation state directly.

2. **100% Pure Sidra**:
   - All engine logic, spatial queries, JSON codec, MCP schema, and `llms.txt` generation MUST be written in pure Sidra.
   - Follow modern Sidra 0.9.0 style: `cell`/`@`/`<-` mutable cells, no `Mk*` ADT constructor prefixes, `[lints] effect-l3 = "deny"` and `effect-accidental-l3 = "deny"`.

3. **Verify-First (Spec-First) Development**:
   - All decidable invariants (generational `EntityId` slot safety, 60 Hz fixed-step accumulator conservation, NaN/Inf scrubbing, AABB/Circle/Sphere/Capsule/Ray slab geometry, input routing priority, `replayDiff` first-divergence index) MUST be stated from independent specifications as `verified def` or `--protocol --induction` proofs.
   - Production hot paths MUST call the verified kernels as the Single Source of Truth (no duplicated unverified logic, no unwired orphan proofs).

## Build, Verify & Test Commands

- Typecheck & lint (zero warnings):
  ```sh
  sidra check
  ```
- Static SMT verification (IEEE/BV kernels + Real geometry + ∞-step protocol induction):
  ```sh
  make verify
  ```
- End-to-end test suite (2D + 3D + 2.5D + 16-way parallel determinism):
  ```sh
  sidra test
  ```
- Full gate:
  ```sh
  make all
  ```

## Module Layout

- `src/orrery.sdr` — Public facade re-exporting Layer 1, Layer 2 & Layer 3 entry points.
- `src/sim/math.sdr` — Unified `Vec2`/`Vec3`/`Quat`/`Transform` (3D native + zero-cost 2D/2.5D views) + verified NaN/Inf scrubbing.
- `src/sim/rng.sdr` — Explicit-state SplitMix64 + Xoshiro256++ deterministic PRNG (zero global state).
- `src/sim/spatial.sdr` — Unified Ray/Overlap/Sweep protocol, 2D (`Aabb2`/`Circle`/`Grid2`), 3D (`Aabb3`/`Sphere`/`Capsule`/`Bvh3`).
- `src/sim/world.sdr` — Generational `EntityId`, 60 Hz fixed-step accumulator, `InputFrame` + who-ate-input trace, canonical `WorldDigest`, `replayDiff`.
- `src/argus/runner.sdr` — Lock-free headless parallel multi-instance runner (16+ isolated worlds via `std.conc`).
- `src/argus/introspect.sdr` — Frozen introspection primitives (`step`/`getEntities`/`getInputTrace`/`getFeelReport`/`diffReplays`), pure-Sidra JSON codec, compact `< 2k` token MCP Toolset (`sim`/`inspect`/`critic`), and source-driven `llms.txt` generator.
- `src/argus/server.sdr` — Live loopback Argus HTTP/1.1 API and stdio JSON-RPC 2.0 MCP server (Layer 3 injected via IoC `ArgusHooks`).
- `src/view/{png,camera,audio,viewport}.sdr` — Deterministic pure-Sidra PNG encoder, unified 2D/2.5D/3D camera, `AudioBus` + `AudioFeelReport`, and headless software rasterizer baseline.
- `src/view/{input,hud_model,gpu}.sdr` — Real-time `InputCapture` → deterministic `InputFrame` recorder, HUD ratio/modal data contract, and GPU scene instance packet bridge.
- `host/{orrery_macos.m,audio_macos.m,orrery_web.js,audio_web.js}` — Minimal platform glue for macOS (`CAMetalLayer` + Carafe HUD overlay + `AVAudioEngine`) and Web (WebGPU + Carafe HUD canvas + `WebAudio`).
- `examples/roguelike/` — Complete playable 2D/2.5D action roguelike demo (`kernel.sdr`, `game.sdr`, `gpu_renderer.sdr` on `three.sdr`, `hud.sdr` on `carafe`, `app.sdr`, `native_main.sdr`, `web_main.sdr`, `tests/spec.sdr`).
- `verify/` — Exact Real geometry proofs (`--float-model real`) and ∞-step inductive protocol proofs (`--protocol --induction`), including `verify/roguelike_protocol.sdr`.
- `tests/spec.sdr` — Comprehensive 2D, 3D, 2.5D, Argus introspection, MCP schema budget, `llms.txt`, Phase 3 input/HUD/GPU packet, and 16-way parallel determinism tests.

## 纯 Sidra 工程铁律

- **纯 Sidra 铁律**：本仓库业务逻辑一律用纯 Sidra（`.sdr`）编写，只允许最小平台宿主胶水（如系统/Web/Metal/Audio API 桥接）；严禁绕道用 TS/JS/Swift/Python 等写业务逻辑。若 Sidra 语言或标准库对目标平台支持不足，优先补齐 Sidra 自身能力而非在下游绕道。
- **Verify 规范**：可判定不变量优先用 `sidra verify`（`verified def`）覆盖并接入热路径单一事实来源；严禁手写脱离生产迁移函数的独立纸面 `*_protocol.sdr` 模型。
