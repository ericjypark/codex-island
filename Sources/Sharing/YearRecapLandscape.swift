import CoreGraphics
import Foundation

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

    init(screen: CGSize, peak: Int, overview: Double, landing: CGRect = .zero, gather: Double = 0) {
        self.overview = overview
        let wide = screen.width * 0.86 / 11
        let center = screen.width * 0.5
        let focus = YearRecapMotion.mix(center, screen.width * 0.07 + CGFloat(peak) * wide, overview)
        let pitch = wide * pow(4.4, 1 - overview)
        step = YearRecapMotion.mix(pitch, landing.width / 11, gather)
        left = YearRecapMotion.mix(focus - pitch * CGFloat(peak), landing.minX, gather)
        ground = YearRecapMotion.mix(screen.height * YearRecapMotion.mix(0.99, 0.74, overview), landing.maxY, gather)
        height = YearRecapMotion.mix(screen.height * YearRecapMotion.mix(0.48, 0.38, overview), landing.height, gather)
    }

    func x(_ month: Double) -> CGFloat { left + step * month }

    func point(_ month: Double, on ridge: YearRecapRidge) -> CGPoint {
        CGPoint(x: x(month), y: ground - height * ridge.height(at: month, overview: overview))
    }
}
