import Foundation

/// A span of history to look at, and how finely to divide it.
public enum Period: String, CaseIterable, Identifiable, Sendable {
    case day = "Day", week = "Week", month = "Month", year = "Year", forever = "Forever"

    public var id: Self { self }

    private var span: Calendar.Component? {
        switch self {
        case .forever: return nil
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    /// Size of one bar: hours in a day, days in a week or month, otherwise months.
    public var bucket: Calendar.Component {
        switch self {
        case .day: return .hour
        case .week, .month: return .day
        case .year, .forever: return .month
        }
    }

    /// The calendar period containing `date`, in local time. `forever` is unbounded.
    public func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        guard let span else { return DateInterval(start: .distantPast, end: .distantFuture) }
        return calendar.dateInterval(of: span, for: date)
            ?? DateInterval(start: date, duration: 86400)
    }
}

public struct StepsBucket: Equatable, Identifiable, Sendable {
    public let start: Date
    public let steps: Int
    public var id: Date { start }
}
