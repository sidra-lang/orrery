# `orrery.sdr`

Pure-Sidra, 2D + 2.5D + 3D compatible **AI-Native deterministic game engine**.

## Why Orrery

Orrery isolates deterministic simulation (`sim`) and AI-first headless introspection (`argus`) from rendering (`view`):

- **Bit-exact determinism**: fixed 60 Hz simulation step, explicit-state SplitMix64/Xoshiro256++ PRNG, canonical IEEE-754 NaN/Inf scrubbing with counters, sorted entity canonicalization, SHA-256 `WorldDigest`, and `replayDiff` pinpoint divergence diagnosis (`tick / entityId / field`).
- **Unified 2D + 2.5D + 3D core**: single `Transform` (`pos: Vec3`, `rot: Quat`, `scale: Vec3`) with zero-cost 2D (`z = 0, rotZ`) and 2.5D (`z = elevation`) views; unified `Ray` / `Overlap` / `Sweep` spatial protocol backed by 2D spatial hash grid (`Grid2`) and 3D AABB BVH (`Bvh3`).
- **Argus headless concurrency & introspection**: spawn 16+ completely isolated worlds in parallel on CPU (`std.conc`), inspect who ate every input (`getInputTrace`), probe blind feel anomalies (`getFeelReport`: clipping, out-of-bounds, NaN scrubs), interact via compact `< 2k` token MCP schemas (`sim` / `inspect` / `critic`), and generate `llms.txt` directly from source.
- **Verify-First**: critical invariants are statically proved by Z3 (`sidra verify`) across IEEE-754/BitVec, exact Real geometry (`--float-model real`), and ∞-step protocol induction (`--protocol --induction`).

## Quick Start

```sh
make check      # sidra check (typecheck + lints, effect-l3 denied)
make audit-dag  # verify strict acyclic Layer 1 -> Layer 2 -> Layer 3 DAG
make verify     # sidra verify (IEEE/BV + Real geometry + ∞-step protocol induction)
make test       # sidra test (2D, 2.5D, 3D, PNG, AudioBus, HTTP/MCP, 16-way determinism)
make build      # compile build/orrery CLI binary
make all        # run full gate
```

## Phase 2 CLI (`build/orrery`)

```sh
# Headless offscreen PNG capture (2D / 2.5D / stylized 3D)
./build/orrery --scene 3d --ticks 15 --width 480 --height 270 --render scene_3d.png

# Live loopback Argus HTTP/1.1 API
# (GET /health, POST /step, GET /entities, GET /trace, GET /input, GET /feel, GET /digest, GET /frame.png, POST /mcp)
./build/orrery --scene 3d --http 8787

# Live stdio MCP JSON-RPC 2.0 server (< 600 tokens tool schema)
./build/orrery --scene 2d --mcp
```

## Documentation

- Architecture & Phase 1–3 Roadmap: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Repository Engineering Guidelines: [AGENTS.md](AGENTS.md)
