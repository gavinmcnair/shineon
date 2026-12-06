import Foundation

/// A weighing the user entered.
public struct WeighIn: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var at: Date
    public var kg: Double

    public init(id: UUID = UUID(), at: Date, kg: Double) {
        self.id = id
        self.at = at
        self.kg = kg
    }
}

/// Something the user ate.
public struct Meal: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var at: Date
    public var name: String

    public init(id: UUID = UUID(), at: Date, name: String) {
        self.id = id
        self.at = at
        self.name = name
    }
}

public extension ShineDatabase {
    // MARK: - Weight

    func weighIns(
        in interval: DateInterval = DateInterval(start: .distantPast, end: .distantFuture)
    ) throws -> [WeighIn] {
        try journal("weight", in: interval).compactMap { id, at, value in
            Double(value).map { WeighIn(id: id, at: at, kg: $0) }
        }
    }

    func save(_ entry: WeighIn) throws {
        try saveJournal("weight", entry.id, entry.at, String(entry.kg))
    }

    func deleteWeighIn(_ id: UUID) throws { try deleteJournal(id) }

    /// The weight that applied by `date`: the last one logged before it, else the one
    /// in the profile.
    func weight(asOf date: Date) throws -> Double? {
        try weighIns().last { $0.at < date }?.kg ?? profile()?.weightKg
    }

    /// Saves measurements entered by hand. A changed weight is logged as a weighing
    /// once there is a log, which would otherwise outrank it.
    func update(_ new: Profile, at date: Date = Date()) throws {
        guard let current = try weighIns().last else {
            try save(new)
            return
        }
        if abs(new.weightKg - current.kg) > 0.05 { try save(WeighIn(at: date, kg: new.weightKg)) }
        // The profile's own weight keeps standing for the days before the log.
        var saved = new
        saved.weightKg = try profile()?.weightKg ?? new.weightKg
        try save(saved)
    }

    func weightGoalKg() throws -> Double? { try preference("weightGoal").flatMap(Double.init) }

    func setWeightGoalKg(_ kg: Double?) throws {
        if let kg {
            try setPreference("weightGoal", String(kg))
        } else {
            try removePreference("weightGoal")
        }
    }

    // MARK: - Food

    func meals(
        in interval: DateInterval = DateInterval(start: .distantPast, end: .distantFuture)
    ) throws -> [Meal] {
        try journal("meal", in: interval).map { Meal(id: $0.0, at: $0.1, name: $0.2) }
    }

    func save(_ meal: Meal) throws { try saveJournal("meal", meal.id, meal.at, meal.name) }

    func deleteMeal(_ id: UUID) throws { try deleteJournal(id) }
}
