import Foundation

/// Stable identities (STATE_MODEL §1).
public struct PlaythroughID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }
public struct DeviceID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }
public struct EventID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }
public struct RevisionID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }
public struct EntryID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }
public struct AssignmentID: Codable, Hashable, Sendable { public let uuid: UUID; public init(_ uuid: UUID) { self.uuid = uuid } }

/// What a journal entry belongs to: a game day, or the final restoration entry.
public enum EntryKey: Hashable, Sendable, CustomStringConvertible {
    case day(Int)
    case restoration

    public var description: String {
        switch self {
        case .day(let n): return "day:\(n)"
        case .restoration: return "restoration"
        }
    }
}

public enum AssignmentKind: String, Codable, Sendable {
    case daily, lead, event, holiday
}

public extension EntryID {
    /// The same on every device for the same playthrough and entry (UUID v5).
    static func derived(playthrough: PlaythroughID, key: EntryKey) -> EntryID {
        EntryID(UUIDv5.make(namespace: playthrough.uuid, name: "entry:\(key)"))
    }
}

public extension AssignmentID {
    static func derived(playthrough: PlaythroughID, gameDay: Int, kind: AssignmentKind) -> AssignmentID {
        AssignmentID(UUIDv5.make(namespace: playthrough.uuid, name: "assignment:\(kind.rawValue):\(gameDay)"))
    }
}

/// Name-based UUIDs, version 5 (RFC 9562), using SHA-1.
public enum UUIDv5 {
    public static func make(namespace: UUID, name: String) -> UUID {
        var bytes = withUnsafeBytes(of: namespace.uuid) { Array($0) }
        bytes.append(contentsOf: Array(name.utf8))
        var hash = SHA1.digest(bytes)
        hash[6] = (hash[6] & 0x0F) | 0x50
        hash[8] = (hash[8] & 0x3F) | 0x80
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                           hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}

/// A small SHA-1, used only for UUID v5 (not for security).
/// Foundation on Linux has no CryptoKit, so it is written here.
enum SHA1 {
    static func digest(_ message: [UInt8]) -> [UInt8] {
        var h0: UInt32 = 0x6745_2301, h1: UInt32 = 0xEFCD_AB89, h2: UInt32 = 0x98BA_DCFE
        var h3: UInt32 = 0x1032_5476, h4: UInt32 = 0xC3D2_E1F0
        var data = message
        let bitLength = UInt64(message.count) * 8
        data.append(0x80)
        while data.count % 64 != 56 { data.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { data.append(UInt8((bitLength >> UInt64(shift)) & 0xFF)) }

        var w = [UInt32](repeating: 0, count: 80)
        for chunk in stride(from: 0, to: data.count, by: 64) {
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(data[j]) << 24 | UInt32(data[j + 1]) << 16 | UInt32(data[j + 2]) << 8 | UInt32(data[j + 3])
            }
            for i in 16..<80 { w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1) }
            var a = h0, b = h1, c = h2, d = h3, e = h4
            for i in 0..<80 {
                let f: UInt32, k: UInt32
                switch i {
                case 0..<20: f = (b & c) | (~b & d); k = 0x5A82_7999
                case 20..<40: f = b ^ c ^ d; k = 0x6ED9_EBA1
                case 40..<60: f = (b & c) | (b & d) | (c & d); k = 0x8F1B_BCDC
                default: f = b ^ c ^ d; k = 0xCA62_C1D6
                }
                let temp = rotl(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = rotl(b, 30); b = a; a = temp
            }
            h0 = h0 &+ a; h1 = h1 &+ b; h2 = h2 &+ c; h3 = h3 &+ d; h4 = h4 &+ e
        }
        var out: [UInt8] = []
        for h in [h0, h1, h2, h3, h4] {
            out += [UInt8(h >> 24), UInt8((h >> 16) & 0xFF), UInt8((h >> 8) & 0xFF), UInt8(h & 0xFF)]
        }
        return out
    }

    private static func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
}
