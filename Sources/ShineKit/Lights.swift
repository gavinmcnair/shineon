import CoreBluetooth
import Foundation

/// A light pattern the tracker can be asked to play. Layouts and numbers are from
/// the official Misfit app 2.20.1; which ones a model supports varies.
public struct LightEffect: Identifiable, Equatable, Sendable {
    public let name: String
    public let command: Data
    public var id: Data { command }

    /// [0..2]=02 f1 05. Only this one in the `02 f1` group is a light pattern; its
    /// neighbours include reset and firmware update, so never guess at them.
    public static let sync = LightEffect(name: "Sync", command: ShineCommand.playAnimation)

    /// [0..1]=02 0b, [2]=01 (play once), [3]=animation number.
    private static func button(_ name: String, _ number: UInt8) -> LightEffect {
        LightEffect(name: name, command: Data([0x02, 0x0b, 0x01, number]))
    }

    /// [0..2]=02 0e 04, [3]=sequence, [4]=repeats, [5..6]=u16 gap ms, [7]=colour.
    private static func sequence(_ name: String, _ number: UInt8) -> LightEffect {
        LightEffect(name: name, command: Data([0x02, 0x0e, 0x04, number, 1, 0, 0, 0]))
    }

    public static let all: [LightEffect] = [
        sync,
        button("Success", 11), button("Error", 12),
        button("Double click received", 13), button("Triple click received", 14),
        button("Double click done", 15), button("Triple press done", 16),
        button("Single click received", 17), button("Long press received", 18),
        button("Press and hold received", 19), button("Single click done", 20),
        button("Long press done", 21), button("Press and hold done", 22),
        sequence("Sequence 0", 0), sequence("Sequence 1", 1),
    ]
}

public extension ShineSession {
    func play(_ effect: LightEffect) async throws {
        try await send(effect.command, to: command)
    }
}
