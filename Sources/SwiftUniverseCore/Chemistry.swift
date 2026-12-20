import Foundation

public enum ChemistryEngine {
    public static func step(world: inout WorldState, config: SimulationConfig, dt: Double) {
        guard world.temperature <= UniverseRules.atomFormationTemperature else { return }
        condenseMatter(world: &world, maxAtoms: config.maxAtoms)

        guard world.temperature <= UniverseRules.moleculeFormationTemperature else { return }
        synthesize(world: &world, dt: dt)
        polymerize(world: &world, dt: dt)
    }

    private static func condenseMatter(world: inout WorldState, maxAtoms: Int) {
        guard world.atoms.count < maxAtoms else { return }
        var newAtoms: [Atom] = []
        newAtoms.reserveCapacity(256)

        for i in world.matter.indices {
            if world.atoms.count + newAtoms.count >= maxAtoms { break }
            if !world.matter[i].alive { continue }
            if world.matter[i].kind == .star { continue }
            if !world.rng.chance(0.35) { continue }

            let atomCount = world.rng.nextInt(10, 21)
            for _ in 0..<atomCount {
                if world.atoms.count + newAtoms.count >= maxAtoms { break }
                let kind = pickElement(rng: &world.rng)
                let offset = Vec3(world.rng.gaussian() * 0.3, world.rng.gaussian() * 0.3, world.rng.gaussian() * 0.3)
                newAtoms.append(Atom(
                    id: world.newId(),
                    kind: kind,
                    position: world.matter[i].position + offset,
                    velocity: world.matter[i].velocity,
                    alive: true
                ))
            }
            world.matter[i].alive = false
        }

        if !newAtoms.isEmpty { world.atoms.append(contentsOf: newAtoms) }
        world.matter.removeAll { !$0.alive }
    }

    private static func pickElement(rng: inout RandomManager) -> Element {
        let roll = rng.nextDouble()
        if roll < 0.62 { return .hydrogen }
        if roll < 0.80 { return .helium }
        if roll < 0.88 { return .carbon }
        if roll < 0.94 { return .nitrogen }
        if roll < 0.99 { return .oxygen }
        return .iron
    }

    private static func synthesize(world: inout WorldState, dt: Double) {
        let attempts = max(1, Int((world.temperature > UniverseRules.organicFormationTemperature ? 3.0 : 14.0) * min(dt, 5.0)))
        for _ in 0..<attempts {
            guard let molecule = trySynthesize(world: &world) else { continue }
            world.molecules.append(molecule)
        }
        world.atoms.removeAll { !$0.alive }
    }

    private static func takeAtom(_ kind: Element, from world: inout WorldState) -> Atom? {
        guard let idx = world.atoms.firstIndex(where: { $0.alive && $0.kind == kind }) else { return nil }
        var atom = world.atoms[idx]
        atom.alive = false
        world.atoms[idx] = atom
        return atom
    }

    private static func trySynthesize(world: inout WorldState) -> Molecule? {
        // Simple recipes, temperature-gated.
        let t = world.temperature
        let recipes: [(name: String, needs: [Element], organic: Bool, minT: Double, maxT: Double)] = [
            ("H2", [.hydrogen, .hydrogen], false, 0, 5000),
            ("H2O", [.hydrogen, .hydrogen, .oxygen], false, 0, 5000),
            ("CO2", [.carbon, .oxygen, .oxygen], false, 0, 5000),
            ("NH3", [.nitrogen, .hydrogen, .hydrogen, .hydrogen], false, 0, 1500),
            ("CH4", [.carbon, .hydrogen, .hydrogen, .hydrogen, .hydrogen], true, 0, 800),
            ("C2H6O", [.carbon, .carbon, .hydrogen, .hydrogen, .hydrogen, .hydrogen, .hydrogen, .hydrogen, .oxygen], true, 0, 500),
        ]

        let viable = recipes.filter { t >= $0.minT && t <= $0.maxT }
        guard !viable.isEmpty else { return nil }
        // Prefer organics when cool
        let pick = viable[world.rng.nextInt(0, viable.count)]

        // Check availability
        var counts: [Element: Int] = [:]
        for a in world.atoms where a.alive { counts[a.kind, default: 0] += 1 }
        for need in pick.needs {
            guard (counts[need] ?? 0) > 0 else { return nil }
            counts[need, default: 0] -= 1
        }

        var consumed: [Atom] = []
        var pos = Vec3.zero
        for need in pick.needs {
            guard let atom = takeAtom(need, from: &world) else {
                // should not happen due to check; restore is omitted for simplicity
                return nil
            }
            pos = pos + atom.position
            consumed.append(atom)
        }
        let center = pos / Double(consumed.count)
        let mass = consumed.reduce(0.0) { $0 + $1.mass }
        return Molecule(
            id: world.newId(),
            formula: pick.name,
            mass: mass,
            position: center,
            velocity: .zero,
            alive: true,
            isOrganic: pick.organic
        )
    }

    private static func polymerize(world: inout WorldState, dt: Double) {
        guard world.temperature <= UniverseRules.organicFormationTemperature else { return }
        guard world.rng.chance(0.25 * min(dt, 2.0)) else { return }

        let organicIndices = world.molecules.indices.filter { world.molecules[$0].alive && world.molecules[$0].isOrganic }
        guard organicIndices.count >= 2 else { return }
        let a = organicIndices[world.rng.nextInt(0, organicIndices.count)]
        var b = organicIndices[world.rng.nextInt(0, organicIndices.count)]
        if a == b { b = organicIndices[(organicIndices.firstIndex(of: a)! + 1) % organicIndices.count] }
        if a == b { return }

        let m1 = world.molecules[a]
        let m2 = world.molecules[b]
        world.molecules[a].alive = false
        world.molecules[b].alive = false

        let polymer = Molecule(
            id: world.newId(),
            formula: "OrganicPolymer",
            mass: m1.mass + m2.mass,
            position: (m1.position + m2.position) / 2.0,
            velocity: .zero,
            alive: true,
            isOrganic: true
        )
        world.molecules.append(polymer)
        world.molecules.removeAll { !$0.alive }
    }
}
