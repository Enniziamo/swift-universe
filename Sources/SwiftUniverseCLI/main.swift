import Foundation
import SwiftUniverseCore

var config = SimulationConfig()
var mode: RunMode = .status
var sortHab = false

let args = Array(CommandLine.arguments.dropFirst())
var i = 0
while i < args.count {
    let arg = args[i]
    switch arg {
    case "--overview":
        mode = .overview
        config.statusIntervalTicks = min(config.statusIntervalTicks, 10)
    case "--sort-hab":
        sortHab = true
    case "--no-web":
        config.enableWebPanel = false
    case "--web-port":
        let next = i + 1
        guard next < args.count, let port = UInt16(args[next]) else {
            fputs("Invalid value for --web-port\n", stderr)
            exit(2)
        }
        config.webPort = port
        i = next
    case "--help", "-h":
        print("""
        swift-universe

        Usage:
          swift-universe [--overview] [--sort-hab] [--web-port 3330] [--no-web]

        Options:
          --overview           Print periodic overview snapshots (includes life-planet alt targets)
          --sort-hab           Print planets sorted by habitability (once, then exit)
          --web-port <port>    Web panel port (default: 3330)
          --no-web             Disable the web panel
          -h, --help           Show this help
        """)
        exit(0)
    default:
        fputs("Unknown argument: \(arg)\n", stderr)
        exit(2)
    }
    i += 1
}

let checkpoint = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent(".swift-universe-checkpoint.json")
let engine = SimulationEngine(config: config, checkpointURL: checkpoint)

// Print planets sorted by habitability once, then exit if --sort-hab was given
if sortHab {
    let snap = engine.snapshot()
    let sortedPlanets = snap.planetSnapshots.sorted { $0.habitability > $1.habitability }
    print("=== Planets sorted by habitability ===")
    for p in sortedPlanets.prefix(20) {
        print(String(format: "  %@ [hab=%.2f] %@ %@ pop=%d T=%.0fK", p.name, p.habitability, p.type, p.starName, p.lifeCount, p.temperatureK))
    }
    if sortedPlanets.count > 20 {
        print(String(format: "  ... and %d more planets", sortedPlanets.count - 20))
    }
    exit(0)
}

engine.run(mode: mode)
