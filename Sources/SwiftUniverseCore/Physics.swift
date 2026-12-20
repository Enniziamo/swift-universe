import Foundation

public enum Thermodynamics {
    public static func temperatureAt(ageMyr: Double) -> Double {
        // Simplified cooling curve: very hot early, cools toward ambient.
        let t = max(0.0, ageMyr)
        return 1.0e10 / pow(1.0 + t * 0.35, 2.2) + 2.7
    }
}

public enum Spacetime {
    public static func scaleFactorAt(ageMyr: Double) -> Double {
        let t = max(0.0, ageMyr)
        return pow(1.0 + t * 0.08, 0.65)
    }
}

public enum UniverseRules {
    public static let atomFormationTemperature = 1.0e6
    public static let moleculeFormationTemperature = 5000.0
    public static let organicFormationTemperature = 500.0
    public static let lifeTemperature = 350.0
    public static let minOrganicForLife = 20

    public static func epochName(temperature: Double) -> String {
        switch temperature {
        case let t where t > 1.0e9: return "Inflation"
        case let t where t > 1.0e6: return "Nucleosynthesis"
        case let t where t > 5000.0: return "Recombination"
        case let t where t > 500.0: return "First Stars"
        case let t where t > 350.0: return "Chemistry"
        case let t where t > 200.0: return "Life"
        default: return "Evolution"
        }
    }

    public static func describe(temperature: Double) -> String {
        switch epochName(temperature: temperature) {
        case "Inflation": return "Space expands rapidly, matter is not stable yet."
        case "Nucleosynthesis": return "Particles and light elements form."
        case "Recombination": return "Atoms form and the universe becomes transparent."
        case "First Stars": return "Stars and molecules emerge."
        case "Chemistry": return "Organic chemistry accelerates."
        case "Life": return "Conditions allow the first cells."
        default: return "Life evolves and diversifies."
        }
    }
}

public enum Gravity {
    public static let G = 1.0
    public static let softening = 0.5
    public static let mergeDistance = 1.2
    public static let blackHoleFormationMass = 15.0
    private static let maxSpeed = 50.0

    public static func step(world: inout WorldState, dt: Double) {
        var indices: [Int] = []
        indices.reserveCapacity(world.matter.count)
        for i in world.matter.indices where world.matter[i].alive { indices.append(i) }
        if indices.isEmpty && world.blackHoles.isEmpty { return }

        var acc = Array(repeating: Vec3.zero, count: indices.count)

        // matter-matter
        if indices.count > 1 {
            for a in 0..<(indices.count - 1) {
                let i = indices[a]
                for b in (a+1)..<indices.count {
                    let j = indices[b]
                    let delta = world.matter[j].position - world.matter[i].position
                    let distSq = delta.lengthSquared + softening * softening
                    let invDist = 1.0 / sqrt(distSq)
                    let invCube = invDist * invDist * invDist
                    let dir = delta * invCube
                    acc[a] = acc[a] + dir * (G * world.matter[j].mass)
                    acc[b] = acc[b] - dir * (G * world.matter[i].mass)
                }
            }
        }

        // black hole pulls matter
        for bhIndex in world.blackHoles.indices {
            let bh = world.blackHoles[bhIndex]
            let soft = max(bh.radius, softening)
            for a in 0..<indices.count {
                let i = indices[a]
                let delta = bh.position - world.matter[i].position
                let distSq = delta.lengthSquared + soft * soft
                let invDist = 1.0 / sqrt(distSq)
                let invCube = invDist * invDist * invDist
                let pull = delta * (G * bh.mass * invCube)
                acc[a] = acc[a] + pull
            }
        }

        // integrate matter
        for a in 0..<indices.count {
            let i = indices[a]
            var body = world.matter[i]
            body.velocity = clampSpeed(body.velocity + acc[a] * dt)
            body.position = body.position + body.velocity * dt
            world.matter[i] = body
        }

        // simple black hole attraction update (stationary-ish but drift slightly)
        if world.blackHoles.count > 1 {
            for i in 0..<world.blackHoles.count {
                var aBH = world.blackHoles[i]
                var aAcc = Vec3.zero
                for j in 0..<world.blackHoles.count where j != i {
                    let bBH = world.blackHoles[j]
                    let delta = bBH.position - aBH.position
                    let soft = max(aBH.radius + bBH.radius, softening)
                    let distSq = delta.lengthSquared + soft * soft
                    let invDist = 1.0 / sqrt(distSq)
                    let invCube = invDist * invDist * invDist
                    aAcc = aAcc + delta * (G * bBH.mass * invCube)
                }
                aBH.velocity = clampSpeed(aBH.velocity + aAcc * dt)
                aBH.position = aBH.position + aBH.velocity * dt
                world.blackHoles[i] = aBH
            }
        }

        mergeCollisions(world: &world)
        absorbByBlackHoles(world: &world)
    }

    private static func clampSpeed(_ v: Vec3) -> Vec3 {
        let len = v.length
        if len <= maxSpeed { return v }
        return v * (maxSpeed / max(len, 1e-12))
    }

    private static func mergeCollisions(world: inout WorldState) {
        let alive = world.matter.enumerated().filter { $0.element.alive }.map { $0.offset }
        var toRemove = Set<Int>()
        for a in 0..<alive.count {
            let i = alive[a]
            if toRemove.contains(i) || !world.matter[i].alive { continue }
            for b in (a+1)..<alive.count {
                let j = alive[b]
                if toRemove.contains(j) || !world.matter[j].alive { continue }
                let dist = Vec3.distance(world.matter[i].position, world.matter[j].position)
                if dist < mergeDistance {
                    let mi = world.matter[i].mass
                    let mj = world.matter[j].mass
                    let total = mi + mj
                    world.matter[i].position = (world.matter[i].position * mi + world.matter[j].position * mj) / total
                    world.matter[i].velocity = (world.matter[i].velocity * mi + world.matter[j].velocity * mj) / total
                    world.matter[i].mass = total
                    if total > 8.0 { world.matter[i].kind = .star }
                    world.matter[j].alive = false
                    toRemove.insert(j)

                    if world.matter[i].mass >= blackHoleFormationMass {
                        let bh = BlackHole(
                            id: world.newId(),
                            mass: world.matter[i].mass,
                            position: world.matter[i].position,
                            velocity: world.matter[i].velocity * 0.1,
                            radius: max(0.8, 0.15 * world.matter[i].mass),
                            formedAtAge: world.ageMyr
                        )
                        world.blackHoles.append(bh)
                        world.matter[i].alive = false
                        toRemove.insert(i)
                        break
                    }
                }
            }
        }
        if !toRemove.isEmpty {
            world.matter.removeAll { !$0.alive }
        }
    }

    private static func absorbByBlackHoles(world: inout WorldState) {
        guard !world.blackHoles.isEmpty else { return }
        for bi in world.blackHoles.indices {
            let bh = world.blackHoles[bi]
            for i in world.matter.indices {
                if !world.matter[i].alive { continue }
                let d = Vec3.distance(world.matter[i].position, bh.position)
                if d < max(1.0, bh.radius) {
                    world.blackHoles[bi].mass += world.matter[i].mass * 0.8
                    world.blackHoles[bi].radius = max(0.8, 0.15 * world.blackHoles[bi].mass)
                    world.matter[i].alive = false
                }
            }
            // absorb atoms/molecules lightly (keeps sim dynamic)
            for i in world.atoms.indices where world.atoms[i].alive {
                if Vec3.distance(world.atoms[i].position, bh.position) < max(0.8, bh.radius * 0.7) {
                    world.atoms[i].alive = false
                }
            }
            for i in world.molecules.indices where world.molecules[i].alive {
                if Vec3.distance(world.molecules[i].position, bh.position) < max(0.8, bh.radius * 0.7) {
                    world.molecules[i].alive = false
                }
            }
        }
        world.matter.removeAll { !$0.alive }
        world.atoms.removeAll { !$0.alive }
        world.molecules.removeAll { !$0.alive }
    }
}
