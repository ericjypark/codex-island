import Foundation

/// What is still missing from the year card while the recap plays. The recap draws the title, the
/// total and both charts over it, and the rest follows one thing at a time.
struct WeeklyCardReveal: Equatable {
    static let done = Self(progress: 1, whole: true)
    let progress: Double
    /// Whether the card draws the title, the total and the charts itself.
    let whole: Bool

    // Not fully hidden, for the same reason as in `materialized`.
    var figures: Double { whole ? 1 : 0.002 }
    var seal: Double { phase(0, 0.24) }
    var detail: Double { phase(0.22, 0.50) }
    var providers: Double { phase(0.46, 0.76) }
    var footer: Double { phase(0.72, 1) }

    // Lands a little too large and springs back.
    var stamp: Double {
        let position = seal - 1
        return 0.6 + 0.4 * (1 + 2.7 * position * position * position + 1.7 * position * position)
    }

    private func phase(_ start: Double, _ end: Double) -> Double {
        let position = min(max((progress - start) / (end - start), 0), 1)
        return position * position * (3 - 2 * position)
    }
}
