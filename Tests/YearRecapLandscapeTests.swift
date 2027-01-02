import CoreGraphics
import Foundation
import Metal
import simd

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
        checkSweep()
        checkLift()
        checkTints()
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
        for layout in [labels, YearRecapFilmLayout(screen: screen, showsTokenDetail: false)] {
            let plot = YearRecapLandscape(screen: screen, peak: peak, overview: 1, readout: (layout.readout, ridge))
            let tokenEdge = (layout.readout.maxX - plot.left) / plot.step
            expect(plot.point(tokenEdge, on: ridge).y >= layout.readout.maxY + screen.height * 0.14,
                   "the glow clears both the token count and a token-only headline, even at a January peak")
        }
        let plot = YearRecapLandscape(screen: screen, peak: peak, overview: 1, readout: (labels.readout, ridge))
        expect(plot.ground < labels.axis - screen.height * 0.08 && labels.axis < labels.calendar.minY
               && labels.calendar.maxY <= screen.height * 0.95,
               "the month labels and seven rows fit below the lowest point on the curve")
        for i in 0..<12 {
            let point = plot.point(Double(i), on: ridge)
            expect(point.y > labels.number.maxY && point.y < labels.axis, "values stay between the type and month labels")
            let end = labels.calendar.minX + labels.calendar.width * Double(i + 1) / 12
            expect(abs(point.x - end) < 0.001, "each monthly total lands at the end of its calendar interval")
        }
        let scale: CGFloat = screen.height < 800 ? 0.8 : 1
        let slot = CGRect(x: 540, y: 330, width: 468 * scale, height: 133 * scale)
        let landing = WeeklyFlowPlot.bounds(in: slot, scale: scale)
        let end = YearRecapLandscape(screen: screen, peak: peak, overview: 1, landing: landing, gather: 1)
        expect(end.bounds == landing && abs(end.x(-1) - (slot.minX + 4 * scale)) < 0.001
               && abs(end.x(11) - (slot.maxX - 4 * scale)) < 0.001
               && abs(end.ground - (slot.maxY - scale)) < 0.001 && abs(end.height - 120 * scale) < 0.001,
               "the curve lands inside the card's plot from the start of January to the end of December")

        let lifted = WeeklyFlowPlot(bounds: plot.bounds, ridge: ridge, detail: 0)
        for month in stride(from: -1.0, through: 11, by: 0.25) {
            let point = plot.point(month, on: ridge)
            let edge = lifted.vertex(at: (month + 1) / 12, value: 0).point
            expect(abs(point.x - edge.x) < 0.001 && abs(point.y - edge.y) < 0.001,
                   "the incoming card line starts exactly on the glowing edge")
        }
        let card = WeeklyFlowPlot(bounds: landing)
        let settled = WeeklyFlowPlot(bounds: end.bounds, ridge: ridge, detail: 1)
        for x in [0.0, 0.3, 0.75, 1.0] {
            let a = card.vertex(at: x, value: x * x)
            let b = settled.vertex(at: x, value: x * x)
            expect(a.point == b.point && a.tangent == b.tangent,
                   "the last frame and the exported card use the same points and handles")
        }
        for detail in stride(from: 0.0, through: 1.0, by: 0.05) {
            let curve = WeeklyFlowPlot(bounds: landing, ridge: ridge, detail: detail)
            let split = curve.vertex(at: 0.4, value: 0.2)
            let low = curve.vertex(at: 0.5, value: 0.2), high = curve.vertex(at: 0.5, value: 0.9)
            expect(split.control(toward: low).y >= split.control(toward: high).y
                   && low.control(toward: split).y >= high.control(toward: split).y,
                   "provider bands stay ordered as they split from the same curve")
        }
    }

    static func checkSweep() {
        let screen = CGSize(width: 1512, height: 982)
        let frame = YearRecapFilmLayout(screen: screen).calendar
        let plot = YearRecapLandscape(screen: screen, peak: 11, overview: 1)
        let grid = CGSize(width: 468, height: 62)
        for columns in [53, 54] {
            let pitch = (grid.width + 1.8) / CGFloat(columns)
            func rect(_ column: Int) -> CGRect {
                CGRect(x: CGFloat(column) * pitch, y: 0, width: pitch - 1.8, height: pitch - 1.8)
            }
            for column in 0..<columns {
                let tile = rect(column)
                let center = frame.minX + tile.midX * frame.width / grid.width
                let sweep = YearRecapSweep(light: CGPoint(x: center, y: 200), frame: frame, grid: grid, summary: 0)
                expect(abs(sweep.brightness(tile) - 0.5) < 0.0001
                       && sweep.brightness(tile) == sweep.brightness(tile.offsetBy(dx: 0, dy: pitch * 6)),
                       "the whole week is half lit directly under the guide")
            }
            let cases: [([Int], Range<Int>)] = [(Array(0..<12), 0..<columns), ([0, 11], 0..<columns), ([4], 17..<23)]
            for (months, weeks) in cases {
                let values: [Double?] = (0..<12).map { months.contains($0) ? 1 : nil }
                let year = YearRecapTimeline(amounts: values)
                let amounts = values.map { $0 ?? 0 }
                let totals = amounts.indices.map { amounts[...$0].reduce(0, +) }
                let ridge = YearRecapRidge(monthly: amounts, cumulative: totals)
                let span = (Double(weeks.lowerBound) / Double(columns))...(Double(weeks.upperBound) / Double(columns))
                let times = stride(from: YearRecapMotion.sweepStart, to: year.arrival, by: 1.0 / 60)
                let frames = (Array(times) + [year.arrival]).map { time in
                    let film = year.film(at: time)
                    let light = plot.light(film, on: ridge, timeline: year, activeSpan: span)
                    let earlier = year.film(at: time - YearRecapSweep.liftDuration)
                    let trail = plot.light(earlier, on: ridge, timeline: year, activeSpan: span)
                    return YearRecapSweep(light: light, frame: frame, grid: grid, summary: film.summary, trail: trail.x)
                }
                for column in weeks {
                    let tile = rect(column)
                    let lights = frames.map { $0.brightness(tile) }
                    expect(lights.first == 0 && lights.last == 1 && zip(lights, lights.dropFirst()).allSatisfy { $0 <= $1 },
                           "the light sweeps through every column exactly once, including across gaps")
                    expect(frames.allSatisfy { $0.brightness(tile) > 0 || $0.liftedFrame(tile, row: 0) == nil },
                           "no tile moves ahead of the guide")
                }
            }
        }
        let folded = YearRecapSweep(light: .zero, frame: frame, grid: grid, summary: 1)
        expect(folded.brightness(CGRect(x: 461, y: 10, width: 7, height: 7)) == 1,
               "the fold never clears the last lit week")
    }

    static func checkLift() {
        let frame = CGRect(x: 80, y: 40, width: 600, height: 100)
        let grid = CGSize(width: 300, height: 50)
        let tile = CGRect(x: 100, y: 0, width: 8, height: 8)
        func sweep(_ x: CGFloat, trail: CGFloat, summary: Double = 0) -> YearRecapSweep {
            let light = CGPoint(x: frame.minX + x * 2, y: 0)
            return YearRecapSweep(light: light, frame: frame, grid: grid, summary: summary,
                                  trail: frame.minX + trail * 2)
        }
        let entering = sweep(tile.midX, trail: 80)
        let first = entering.liftedFrame(tile, row: 0), last = entering.liftedFrame(tile, row: 6)
        expect((first?.height ?? 0) > (last?.height ?? 0) && entering.brightness(tile) == 0.5,
               "the top row opens first while the guide still controls the whole week's color")
        let peak = sweep(110, trail: 90).liftedFrame(tile, row: 5)
        expect((peak?.midY ?? tile.midY) < tile.midY && peak?.size == tile.size && peak?.midX == tile.midX,
               "the tile lifts in its own column without growing past its final size")
        expect(sweep(120, trail: 105).liftedFrame(tile, row: 6) == nil
               && sweep(110, trail: 90, summary: 1).liftedFrame(tile, row: 0) == nil,
               "the lift settles and cannot restart during the fold")
    }

    static func checkTints() {
        let agents = IslandProvider.allCases
        let solo = YearRecapTint.year(agents.map { [$0: 100] })
        expect(Set(solo.map(\.sky)).count == agents.count && solo.allSatisfy { $0.sky == $0.land },
               "each agent can light the whole landscape in its own color")
        let colors = YearRecapTint.year([[:], [.claude: 7], [:], [.codex: 19], [:]])
        let warm = colors[1], cool = colors[3]
        expect(colors[0] == warm && colors[4] == cool && colors[2].sky == colors[2].land
               && simd_distance(colors[2].sky, (warm.sky + cool.sky) / 2) < 0.00001,
               "quiet months extend or bridge the adjacent colors")
        let mixed = YearRecapTint.year([[.claude: 4, .codex: 4], [.claude: 10, .codex: 30],
                                        [.codex: 3, .claude: 1, .grok: 0]])
        expect(mixed[0].sky == warm.sky && mixed[0].land == cool.land,
               "both colors survive an even split")
        expect(mixed[1] == mixed[2] && mixed[1].land == cool.land && mixed[1].sky == (warm.sky + cool.sky) / 2,
               "token shares determine the mix regardless of scale or zero records")
        expect(mixed[0].sun == warm.sun && mixed[1].sun == cool.sun,
               "the moving light follows the top agent with a stable tie break")
        let empty = YearRecapTint.year(Array(repeating: [:], count: 12))
        expect(empty.count == 12 && empty.allSatisfy { $0.sky.x == $0.sky.y && $0.sky.y == $0.sky.z },
               "an empty year has no provider hue")
    }

    static func checkShader() {
        guard MTLCreateSystemDefaultDevice() != nil else { print("No Metal device for the rendering test."); return }
        let ridge = YearRecapRidge(monthly: [1] + Array(repeating: 0, count: 11), cumulative: Array(repeating: 1, count: 12))
        let (width, height) = (600, 240)
        let tints = YearRecapTint.year(Array(repeating: [.claude: 1], count: 6) + Array(repeating: [.codex: 1], count: 6))
        guard let renderer = YearRecapLandscapeRenderer(ridge: ridge, tints: tints),
              let canvas = renderer.canvas(SIMD2(width, height)) else { expect(false, "the shader compiles"); return }
        func draw(x: Float, overview: Float = 1, title: YearRecapTint = .cobalt) -> [UInt8] {
            let scene = YearRecapLandscapeRenderer.Scene(screen: [600, 240, 1, 3], plot: [25, 50, 180, 70],
                surface: [300, 120, 280, 120], edge: [12, 1], light: [x, 110, overview, 0], title: title)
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
        let warm = (width * 78 + 125) * 4, cool = (width * 78 + 475) * 4
        let opening = draw(x: 125, overview: 0)
        expect(Int(opening[warm]) > Int(opening[warm + 2]) + 60,
               "a blue drop lights the title in blue even over a Claude peak")
        expect(early == draw(x: 125, title: .paper) && early == draw(x: 125, title: .midnight),
               "once the chart is visible only the provider palette lights the landscape")
        expect(early[warm + 2] > early[warm] && late[cool] > late[cool + 2],
               "the same light changes from Claude's warm glow to Codex's cool silver")
    }
}
