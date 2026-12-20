import Foundation

public enum BiologyEngine {
    public static func step(world: inout WorldState, config: SimulationConfig, dt: Double) {
        updateEnvironment(world: &world, dt: dt)
        updatePlanets(world: &world, dt: dt)

        if !world.lifeStarted {
            tryStartLife(world: &world, config: config)
            if !world.lifeStarted { return }
        }

        let snapshot = world.cells.filter { $0.alive }
        for cellSnap in snapshot {
            guard let idx = world.cells.firstIndex(where: { $0.id == cellSnap.id && $0.alive }) else { continue }
            var cell = world.cells[idx]
            let planet = resolvePlanet(world: world, planetId: cell.planetId)
            if let planet {
                cell.position = planet.position + clampOffset(cell.position - planet.position, maxLen: 2.5)
            }

            metabolism(cell: &cell, world: &world, planet: planet, dt: dt)
            if !cell.alive {
                world.cells[idx] = cell
                continue
            }

            adaptation(cell: &cell, world: world, dt: dt)
            if !cell.alive {
                world.cells[idx] = cell
                continue
            }

            world.cells[idx] = cell
            tryPredation(predatorIndex: idx, world: &world, dt: dt)
        }

        // reproduction
        var newborns: [Cell] = []
        for cell in world.cells where cell.alive {
            if let child = tryDivide(cell: cell, world: &world, dt: dt) {
                newborns.append(child)
            }
        }
        if !newborns.isEmpty { world.cells.append(contentsOf: newborns) }

        naturalSelection(world: &world)
        world.populations = buildPopulations(world: world)

        // mark planets with life
        let livingByPlanet = Set(world.cells.filter { $0.alive }.map { $0.planetId })
        for i in world.planets.indices {
            world.planets[i].hasLife = livingByPlanet.contains(world.planets[i].id)
        }

        world.cells.removeAll { !$0.alive }
    }

    private static func updateEnvironment(world: inout WorldState, dt: Double) {
        world.environment.temperature = world.temperature
        world.environment.radiation = max(0.0, 1.0 - world.ageMyr / 60.0)
        if !world.planets.isEmpty {
            world.environment.water = clamp(world.planets.map(\.water).reduce(0,+) / Double(world.planets.count), 0, 1)
            world.environment.oxygen = clamp(world.planets.map(\.oxygen).reduce(0,+) / Double(world.planets.count), 0, 1)
        }
        let producers = Double(world.cells.filter { $0.alive && $0.isProducer }.count)
        let organic = Double(world.organicMoleculeCount)
        world.environment.resourceLevel = min(5000.0, world.environment.resourceLevel + (0.2 + organic * 0.02 + producers * 0.08) * dt)
    }

    private static func updatePlanets(world: inout WorldState, dt: Double) {
        let starsById = Dictionary(uniqueKeysWithValues: world.stars.filter{$0.alive}.map { ($0.id, $0) })
        for i in world.planets.indices {
            guard let star = starsById[world.planets[i].starId] else { continue }
            world.planets[i].updateOrbit(ageMyr: world.ageMyr, starPosition: star.position)
            let localProducers = world.cells.filter { $0.alive && $0.planetId == world.planets[i].id && $0.isProducer }.count
            if localProducers > 0 {
                world.planets[i].oxygen = min(1.0, world.planets[i].oxygen + Double(localProducers) * 0.0005 * dt)
                world.planets[i].water = clamp(world.planets[i].water + Double(localProducers) * 0.00002 * dt, 0, 1)
            }
            world.planets[i].oxygen = clamp(world.planets[i].oxygen, 0, 1)
            world.planets[i].water = clamp(world.planets[i].water, 0, 1)
        }
    }

    private static func tryStartLife(world: inout WorldState, config: SimulationConfig) {
        guard config.enableLife else { return }
        guard world.temperature <= UniverseRules.lifeTemperature else { return }
        guard world.organicMoleculeCount >= UniverseRules.minOrganicForLife else { return }

        let candidates = world.planets
            .filter { $0.isHabitable }
            .sorted { $0.habitabilityScore > $1.habitabilityScore }
            .prefix(3)

        if candidates.isEmpty {
            if world.planets.isEmpty {
                seedCells(world: &world, planetId: 0, center: .zero, count: 24)
                world.lifeStarted = true
                world.populations = buildPopulations(world: world)
            }
            return
        }

        for planet in candidates {
            let count = 18 + world.rng.nextInt(0, 14)
            seedCells(world: &world, planetId: planet.id, center: planet.position, count: count)
        }
        world.environment.resourceLevel = max(world.environment.resourceLevel, 250.0)
        world.lifeStarted = true
        world.populations = buildPopulations(world: world)
    }

    private static func seedCells(world: inout WorldState, planetId: Int, center: Vec3, count: Int) {
        for _ in 0..<count {
            let isProducer = world.rng.chance(0.7)
            let genome = (0..<6).map { _ in clamp(world.rng.nextDouble() * 0.8 + 0.1, 0, 1) }
            let pos = center + Vec3(world.rng.gaussian() * 0.5, world.rng.gaussian() * 0.5, world.rng.gaussian() * 0.5)
            world.cells.append(Cell(
                id: world.newId(),
                planetId: planetId,
                position: pos,
                energy: 1.0,
                fitness: 0.5,
                genome: genome,
                generation: 0,
                alive: true,
                age: 0,
                isProducer: isProducer
            ))
        }
    }

    private static func metabolism(cell: inout Cell, world: inout WorldState, planet: Planet?, dt: Double) {
        cell.age += dt
        let baseCost = 0.03 * dt
        let moveCost = 0.005 * dt
        var gain = 0.0

        if cell.isProducer {
            let habitability = planet?.habitabilityScore ?? world.environment.habitability
            gain += (0.05 + habitability * 0.08) * dt
            // producers also consume local environment resources slowly
            if world.environment.resourceLevel > 0 {
                let take = min(world.environment.resourceLevel, 0.01 * dt)
                world.environment.resourceLevel -= take
                gain += take * 0.5
            }
        } else {
            // consumers nibble ambient resources (predation handled separately)
            let take = min(world.environment.resourceLevel, 0.015 * dt)
            world.environment.resourceLevel -= take
            gain += take * 0.8
        }

        cell.energy += gain - baseCost - moveCost
        // age/energy death
        if cell.energy <= 0 || cell.age > 120.0 {
            cell.alive = false
        }
        cell.fitness = clamp(cell.fitness * 0.99 + cell.energy * 0.01, 0, 2)
    }

    private static func adaptation(cell: inout Cell, world: WorldState, dt: Double) {
        // Small drift toward local environment (phenotypic plasticity proxy).
        let target = world.environment.habitability
        if !cell.genome.isEmpty {
            cell.genome[0] = clamp(cell.genome[0] + (target - cell.genome[0]) * 0.01 * dt, 0, 1)
        }
    }

    private static func tryPredation(predatorIndex: Int, world: inout WorldState, dt: Double) {
        guard predatorIndex < world.cells.count else { return }
        guard world.cells[predatorIndex].alive else { return }
        if world.cells[predatorIndex].isProducer { return }
        guard world.rng.chance(min(0.9, 0.2 * dt + 0.05)) else { return }

        let predator = world.cells[predatorIndex]
        // find prey on same planet
        if let preyIndex = world.cells.indices.first(where: { i in
            i != predatorIndex &&
            world.cells[i].alive &&
            world.cells[i].isProducer &&
            world.cells[i].planetId == predator.planetId
        }) {
            world.cells[preyIndex].alive = false
            world.cells[predatorIndex].energy += 0.6
            world.cells[predatorIndex].fitness += 0.05
        }
    }

    private static func tryDivide(cell: Cell, world: inout WorldState, dt: Double) -> Cell? {
        guard cell.alive else { return nil }
        guard cell.energy > 1.4 else { return nil }
        let pressure = Double(world.livingCellCount) / max(1.0, world.environment.carryingCapacity)
        let chance = (cell.isProducer ? 0.10 : 0.07) * dt * max(0.1, 1.2 - pressure)
        guard world.rng.chance(min(0.9, chance)) else { return nil }

        var childGenome = cell.genome
        for i in childGenome.indices {
            if world.rng.chance(0.20) {
                childGenome[i] = clamp(childGenome[i] + world.rng.gaussian() * 0.08, 0, 1)
            }
        }
        // sometimes flip trophic strategy
        var childIsProducer = cell.isProducer
        if world.rng.chance(0.02) { childIsProducer.toggle() }

        let child = Cell(
            id: world.newId(),
            planetId: cell.planetId,
            position: cell.position + Vec3(world.rng.gaussian() * 0.2, world.rng.gaussian() * 0.2, world.rng.gaussian() * 0.2),
            energy: cell.energy * 0.45,
            fitness: max(0.1, cell.fitness * 0.9),
            genome: childGenome,
            generation: cell.generation + 1,
            alive: true,
            age: 0,
            isProducer: childIsProducer
        )
        return child
    }

    private static func naturalSelection(world: inout WorldState) {
        let cap = Int(world.environment.carryingCapacity)
        let living = world.cells.indices.filter { world.cells[$0].alive }
        guard living.count > cap else { return }
        // remove weakest extra cells
        let sorted = living.sorted { world.cells[$0].fitness < world.cells[$1].fitness }
        let toKill = sorted.prefix(living.count - cap)
        for idx in toKill {
            world.cells[idx].alive = false
        }
    }

    private static func buildPopulations(world: WorldState) -> [PopulationStat] {
        let living = world.cells.filter { $0.alive }
        let grouped = Dictionary(grouping: living, by: { "\($0.planetId)|\($0.speciesKey)" })
        let planetById = Dictionary(uniqueKeysWithValues: world.planets.map { ($0.id, $0) })
        return grouped.map { _, cells in
            let sample = cells[0]
            let planet = planetById[sample.planetId]
            let avgEnergy = cells.map(\.energy).reduce(0,+) / Double(cells.count)
            let avgFitness = cells.map(\.fitness).reduce(0,+) / Double(cells.count)
            let maxGen = cells.map(\.generation).max() ?? 0
            return PopulationStat(
                speciesKey: sample.speciesKey,
                name: sample.speciesKey,
                planetId: sample.planetId,
                planetName: planet?.name ?? "Free Space",
                planetType: planet?.type.rawValue ?? "-",
                count: cells.count,
                generation: maxGen,
                averageEnergy: avgEnergy,
                averageFitness: avgFitness,
                isProducer: sample.isProducer
            )
        }.sorted { $0.count > $1.count }
    }

    private static func resolvePlanet(world: WorldState, planetId: Int) -> Planet? {
        world.planets.first(where: { $0.id == planetId })
    }

    private static func clamp(_ v: Double, _ minV: Double, _ maxV: Double) -> Double { min(max(v, minV), maxV) }
    private static func clampOffset(_ v: Vec3, maxLen: Double) -> Vec3 {
        let len = v.length
        if len <= maxLen || len < 1e-9 { return v }
        return v * (maxLen / len)
    }
}
