import Foundation

public struct SimulationConfig: Codable {
    public var universeName: String = "swift-universe"
    public var seed: UInt64 = 2026
    public var initialTime: Double = 0
    /// Simulated million-years per real second.
    public var timeScale: Double = 20
    public var checkpointIntervalSeconds: Double = 30
    public var maxPhysicsStep: Double = 1.0
    public var autoSave: Bool = true
    public var initialMatterCount: Int = 256
    public var initialUniverseRadius: Double = 40
    public var maxAtoms: Int = 12000
    public var carryingCapacity: Int = 600
    public var initialStarCount: Int = 16
    public var enableLife: Bool = true
    public var statusIntervalTicks: Int = 25
    public var enableWebPanel: Bool = true
    public var webPort: UInt16 = 3330

    public init() {}
}
