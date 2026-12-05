import Foundation

// Formulas recovered from the official Misfit app 2.20.1 by static analysis.
// "Points" here are always the tracker's raw points (shown to people as raw / 2.5).

public enum Sex: String, CaseIterable, Identifiable, Sendable {
    case female = "Female", male = "Male"
    public var id: Self { self }
}

/// Body measurements, used only for calories and distance and kept only locally.
public struct Profile: Equatable, Sendable {
    public var sex: Sex
    public var birthYear: Int
    public var heightCm: Double
    public var weightKg: Double

    public init(sex: Sex, birthYear: Int, heightCm: Double, weightKg: Double) {
        self.sex = sex
        self.birthYear = birthYear
        self.heightCm = heightCm
        self.weightKg = weightKg
    }

    /// Mifflin-St Jeor resting energy, kcal per day.
    public func restingEnergy(age: Int) -> Double {
        10 * weightKg + 625 * heightCm / 100 - 5 * Double(age) + (sex == .female ? -161 : 5)
    }

    /// Total kcal for one local day. `hours` is the elapsed part of the day (24 once
    /// it is over).
    public func calories(rawPoints: Int, hours: Double, age: Int) -> Double {
        let resting = restingEnergy(age: age)
        let total = 0.145 * Double(rawPoints) * (weightKg / 60) + 1.26 * hours * resting / 24
        return min(total, 0.5 * total + 0.925 * resting)
    }

    /// Kilometres covered, from the steps in each minute: the stride lengthens with
    /// cadence.
    public func distanceKm(stepsPerMinute: [Int]) -> Double {
        let heightInches = heightCm / 2.54
        let weighted = stepsPerMinute.reduce(0.0) { sum, steps in
            let s = Double(steps)
            let k: Double
            switch steps {
            case ...80: k = 0.33
            case 81...140: k = 0.33 + 0.002 * (s - 80)
            case 141...186: k = 0.45 + 0.0085 * (s - 140)
            case 187...255: k = 0.841 + 0.001 * (s - 186)
            default: k = 0.91
            }
            return sum + s * k
        }
        return heightInches * weighted / 63360 * 1.609344
    }
}
