import Foundation

struct WeeklyCardReveal {
    static let done = Self(progress: 1)
    let progress: Double

    var header: Double { phase(0, 0.065) }
    var charts: Double { phase(0.055, 0.12) }
    // Both charts and the headline number share this, so the year plays out in step. Months pass
    // at an even pace, then December slows down and the total stands alone before the rest appears.
    var sweep: Double {
        let (start, end, rise, settle) = (0.12, 0.715, 0.08, 0.24)
        let position = min(max((progress - start) / (end - start), 0), 1)
        let pace = 1 / (1 - (rise + settle) / 2)
        if position < rise { return pace * position * position / (2 * rise) }
        if position < 1 - settle { return pace * (position - rise / 2) }
        return 1 - pace * (1 - position) * (1 - position) / (2 * settle)
    }
    var seal: Double { phase(0.77, 0.815) }
    var detail: Double { phase(0.82, 0.875) }
    var providers: Double { phase(0.875, 0.935) }
    var footer: Double { phase(0.935, 1) }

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
