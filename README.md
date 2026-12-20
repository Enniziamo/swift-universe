# swift-universe

A Swift port of the BlackHole Universe simulation concept.

## Build

```bash
swift build
```

## Run simulation

```bash
swift run swift-universe
```

This starts the simulation and (by default) a local web panel on port `3330`.

## Web panel

Open:

```text
http://localhost:3330
```

The panel is a retro, colorful monitor with advanced planet telemetry:
- global stats (epoch/age, water, oxygen, habitability/atmosphere, life, planets/stars)
- top-down planet map (filter: `ALL` / `INHABITED` / `WATER-RICH`, color mode, labels)
- selected planet inspector with advanced fields: **water**, oxygen, atmosphere, habitability, temperature, life/species, position
- **ALT targets** list for inhabited planets (planets with life)

Click a planet on the map or a row in the list to inspect it. Use `PREV/NEXT` or `PICK TOP WATER` for quick navigation.

### Options

```bash
# periodic console overview (also highlights life planets as alt targets)
swift run swift-universe -- --overview

# change web panel port
swift run swift-universe -- --web-port 3330

# disable web panel
swift run swift-universe -- --no-web
```

## Notes

- The simulation saves a checkpoint to `.swift-universe-checkpoint.json` in the current working directory.
- If you move/rename the project directory and SwiftPM fails with stale module cache errors, clean and rebuild:
  - `rm -rf .build .swiftpm && swift build`
