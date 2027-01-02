import CoreGraphics
import Foundation

/// The card's provider hues under low light. A warm and a cool exposure keep
/// a mixed month from turning gray when its colors are complementary.
struct YearRecapTint: Equatable {
    let sky, land, sun: SIMD3<Float>

    private static func light(_ provider: IslandProvider) -> SIMD3<Float> {
        switch provider {
        case .claude: return [1.00, 0.57, 0.37]
        case .grok: return [0.74, 0.95, 0.52]
        case .codex: return [0.69, 0.81, 0.98]
        case .muse: return [0.08, 0.61, 1.00]
        case .antigravity: return [0.66, 0.39, 1.00]
        }
    }

    private static func month(_ tokens: [IslandProvider: Int]) -> Self? {
        let total = tokens.values.reduce(0, +)
        guard total > 0 else { return nil }
        // Split the month's tokens between the sky and the terrain in hue order.
        // At 50/50 both colors survive intact. A single agent fills both halves.
        var sky = SIMD3<Float>.zero, land = sky
        var space: Float = 1
        var sun = SIMD3<Float>.zero, peak = 0
        for provider: IslandProvider in [.claude, .grok, .codex, .muse, .antigravity] {
            guard let count = tokens[provider], count > 0 else { continue }
            if count > peak {
                sun = light(provider)
                peak = count
            }
            let share = 2 * Float(count) / Float(total)
            let upper = min(space, share)
            sky += light(provider) * upper
            land += light(provider) * (share - upper)
            space -= upper
        }
        return Self(sky: sky, land: land, sun: sun)
    }

    static func year(_ tokens: [[IslandProvider: Int]]) -> [Self] {
        let active = tokens.enumerated().compactMap { index, counts in
            month(counts).map { (index: index, tint: $0) }
        }
        guard let first = active.first else {
            let neutral = SIMD3<Float>(repeating: 0.85)
            return Array(repeating: Self(sky: neutral, land: neutral, sun: neutral), count: tokens.count)
        }
        // Bridge quiet stretches using only agents that appeared in this year.
        return tokens.indices.map { i in
            guard let left = active.last(where: { $0.index <= i }) else { return first.tint }
            guard left.index < i, let right = active.first(where: { $0.index > i }) else { return left.tint }
            let t = Float(i - left.index) / Float(right.index - left.index)
            return Self(sky: left.tint.sky + (right.tint.sky - left.tint.sky) * t,
                        land: left.tint.land + (right.tint.land - left.tint.land) * t,
                        sun: left.tint.sun + (right.tint.sun - left.tint.sun) * t)
        }
    }
}

/// Cubics in month coordinates. The label, the moving point and the lit edge use the same curve.
struct YearRecapRidge {
    private let cover, climb: [SIMD4<Float>]

    init(monthly: [Double], cumulative: [Double]) {
        cover = Self.curve(monthly, end: 0)
        climb = Self.curve(cumulative, end: cumulative.last ?? 0)
    }

    private static func curve(_ amounts: [Double], end: Double) -> [SIMD4<Float>] {
        let peak = amounts.max() ?? 0
        let heights = [0.0] + (amounts + [end]).map { peak > 0 ? $0 / peak : 0 }
        let changes = zip(heights.dropFirst(), heights).map(-)
        // The harmonic mean keeps the curve inside the data at the shoulders of a peak.
        let slopes = [0.0] + zip(changes, changes.dropFirst()).map { a, b in
            a * b > 0 ? 2 * a * b / (a + b) : 0
        } + [0.0]
        return changes.indices.map { i in
            let delta = changes[i], a = slopes[i], b = slopes[i + 1]
            return SIMD4(Float(heights[i]), Float(a), Float(3 * delta - 2 * a - b), Float(a + b - 2 * delta))
        }
    }

    private func segment(_ index: Int, at overview: Double) -> SIMD4<Float> {
        cover[index] * Float(1 - overview) + climb[index] * Float(overview)
    }

    /// Open on the busiest month's silhouette and finish the pullback on the cumulative curve.
    func segments(at overview: Double) -> [SIMD4<Float>] {
        if overview == 0 { return cover }
        if overview == 1 { return climb }
        return (0..<min(cover.count, climb.count)).map { segment($0, at: overview) }
    }

    func height(at month: Double, overview: Double = 1) -> Double {
        let count = min(cover.count, climb.count)
        let x = min(max(0, month + 1), Double(count))
        let index = min(Int(x), count - 1)
        let s = segment(index, at: overview), t = Float(x - Double(index))
        return Double(((s.w * t + s.z) * t + s.y) * t + s.x)
    }
}

struct YearRecapLandscape {
    let left, step, ground, height: CGFloat
    let overview: Double

    init(screen: CGSize, peak: Int, overview: Double, landing: CGRect = .zero, gather: Double = 0,
         tokenDetail: (frame: CGRect, ridge: YearRecapRidge)? = nil) {
        self.overview = overview
        let wide = screen.width * 0.86 / 11
        let center = screen.width * 0.5
        let focus = YearRecapMotion.mix(center, screen.width * 0.07 + CGFloat(peak) * wide, overview)
        let pitch = wide * pow(4.4, 1 - overview)
        step = YearRecapMotion.mix(pitch, landing.width / 11, gather)
        left = YearRecapMotion.mix(focus - pitch * CGFloat(peak), landing.minX, gather)
        let baseline = screen.height * 0.74
        var rise = screen.height * 0.38
        if let tokenDetail {
            // The cumulative curve never descends. Its height at the right edge
            // of the label bounds the glow below the entire token count.
            let fraction = tokenDetail.ridge.height(at: tokenDetail.frame.width / max(1, wide))
            let clearance = baseline - tokenDetail.frame.maxY - screen.height * 0.15
            if fraction > 0 { rise = min(rise, max(0, clearance) / fraction) }
        }
        ground = YearRecapMotion.mix(YearRecapMotion.mix(screen.height * 0.99, baseline, overview), landing.maxY, gather)
        height = YearRecapMotion.mix(YearRecapMotion.mix(screen.height * 0.48, rise, overview), landing.height, gather)
    }

    func x(_ month: Double) -> CGFloat { left + step * month }

    func point(_ month: Double, on ridge: YearRecapRidge) -> CGPoint {
        CGPoint(x: x(month), y: ground - height * ridge.height(at: month, overview: overview))
    }
}
