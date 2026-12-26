/// The per-playthrough random seed: 128 bits (STATE_MODEL §2.1).
public struct PlaythroughSeed: Codable, Hashable, Sendable {
    public let high: UInt64
    public let low: UInt64

    public init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    /// A new seed from the system's secure random source.
    public static func random() -> PlaythroughSeed {
        var generator = SystemRandomNumberGenerator()
        return PlaythroughSeed(high: generator.next(), low: generator.next())
    }
}

/// A deterministic random generator, fixed by `assignmentAlgorithmVersion` 1.
///
/// It is xoshiro256** seeded through SplitMix64. Its output must never change
/// for a given version, because every device rebuilds the same card deals from
/// the seed. Test vectors in the test suite pin it. Swift's own random APIs are
/// not used, because their algorithms may change between Swift versions.
public struct SeededGenerator: Sendable {
    private var s0: UInt64, s1: UInt64, s2: UInt64, s3: UInt64

    /// `stream` separates independent sequences drawn from one seed
    /// (for example one per season deck).
    public init(seed: PlaythroughSeed, stream: UInt64) {
        var mix = seed.high ^ Self.rotateLeft(seed.low, 32) ^ (stream &* 0x9E37_79B9_7F4A_7C15)
        s0 = Self.splitMix(&mix)
        s1 = Self.splitMix(&mix)
        s2 = Self.splitMix(&mix)
        s3 = Self.splitMix(&mix)
    }

    public mutating func next() -> UInt64 {
        let result = Self.rotateLeft(s1 &* 5, 7) &* 9
        let t = s1 << 17
        s2 ^= s0
        s3 ^= s1
        s1 ^= s2
        s0 ^= s3
        s2 ^= t
        s3 = Self.rotateLeft(s3, 45)
        return result
    }

    /// A uniform integer in 0..<bound, without modulo bias (rejection sampling).
    public mutating func next(below bound: Int) -> Int {
        precondition(bound > 0, "bound must be positive")
        let b = UInt64(bound)
        let limit = UInt64.max - (UInt64.max % b)
        while true {
            let value = next()
            if value < limit { return Int(value % b) }
        }
    }

    /// A Fisher–Yates shuffle of `items`.
    public mutating func shuffled<T>(_ items: [T]) -> [T] {
        var result = items
        var index = result.count - 1
        while index > 0 {
            let other = next(below: index + 1)
            result.swapAt(index, other)
            index -= 1
        }
        return result
    }

    private static func splitMix(_ state: inout UInt64) -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    private static func rotateLeft(_ x: UInt64, _ k: UInt64) -> UInt64 {
        (x << k) | (x >> (64 - k))
    }
}
