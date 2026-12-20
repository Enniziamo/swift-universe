import Foundation

/// xorshift64* deterministic RNG with persisted state.
public struct RandomManager: Codable {
    public var state: UInt64

    public init(seed: UInt64 = 2026) {
        self.state = seed == 0 ? 1 : seed
    }

    @discardableResult
    public mutating func nextUInt64() -> UInt64 {
        var x = state
        x ^= x >> 12
        x ^= x << 25
        x ^= x >> 27
        state = x
        return x &* 2685821657736338717
    }

    public mutating func nextDouble() -> Double {
        // 53-bit mantissa
        let v = (nextUInt64() >> 11)
        return Double(v) * (1.0 / 9007199254740992.0)
    }

    public mutating func nextInt(_ min: Int, _ maxExclusive: Int) -> Int {
        precondition(min < maxExclusive, "max must be > min")
        let span = UInt64(maxExclusive - min)
        return min + Int(nextUInt64() % span)
    }

    public mutating func range(_ min: Double, _ max: Double) -> Double {
        min + nextDouble() * (max - min)
    }

    public mutating func chance(_ probability: Double) -> Bool {
        nextDouble() < probability
    }

    public mutating func gaussian() -> Double {
        let u1 = max(nextDouble(), 1e-12)
        let u2 = nextDouble()
        return sqrt(-2.0 * log(u1)) * cos(2.0 * .pi * u2)
    }

    public mutating func pick<T>(_ items: [T]) -> T {
        precondition(!items.isEmpty, "Cannot pick from empty array")
        return items[nextInt(0, items.count)]
    }
}
