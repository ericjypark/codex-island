import CoreGraphics
import Foundation
import Metal
import simd

@main
struct YearRecapSkylineTests {
    static var assertions = 0

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() {
        for screen in [CGSize(width: 1512, height: 982), CGSize(width: 1280, height: 720), CGSize(width: 1920, height: 1080),
                       CGSize(width: 3440, height: 1440), CGSize(width: 1080, height: 1920)] {
            for (year, amounts) in [("rising", [86, 143, 117, 637, 828, 748, 397, 2639, 4097, 4346, 8338, 4310]),
                                    ("falling", [900, 800, 700, 600, 500, 400, 300, 200, 100, 50, 20, 10]),
                                    ("sparse", [0, 0, 5, 0, 0, 0, 300, 0, 0, 0, 0, 0])] as [(String, [Double])] {
                check(screen, amounts, "\(Int(screen.width))x\(Int(screen.height)) \(year)")
            }
        }
        checkPicture()
        print("Year recap skyline tests passed (\(assertions) assertions).")
    }

    static func check(_ screen: CGSize, _ amounts: [Double], _ name: String) {
        let layout = YearRecapLayout(rest: CGSize(width: 261, height: 32), notch: CGSize(width: 185, height: 32), screen: screen, card: CGSize(width: 540, height: 675))
        let card = layout.card.offsetBy(dx: screen.width / 2, dy: 0)
        let curve = CGRect(x: card.minX + 36, y: card.minY + 250, width: card.width - 72, height: 140)
        let blocks = (0..<12).map { CGRect(x: curve.minX + CGFloat($0) * curve.width / 12, y: curve.maxY + 25, width: curve.width / 12 - 2, height: 60) }
        func skyline(_ time: Double) -> YearRecapSkyline {
            YearRecapSkyline(YearRecapMotion.opening(time, layout).film, amounts: amounts, screen: screen, curve: curve, blocks: blocks, scale: 1)
        }
        let used = amounts.indices.filter { amounts[$0] > 0 }

        let title = skyline(YearRecapMotion.dim)
        expect(title.towers.contains { $0.frame.minY < screen.height } && title.towers.allSatisfy { $0.frame.minY > YearRecapFilmLayout(screen: screen).hero.maxY },
               "\(name): the year looks in from below the title")
        expect(skyline(YearRecapMotion.january - 0.001).towers.allSatisfy { $0.frame.minY >= screen.height }
               && skyline(YearRecapMotion.january).towers.allSatisfy { $0.light == 0 }, "\(name): the year starts over while none of it is in view")

        let number = YearRecapFilmLayout(screen: screen).number
        for time in stride(from: YearRecapMotion.sweepStart, through: YearRecapMotion.compress, by: 1.0 / 30) {
            let (now, month) = (skyline(time), YearRecapMotion.opening(time, layout).film.month)
            let begun = now.towers.prefix(min(Int(month) + 1, 12))
            expect(begun.allSatisfy { $0.frame.minX > 0 && $0.frame.maxX < screen.width && $0.frame.minY > number.maxY && $0.frame.maxY < screen.height * 0.9 },
                   "\(name): every month so far is in view at \(time)s")
            expect(zip(now.towers, now.towers.dropFirst()).allSatisfy { $0.frame.maxX < $1.frame.minX }, "\(name): the months stand side by side at \(time)s")
        }
        let whole = skyline(YearRecapMotion.compress)
        let heights = whole.towers.map(\.frame.height)
        expect(amounts.indices.allSatisfy { one in amounts.indices.allSatisfy { amounts[one] <= amounts[$0] || heights[one] > heights[$0] } },
               "\(name): a busier month is always taller, \(heights)")
        expect(abs(heights.max()! - whole.plot.height) < 1, "\(name): the busiest month reaches the top")
        let steps = used.map { (amounts[$0] / amounts.max()!, heights[$0]) }
        let width = whole.towers[used[0]].frame.width
        expect(steps.allSatisfy { abs($1 - width - (whole.plot.height - width) * $0) < 1 }, "\(name): the heights are true to the amounts, \(steps)")

        let finished = skyline(YearRecapMotion.openDuration)
        expect(zip(finished.towers, blocks).allSatisfy { $0.frame == $1 && $0.light == 0 }, "\(name): the months end up over their days and are replaced by them")
        let frames = stride(from: YearRecapMotion.january, through: YearRecapMotion.openDuration, by: 1.0 / 120).map(skyline)
        for (index, pair) in zip(frames, frames.dropFirst()).enumerated() {
            for (before, after) in zip(pair.0.towers, pair.1.towers) {
                expect(abs(before.frame.minY - after.frame.minY) < screen.height * 0.03 && abs(before.frame.midX - after.frame.midX) < screen.width * 0.02
                       && abs(before.light - after.light) < 0.12 && abs(before.fresh - after.fresh) < 0.12,
                       "\(name): the months move without a jump, frame \(index) \(before) \(after)")
            }
        }
    }

    /// The shader is compiled on the user's Mac, so nothing else would notice a mistake in it.
    static func checkPicture() {
        guard MTLCreateSystemDefaultDevice() != nil else { print("No Metal here, so the picture was not checked."); return }
        // Red at the top and green at the bottom in the first half of the year, blue in the second.
        let (red, green, blue) = (SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0), SIMD3<Float>(0, 0, 1))
        let paint = (0..<12).map { month in (0..<64).map { month >= 6 ? blue : $0 < 32 ? red : green } }
        guard let renderer = YearRecapSkylineRenderer(paint: paint) else { expect(false, "the shader compiles"); return }
        let (width, height) = (600, 200)
        guard let canvas = renderer.canvas(SIMD2(width, height)) else { expect(false, "there is something to draw on"); return }
        func draw(light: Float = 1, flat: Float = 0, room: Float = 0) -> [[SIMD4<Int>]] {
            // January to December from left to right, 50 points each, on a surface that leaves the last 5 points free.
            let towers = (0..<12).map {
                YearRecapSkylineRenderer.Tower(frame: [Float($0) * 50 + 25, 40, 15, 160], look: [15, light, 0, flat])
            }
            renderer.draw(.init(place: .init(screen: [Float(width), Float(height), 1, 3], surface: [297.5, 100, 297.5, 100],
                                             color: [0.2, 0.2, 0.2, room], finish: [0, 0, 160, 0]), towers: towers), on: canvas.texture)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            canvas.texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            return (0..<height).map { y in (0..<width).map { x in
                let pixel = (y * width + x) * 4
                return SIMD4(Int(bytes[pixel + 2]), Int(bytes[pixel + 1]), Int(bytes[pixel]), Int(bytes[pixel + 3]))
            } }
        }
        let year = draw()
        let (top, bottom, december) = (year[60][75], year[140][75], year[100][575])
        expect(top.x > 180 && top.y < 90 && bottom.y > 180 && bottom.x < 90 && december.z > 180 && december.x < 90,
               "each month shows its own colors in order, \(top) \(bottom) \(december)")
        expect(year.allSatisfy { $0[597] == .zero && $0[300].w == 255 }, "the picture ends where the surface does and hides what is behind it")
        expect(year[100][100].x < 120 && year[20][75].x < 120, "there is room between the months and above them, \(year[100][100]) \(year[20][75])")
        let flat = SIMD4(51, 51, 51, 255)
        expect(draw(light: 0).allSatisfy { $0[..<595].allSatisfy { $0 == flat } }, "without months and light only the color of the card is left")
        expect(draw(light: 0, room: 1)[10][300].x > draw(light: 0, room: 1)[190][10].x + 10, "the light comes from the island")
        expect(draw(flat: 1)[60][75] == SIMD4(255, 0, 0, 255), "a flat month has exactly its own color, \(draw(flat: 1)[60][75])")
    }
}
