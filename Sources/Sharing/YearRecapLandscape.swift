import CoreGraphics
import Foundation

/// The card's provider hues under low light. A warm and a cool exposure keep
/// a mixed month from turning gray when its colors are complementary.
struct YearRecapTint: Equatable {
    let sky, land, sun: SIMD3<Float>

    // The drop's surface becomes the light on the title ridge.
    static let cobalt = Self(sky: [0.32, 0.48, 1], land: [0.28, 0.39, 0.97], sun: [0.54, 0.72, 1])
    static let midnight = Self(sky: [0.50, 0.61, 0.73], land: [0.36, 0.46, 0.59], sun: [0.75, 0.85, 0.96])
    static let paper = Self(sky: [0.88, 0.85, 0.78], land: [0.66, 0.68, 0.72], sun: [1, 0.97, 0.88])

    static func light(_ provider: IslandProvider) -> SIMD3<Float> {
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
        let changes: [Double] = zip(heights.dropFirst(), heights).map { $0 - $1 }
        // The harmonic mean keeps the curve inside the data at the shoulders of a peak.
        let innerSlopes = zip(changes, changes.dropFirst()).map { a, b -> Double in
            guard a * b > 0 else { return 0 }
            return 2 * a * b / (a + b)
        }
        let slopes = [0.0] + innerSlopes + [0.0]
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
         readout: (frame: CGRect, ridge: YearRecapRidge)? = nil) {
        self.overview = overview
        let wide = screen.width * 0.86 / 12
        let center = screen.width * 0.5
        // A cumulative reading is at the end of the month, with its label centered below the interval.
        let focus = YearRecapMotion.mix(center, screen.width * 0.07 + CGFloat(peak + 1) * wide, overview)
        let pitch = wide * pow(4.4, 1 - overview)
        let monthWidth = landing.width / 12
        step = YearRecapMotion.mix(pitch, monthWidth, gather)
        left = YearRecapMotion.mix(focus - pitch * CGFloat(peak), landing.minX + monthWidth, gather)
        let baseline = screen.height * 0.635
        var rise = screen.height * 0.30
        if let readout {
            // The cumulative curve never descends. Its height at the right edge
            // of the label bounds the glow below the entire token count.
            let readoutMonth = Double(readout.frame.width / max(1, wide)) - 1
            let fraction = CGFloat(readout.ridge.height(at: readoutMonth))
            let clearance = baseline - readout.frame.maxY - screen.height * 0.15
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

    /// A week can extend past the first or last active month. Taper any
    /// overhang to zero within that month without changing the counter's pace.
    func light(_ film: YearRecapFilmPose, on ridge: YearRecapRidge, timeline: YearRecapTimeline,
               activeSpan: ClosedRange<Double>?) -> CGPoint {
        if overview < 0.5 { return point(Double(timeline.cover), on: ridge) }
        guard let activeSpan, let first = timeline.readings.first, let last = timeline.readings.last else {
            return point(film.month, on: ridge)
        }
        let lead = max(0, Double(first.month) - 12 * activeSpan.lowerBound)
        let tail = max(0, 12 * activeSpan.upperBound - Double(last.month + 1))
        let start = max(0, Double(first.month) - film.month)
        let end = max(0, film.month - Double(last.month - 1))
        return point(film.month - lead * start * start + tail * end * end, on: ridge)
    }
}

/// The guide and the glow live in screen space. Project the same point into
/// the grid so even a week spanning two months lights as one column.
struct YearRecapSweep {
    static let liftDuration = 0.20
    private let x: CGFloat
    private let trail: CGFloat?
    private let summary: Double

    init(light: CGPoint, frame: CGRect, grid: CGSize, summary: Double, trail: CGFloat? = nil) {
        x = (light.x - frame.minX) * grid.width / frame.width
        self.trail = trail.map { ($0 - frame.minX) * grid.width / frame.width }
        self.summary = summary
    }

    func brightness(_ tile: CGRect) -> Double {
        // The calendar and the curve have different insets on the folded card.
        max(summary, YearRecapMotion.ease(x, tile.minX, tile.maxX))
    }

    /// Stagger the lift down the seven rows without delaying the color under the guide.
    func liftedFrame(_ tile: CGRect, row: Int) -> CGRect? {
        guard let trail, summary == 0, x > tile.minX, x < tile.maxX || trail < tile.midX else { return nil }
        let delay = Double(row) * 0.04
        let entry = (x - tile.minX) / tile.width
        let grow = YearRecapMotion.ease(entry, delay, 0.76 + delay)
        let phase = (x - tile.midX) / max(tile.width * 0.5, x - trail)
        let lift = grow * YearRecapMotion.ease(phase, -0.15, 0.08 + delay)
            * (1 - YearRecapMotion.ease(phase, 0.08 + delay, 0.76 + delay))
        let inset = tile.height * (1 - grow)
        return tile.insetBy(dx: 0.15 * inset, dy: 0.29 * inset)
            .offsetBy(dx: 0, dy: 0.24 * inset - 0.12 * tile.height * lift)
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
