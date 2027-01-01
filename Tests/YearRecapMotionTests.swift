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
        checkGlide()
        checkPace()
        checkYear(YearRecapLayout(rest: displays[0].rest, notch: displays[0].notch, screen: displays[0].screen, card: CGSize(width: 540, height: 675)))
        checkRest()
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
        expect(finished.card == layout.card && finished.content == layout.card && finished.radius == 20
               && finished.cover == 0 && finished.logo == 0, "\(name): the card settles in its place")
        expect([finished.film.gather, finished.film.axis, finished.film.turn, finished.film.settle].allSatisfy { $0 == 1 }
               && finished.film.counted == 12 && finished.film.peak == 0, "\(name): the whole year ends up on the card")
        expect(finished.progress == 1 && finished.controls == 1 && finished.year == 0 && finished.month == 0,
               "\(name): ends on the finished card with its buttons")
        checkDrop(layout, name)
        checkFilm(layout, name)
        checkFlow(opening, layout, "\(name) opening")
        expect(opening.allSatisfy { !$0.whole }, "\(name): nothing is swapped while the card stands still")

        for start in [0.05, 0.6, 1.2, YearRecapMotion.drop + 0.1, YearRecapMotion.pinch - 0.03, YearRecapMotion.pinch + 0.1,
                      YearRecapMotion.flood + 0.3, YearRecapMotion.titleStart + 0.5, YearRecapMotion.sweepStart + 3,
                      YearRecapMotion.compress + 0.3, YearRecapMotion.openDuration] {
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
            expect(closing.allSatisfy { $0.whole == (start == YearRecapMotion.openDuration) }, "\(name): closing at \(start)s keeps the year in sight")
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
        let fall = stride(from: YearRecapMotion.drop + 0.03, to: YearRecapMotion.drop + 0.58, by: frame).map { YearRecapMotion.opening($0, layout) }
        let parted = fall.firstIndex { neck($0) == 0 } ?? 0
        expect(parted > 0 && fall[parted...].allSatisfy { neck($0) == 0 }, "\(name): the drop parts from the island once")
        expect(abs(Double(parted) * frame + 0.03 + YearRecapMotion.drop - YearRecapMotion.pinch) < 0.03,
               "\(name): and the island rebounds as it does")
        let necks = fall[..<parted].map(neck)
        expect(necks[parted - 1] < 4 && zip(necks, necks.dropFirst()).suffix(24).allSatisfy { $0 > $1 - 0.5 && $0 - $1 < 5 },
               "\(name): the neck thins to a thread before it breaks, \(necks.suffix(24))")
        expect(fall[parted..<parted + 16].allSatisfy { $0.card.height < layout.drop.height * 1.2 && $0.radius >= $0.card.width / 2 },
               "\(name): the drop is round and free before it opens")
        expect(zip(fall, fall.dropFirst()).dropFirst(6).allSatisfy { $1.card.maxY - $0.card.maxY > 0.2 },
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
            // Nobody sees the surface change while its edges are off the screen.
            let covered = covers(before, layout) && covers(after, layout)
            let moved = [covered ? 0 : before.card.minY - after.card.minY, covered ? 0 : before.card.maxY - after.card.maxY,
                         covered ? 0 : before.card.width - after.card.width,
                         before.wings - after.wings, before.liquid.island.height - after.liquid.island.height].map(abs).max() ?? 0
            expect(moved < layout.flood.width * 0.08, "\(name): moves without a jump, frame \(index) moved \(moved)")
            expect(abs(before.rim - after.rim) < 2
                   && (covered || abs(before.radius - after.radius) < max(14, abs(before.card.width - after.card.width)))
                   && (before.liquid.drop == nil || after.liquid.drop == nil || abs(before.liquid.pull - after.liquid.pull) < 16),
                   "\(name): the liquid changes without a jump, frame \(index)")
        }
    }

    /// Whether the surface fills the display to its corners.
    static func covers(_ pose: YearRecapPose, _ layout: YearRecapLayout) -> Bool {
        let (width, height) = (layout.screen.width / 2, layout.screen.height)
        return [CGPoint(x: -width, y: 0), CGPoint(x: width, y: 0), CGPoint(x: -width, y: height), CGPoint(x: width, y: height)].allSatisfy { corner in
            let dx = abs(corner.x - pose.card.midX) - pose.card.width / 2 + pose.radius
            let dy = abs(corner.y - pose.card.midY) - pose.card.height / 2 + pose.radius
            return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) <= pose.radius
        }
    }

    static func checkFilm(_ layout: YearRecapLayout, _ name: String) {
        for time in stride(from: YearRecapMotion.titleStart + 0.3, through: YearRecapMotion.compress, by: 1.0 / 30) {
            let pose = YearRecapMotion.opening(time, layout)
            expect(covers(pose, layout) && pose.islandInFront, "\(name): the color fills the screen behind the island at \(time)s")
        }
        let film = YearRecapFilmLayout(screen: layout.screen)
        expect([film.hero, film.heading, film.number].allSatisfy { CGRect(origin: .zero, size: layout.screen).insetBy(dx: 40, dy: 40).contains($0) }
               && film.heading.maxY <= film.number.minY + 1 && film.heading.minX == film.number.minX && abs(film.hero.midX - layout.screen.width / 2) < 0.01,
               "\(name): the title and the number fit the screen, one above the other")
        // On the card the year sits inside 36 pt margins.
        let stage = CGRect(x: -film.legend + layout.screen.width / 2, y: film.heading.minY, width: 2 * film.legend - layout.screen.width, height: layout.screen.height * 0.90 - film.heading.minY)
        for time in stride(from: YearRecapMotion.compress, through: YearRecapMotion.yearEnd, by: 1.0 / 120) {
            let pose = YearRecapMotion.opening(time, layout)
            let year = YearRecapMotion.mix(stage, pose.content.insetBy(dx: 36, dy: 32), pose.film.gather)
            expect(pose.card.contains(year), "\(name): the closing edges never cut into the year, \(pose.card) \(year) at \(time)s")
        }
        let fold = stride(from: YearRecapMotion.compress, through: YearRecapMotion.openDuration, by: 1.0 / 120)
            .map { YearRecapMotion.opening($0, layout).card.width }
        expect(zip(fold, fold.dropFirst()).allSatisfy { $1 <= $0 + 0.001 }, "\(name): the card never shrinks too far and grows back")
    }

    static func checkPace() {
        expect(YearRecapMotion.beat > 0.8, "each month is on screen long enough to take in")
        expect(YearRecapMotion.dim - YearRecapMotion.titleStart > 2.2, "the title can be read before it makes room for the number")
        expect(YearRecapMotion.compress - YearRecapMotion.sweepEnd >= 2, "the whole year stands still before everything folds into the card")
    }

    static func checkYear(_ layout: YearRecapLayout) {
        let frames = stride(from: YearRecapMotion.flood, through: YearRecapMotion.openDuration, by: 1.0 / 120).map { YearRecapMotion.opening($0, layout).film }
        for (before, after) in zip(frames, frames.dropFirst()) {
            expect(after.month >= before.month && after.month - before.month < 0.01 && after.counted >= before.counted && after.counted - before.counted < 0.03
                   && after.axis >= before.axis && after.axis - before.axis < 0.03 && abs(after.peak - before.peak) < 0.03,
                   "the year never jumps, \(before) \(after)")
        }
        for month in 0..<12 {
            let grown = frames.map { $0.grown(month) }
            let speeds = zip(grown, grown.dropFirst()).map { $1 - $0 }
            let (start, top) = (speeds.firstIndex { $0 > 0 } ?? 0, speeds.max() ?? 0)
            expect(speeds[start..<(start + 6)].allSatisfy { $0 < top * 0.5 } && top < 0.05, "month \(month + 1) gathers speed before it is fast, \(speeds[start..<(start + 6)])")
            expect(grown.max()! < 1.08 && grown.last == 1, "month \(month + 1) goes only a little too far")
            let risen = frames.first { $0.grown(month) > 0.95 }?.time ?? .infinity
            let counted = frames.first { $0.counted >= Double(month + 1) }?.time ?? .infinity
            expect(abs(counted - risen) < 0.35, "the total and month \(month + 1) arrive together, \(counted) \(risen)")
        }
        for month in 1..<12 {
            let still = Double(frames.filter { $0.counted == Double(month) }.count) / 120
            expect(still > 0.2, "the total after month \(month) stands still long enough to read, \(still)s")
        }
        expect(frames.filter { $0.counted < 12 }.allSatisfy { $0.peak == 0 }, "no month is singled out before the year is over")
        expect(frames.filter { $0.settle > 0 }.allSatisfy { $0.gather > 0.97 && $0.turn > 0.5 }, "the days appear once the months have come to them")
    }

    static func checkRest() {
        let steps = stride(from: 0.0, through: 1, by: 0.01).map { WeeklyCardReveal(progress: $0, whole: true) }
        func start(_ part: (WeeklyCardReveal) -> Double) -> Int { steps.firstIndex { part($0) > 0 } ?? 0 }
        let starts = [start(\.seal), start(\.detail), start(\.providers), start(\.footer)]
        expect(zip(starts, starts.dropFirst()).allSatisfy { $1 - $0 > 15 }, "the rest appears one thing at a time, \(starts)")
        let end = WeeklyCardReveal.done
        expect([end.figures, end.seal, end.detail, end.providers, end.footer].allSatisfy { $0 == 1 } && abs(end.stamp - 1) < 0.0001,
               "the finished card shows everything")
    }

    static func checkGlide() {
        let frame = 1.0 / 60
        let moves: [(name: String, start: Double, shown: (YearRecapPose) -> Double)] = [
            ("flood", YearRecapMotion.flood, { $0.card.width }), ("title", YearRecapMotion.dim, { $0.film.rise }),
            ("turn", YearRecapMotion.turn, { $0.film.turn }), ("fold", YearRecapMotion.compress, { $0.card.width })
        ]
        let layout = YearRecapLayout(rest: CGSize(width: 261, height: 32), notch: CGSize(width: 185, height: 32),
                                     screen: CGSize(width: 1728, height: 1117), card: CGSize(width: 540, height: 675))
        for move in moves {
            let shown = stride(from: move.start, through: move.start + 1.5, by: frame).map { move.shown(YearRecapMotion.opening($0, layout)) }
            let speeds = zip(shown, shown.dropFirst()).map { abs($1 - $0) }
            let top = speeds.max() ?? 0
            let peak = speeds.firstIndex(of: top) ?? 0
            expect(speeds.prefix(3).allSatisfy { $0 < top * 0.2 } && peak > 12, "the \(move.name) gathers speed before it is fast, \(speeds.prefix(6))")
            expect(zip(speeds, speeds.dropFirst()).allSatisfy { abs($1 - $0) < top * 0.16 }, "the \(move.name) never changes speed abruptly")
            // The drop is still slowing down when the flood begins.
            let (rising, falling) = (speeds[..<peak].filter { $0 > top * 0.05 }, speeds[peak...])
            expect(rising == rising.sorted() && zip(falling, falling.dropFirst()).allSatisfy { $1 <= $0 + 0.0001 },
                   "the \(move.name) speeds up once and slows down once")
        }
        expect(YearRecapMotion.glide(-1, 1) == 0 && YearRecapMotion.glide(2, 1) == 1 && YearRecapMotion.glide(1.9999, 1) > 0.99999,
               "a glide starts at 0 and has no visible step when it settles")
        for ratio in [0.3, 28] {
            expect(YearRecapMotion.zoom(0, ratio) == 0 && YearRecapMotion.zoom(1, ratio) == 1, "a zoom is exact at both ends")
        }
        let halfway = 1 + (16 - 1) * YearRecapMotion.zoom(0.5, 16)
        expect(abs(halfway - 4) < 0.0001, "halfway through a zoom to 16 times the size it is 4 times the size, \(halfway)")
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
