import CoreGraphics
import Foundation
import Metal

@main
struct YearRecapLandscapeTests {
    static var assertions = 0

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() {
        let years: [[Double]] = [
            [0, 1, 0, 0, 1, 2, 5, 3, 2, 1, 9, 35],
            [99, 12, 8, 3, 0, 0, 1, 2, 0, 0, 0, 0],
            [0, 0, 0, 0, 0, 19, 0, 0, 0, 0, 0, 0],
            Array(repeating: 5, count: 12),
            Array(repeating: 0, count: 12)
        ]
        for amounts in years {
            let cumulative = amounts.indices.map { amounts[...$0].reduce(0, +) }
            let ridge = YearRecapRidge(monthly: amounts, cumulative: cumulative)
            let high = amounts.max() ?? 0
            let total = amounts.reduce(0, +)
            for (i, amount) in amounts.enumerated() {
                let cover = high > 0 ? amount / high : 0
                let height = total > 0 ? cumulative[i] / total : 0
                expect(abs(ridge.height(at: Double(i), overview: 0) - cover) < 0.00001, "the title rises above the monthly peak")
                expect(abs(ridge.height(at: Double(i), overview: 0.5) - (cover + height) / 2) < 0.00001,
                       "the two silhouettes meet during the pullback")
                expect(abs(ridge.height(at: Double(i)) - height) < 0.00001, "the light passes through each actual running total")
            }
            expect(ridge.height(at: 11) == ridge.height(at: 13), "the right edge stays at the final height")
            for i in -1...11 {
                let a = ridge.height(at: Double(i)), b = ridge.height(at: Double(i + 1))
                var previous = a
                for sample in 1...100 {
                    let value = ridge.height(at: Double(i) + Double(sample) / 100)
                    expect(value.isFinite && value >= min(a, b) - 0.00001 && value <= max(a, b) + 0.00001,
                           "the line cannot invent a new peak between readings")
                    expect(value >= previous - 0.00001, "the cumulative line never dips, even after a peak")
                    previous = value
                }
            }
            for screen in [CGSize(width: 1512, height: 982), CGSize(width: 1280, height: 720), CGSize(width: 3440, height: 1440),
                           CGSize(width: 1080, height: 1920)] {
                check(screen, ridge, peak: amounts.firstIndex(of: high) ?? 0)
            }
        }
        checkShader()
        print("Year recap landscape tests passed (\(assertions) assertions).")
    }

    static func check(_ screen: CGSize, _ ridge: YearRecapRidge, peak: Int) {
        let labels = YearRecapFilmLayout(screen: screen)
        for progress in stride(from: 0.0, through: 1.0, by: 0.01) {
            let plot = YearRecapLandscape(screen: screen, peak: peak, overview: progress)
            let point = plot.point(Double(peak), on: ridge)
            expect(point.x > 0 && point.x < screen.width && point.y >= labels.number.maxY, "the cover never pans past the peak")
        }
        let plot = YearRecapLandscape(screen: screen, peak: peak, overview: 1)
        for i in 0..<12 {
            let point = plot.point(Double(i), on: ridge)
            expect(point.y > labels.number.maxY && point.y < labels.axis, "values stay between the type and month labels")
            expect(point.x >= plot.step / 2 && point.x <= screen.width - plot.step / 2, "each month fits on screen")
        }
        let slot = CGRect(x: 540, y: 330, width: 460, height: 120)
        let end = YearRecapLandscape(screen: screen, peak: peak, overview: 1, landing: slot, gather: 1)
        expect(end.x(0) == slot.minX && end.x(11) == slot.maxX && end.ground == slot.maxY && end.height == slot.height,
               "the landscape folds into the card's chart bounds")
    }

    static func checkShader() {
        guard MTLCreateSystemDefaultDevice() != nil else { print("No Metal device for the rendering test."); return }
        let ridge = YearRecapRidge(monthly: [1] + Array(repeating: 0, count: 11), cumulative: Array(repeating: 1, count: 12))
        let (width, height) = (600, 240)
        guard let renderer = YearRecapLandscapeRenderer(ridge: ridge),
              let canvas = renderer.canvas(SIMD2(width, height)) else { expect(false, "the shader compiles"); return }
        func draw(x: Float) -> [UInt8] {
            let scene = YearRecapLandscapeRenderer.Scene(screen: [600, 240, 1, 3], plot: [25, 50, 180, 70],
                surface: [300, 120, 280, 120], edge: [12, 1], light: [x, 110, 1, 0])
            renderer.draw(scene, on: canvas.texture)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            canvas.texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            return bytes
        }
        let early = draw(x: 125), late = draw(x: 475)
        let left = (width * 105 + 125) * 4, right = (width * 105 + 475) * 4
        expect(early[3] == 0 && early[left + 3] == 255 && late[right + 3] == 255, "the drawing stays inside the surface")
        expect(Int(early[left + 2]) > Int(late[left + 2]) + 80 && Int(late[right + 2]) > Int(early[right + 2]) + 80,
               "the light tracks the current month")
    }
}
