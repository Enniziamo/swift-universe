import Foundation

public struct Vec3: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vec3(0, 0, 0)

    public var lengthSquared: Double { x * x + y * y + z * z }
    public var length: Double { sqrt(lengthSquared) }

    public func normalized() -> Vec3 {
        let len = length
        guard len > 1e-12 else { return .zero }
        return self / len
    }

    public static func distance(_ a: Vec3, _ b: Vec3) -> Double { (a - b).length }

    public static func + (lhs: Vec3, rhs: Vec3) -> Vec3 { Vec3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z) }
    public static func - (lhs: Vec3, rhs: Vec3) -> Vec3 { Vec3(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z) }
    public static prefix func - (v: Vec3) -> Vec3 { Vec3(-v.x, -v.y, -v.z) }
    public static func * (lhs: Vec3, rhs: Double) -> Vec3 { Vec3(lhs.x * rhs, lhs.y * rhs, lhs.z * rhs) }
    public static func * (lhs: Double, rhs: Vec3) -> Vec3 { rhs * lhs }
    public static func / (lhs: Vec3, rhs: Double) -> Vec3 { Vec3(lhs.x / rhs, lhs.y / rhs, lhs.z / rhs) }
}
