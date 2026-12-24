# readfiles.md — Source Code Overview

This document provides a quick reference for the source files in the `swift-universe` project, explaining their purpose and key types/functions.

## SwiftUniverseCore

| File | Purpose |
|------|---------|
| **BigBang.swift** | Creates the initial universe state (`BigBang.create(config:)`) and provides the opening announcement. |
| **Biology.swift** | Handles cell reproduction, evolution, and life‑related logic. |
| **Chemistry.swift** | Synthesizes atoms and molecules from available matter and elemental abundances. |
| **Config.swift** | `SimulationConfig` struct holding all runtime options (seed, time scale, checkpoint settings, initial counts, web panel, etc.). |
| **Engine.swift** | Core `SimulationEngine` class that drives the tick loop, manages world state, checkpoint I/O, web‑panel server, and epoch transitions. Also contains `ConsoleRenderer` for human‑readable text output and `SimulationSnapshot` / `PlanetSnapshot` data structures. |
| **Models.swift** | All data models: `Matter`, `Atom`, `Molecule`, `Star`, `Planet`, `BlackHole`, `Cell`, `PopulationStat`, `EnvironmentState`, plus enums `MatterKind`, `Element`, `StarKind`, `PlanetType`. Includes computed properties such as `habitabilityScore` and `isHabitable`. |
| **Physics.swift** | Gravitational forces and spatial updates for celestial bodies. |
| **RandomManager.swift** | Wraps a deterministic random number generator (used for reproducible simulations). |
| **Vec3.swift** | 3‑dimensional vector type with basic arithmetic (`+`, `-`, `*`, dot product, etc.). |
| **WebPanel.swift** | HTTP server that serves a real‑time visual panel (planet map, stats) at `localhost:3330` by default. |
| **WorldState.swift** | Holds the global simulation state (`WorldState` struct): tick count, age, temperature, matter/atom/molecule/cell/star/planet/black‑hole arrays, population stats, environment, flags for milestones, and the RNG. Provides living‑count combinators (`livingMatterCount`, `speciesCount`, etc.). |

## SwiftUniverseCLI

| File | Purpose |
|------|---------|
| **main.swift** | Argument parser that supports `--overview`, `--sort-hab`, `--web-port`, `--no-web`, and `-h/--help`. Instantiates `SimulationEngine` and either runs the interactive simulation or, when `--sort-hab` is given, prints the top 20 planets sorted by habitability and exits. |

## How the Pieces Fit Together

1. **Configuration** (`Config.swift`) is read once at launch and passed to `SimulationEngine`.
2. **`WorldState`** maintains all mutable data; each `step(dt:)` call advances the universe by updating gravity, chemistry, biology, and epoch.
3. **`SimulationEngine`** orchestrates the step loop, handles checkpoint save/load, and serves the web panel if enabled.
4. **`ConsoleRenderer`** formats textual snapshots (`statusLine`, `detailLine`, `envLine`, `overview`) that are printed at regular intervals (`statusIntervalTicks`).
5. **`SimulationSnapshot`** (`Engine.swift`) extracts a frozen view of the world for checkpointing or display; planet snapshots are sorted by habitability (high‑habitability planets appear first in the life‑map section).
6. **`Models.swift`** defines the typed data structures; habitability on a planet is computed from temperature, water, atmosphere, and oxygen fractions.
7. **`WebPanel.swift`** exposes a real‑time HTTP API that streams `SimulationSnapshot` data to a browser UI.
8. **CLI flags** modify engine behavior: `--overview` switches to a verbose text mode, `--sort-hab` prints a one‑off sorted planet list, `--web-port`/`--no-web` control the visual panel.

---

**Tip:** If you modify a model struct, remember that `WorldState` codable conformance relies on all stored properties being `Codable`. Adding `non‑Codable` fields will break checkpoint persistence.