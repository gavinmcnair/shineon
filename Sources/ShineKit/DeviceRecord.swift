import Foundation

/// A tracker and what was last read from it. The serial number is its identity.
public struct DeviceRecord: Equatable, Identifiable, Sendable {
    public var serial: String
    public var nickname: String
    public var model: String?
    public var firmware: String?
    public var hardware: String?
    public var lastSeen: Date?
    public var clockSet: Date?
    public var clockZone: String?
    public var battery: Int?
    public var goalPoints: Int?
    public var currentPoints: Int?
    public var filesOnDevice: Int?
    public var dataThrough: Date?
    public var problem: String?

    public var id: String { serial }

    public init(serial: String) {
        self.serial = serial
        nickname = "Shine \(serial.suffix(4))"
    }
}
