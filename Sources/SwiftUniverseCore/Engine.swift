import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct PlanetSnapshot: Codable {
    public var id: Int
    public var name: String
    public var starName: String
    public var type: String
    public var x: Double
    public var y: Double
    public var z: Double
    public var temperatureK: Double
    public var water: Double
    public var oxygen: Double
    public var atmosphere: Double
    public var habitability: Double
    public var hasLife: Bool
    public var lifeCount: Int
    public var speciesCount: Int
}

public struct SimulationSnapshot: Codable {
    public var tick: Int64
    public var ageMyr: Double
    public var temperatureK: Double
    public var epoch: String
    public var scaleFactor: Double
    public var redshift: Double
    public var matter: Int
    public var atoms: Int
    public var molecules: Int
    public var organicMolecules: Int
    public var stars: Int
    public var planets: Int
    public var habitablePlanets: Int
    public var neutronStars: Int
    public var blackHoles: Int
    public var cells: Int
    public var species: Int
    public var water: Double
    public var oxygen: Double
    public var resources: Double
    public var habitability: Double
    public var topPopulations: [PopulationStat]
    public var planetSnapshots: [PlanetSnapshot]

    public static func from(world: WorldState) -> SimulationSnapshot {
        let livingByPlanet = Dictionary(grouping: world.cells.filter { $0.alive }, by: { $0.planetId })
        let speciesByPlanet: [Int: Int] = livingByPlanet.mapValues { Set($0.map(\.speciesKey)).count }
        let planetSnapshots = world.planets.map { p in
            let life = livingByPlanet[p.id] ?? []
            return PlanetSnapshot(
                id: p.id,
                name: p.name,
                starName: p.starName,
                type: p.type.rawValue,
                x: p.position.x,
                y: p.position.y,
                z: p.position.z,
                temperatureK: p.surfaceTemperatureK,
                water: p.water,
                oxygen: p.oxygen,
                atmosphere: p.atmosphere,
                habitability: p.habitabilityScore,
                hasLife: !life.isEmpty,
                lifeCount: life.count,
                speciesCount: speciesByPlanet[p.id] ?? 0
            )
        }.sorted { lhs, rhs in
            if lhs.hasLife != rhs.hasLife { return lhs.hasLife && !rhs.hasLife }
            if lhs.lifeCount != rhs.lifeCount { return lhs.lifeCount > rhs.lifeCount }
            return lhs.habitability > rhs.habitability
        }

        return SimulationSnapshot(
            tick: world.tick,
            ageMyr: world.ageMyr,
            temperatureK: world.temperature,
            epoch: world.epoch,
            scaleFactor: world.scaleFactor,
            redshift: world.redshift,
            matter: world.livingMatterCount,
            atoms: world.livingAtomCount,
            molecules: world.livingMoleculeCount,
            organicMolecules: world.organicMoleculeCount,
            stars: world.starCount,
            planets: world.planetCount,
            habitablePlanets: world.habitablePlanetCount,
            neutronStars: world.neutronStarCount,
            blackHoles: world.blackHoles.count,
            cells: world.livingCellCount,
            species: world.speciesCount,
            water: world.environment.water,
            oxygen: world.environment.oxygen,
            resources: world.environment.resourceLevel,
            habitability: world.environment.habitability,
            topPopulations: Array(world.populations.prefix(5)),
            planetSnapshots: planetSnapshots
        )
    }
}

public enum ConsoleRenderer {
    public static func statusLine(_ s: SimulationSnapshot) -> String {
        let epoch = s.epoch.padding(toLength: 14, withPad: " ", startingAt: 0)
        return String(format: "Tick %6lld | age %8.1f Myr | T %9.2e K | %@", s.tick, s.ageMyr, s.temperatureK, epoch)
    }

    public static func detailLine(_ s: SimulationSnapshot) -> String {
        String(format: "  matter %4d | atoms %4d | molecules %4d (organic %3d) | stars %3d (neutron %2d) | planets %3d | black holes %2d | cells %4d | species %3d",
               s.matter, s.atoms, s.molecules, s.organicMolecules, s.stars, s.neutronStars, s.planets, s.blackHoles, s.cells, s.species)
    }

    public static func envLine(_ s: SimulationSnapshot) -> String {
        String(format: "  water %.2f  O2 %.2f  resources %.0f  habitability %.2f  z=%.2f",
               s.water, s.oxygen, s.resources, s.habitability, s.redshift)
    }

    public static func overview(_ s: SimulationSnapshot) -> String {
        var lines: [String] = []
        lines.append("=== UNIVERSE OVERVIEW ===")
        lines.append("epoch: \(s.epoch)   tick: \(s.tick)   age: \(String(format: "%.1f", s.ageMyr)) Myr")
        lines.append(String(format: "temperature: %.2e K   scale: %.3f   redshift: %.3f", s.temperatureK, s.scaleFactor, s.redshift))
        lines.append("matter: \(s.matter)  atoms: \(s.atoms)  molecules: \(s.molecules) (organic \(s.organicMolecules))")
        lines.append("stars: \(s.stars) (neutron \(s.neutronStars))  planets: \(s.planets) (habitable \(s.habitablePlanets))  black holes: \(s.blackHoles)")
        lines.append("life: cells=\(s.cells) species=\(s.species)  water=\(String(format: "%.2f", s.water)) O2=\(String(format: "%.2f", s.oxygen)) hab=\(String(format: "%.2f", s.habitability))")
        let lifePlanets = s.planetSnapshots.filter { $0.hasLife }
        if lifePlanets.isEmpty {
            lines.append("life map: (no inhabited planets yet)")
        } else {
            lines.append("life map (alt targets):")
            for p in lifePlanets.prefix(5) {
                lines.append(String(format: "  - %@ [alt] %@ @ %@ | pop=%d species=%d hab=%.2f T=%.0fK", p.name, p.type, p.starName, p.lifeCount, p.speciesCount, p.habitability, p.temperatureK))
            }
        }
        if s.topPopulations.isEmpty {
            lines.append("top populations: (none)")
        } else {
            lines.append("top populations:")
            for p in s.topPopulations {
                let role = p.isProducer ? "producer" : "consumer"
                lines.append("  - \(p.name) @ \(p.planetName) [\(p.planetType)] count=\(p.count) gen=\(p.generation) \(role)")
            }
        }
        lines.append("=========================")
        return lines.joined(separator: "\n")
    }
}

public final class SimulationEngine {
    public let config: SimulationConfig
    public private(set) var world: WorldState
    private let checkpointURL: URL?
    private var lastSaveAt: Date = Date()
    private var lastEpoch: String = ""
    private var lastCellCount: Int = 0
    private var extinctionLogged = false
    private let snapshotStore = SnapshotStore()
    private var webServer: WebPanelServer?

    public init(config: SimulationConfig = SimulationConfig(), checkpointURL: URL? = nil) {
        self.config = config
        self.checkpointURL = checkpointURL
        if let checkpointURL, let loaded = Self.loadCheckpoint(from: checkpointURL) {
            self.world = loaded
            print("Resumed universe from checkpoint: \(checkpointURL.path)")
        } else {
            self.world = BigBang.create(config: config)
            print(BigBang.announcement(world: world))
        }
        self.lastEpoch = world.epoch
        self.lastCellCount = world.livingCellCount
        self.snapshotStore.update(SimulationSnapshot.from(world: world))
        if config.enableWebPanel {
            let server = WebPanelServer(port: config.webPort, store: snapshotStore)
            do {
                try server.start()
                self.webServer = server
            } catch {
                print("[warn] web panel disabled: \(error)")
            }
        }
    }

    public func step(dt: Double) -> [String] {
        var events: [String] = []
        world.tick += 1
        world.ageMyr += dt
        world.temperature = Thermodynamics.temperatureAt(ageMyr: world.ageMyr)
        world.scaleFactor = Spacetime.scaleFactorAt(ageMyr: world.ageMyr)

        Gravity.step(world: &world, dt: dt)
        updateCelestialBodies(dt: dt)
        ChemistryEngine.step(world: &world, config: config, dt: dt)
        BiologyEngine.step(world: &world, config: config, dt: dt)

        let newEpoch = UniverseRules.epochName(temperature: world.temperature)
        if newEpoch != world.epoch {
            world.epoch = newEpoch
            events.append("[epoch] \(newEpoch): \(UniverseRules.describe(temperature: world.temperature))")
        }

        events.append(contentsOf: checkMilestones())
        maybeSave()
        return events
    }

    public func run(mode: RunMode = .status) {
        print("swift-universe starting (\(mode.rawValue) mode)")
        print("Seed=\(config.seed) timeScale=\(config.timeScale)Myr/s")
        if config.enableWebPanel {
            print("Web panel: http://localhost:\(config.webPort)")
        }
        let start = Date()
        var last = start
        var accumulator = 0.0
        let statusEvery = max(1, config.statusIntervalTicks)

        while true {
            Thread.sleep(forTimeInterval: 0.1)
            let now = Date()
            let elapsed = now.timeIntervalSince(last)
            last = now
            if elapsed <= 0 { continue }
            accumulator += elapsed * config.timeScale

            var stepEvents: [String] = []
            while accumulator > 0 {
                let dt = min(accumulator, config.maxPhysicsStep)
                stepEvents.append(contentsOf: step(dt: dt))
                accumulator -= dt
            }

            let snap = SimulationSnapshot.from(world: world)
            snapshotStore.update(snap)
            for e in stepEvents { print(e) }

            if world.tick % Int64(statusEvery) == 0 {
                switch mode {
                case .status:
                    print(ConsoleRenderer.statusLine(snap))
                    print(ConsoleRenderer.detailLine(snap))
                    if world.lifeStarted {
                        print(ConsoleRenderer.envLine(snap))
                    }
                case .overview:
                    print(ConsoleRenderer.overview(snap))
                }
            }
        }
    }

    public func snapshot() -> SimulationSnapshot { SimulationSnapshot.from(world: world) }

    private func updateCelestialBodies(dt: Double) {
        let starsById = Dictionary(uniqueKeysWithValues: world.stars.map { ($0.id, $0.position) })
        for i in world.planets.indices {
            if let pos = starsById[world.planets[i].starId] {
                world.planets[i].updateOrbit(ageMyr: world.ageMyr, starPosition: pos)
            }
        }
    }

    private func checkMilestones() -> [String] {
        var events: [String] = []
        if !world.firstAtomsLogged && world.livingAtomCount > 0 {
            world.firstAtomsLogged = true
            events.append("[milestone] First atoms formed: \(world.livingAtomCount)")
        }
        if !world.firstMoleculeLogged && world.livingMoleculeCount > 0 {
            world.firstMoleculeLogged = true
            events.append("[milestone] First molecules synthesized: \(world.livingMoleculeCount)")
        }
        if !world.firstOrganicLogged && world.organicMoleculeCount > 0 {
            world.firstOrganicLogged = true
            events.append("[milestone] First organic compounds appeared: \(world.organicMoleculeCount)")
        }
        if !world.firstStarLogged && world.starCount > 0 {
            world.firstStarLogged = true
            events.append("[milestone] Star systems formed: \(world.starCount) stars, \(world.planetCount) planets")
        }
        if !world.firstPlanetLogged && world.habitablePlanetCount > 0 {
            world.firstPlanetLogged = true
            if let p = world.planets.first(where: { $0.isHabitable }) {
                events.append("[milestone] Habitable planet found: \(p.name) (\(p.type.rawValue), \(Int(p.surfaceTemperatureK))K)")
            }
        }
        if !world.firstBlackHoleLogged && !world.blackHoles.isEmpty {
            world.firstBlackHoleLogged = true
            events.append("[milestone] First black hole formed. Mass=\(String(format: "%.1f", world.blackHoles[0].mass))")
        }

        let cells = world.livingCellCount
        if world.lifeStarted && lastCellCount == 0 && cells > 0 {
            extinctionLogged = false
            events.append("[milestone] Life began: \(cells) cells, \(world.speciesCount) species")
        }
        if world.lifeStarted && lastCellCount > 0 && cells == 0 && !extinctionLogged {
            extinctionLogged = true
            events.append("[milestone] Mass extinction: all cells died")
        }
        lastCellCount = cells
        return events
    }

    private func maybeSave() {
        guard config.autoSave, let checkpointURL else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSaveAt) >= config.checkpointIntervalSeconds else { return }
        saveCheckpoint(to: checkpointURL)
        lastSaveAt = now
    }

    private func saveCheckpoint(to url: URL) {
        do {
            let data = try JSONEncoder.pretty.encode(world)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[warn] failed to save checkpoint: \(error)")
        }
    }

    private static func loadCheckpoint(from url: URL) -> WorldState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WorldState.self, from: data)
    }
}

public enum RunMode: String {
    case status
    case overview
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}
