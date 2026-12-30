import SwiftUI
import StandUpCore

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch clean.count {
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 255, 255, 255)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}

enum Theme {
    static let bgDeep = Color(hex: "#111126")
    static let bgCard = Color(hex: "#1B1B38")
    static let cyan = Color(hex: "#06B6D4")
    static let electricBlue = Color(hex: "#3B82F6")
    static let purple = Color(hex: "#8B5CF6")
    static let pink = Color(hex: "#EC4899")
    static let yellow = Color(hex: "#FBBF24")
    static let green = Color(hex: "#10B981")
    static let red = Color(hex: "#FF1E2D")

    static let heroGradient = LinearGradient(
        colors: [cyan, electricBlue, purple, pink],
        startPoint: .leading, endPoint: .trailing
    )
    static let fireGradient = LinearGradient(
        colors: [yellow, Color(hex: "#FB923C"), pink, purple],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let s3Gradient = LinearGradient(
        colors: [Color(hex: "#22D3EE"), Color(hex: "#818CF8"), Color(hex: "#F472B6"), Color(hex: "#FBBF24"), Color(hex: "#34D399")],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let greenGradient = LinearGradient(
        colors: [Color(hex: "#34D399"), Color(hex: "#10B981"), cyan],
        startPoint: .leading, endPoint: .trailing
    )

    static func gradeGradient(_ grade: StandGrade) -> LinearGradient {
        switch grade {
        case .s3: return s3Gradient
        case .s2: return LinearGradient(colors: [purple, pink, yellow], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .s1: return LinearGradient(colors: [yellow, Color(hex: "#F97316"), pink], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .a: return LinearGradient(colors: [green, cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .b: return LinearGradient(colors: [cyan, electricBlue], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .c: return LinearGradient(colors: [Color.gray, Color(hex: "#9CA3AF")], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
