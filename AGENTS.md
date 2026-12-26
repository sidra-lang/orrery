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

- `src/orrery.sdr` — Public facade re-exporting Layer 1 & Layer 2 entry points.
- `src/sim/math.sdr` — Unified `Vec2`/`Vec3`/`Quat`/`Transform` (3D native + zero-cost 2D/2.5D views) + verified NaN/Inf scrubbing.
- `src/sim/rng.sdr` — Explicit-state SplitMix64 + Xoshiro256++ deterministic PRNG (zero global state).
- `src/sim/spatial.sdr` — Unified Ray/Overlap/Sweep protocol, 2D (`Aabb2`/`Circle`/`Grid2`), 3D (`Aabb3`/`Sphere`/`Capsule`/`Bvh3`).
- `src/sim/world.sdr` — Generational `EntityId`, 60 Hz fixed-step accumulator, `InputFrame` + who-ate-input trace, canonical `WorldDigest`, `replayDiff`.
- `src/argus/runner.sdr` — Lock-free headless parallel multi-instance runner (16+ isolated worlds via `std.conc`).
- `src/argus/introspect.sdr` — Frozen introspection primitives (`step`/`getEntities`/`getInputTrace`/`getFeelReport`/`diffReplays`), pure-Sidra JSON codec, compact `< 2k` token MCP Toolset (`sim`/`inspect`/`critic`), and source-driven `llms.txt` generator.
- `verify/` — Exact Real geometry proofs (`--float-model real`) and ∞-step inductive protocol proofs (`--protocol --induction`).
- `tests/spec.sdr` — Comprehensive 2D, 3D, 2.5D, Argus introspection, MCP schema budget, `llms.txt`, and 16-way parallel determinism tests.
