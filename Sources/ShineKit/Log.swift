import Foundation

/// Timestamped logging to stdout and, optionally, an append-only local file.
public final class Log: @unchecked Sendable {
    public static let shared = Log()

    private let lock = NSLock()
    private var file: FileHandle?
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = .current
        return f
    }()

    public func open(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        lock.lock()
        file = handle
        lock.unlock()
    }

    public func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "\(formatter.string(from: Date())) \(message)\n"
        FileHandle.standardOutput.write(Data(line.utf8))
        try? file?.write(contentsOf: Data(line.utf8))
    }
}

public func log(_ message: String) { Log.shared.write(message) }

public extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined(separator: " ") }

    /// Printable form for logs: hex, plus the text if it is plain ASCII.
    var described: String {
        if isEmpty { return "(empty)" }
        let trimmed = self.prefix { $0 != 0 }
        if !trimmed.isEmpty, trimmed.allSatisfy({ $0 >= 0x20 && $0 < 0x7f }) {
            return "\(hex)  \"\(String(decoding: trimmed, as: UTF8.self))\""
        }
        return hex
    }
}
