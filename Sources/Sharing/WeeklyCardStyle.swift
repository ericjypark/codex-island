import SwiftUI

enum WeeklyCardFormat: String, CaseIterable, Identifiable {
    case feed, square, story
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feed: return "Feed · 4:5"
        case .square: return "Square · 1:1"
        case .story: return "Story · 9:16"
        }
    }
    var size: CGSize {
        switch self {
        case .feed: return CGSize(width: 540, height: 675)
        case .square: return CGSize(width: 540, height: 540)
        case .story: return CGSize(width: 540, height: 960)
        }
    }
    var pixelLabel: String { "1080 × \(Int(size.height * 2)) PNG" }
}

extension WeeklyCardTier {
    var theme: WeeklyCardTheme {
        switch self {
        case .white: return .paper
        case .black: return .midnight
        case .blue: return .cobalt
        }
    }
}

enum WeeklyCardTheme {
    case midnight, paper, cobalt

    var background: Color {
        switch self {
        case .midnight: return Color(red: 0.035, green: 0.044, blue: 0.052)
        case .paper: return Color(red: 0.956, green: 0.946, blue: 0.918)
        case .cobalt: return Color(red: 0.085, green: 0.15, blue: 0.66)
        }
    }
    var foreground: Color {
        self == .paper ? Color(red: 0.10, green: 0.15, blue: 0.19) : Color(red: 0.97, green: 0.96, blue: 0.91)
    }
    var secondary: Color { foreground.opacity(self == .paper ? 0.72 : 0.70) }
    var rule: Color { foreground.opacity(0.18) }

    func color(for provider: IslandProvider) -> Color {
        switch (self, provider) {
        case (.cobalt, _): return Color(Self.cobaltRange(for: provider).full)
        case (.paper, .claude): return Color(red: 0.75, green: 0.30, blue: 0.20)
        case (.paper, .codex): return Color(white: 0.20)
        case (.paper, .antigravity): return Color(red: 0.47, green: 0.32, blue: 0.71)
        case (.paper, .muse): return Color(red: 0/255, green: 100/255, blue: 223/255)
        case (.paper, .grok): return Color(red: 0.19, green: 0.30, blue: 0.30)
        case (_, .claude): return Color(red: 0.96, green: 0.57, blue: 0.42)
        case (_, .codex): return IslandColor.codex
        case (_, .antigravity): return Color(red: 0.76, green: 0.66, blue: 0.98)
        case (_, .muse): return IslandColor.muse
        case (_, .grok): return Color(red: 0.87, green: 0.96, blue: 0.73)
        }
    }

    func shade(for provider: IslandProvider, strength: Double) -> Color {
        guard self == .cobalt else { return color(for: provider).opacity(strength) }
        let range = Self.cobaltRange(for: provider)
        return Color(range.quiet + (range.full - range.quiet) * max(0, (strength - 0.24) / 0.76))
    }

    func areaGradient(for provider: IslandProvider) -> Gradient {
        let color = color(for: provider)
        guard self == .cobalt else { return Gradient(colors: [color, color.opacity(0.70), color.opacity(0.12)]) }
        return Gradient(colors: [color, shade(for: provider, strength: 0.6), shade(for: provider, strength: 0).opacity(0.3)])
    }

    // Fading a warm color into blue turns it gray, so quiet shades shift hue toward the background instead.
    private static func cobaltRange(for provider: IslandProvider) -> (quiet: SIMD3<Double>, full: SIMD3<Double>) {
        switch provider {
        case .claude: return (SIMD3(0.38, 0.21, 0.60), SIMD3(0.99, 0.66, 0.50))
        case .codex: return (SIMD3(0.20, 0.30, 0.77), SIMD3(0.91, 0.93, 0.99))
        case .antigravity: return (SIMD3(0.36, 0.25, 0.82), SIMD3(0.86, 0.67, 0.98))
        case .grok: return (SIMD3(0.08, 0.36, 0.60), SIMD3(0.80, 0.95, 0.68))
        case .muse: return (SIMD3(0.06, 0.32, 0.78), SIMD3(0.38, 0.82, 0.98))
        }
    }
}

private extension Color {
    init(_ rgb: SIMD3<Double>) { self.init(red: rgb.x, green: rgb.y, blue: rgb.z) }
}
