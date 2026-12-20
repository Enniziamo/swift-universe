import Foundation

public struct WorldState: Codable {
    public var tick: Int64 = 0
    public var ageMyr: Double = 0
    public var scaleFactor: Double = 1.0
    public var temperature: Double = 1e10
    public var epoch: String = "Inflation"

    public var matter: [Matter] = []
    public var atoms: [Atom] = []
    public var molecules: [Molecule] = []
    public var cells: [Cell] = []
    public var stars: [Star] = []
    public var planets: [Planet] = []
    public var blackHoles: [BlackHole] = []
    public var populations: [PopulationStat] = []
    public var environment: EnvironmentState = EnvironmentState()

    public var lifeStarted: Bool = false
    public var firstAtomsLogged: Bool = false
    public var firstMoleculeLogged: Bool = false
    public var firstOrganicLogged: Bool = false
    public var firstStarLogged: Bool = false
    public var firstPlanetLogged: Bool = false
    public var firstBlackHoleLogged: Bool = false
    public var nextId: Int = 1

    public var rng: RandomManager

    public init(config: SimulationConfig) {
        self.temperature = Thermodynamics.temperatureAt(ageMyr: config.initialTime)
        self.ageMyr = config.initialTime
        self.scaleFactor = Spacetime.scaleFactorAt(ageMyr: config.initialTime)
        self.environment = EnvironmentState()
        self.environment.carryingCapacity = Double(config.carryingCapacity)
        self.rng = RandomManager(seed: config.seed)
    }

    public mutating func newId() -> Int {
        defer { nextId += 1 }
        return nextId
    }

    public var livingMatterCount: Int { matter.filter { $0.alive }.count }
    public var livingAtomCount: Int { atoms.filter { $0.alive }.count }
    public var livingMoleculeCount: Int { molecules.filter { $0.alive }.count }
    public var organicMoleculeCount: Int { molecules.filter { $0.alive && $0.isOrganic }.count }
    public var livingCellCount: Int { cells.filter { $0.alive }.count }
    public var speciesCount: Int { Set(cells.filter{$0.alive}.map{$0.speciesKey}).count }
    public var starCount: Int { stars.filter { $0.alive }.count }
    public var planetCount: Int { planets.count }
    public var habitablePlanetCount: Int { planets.filter { $0.isHabitable }.count }
    public var neutronStarCount: Int { stars.filter { $0.alive && $0.kind == .neutronStar }.count }
    public var redshift: Double { 1.0 / max(scaleFactor, 1e-9) - 1.0 }
}
