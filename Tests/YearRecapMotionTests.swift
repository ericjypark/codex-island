import CoreGraphics
import Foundation

@main
struct YearRecapMotionTests {
    static var assertions = 0

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() {
        let displays: [(name: String, rest: CGSize, notch: CGSize, screen: CGSize)] = [
            ("notched display", CGSize(width: 261, height: 32), CGSize(width: 185, height: 32), CGSize(width: 1512, height: 982)),
            ("small display", CGSize(width: 226, height: 24), CGSize(width: 150, height: 24), CGSize(width: 1280, height: 720)),
            ("island pinned open", CGSize(width: 373, height: 38), CGSize(width: 185, height: 38), CGSize(width: 1728, height: 1117))
        ]
        for display in displays {
            let layout = YearRecapLayout(rest: display.rest, notch: display.notch, screen: display.screen,
                                         card: CGSize(width: 540, height: 675))
            check(layout, on: display.name, screen: display.screen)
        }
        checkSpring()
        checkPace()
        print("Year recap motion tests passed (\(assertions) assertions).")
    }

    static func check(_ layout: YearRecapLayout, on name: String, screen: CGSize) {
        let frame = 1.0 / 120
        let opening = stride(from: 0, through: YearRecapMotion.openDuration, by: frame).map { YearRecapMotion.opening($0, layout) }
        let finished = YearRecapMotion.opening(YearRecapMotion.openDuration, layout)
        let island = YearRecapLiquid(island: layout.rest)
        expect(layout.controlsCenter + YearRecapLayout.controlsHeight / 2 + 20 <= screen.height, "\(name): the card and buttons fit the screen")
        expect(opening[0].liquid == island && opening[0].mass == 0, "\(name): starts exactly as the island")
        expect(island.halfWidth(at: layout.rest.height) > 0 && island.halfWidth(at: layout.rest.height + 0.5) == 0
               && abs(island.halfWidth(at: 0) - layout.rest.width / 2) < 0.1, "\(name): the black covers the island to the pixel")
        expect(finished.liquid == island && finished.mass == 0, "\(name): gives the island back once the year has played")
        expect(finished.card == layout.card && finished.radius == 20 && finished.cover == 0 && finished.logo == 0,
               "\(name): the card settles in its place")
        expect(finished.progress == 1 && finished.controls == 1 && finished.year == 0 && finished.month == 0,
               "\(name): ends on the finished card with its buttons")
        checkDrop(layout, name)
        checkFlow(opening, layout, "\(name) opening")

        for start in [0.05, 0.6, 1.2, YearRecapMotion.drop + 0.1, YearRecapMotion.pinch - 0.03, YearRecapMotion.pinch + 0.1, 3,
                      YearRecapMotion.openDuration] {
            let from = YearRecapMotion.opening(start, layout)
            let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map {
                YearRecapMotion.closing($0, from: from, layout)
            }
            let end = YearRecapMotion.closing(YearRecapMotion.closeDuration, from: from, layout)
            expect(abs(end.wings - layout.rest.width) < 0.5 && outline(end, layout.rest.height) == outline(finished, layout.rest.height)
                   && end.mass == 0 && end.compact == 0, "\(name): closing at \(start)s hands back the island as it was")
            let visible = from.rim > 0 ? from.card.maxY : from.card.minY - 1
            expect(closing[0].card == from.card && closing[0].radius == from.radius
                   && zip(outline(closing[0], visible), outline(from, visible)).allSatisfy { abs($0 - $1) < 0.5 },
                   "\(name): closing at \(start)s continues from the current shape")
            checkFlow([from] + closing, layout, "\(name) closing at \(start)s")
            expect(!end.hidesIsland && !end.backdrop, "\(name): closing at \(start)s leaves the island and the screen visible")
        }

        let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map { YearRecapMotion.closing($0, from: finished, layout) }
        let caught = closing.firstIndex { $0.liquid.drop != nil && $0.rim > 1 && neck($0) > 0 } ?? 0
        expect(caught > 0 && closing[caught].card.width < layout.drop.width * 1.2
               && closing[caught].radius >= closing[caught].card.width / 2 && neck(closing[caught]) < 12,
               "\(name): the card is a round drop again by the time the island catches it, \(closing[caught].card.width) wide with a \(neck(closing[caught])) neck")
    }

    static func outline(_ pose: YearRecapPose, _ bottom: CGFloat) -> [CGFloat] {
        stride(from: 0, through: bottom, by: 2).map { pose.liquid.halfWidth(at: $0) }
    }

    /// The narrowest black between the island and the middle of the card, or 0 once they have parted.
    static func neck(_ pose: YearRecapPose) -> CGFloat {
        stride(from: 0, through: pose.card.midY, by: 0.5).map { pose.liquid.halfWidth(at: $0) * 2 }.min() ?? 0
    }

    static func checkDrop(_ layout: YearRecapLayout, _ name: String) {
        let frame = 1.0 / 240
        let fall = stride(from: YearRecapMotion.drop + 0.03, to: YearRecapMotion.drop + 0.5, by: frame).map { YearRecapMotion.opening($0, layout) }
        let parted = fall.firstIndex { neck($0) == 0 } ?? 0
        expect(parted > 0 && fall[parted...].allSatisfy { neck($0) == 0 }, "\(name): the drop parts from the island once")
        expect(abs(Double(parted) * frame + 0.03 + YearRecapMotion.drop - YearRecapMotion.pinch) < 0.03,
               "\(name): and the island rebounds as it does")
        let necks = fall[..<parted].map(neck)
        expect(necks[parted - 1] < 4 && zip(necks, necks.dropFirst()).suffix(24).allSatisfy { $0 > $1 - 0.5 && $0 - $1 < 5 },
               "\(name): the neck thins to a thread before it breaks, \(necks.suffix(24))")
        expect(fall[parted..<parted + 16].allSatisfy { $0.card.height < layout.drop.height * 1.2 && $0.radius >= $0.card.width / 2 },
               "\(name): the drop is round and free before it opens")
        expect(zip(fall, fall.dropFirst()).prefix(Int(0.44 / frame)).allSatisfy { $1.card.maxY - $0.card.maxY > 0.2 },
               "\(name): it keeps falling while it opens")
        for (index, pose) in fall.enumerated() where pose.rim > 0 {
            expect(pose.liquid.halfWidth(at: pose.card.midY) >= pose.card.width / 2, "\(name): black wraps the drop, frame \(index)")
        }
    }

    static func checkFlow(_ poses: [YearRecapPose], _ layout: YearRecapLayout, _ name: String) {
        for (index, pose) in poses.enumerated() {
            expect(pose.liquid.island.height >= layout.rest.height - 0.01, "\(name): never uncovers the notch, frame \(index)")
            expect(pose.card.maxY <= layout.notch.height || abs(pose.card.midX) < 0.5, "\(name): leaves from the middle, frame \(index)")
            expect(pose.year < 0.15 || pose.wings / 2 - YearRecapLayout.wingInset - 15 >= layout.notch.width / 2,
                   "\(name): the notch does not cut the year, frame \(index)")
        }
        for index in poses.indices.dropFirst() where poses[index].hidesIsland != poses[index - 1].hidesIsland {
            let fade = poses[index..<min(index + (poses[index].hidesIsland ? 12 : 24), poses.count)]
            expect(fade.allSatisfy { $0.mass > 0.99 }, "\(name): stays solid black while the island swaps underneath, frame \(index)")
        }
        for (index, pair) in zip(poses, poses.dropFirst()).enumerated() {
            let (before, after) = pair
            let moved = [before.card.minY - after.card.minY, before.card.maxY - after.card.maxY, before.card.width - after.card.width,
                         before.wings - after.wings, before.liquid.island.height - after.liquid.island.height].map(abs).max() ?? 0
            expect(moved < 48, "\(name): moves without a jump, frame \(index) moved \(moved)")
            expect(abs(before.rim - after.rim) < 2 && abs(before.radius - after.radius) < 6
                   && (before.liquid.drop == nil || after.liquid.drop == nil || abs(before.liquid.pull - after.liquid.pull) < 16),
                   "\(name): the liquid changes without a jump, frame \(index)")
        }
    }

    static func checkPace() {
        let frame = 1.0 / 120
        let year = stride(from: 0, through: YearRecapMotion.yearDuration, by: frame).map {
            WeeklyCardReveal(progress: $0 / YearRecapMotion.yearDuration)
        }
        func seconds(_ matches: (WeeklyCardReveal) -> Bool) -> Double { Double(year.filter(matches).count) * frame }
        for month in 0..<12 {
            let shown = seconds { $0.sweep > 0 && $0.sweep < 1 && Int($0.sweep * 12) == month }
            expect(shown > 0.45, "month \(month + 1) is on screen long enough to take in, \(shown)s")
        }
        expect(zip(year, year.dropFirst()).allSatisfy { $0.sweep <= $1.sweep && $1.sweep - $0.sweep < 0.002 }, "the year never jumps")
        expect(seconds { $0.header == 1 && $0.sweep == 0 } > 0.5, "the title can be read before the year starts")
        expect(seconds { $0.sweep == 1 && $0.seal == 0 } > 0.6, "the total stands alone before anything else appears")
        expect(seconds { $0.detail > 0 && $0.seal < 1 } == 0 && seconds { $0.providers > 0 && $0.detail < 1 } == 0
               && seconds { $0.footer > 0 && $0.providers < 1 } == 0, "the rest appears one thing at a time")
        let end = WeeklyCardReveal.done
        expect([end.header, end.charts, end.sweep, end.seal, end.detail, end.providers, end.footer].allSatisfy { $0 == 1 }
               && abs(end.stamp - 1) < 0.0001, "the finished card shows everything")
    }

    static func checkSpring() {
        for damping in [0.58, 0.74, 1] {
            expect(YearRecapMotion.spring(-1, response: 0.4, damping: damping) == 0
                   && YearRecapMotion.spring(5, response: 0.4, damping: damping) == 1, "a spring starts at 0 and settles at 1")
            expect(abs(YearRecapMotion.spring(1.1999, response: 0.4, damping: damping) - 1) < 0.0001,
                   "a spring has no visible step when it settles")
        }
    }
}
