import Foundation

/// Weeks of days, each shaded by how far it got towards its goal.
public struct HeatCalendar {
    public struct Cell: Identifiable, Equatable, Sendable {
        public let day: Date
        public let steps: Int
        /// 0 nothing recorded, 1 under half the goal, 2 under the goal, 3 met, 4 half
        /// as much again. Without a goal, steps against the best day shown.
        public let level: Int
        public let isFuture: Bool
        public var id: Date { day }
    }

    /// Oldest week first, each running Monday to Sunday or as the calendar has it.
    public let weeks: [[Cell]]

    public init(
        _ days: [DayProgress], ending end: Date, count: Int, today: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard count > 0, let last = calendar.dateInterval(of: .weekOfYear, for: end)?.start,
              let first = calendar.date(byAdding: .weekOfYear, value: 1 - count, to: last)
        else { weeks = []; return }
        let found = Dictionary(days.map { (calendar.startOfDay(for: $0.day), $0) },
                               uniquingKeysWith: { a, _ in a })
        let limit = min(today, end)
        let best = days.filter { $0.day >= first && $0.day <= limit }.map(\.steps).max() ?? 0
        weeks = (0..<count).map { week in
            (0..<7).compactMap { weekday in
                guard let day = calendar.date(byAdding: .day, value: week * 7 + weekday, to: first)
                else { return nil }
                let data = found[calendar.startOfDay(for: day)]
                return Cell(day: day, steps: data?.steps ?? 0,
                            level: Self.level(data, best: best),
                            isFuture: day > limit)
            }
        }
    }

    static func level(_ data: DayProgress?, best: Int) -> Int {
        guard let data, data.steps > 0 || data.points > 0 else { return 0 }
        guard let progress = data.progress else {
            return best > 0 ? min(4, 1 + data.steps * 4 / (best + 1)) : 1
        }
        switch progress {
        case ..<0.5: return 1
        case ..<1: return 2
        case ..<1.5: return 3
        default: return 4
        }
    }
}
