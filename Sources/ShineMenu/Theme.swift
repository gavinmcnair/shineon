import SwiftUI

enum Theme {
    static let coral = Color(red: 1.00, green: 0.45, blue: 0.40)
    static let amber = Color(red: 1.00, green: 0.70, blue: 0.25)
    static let violet = Color(red: 0.52, green: 0.38, blue: 0.95)
    static let teal = Color(red: 0.15, green: 0.72, blue: 0.68)

    static let unworn = Color.gray.opacity(0.28)
    static let accent = LinearGradient(
        colors: [coral, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let bars = LinearGradient(
        colors: [violet, coral, amber], startPoint: .bottom, endPoint: .top)
}

extension View {
    func card(tint: Color = .primary) -> some View {
        padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// A label and its value on one line.
struct InfoRow: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.callout)
    }
}

enum Points {
    /// The official app showed the tracker's raw points divided by 2.5, so the
    /// default goal of 2500 read as 1000.
    static func shown(_ raw: Int) -> Int { raw * 2 / 5 }
}
