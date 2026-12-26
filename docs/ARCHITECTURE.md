# Orrery Architecture (`orrery.sdr`)

`orrery.sdr` is a pure-Sidra, 2D + 2.5D + 3D compatible AI-Native deterministic game engine designed for fast, verifiable, parallel headless execution by autonomous coding agents and native/Web deployment.

---

## 1. Strict Three-Layer Acyclic DAG

Dependencies strictly flow downward. Cyclic imports and upward dependencies are forbidden:

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Layer 3: Pluggable Presentation & Live HMR (`src/view/` — Phase 2+)     │
│  - Unified `three.sdr` viewport (2D orthographic / 2.5D / stylized 3D)  │
│  - `carafe` GPU HUD overlay (menus, modals, debug overlays)             │
│  - Thin dual-platform Audio Shim (WebAudio + AVAudioEngine; headless    │
│    mock emitting structured SoundEvents to `getFeelReport`)             │
│  - Stateful WasmGC HMR (~300ms reload preserving World state)           │
│  - Offscreen `frame.png` capture via Metal / WebGPU                     │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │ read-only RenderSnapshot / SoundEvents
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ Layer 2: Argus Headless Runner & Introspection (`src/argus/`)           │
│  - `runner.sdr`: Lock-free parallel multi-instance pool (16+ isolated   │
│    worlds via `std.conc`, zero shared global mutable state)             │
│  - `introspect.sdr`: Frozen introspection API (`step`, `getEntities`,   │
│    `getInputTrace`, `getFeelReport`, `diffReplays`), pure-Sidra JSON    │
│    codec, compact MCP Toolset (`sim` / `inspect` / `critic`, < 2k tok), │
│    source-driven `llms.txt` generator                                   │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │ deterministic InputFrame / WorldDigest
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ Layer 1: Unified 2D/3D Deterministic Simulation Core (`src/sim/`)       │
│  - `math.sdr`: `Vec2`/`Vec3`/`Quat`/`Transform` (3D native + zero-cost  │
│    2D/2.5D views) + verified NaN/Inf scrubbing & `-0.0` canonicalization│
│  - `rng.sdr`: Explicit-state SplitMix64 + Xoshiro256++ (zero globals)   │
│  - `spatial.sdr`: Unified `Ray` / `Overlap` / `Sweep` protocol;         │
│    2D (`Aabb2`/`Circle`/`Grid2`) + 3D (`Aabb3`/`Sphere`/`Capsule`/BVH)  │
│  - `world.sdr`: Generational `EntityId` (slot + gen), exact 60 Hz fixed │
│    step accumulator, `InputFrame` + `who-ate-input` trace, canonical    │
│    SHA-256 `WorldDigest`, pinpoint `replayDiff` (tick/entity/field)     │
└─────────────────────────────────────────────────────────────────────────┘
```

### Hard Dependency Invariants
- **`src/sim/` MUST NEVER depend on `src/argus/`, `src/view/`, `carafe`, `three.sdr`, or any non-deterministic host IO** (`sys.io`, `sys.fs`, `sys.time`, `sys.net`, `std.rand`).
- **Zero L3 algebraic effects** (`[lints] effect-l3 = "deny"`, `effect-accidental-l3 = "deny"` in `sidra.toml`), guaranteeing predictable stack-only control flow across Native, WasmGC, and JS targets.
- **Zero shared global mutable state**: every `World` owns its complete `RngState`, entity slot table, accumulator, input trace, and anomaly counters. Running 16+ instances concurrently in `std.conc` threads/fibers requires zero locks inside simulation code.

---

## 2. Determinism & Canonicalization Model

1. **Exact 60 Hz Fixed-Timestep Accumulator**:
   - Time is tracked in integer sub-ticks (`UNITS_PER_SECOND = 60000`, `FIXED_STEP_UNITS = 1000`, i.e. exact `1/60` s with zero decimal drift) paired with `FIXED_DT = 1.0 / 60.0`.
   - Sub-steps per frame are bounded by `maxSubsteps` (default `8`) to prevent spiral-of-death freezes while preserving conservation (`oldAccum + delta == steps * stepUnits + newAccum`) whenever uncapped.
2. **Explicit-State PRNG (`SplitMix64` → `Xoshiro256++`)**:
   - No global seed or ambient random generator. Every random draw returns `(nextRng, value)` and increments `draws`. Sub-streams are forked deterministically via `rngFork(rng, streamId)`.
3. **IEEE-754 NaN/Inf Scrubbing & `-0.0` Canonicalization**:
   - Every simulated float component passes through `scrubFloat` (replacing `NaN`/`±Inf` with a finite fallback and incrementing `nonfiniteScrubbed`) and `canonicalZero` (normalizing `-0.0` to `+0.0`).
4. **Canonical `WorldDigest` & Pinpoint `replayDiff`**:
   - Alive entities are iterated in strictly ascending `(slot, gen)` order (independent of hash-map iteration order or allocation history).
   - Every float is hashed via its canonical 64-bit IEEE-754 representation (`floatToBits64(canonicalZero(x))`) into subsystem SHA-256 digests (`rngHash`, `entitiesHash`, `spatialHash`, `combinedHash`).
   - `replayDiff` locates the exact first diverging tick via a verified index scanner and drills down to `(tick, entityId, field, expected, actual)`.

---

## 3. Verify-First (Spec-First) Kernel Architecture

Every decidable safety/correctness invariant is formalized as an independent specification (`verified def` or `--protocol --induction`) and invoked directly on the production hot path as the Single Source of Truth:

| Domain | Proof Module / Mode | Verified Properties |
|---|---|---|
| NaN/Inf Scrubbing | `src/sim/math.sdr` (`QF_FP`) | Output is always finite (`!isNaN && !isInfinite`), finite inputs are preserved, non-finite inputs map to fallback, exact scrub counter `0..1` / `0..3` / `0..10` |
| PRNG Bit/Range Math | `src/sim/rng.sdr` (`QF_BV`) | `rotl64` invertibility (`rotl(rotl(x, k), 64-k) == x`), bounded unsigned range mapping `lo <= r < hi` for arbitrary 64-bit input |
| 2D/3D Geometry & Slabs | `src/sim/spatial.sdr` + `verify/spatial_geom_verify.sdr` (`--float-model real`) | AABB2/AABB3 overlap reflexivity, symmetry & intersection equivalence; AABB3 union containment; Circle/Sphere symmetry & closest-point containment; 1D ray-slab interval validity (`0 <= tMin <= tMax` & inside-box `tMin == 0`) |
| Generational `EntityId` | `src/sim/world.sdr` + `verify/entity_slot_protocol.sdr` (`--protocol --induction`) | Bijective `slot|gen` bit packing; freed handle never validates as alive even after slot reallocation (ABA-free); double-free idempotence; `aliveCount` conservation; monotonic `gen >= 1` |
| 60 Hz Accumulator | `src/sim/world.sdr` + `verify/fixed_step_protocol.sdr` (`--protocol --induction`) | `0 <= steps <= maxSteps`, `0 <= accum < stepUnits`, exact unit conservation when uncapped |
| Input Routing Priority | `src/sim/world.sdr` + `verify/input_routing_protocol.sdr` (`--protocol --induction`) | Modal/Menu preemption over gameplay; system actions bypass UI lock; unrouted inputs accurately flagged |
| Replay Diff Scanner | `src/sim/world.sdr` (`Array SMT`) | `firstDivergentIdx` returns `None` iff sequences are equal; `Some(k)` guarantees prefix `[0..k)` equal and exact divergence at `k` |

---

## 4. Phased Roadmap

### Phase 1 (Current): Architecture Foundation + Unified 2D/3D Sim Core + Argus Headless Protocol
- Zero external dependencies; 100% pure Sidra.
- Unified 2D/2.5D/3D math, SplitMix64/Xoshiro256++ PRNG, 2D Grid + 3D BVH spatial queries, generational world + 60 Hz step + input trace + `WorldDigest` + `replayDiff`.
- 16+ parallel headless world runner (`std.conc`), frozen Argus introspection primitives, pure-Sidra JSON codec, compact `< 2k` token MCP Toolset (`sim` / `inspect` / `critic`), and source-driven `llms.txt` generator.

### Phase 2: Unified `three.sdr` Viewport + `carafe` HUD + Thin Audio Shim + HMR
- **Unified Rendering (`src/view/`)**: Use `three.sdr` for a single unified GPU viewport supporting 2D orthographic sprites/SDFs, 2.5D depth-sorted scenes, and lightweight stylized 3D meshes across WebGPU and zero-C Apple Metal (macOS/iOS).
- **HUD Overlay**: Composite `carafe` GPU UI directly over the `three.sdr` viewport for menus, HUDs, modals, and developer overlays, feeding UI focus/modal state cleanly into `sim` input routing.
- **Thin Audio Shim (~300–500 LOC)**: Minimal WebAudio (WasmGC) + `AVAudioEngine` (Apple) bridge; automatically mocked in headless mode and reported as structured sound triggers in `getFeelReport`.
- **Sub-Second Stateful HMR & Offscreen Capture**: Integrate `carafe.hmr` WasmGC hot-swap preserving `World` state and Metal/WebGPU offscreen `GET /frame.png` rendering for visual verification.

### Phase 3: Loom Agent × Argus MCP Playable Demo & Critic Loop
- Expose Argus over stdio JSON-RPC 2.0 MCP (and loopback HTTP/WS) using the Phase 1 `< 2k` token toolsets (`sim`, `inspect`, `critic`).
- Implement automated Critics (`critic.check`, `critic.ui` via `carafe.tester`, `critic.play` goal-driven playtest bot) and have Loom Agents autonomously build, playtest, debug (e.g., modal input interception, clipping, soft-locks), and export a playable 2D/2.5D/stylized-3D showcase game for Web and macOS.

---

## 5. AAA Stop-Loss Boundary (Explicit Non-Goals)

To preserve high leverage for AI-driven game creation and avoid multi-year AAA engineering traps, Orrery **explicitly will NOT build**:
- Hardware ray-traced GI / reflections / shadows (RT GI), virtualized micro-polygon geometry (Nanite), volumetric clouds, or ocean/fluid simulation.
- Heavy 3D character animation pipelines (full glTF skinning, retargeting, IK, facial blendshapes) or general-purpose rigid-body physics suites (Jolt/Rapier full feature parity). If external 3D asset loading or rigid-body solvers are ever needed post-V1, they will be isolated behind minimal L0 C ABI bindings rather than bloating the pure-Sidra core.
- Human-centric visual drag-and-drop GUI level editors.
- Massive-scale (1000+ player) rollback networking or OpenXR VR runtimes.
