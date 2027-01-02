import CoreGraphics
import Foundation

/// Cubics in month coordinates. The label, the moving point and the lit edge use the same curve.
struct YearRecapRidge {
    let segments: [SIMD4<Float>]

    init(_ amounts: [Double]) {
        let peak = amounts.max() ?? 0
        let heights = [0.0] + amounts.map { peak > 0 ? $0 / peak : 0 } + [0.0]
        let changes = zip(heights.dropFirst(), heights).map(-)
        // The harmonic mean keeps the curve inside the data at the shoulders of a peak.
        let slopes = [0.0] + zip(changes, changes.dropFirst()).map { a, b in
            a * b > 0 ? 2 * a * b / (a + b) : 0
        } + [0.0]
        segments = changes.indices.map { i in
            let delta = changes[i], a = slopes[i], b = slopes[i + 1]
            return SIMD4(Float(heights[i]), Float(a), Float(3 * delta - 2 * a - b), Float(a + b - 2 * delta))
        }
    }

    func height(at month: Double) -> Double {
        let x = max(0, month + 1)
        let index = Int(x)
        guard segments.indices.contains(index) else { return 0 }
        let s = segments[index], t = Float(x - Double(index))
        return Double(((s.w * t + s.z) * t + s.y) * t + s.x)
    }
}

struct YearRecapLandscape {
    let left, step, ground, height: CGFloat

    init(screen: CGSize, peak: Int, overview: Double, landing: CGRect = .zero, gather: Double = 0) {
        let wide = screen.width * 0.86 / 11
        let center = screen.width * 0.5
        let focus = YearRecapMotion.mix(center, screen.width * 0.07 + CGFloat(peak) * wide, overview)
        let pitch = wide * pow(4.4, 1 - overview)
        step = YearRecapMotion.mix(pitch, landing.width / 11, gather)
        left = YearRecapMotion.mix(focus - pitch * CGFloat(peak), landing.minX, gather)
        ground = YearRecapMotion.mix(screen.height * YearRecapMotion.mix(0.99, 0.69, overview), landing.maxY, gather)
        height = YearRecapMotion.mix(screen.height * YearRecapMotion.mix(0.48, 0.29, overview), landing.height, gather)
    }

    func x(_ month: Double) -> CGFloat { left + step * month }

    func point(_ month: Double, on ridge: YearRecapRidge) -> CGPoint {
        CGPoint(x: x(month), y: ground - height * ridge.height(at: month))
    }
}
