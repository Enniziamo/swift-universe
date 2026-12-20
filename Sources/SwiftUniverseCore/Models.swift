import Foundation

public enum MatterKind: String, Codable, CaseIterable {
    case gas, dust, star, remnant
}

public struct Matter: Codable {
    public var id: Int
    public var kind: MatterKind = .gas
    public var mass: Double = 1.0
    public var position: Vec3 = .zero
    public var velocity: Vec3 = .zero
    public var alive: Bool = true
}

public enum Element: String, Codable, CaseIterable {
    case hydrogen = "H"
    case helium = "He"
    case carbon = "C"
    case nitrogen = "N"
    case oxygen = "O"
    case iron = "Fe"

    public var atomicMass: Double {
        switch self {
        case .hydrogen: return 1.0
        case .helium: return 4.0
        case .carbon: return 12.0
        case .nitrogen: return 14.0
        case .oxygen: return 16.0
        case .iron: return 56.0
        }
    }
}

public struct Atom: Codable {
    public var id: Int
    public var kind: Element
    public var position: Vec3 = .zero
    public var velocity: Vec3 = .zero
    public var alive: Bool = true
    public var mass: Double { kind.atomicMass }
}

public struct Molecule: Codable {
    public var id: Int
    public var formula: String
    public var mass: Double
    public var position: Vec3 = .zero
    public var velocity: Vec3 = .zero
    public var alive: Bool = true
    public var isOrganic: Bool
}

public enum StarKind: String, Codable {
    case protostar = "Protostar"
    case mainSequence = "Main Sequence"
    case redGiant = "Red Giant"
    case whiteDwarf = "White Dwarf"
    case neutronStar = "Neutron Star"
}

public struct Star: Codable {
    public var id: Int
    public var name: String
    public var kind: StarKind
    public var position: Vec3
    public var mass: Double
    public var radius: Double
    public var surfaceTemperatureK: Double
    public var luminosity: Double
    public var alive: Bool = true
}

public enum PlanetType: String, Codable {
    case rocky = "Rocky"
    case ocean = "Ocean"
    case desert = "Desert"
    case gasGiant = "Gas Giant"
    case iceWorld = "Ice World"
    case volcanic = "Volcanic"
}

public struct Planet: Codable {
    public var id: Int
    public var name: String
    public var starId: Int
    public var starName: String
    public var type: PlanetType
    public var orbitRadius: Double
    public var orbitPeriodMyr: Double
    public var orbitPhase: Double
    public var mass: Double
    public var radius: Double
    public var surfaceTemperatureK: Double
    public var water: Double
    public var oxygen: Double
    public var atmosphere: Double
    public var hasLife: Bool = false
    public var position: Vec3 = .zero

    public var habitabilityScore: Double {
        if type == .gasGiant { return 0 }
        let temp = max(0.0, 1.0 - abs(surfaceTemperatureK - 288.0) / 160.0)
        let waterScore = min(max(water, 0), 1)
        let atmo = min(max(atmosphere, 0), 1)
        let oxy = min(max(oxygen, 0), 1)
        let oxygenBonus = 0.6 + 0.4 * oxy
        return min(max(temp * (0.35 + 0.65 * waterScore) * (0.25 + 0.75 * atmo) * oxygenBonus, 0.0), 1.0)
    }

    public var isHabitable: Bool { habitabilityScore >= 0.35 && type != .gasGiant }

    public mutating func updateOrbit(ageMyr: Double, starPosition: Vec3) {
        let period = max(1.0, orbitPeriodMyr)
        let angle = orbitPhase + (ageMyr / period) * .pi * 2.0
        position = starPosition + Vec3(cos(angle) * orbitRadius, 0.0, sin(angle) * orbitRadius)
    }
}

public struct BlackHole: Codable {
    public var id: Int
    public var mass: Double
    public var position: Vec3
    public var velocity: Vec3 = .zero
    public var radius: Double
    public var formedAtAge: Double
}

public struct Cell: Codable {
    public var id: Int
    public var planetId: Int
    public var position: Vec3
    public var energy: Double
    public var fitness: Double
    public var genome: [Double]
    public var generation: Int
    public var alive: Bool = true
    public var age: Double = 0
    public var isProducer: Bool

    public var speciesKey: String {
        let a = Int((genome.first ?? 0) * 10)
        let b = Int((genome.dropFirst().first ?? 0) * 10)
        let c = Int((genome.dropFirst(2).first ?? 0) * 10)
        return "\(isProducer ? "P" : "C")-\(a).\(b).\(c)"
    }
}

public struct PopulationStat: Codable {
    public var speciesKey: String
    public var name: String
    public var planetId: Int
    public var planetName: String
    public var planetType: String
    public var count: Int
    public var generation: Int
    public var averageEnergy: Double
    public var averageFitness: Double
    public var isProducer: Bool
}

public struct EnvironmentState: Codable {
    public var temperature: Double = 1e10
    public var resourceLevel: Double = 0
    public var carryingCapacity: Double = 600
    public var radiation: Double = 1.0
    public var water: Double = 0.55
    public var oxygen: Double = 0.0

    public var habitability: Double {
        guard temperature > 0 else { return 0 }
        let thermal = max(0.0, 1.0 - abs(temperature - 300.0) / 300.0)
        let waterScore = min(max(water, 0), 1)
        let radiationScore = min(max(1.0 - radiation, 0), 1)
        return thermal * waterScore * radiationScore
    }
}
