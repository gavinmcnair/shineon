import Foundation
import SQLite3

/// What the user changed about what was detected.
extension ShineDatabase {
    // MARK: - Corrections

    public func corrections(serial: String) throws -> [Correction] {
        try run("""
            SELECT id, subject, start, end, kind, removed FROM corrections
            WHERE serial = ? ORDER BY start
            """, [.text(serial)]).compactMap { row in
            guard case .text(let id) = row[0], let id = UUID(uuidString: id),
                  case .text(let subject) = row[1],
                  let subject = Correction.Subject(rawValue: subject),
                  case .real(let start) = row[2], case .real(let end) = row[3],
                  case .int(let removed) = row[5] else { return nil }
            var kind: ActivityKind?
            if case .text(let name) = row[4] { kind = ActivityKind(rawValue: name) }
            return Correction(
                id: id, subject: subject, start: Date(timeIntervalSince1970: start),
                end: Date(timeIntervalSince1970: end), kind: kind, removed: removed != 0)
        }
    }

    /// Saves a correction. Earlier entries it covers are dropped, and `replacing`, the
    /// session as it was shown, is remembered as gone, so that the detected session
    /// stays hidden however often the new one is moved afterwards.
    public func correct(
        _ c: Correction, serial: String, replacing: DateInterval? = nil
    ) throws {
        try transaction {
            let existing = try corrections(serial: serial).filter { $0.subject == c.subject }
            // A session entered by hand has nothing detected beneath it to keep hidden.
            let handMade = replacing.map { old in
                existing.contains { !$0.removed && $0.start == old.start && $0.end == old.end }
            } ?? false
            let covered = [DateInterval(start: c.start, end: c.end)] + [replacing].compactMap { $0 }
            for old in existing where !old.removed
                && covered.contains(where: { old.overlaps($0.start, $0.end) }) {
                try deleteCorrection(old.id)
            }
            if let old = replacing, !handMade,
               !(c.removed && c.start == old.start && c.end == old.end),
               !existing.contains(where: { $0.removed && $0.start == old.start && $0.end == old.end }) {
                try insert(Correction(subject: c.subject, start: old.start, end: old.end,
                                      removed: true), serial: serial)
            }
            if !(c.removed && handMade) { try insert(c, serial: serial) }
        }
    }

    /// Drops corrections for good, remembering them so no import brings them back.
    public func deleteCorrection(_ id: UUID) throws {
        try run("DELETE FROM corrections WHERE id = ?", [.text(id.uuidString)])
        try noteDeleted(id)
    }

    func noteDeleted(_ id: UUID) throws {
        try run("INSERT OR IGNORE INTO deleted VALUES (?)", [.text(id.uuidString)])
    }

    /// Corrections that show on `day`: a night belongs to the day it ends, an
    /// activity to the day it starts.
    public func corrections(
        serial: String, subject: Correction.Subject, belongingTo day: DateInterval
    ) throws -> [Correction] {
        try corrections(serial: serial).filter {
            guard $0.subject == subject else { return false }
            return subject == .sleep
                ? $0.end > day.start && $0.end <= day.end
                : $0.start >= day.start && $0.start < day.end
        }
    }

    /// Goes back to what was detected for `day`.
    public func undoCorrections(
        serial: String, subject: Correction.Subject, belongingTo day: DateInterval
    ) throws {
        try transaction {
            for c in try corrections(serial: serial, subject: subject, belongingTo: day) {
                try deleteCorrection(c.id)
            }
        }
    }

    func insert(_ c: Correction, serial: String) throws {
        try run("INSERT OR REPLACE INTO corrections VALUES (?,?,?,?,?,?,?)", [
            .text(c.id.uuidString), .text(serial), .text(c.subject.rawValue),
            .real(c.start.timeIntervalSince1970), .real(c.end.timeIntervalSince1970),
            c.kind.map { .text($0.rawValue) } ?? .null, .int(c.removed ? 1 : 0),
        ])
    }
}
