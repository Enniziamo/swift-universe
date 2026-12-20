import Foundation

public enum BigBang {
    public static func create(config: SimulationConfig) -> WorldState {
        var world = WorldState(config: config)
        world.epoch = UniverseRules.epochName(temperature: world.temperature)

        // Initial matter cloud
        for _ in 0..<max(0, config.initialMatterCount) {
            let kindRoll = world.rng.nextDouble()
            let kind: MatterKind = kindRoll < 0.90 ? .gas : .dust
            let mass = world.rng.range(0.6, 1.8)
            let p = randomPointInSphere(rng: &world.rng, radius: config.initialUniverseRadius)
            let v = Vec3(world.rng.gaussian() * 0.04, world.rng.gaussian() * 0.04, world.rng.gaussian() * 0.04)
            world.matter.append(Matter(id: world.newId(), kind: kind, mass: mass, position: p, velocity: v, alive: true))
        }

        // Dense seeds
        for _ in 0..<10 {
            let p = randomPointInSphere(rng: &world.rng, radius: config.initialUniverseRadius * 0.5)
            let v = Vec3(world.rng.gaussian() * 0.02, world.rng.gaussian() * 0.02, world.rng.gaussian() * 0.02)
            world.matter.append(Matter(id: world.newId(), kind: .star, mass: world.rng.range(4.0, 9.0), position: p, velocity: v, alive: true))
        }

        createStarSystems(world: &world, config: config)
        return world
    }

    public static func announcement(world: WorldState) -> String {
        "Big Bang! T=\(formatSci(world.temperature))K, matter=\(world.livingMatterCount), stars=\(world.starCount), planets=\(world.planetCount)"
    }

    private static func createStarSystems(world: inout WorldState, config: SimulationConfig) {
        let starCount = max(6, min(40, config.initialStarCount))
        for _ in 0..<starCount {
            let star = createStar(world: &world, radius: config.initialUniverseRadius * 0.8)
            world.stars.append(star)

            let planetCount = world.rng.nextInt(2, 7)
            for p in 0..<planetCount {
                var planet = createPlanet(world: &world, star: star, index: p)
                planet.updateOrbit(ageMyr: world.ageMyr, starPosition: star.position)
                world.planets.append(planet)
            }
        }
    }

    private static func createStar(world: inout WorldState, radius: Double) -> Star {
        let mass = sampleMass(rng: &world.rng)
        let kind = kindFromMass(mass)
        let props = propertiesFor(kind: kind, mass: mass, rng: &world.rng)
        let id = world.newId()
        return Star(
            id: id,
            name: "Star-\(String(format: "%03d", id))",
            kind: kind,
            position: randomPointInSphere(rng: &world.rng, radius: radius),
            mass: mass,
            radius: props.radius,
            surfaceTemperatureK: props.tempK,
            luminosity: props.luminosity,
            alive: true
        )
    }

    private static func sampleMass(rng: inout RandomManager) -> Double {
        let u = max(0.0001, rng.nextDouble())
        return min(max(0.2 * pow(u, -0.7), 0.2), 25.0)
    }

    private static func kindFromMass(_ mass: Double) -> StarKind {
        if mass >= 10.0 { return .neutronStar }
        if mass >= 2.5 { return .redGiant }
        if mass >= 0.9 { return .mainSequence }
        return .protostar
    }

    private static func propertiesFor(kind: StarKind, mass: Double, rng: inout RandomManager) -> (radius: Double, tempK: Double, luminosity: Double) {
        switch kind {
        case .protostar:
            return (max(0.4, 0.8 * pow(mass, 0.8)), 2500 + rng.nextDouble() * 1500, 0.2 * pow(mass, 2.0))
        case .mainSequence:
            return (pow(mass, 0.8), 3500 + 2200 * pow(mass, 0.55), pow(mass, 3.5))
        case .redGiant:
            return (20 + mass * 8, 3200 + rng.nextDouble() * 800, 200 + mass * 120)
        case .whiteDwarf:
            return (0.012, 8000 + rng.nextDouble() * 20000, 0.001 + rng.nextDouble() * 0.01)
        case .neutronStar:
            return (0.00002, 600000 + rng.nextDouble() * 400000, 0.2 + rng.nextDouble() * 0.5)
        }
    }

    private static func createPlanet(world: inout WorldState, star: Star, index: Int) -> Planet {
        var type = rollType(rng: &world.rng, index: index)
        let orbit = 4.0 + Double(index) * (2.8 + world.rng.nextDouble() * 1.8)
        var baseTemp = star.surfaceTemperatureK / sqrt(orbit / 4.5)
        baseTemp = min(max(baseTemp, 40), 900)

        var water: Double
        switch type {
        case .ocean: water = 0.75 + world.rng.nextDouble() * 0.2
        case .rocky: water = 0.15 + world.rng.nextDouble() * 0.5
        case .iceWorld: water = 0.3 + world.rng.nextDouble() * 0.4
        case .desert: water = world.rng.nextDouble() * 0.08
        case .volcanic: water = world.rng.nextDouble() * 0.15
        case .gasGiant: water = world.rng.nextDouble() * 0.1
        }

        var atmosphere: Double
        switch type {
        case .gasGiant: atmosphere = 1.0
        case .ocean: atmosphere = 0.7 + world.rng.nextDouble() * 0.3
        case .rocky: atmosphere = 0.4 + world.rng.nextDouble() * 0.5
        case .desert: atmosphere = 0.1 + world.rng.nextDouble() * 0.25
        case .iceWorld: atmosphere = 0.2 + world.rng.nextDouble() * 0.3
        case .volcanic: atmosphere = 0.5 + world.rng.nextDouble() * 0.4
        }

        let mass = (type == .gasGiant) ? (30 + world.rng.nextDouble() * 120) : (0.3 + world.rng.nextDouble() * 2.2)
        let radius = (type == .gasGiant) ? (3.5 + world.rng.nextDouble() * 3.0) : (0.5 + pow(mass, 0.35))
        var temp: Double
        switch type {
        case .iceWorld: temp = min(baseTemp, 180)
        case .volcanic: temp = baseTemp + 120
        default: temp = baseTemp
        }

        // Bias one planet toward habitability
        if index == 2 && type != .gasGiant {
            type = .rocky
            temp = 260 + world.rng.nextDouble() * 60
            water = 0.45 + world.rng.nextDouble() * 0.35
            atmosphere = 0.6 + world.rng.nextDouble() * 0.3
        }

        let id = world.newId()
        return Planet(
            id: id,
            name: "\(star.name)-P\(index + 1)",
            starId: star.id,
            starName: star.name,
            type: type,
            orbitRadius: orbit,
            orbitPeriodMyr: 20 + orbit * (6 + world.rng.nextDouble() * 4),
            orbitPhase: world.rng.range(0, .pi * 2),
            mass: mass,
            radius: radius,
            surfaceTemperatureK: temp,
            water: min(max(water, 0), 1),
            oxygen: 0.0,
            atmosphere: min(max(atmosphere, 0), 1),
            hasLife: false,
            position: .zero
        )
    }

    private static func rollType(rng: inout RandomManager, index: Int) -> PlanetType {
        if index >= 4 { return rng.chance(0.6) ? .gasGiant : .iceWorld }
        let roll = rng.nextDouble()
        if roll < 0.30 { return .rocky }
        if roll < 0.45 { return .ocean }
        if roll < 0.60 { return .desert }
        if roll < 0.75 { return .iceWorld }
        if roll < 0.90 { return .volcanic }
        return .gasGiant
    }

    private static func randomPointInSphere(rng: inout RandomManager, radius: Double) -> Vec3 {
        let r = radius * pow(rng.nextDouble(), 1.0/3.0)
        let theta = rng.range(0.0, 2.0 * .pi)
        let phi = acos(rng.range(-1.0, 1.0))
        return Vec3(
            r * sin(phi) * cos(theta),
            r * sin(phi) * sin(theta),
            r * cos(phi)
        )
    }

    private static func formatSci(_ v: Double) -> String {
        if v == 0 { return "0" }
        let exp = Int(floor(log10(abs(v))))
        let mant = v / pow(10.0, Double(exp))
        return String(format: "%.1fE%+d", mant, exp)
    }
}
