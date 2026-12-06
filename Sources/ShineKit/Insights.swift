import Foundation

// Small readings of a day, following rules recovered from the official app.
// Raw points unless said otherwise; the app showed raw / 2.5.

public enum Intensity: String, Sendable {
    case light = "Light", moderate = "Moderate", intense = "Intense"

    /// How hard an untagged session was, relative to a goal in raw points.
    public init(points: Int, goal: Int) {
        if goal <= 2500 {
            self = points < 250 ? .light : points < 750 ? .moderate : .intense
        } else {
            let percent = 100 * Double(points) / Double(goal)
            self = percent <= 10 ? .light : percent < 30 ? .moderate : .intense
        }
    }
}

/// What it would take to reach the goal from here.
public enum Remaining: Equatable, Sendable {
    /// Minutes of each, any one of which would do.
    case points(walk: Int, run: Int, swim: Int)
    /// Steps short, and roughly how long walking them takes.
    case steps(Int, walkMinutes: Int)

    /// Nil once the goal is reached.
    public init?(goal: DailyGoal, steps: Int, points: Int) {
        switch goal.unit {
        case .points:
            // The official app's rates are in shown points per minute.
            let short = goal.value * 2 / 5 - points * 2 / 5
            guard short > 0 else { return nil }
            self = .points(walk: max(1, short / 10), run: max(1, short / 22),
                           swim: max(1, short / 30))
        case .steps:
            let short = goal.value - steps
            guard short > 0 else { return nil }
            // Our own estimate: an easy walk is about 100 steps a minute.
            self = .steps(short, walkMinutes: max(1, short / 100))
        }
    }
}

/// How the cell is doing, in the official app's bands.
public enum BatteryLevel: String, Sendable {
    case veryLow = "Very low", low = "Low", medium = "Medium", high = "High", full = "Full"

    public init(percent: Int) {
        switch percent {
        case ...25: self = .veryLow
        case ...39: self = .low
        case ...59: self = .medium
        case ...94: self = .high
        default: self = .full
        }
    }
}

public struct BatteryReading: Equatable, Sendable {
    public let at: Date
    public let percent: Int

    public init(at: Date, percent: Int) {
        self.at = at
        self.percent = percent
    }
}

public enum BatteryForecast {
    /// Days until empty, from the fall since the cell was fitted. Needs readings
    /// spread over at least a week with a real drop, since a coin cell reads
    /// unevenly; this is our own estimate, deliberately cautious about saying anything.
    public static func daysLeft(_ readings: [BatteryReading]) -> Int? {
        var cell: [BatteryReading] = []
        for r in readings.sorted(by: { $0.at < $1.at }) {
            // A big rise means a new battery.
            if let last = cell.last, r.percent >= last.percent + 10, r.percent >= 50 { cell = [] }
            cell.append(r)
        }
        guard let first = cell.first, let last = cell.last else { return nil }
        let days = last.at.timeIntervalSince(first.at) / 86400
        let fall = first.percent - last.percent
        guard days >= 7, fall >= 3 else { return nil }
        return Int(Double(last.percent) * days / Double(fall))
    }
}

public extension Profile {
    /// How many of a food the body burns in a day just by existing.
    func restingFood(age: Int, day: Int) -> (count: Int, name: String) {
        let foods: [(Double, String)] = [
            (0.0095, "bananas"), (0.003, "avocados"), (0.005, "mangoes"), (0.0135, "eggs"),
            (0.005, "doughnuts"), (0.0035, "slices of pizza"), (0.023, "rashers of bacon"),
        ]
        let (factor, name) = foods[abs(day) % foods.count]
        return (max(1, Int((restingEnergy(age: age) * factor).rounded())), name)
    }
}
