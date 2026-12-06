import Foundation

/// How height and weight are entered. Stored values are always metric.
public enum BodyUnits: String, CaseIterable, Identifiable, Sendable {
    case metric = "Metric", imperial = "Imperial"
    public var id: Self { self }
}

public enum DistanceUnit: String, CaseIterable, Identifiable, Sendable {
    case kilometres = "Kilometres", miles = "Miles"
    public var id: Self { self }

    public func format(km: Double) -> String {
        switch self {
        case .kilometres: return String(format: "%.2f km", km)
        case .miles: return String(format: "%.2f mi", km / Convert.kmPerMile)
        }
    }
}

public enum Convert {
    public static let cmPerInch = 2.54
    public static let kgPerPound = 0.45359237
    public static let kmPerMile = 1.609344

    /// Whole feet and the remaining inches to one decimal place.
    public static func feetAndInches(cm: Double) -> (feet: Int, inches: Double) {
        let tenths = Int((cm / cmPerInch * 10).rounded())
        return (tenths / 120, Double(tenths % 120) / 10)
    }

    public static func cm(feet: Int, inches: Double) -> Double {
        (Double(feet) * 12 + inches) * cmPerInch
    }

    public static func pounds(kg: Double) -> Double { kg / kgPerPound }
    public static func kg(pounds: Double) -> Double { pounds * kgPerPound }
}
