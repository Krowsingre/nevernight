import Foundation

/// A hybrid logical clock stamp (SYNC_SPEC §3).
///
/// It only breaks ties deterministically (which concurrent rewind is canonical,
/// which version is shown first). It never decides a game day.
public struct HLC: Codable, Hashable, Sendable, Comparable {
    public let wallMillis: Int64
    public let counter: UInt32
    public let deviceID: DeviceID

    public init(wallMillis: Int64, counter: UInt32, deviceID: DeviceID) {
        self.wallMillis = wallMillis
        self.counter = counter
        self.deviceID = deviceID
    }

    public static func < (lhs: HLC, rhs: HLC) -> Bool {
        if lhs.wallMillis != rhs.wallMillis { return lhs.wallMillis < rhs.wallMillis }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.deviceID.uuid.uuidString < rhs.deviceID.uuid.uuidString
    }
}

/// The clock one device uses to stamp its events (SYNC_SPEC §3.1).
///
/// The app stores `highWaterMark` in the same transaction as every event it
/// writes or receives, and recovers the clock at launch with `recovering(...)`
/// before creating any new event.
public struct HLCClock: Sendable {
    public let deviceID: DeviceID
    /// The largest (wallMillis, counter) this device has created or received.
    public private(set) var highWaterWall: Int64
    public private(set) var highWaterCounter: UInt32

    public init(deviceID: DeviceID, highWaterWall: Int64 = 0, highWaterCounter: UInt32 = 0) {
        self.deviceID = deviceID
        self.highWaterWall = highWaterWall
        self.highWaterCounter = highWaterCounter
    }

    /// Recovers the clock at launch from the saved mark and every stored stamp.
    public static func recovering(deviceID: DeviceID, savedWall: Int64, savedCounter: UInt32, storedStamps: [HLC]) -> HLCClock {
        var clock = HLCClock(deviceID: deviceID, highWaterWall: savedWall, highWaterCounter: savedCounter)
        for stamp in storedStamps { clock.receive(stamp) }
        return clock
    }

    /// A stamp for a new local event. Never goes backward, even if the device
    /// clock does.
    public mutating func next(nowMillis: Int64) -> HLC {
        if nowMillis > highWaterWall {
            highWaterWall = nowMillis
            highWaterCounter = 0
        } else {
            highWaterCounter += 1
        }
        return HLC(wallMillis: highWaterWall, counter: highWaterCounter, deviceID: deviceID)
    }

    /// Advances past a received stamp, so the next local event sorts after it.
    public mutating func receive(_ stamp: HLC) {
        if stamp.wallMillis > highWaterWall || (stamp.wallMillis == highWaterWall && stamp.counter > highWaterCounter) {
            highWaterWall = stamp.wallMillis
            highWaterCounter = stamp.counter
        }
    }

    /// True if a received stamp is far ahead of the local clock (logged as skew).
    public static func isFutureSkewed(_ stamp: HLC, nowMillis: Int64, toleranceMillis: Int64 = 24 * 60 * 60 * 1000) -> Bool {
        stamp.wallMillis - nowMillis > toleranceMillis
    }
}
