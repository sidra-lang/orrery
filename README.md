# `orrery.sdr`

Pure-Sidra, 2D + 2.5D + 3D compatible **AI-Native deterministic game engine** with cross-platform GPU rendering (`three.sdr` WebGPU & Apple Metal), reactive GPU HUD (`carafe`), and Argus headless introspection / MCP critic loops.

## Why Orrery

Orrery enforces a strict acyclic three-layer DAG (`sim` ← `argus` ← `view` ← `examples`):

- **Bit-exact determinism (`src/sim/`)**: fixed 60 Hz simulation step (`accumAdvance`), explicit-state SplitMix64/Xoshiro256++ PRNG, canonical IEEE-754 NaN/Inf scrubbing with counters, sorted entity canonicalization, SHA-256 `WorldDigest`, and `replayDiff` pinpoint divergence diagnosis (`tick / entityId / field`).
- **Unified 2D + 2.5D + 3D core**: single `Transform` (`pos: Vec3`, `rot: Quat`, `scale: Vec3`) with zero-cost 2D (`z = 0, rotZ`) and 2.5D (`z = elevation`) views; unified `Ray` / `Overlap` / `Sweep` spatial protocol backed by 2D spatial hash grid (`Grid2`) and 3D AABB BVH (`Bvh3`).
- **Argus headless concurrency & introspection (`src/argus/`)**: spawn 16+ completely isolated worlds in parallel on CPU (`std.conc`), inspect who ate every input (`getInputTrace`), probe blind feel & audio anomalies (`getFeelReport`, `AudioFeelReport`), interact over live HTTP/1.1 or stdio JSON-RPC 2.0 MCP (`< 600` token compact toolset: `sim` / `inspect` / `critic`), and generate `llms.txt` directly from source.
- **Pluggable Dual-Path View (`src/view/` + `host/`)**:
  - **Deterministic software rasterizer** (`viewport.sdr`) retained as Argus headless CI & bit-exact `/frame.png` baseline.
  - **Real-time 60 FPS GPU rendering** via `three.sdr` (`three.shader_ir` -> WGSL on WebGPU & MSL on Apple Metal, zero hand-written shader strings) + **`carafe` reactive GPU HUD overlay** + **real-time `InputCapture` → deterministic `InputFrame` recorder** + **Phase 2 `AudioBus`** (`AVAudioEngine` / `WebAudio`).
- **Verify-First**: critical invariants are statically proved by Z3 (`sidra verify`) across IEEE-754/BitVec, exact Real geometry (`--float-model real`), and ∞-step protocol induction (`--protocol --induction`).

## Quick Start

```sh
make check             # sidra check (root + roguelike Web & Native, effect-l3 denied)
make audit-dag         # verify strict acyclic Layer 1 -> Layer 2 -> Layer 3 DAG
make verify            # sidra verify (IEEE/BV + Real geometry + 5 ∞-step protocols)
make test              # sidra test (core 136 checks + roguelike 31 checks incl. 16-way determinism)
make build             # compile build/orrery headless CLI
make roguelike-native  # build build/roguelike_metal (Apple Metal + Carafe HUD + AVAudioEngine)
make roguelike-web     # build examples/roguelike/build/web/ (WasmGC WebGPU + Carafe HUD + WebAudio)
make all               # run complete verification & dual-target build gate
```

## Phase 3: Playable 2D/2.5D Action Roguelike Demo (`examples/roguelike/`)

### Run Real-Time GPU Window (macOS Apple Metal + Carafe HUD + AVAudioEngine)

```sh
make roguelike-native
./build/roguelike_metal
```

### Run Real-Time WebGPU Browser Build (WasmGC + Carafe HUD + WebAudio)

```sh
make serve-roguelike
# Open http://127.0.0.1:8765 in Chrome / Edge / Safari with WebGPU enabled
```

### Controls

| Input | Action |
|---|---|
| `W A S D` / `Arrow Keys` | 8-directional arena movement (normalized diagonal speed) |
| `Mouse Aim` + `LMB` / `J` / `Enter` | Directional crescent melee slash + focused energy bolt |
| `Space` / `Shift` / `RMB` | Invulnerability-frame Dash with cooldown & spark trail |
| `1` / `2` / `3` or Click Card | Pick one of 3 drafted Augments on Wave Clear (Carafe modal) |
| `C` or Click Camera Pill | Live hot-swap `CamOblique25D` (2.5D) ↔ `CamOrtho2D` (2D) |
| `F3` / `` ` `` / Click Argus Pill | Toggle live Argus telemetry overlay (Tick, FPS, Digest, Feel, Input) |
| `R` or Click Restart | Instant deterministic restart after Game Over |

### Headless Offscreen GPU Shots, Replay Equivalence & Argus HTTP/MCP

```sh
# 1. Verify live InputCapture stream -> fresh headless sim replay WorldDigest bit-exact match
./build/roguelike_metal --verify-replay

# 2. Render 4x MSAA Apple Metal + Carafe HUD Retina PNGs (combat / wave2 / upgrade / 2d / argus)
./build/roguelike_metal --shot combat_25d.png --mode wave2 --width 960 --height 540
./build/roguelike_metal --shot upgrade_modal.png --mode upgrade --width 960 --height 540
./build/roguelike_metal --shot combat_2d.png --mode 2d --ticks 85 --width 960 --height 540

# 3. Render deterministic software /frame.png baseline
./build/roguelike_metal --software-shot sw_combat.png --ticks 85 --width 480 --height 270

# 4. Serve live Argus HTTP/1.1 + MCP server over the Roguelike World
./build/roguelike_metal --http 8787 --ticks 85
curl -s http://127.0.0.1:8787/feel | jq .
curl -s http://127.0.0.1:8787/frame.png -o frame.png
curl -s -X POST http://127.0.0.1:8787/mcp \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"critic.feel","arguments":{}}}'

# 5. Live stdio MCP JSON-RPC 2.0 server
./build/roguelike_metal --mcp
```

## Phase 2 Core CLI (`build/orrery`)

```sh
./build/orrery --scene 3d --ticks 15 --width 480 --height 270 --render scene_3d.png
./build/orrery --scene 3d --http 8787
./build/orrery --scene 2d --mcp
./build/orrery --llms > llms.txt
```

## Documentation

- Architecture & Roadmap: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- LLM Source Index: [llms.txt](llms.txt)
- Repository Engineering Guidelines: [AGENTS.md](AGENTS.md)
