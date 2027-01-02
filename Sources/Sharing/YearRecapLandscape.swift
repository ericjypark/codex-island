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
        sample(at: month, overview: overview).height
    }

    func sample(at month: Double, overview: Double = 1) -> (height: Double, slope: Double) {
        let count = min(cover.count, climb.count)
        let x = min(max(0, month + 1), Double(count))
        let index = min(Int(x), count - 1)
        let s = segment(index, at: overview), t = Float(x - Double(index))
        return (Double(((s.w * t + s.z) * t + s.y) * t + s.x), Double((3 * s.w * t + 2 * s.z) * t + s.y))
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
        // January marks the end of the first month. The card starts one step earlier, at zero.
        let monthWidth = landing.width / 12
        step = YearRecapMotion.mix(pitch, monthWidth, gather)
        left = YearRecapMotion.mix(focus - pitch * CGFloat(peak), landing.minX + monthWidth, gather)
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

    var bounds: CGRect { CGRect(x: x(-1), y: ground - height, width: step * 12, height: height) }

    func point(_ month: Double, on ridge: YearRecapRidge) -> CGPoint {
        CGPoint(x: x(month), y: ground - height * ridge.height(at: month, overview: overview))
    }
}

/// The card draws each band through the same sample dates. Start their upper
/// edges on the monthly horizon, then separate them without crossing.
struct WeeklyFlowPlot {
    struct Vertex {
        let point: CGPoint
        let tangent: CGVector

        func control(toward other: Self) -> CGPoint {
            let dx = other.point.x - point.x
            let y = point.y + tangent.dy * dx
            let low = min(point.y, other.point.y), high = max(point.y, other.point.y)
            return CGPoint(x: point.x + tangent.dx * dx, y: min(high, max(low, y)))
        }
    }

    let bounds: CGRect
    var ridge: YearRecapRidge?
    var detail = 1.0

    static func bounds(in slot: CGRect, scale: CGFloat = 1, sharesAxis: Bool = true) -> CGRect {
        let inset = (sharesAxis ? 4 : 12) * scale
        let baseline = max(16 * scale, slot.height - (sharesAxis ? 1 : 24) * scale)
        return CGRect(x: slot.minX + inset, y: slot.minY + 12 * scale,
                      width: max(scale, slot.width - inset * 2), height: baseline - 12 * scale)
    }

    func vertex(at progress: Double, value: Double) -> Vertex {
        let x = bounds.minX + bounds.width * progress
        let y = bounds.maxY - bounds.height * value
        guard let ridge, detail < 1, bounds.width > 0 else {
            return Vertex(point: CGPoint(x: x, y: y), tangent: CGVector(dx: 0.5, dy: 0))
        }
        let sample = ridge.sample(at: progress * 12 - 1)
        let start = bounds.maxY - bounds.height * sample.height
        // The landscape uses linear x(t). The card's Bézier handles meet halfway.
        let slope = -sample.slope * 12 * bounds.height / bounds.width
        return Vertex(point: CGPoint(x: x, y: YearRecapMotion.mix(start, y, detail)),
                      tangent: CGVector(dx: YearRecapMotion.mix(1 / 3, 0.5, detail), dy: slope / 3 * (1 - detail)))
    }
}
