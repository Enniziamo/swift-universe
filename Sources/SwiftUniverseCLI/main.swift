import Foundation
import SwiftUniverseCore

var config = SimulationConfig()
var mode: RunMode = .status

let args = Array(CommandLine.arguments.dropFirst())
var i = 0
while i < args.count {
    let arg = args[i]
    switch arg {
    case "--overview":
        mode = .overview
        config.statusIntervalTicks = min(config.statusIntervalTicks, 10)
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
          swift-universe [--overview] [--web-port 3330] [--no-web]

        Options:
          --overview         Print periodic overview snapshots (includes life-planet alt targets)
          --web-port <port>  Web panel port (default: 3330)
          --no-web           Disable the web panel
          -h, --help         Show this help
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
engine.run(mode: mode)
