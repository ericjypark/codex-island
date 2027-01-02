import CoreGraphics
import Foundation

@main
struct YearRecapMotionTests {
    static var assertions = 0
    static let timeline = YearRecapTimeline(amounts: (1...12).map { Double($0) })

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() {
        let displays: [(name: String, rest: CGSize, notch: CGSize, screen: CGSize, pill: CGFloat)] = [
            ("notched display", CGSize(width: 261, height: 32), CGSize(width: 185, height: 32), CGSize(width: 1512, height: 982), 0),
            ("small display", CGSize(width: 226, height: 24), CGSize(width: 150, height: 24), CGSize(width: 1280, height: 720), 0),
            ("display without a notch", CGSize(width: 176, height: 24), CGSize(width: 100, height: 24), CGSize(width: 1280, height: 720), 0),
            ("island pinned open", CGSize(width: 373, height: 38), CGSize(width: 185, height: 38), CGSize(width: 1728, height: 1117), 56)
        ]
        for display in displays {
            let layout = YearRecapLayout(rest: display.rest, notch: display.notch, screen: display.screen,
                                         card: CGSize(width: 540, height: 675), pillSlotWidth: display.pill)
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
        let opening = stride(from: 0, through: timeline.openDuration, by: frame).map { YearRecapMotion.opening($0, layout, timeline) }
        let finished = YearRecapMotion.opening(timeline.openDuration, layout, timeline)
        let island = YearRecapLiquid(island: layout.rest)
        expect(layout.controlsCenter + YearRecapLayout.controlsHeight / 2 + 20 <= screen.height, "\(name): the card and buttons fit the screen")
        expect(opening[0].liquid == island && opening[0].mass == 0, "\(name): starts exactly as the island")
        expect(island.halfWidth(at: layout.rest.height) > 0 && island.halfWidth(at: layout.rest.height + 0.5) == 0
               && abs(island.halfWidth(at: 0) - layout.rest.width / 2) < 0.1, "\(name): the black covers the island to the pixel")
        expect(opening[0].indicators == 1 && opening[0].surface == 0 && opening[0].card.maxY < layout.notch.height,
               "\(name): only the live provider marks are visible at the start")
        let departure = opening.prefix(while: { $0.indicators > 0 })
        expect(departure.contains { $0.liquid.bottom > layout.rest.height + 8 && $0.indicators > 0.5 }
               && departure.contains { $0.surface > 0.1 && $0.wings < layout.rest.width },
               "\(name): the drop emerges directly between the retreating marks")
        let emerged = YearRecapMotion.opening(0.30, layout, timeline)
        expect(emerged.surface > 0.99 && emerged.card.midY > layout.notch.height && emerged.rim > 0,
               "\(name): the centered drop is visible within 300 ms")
        expect(zip(opening, opening.dropFirst()).allSatisfy { $1.wings <= $0.wings + 0.001 && $1.indicators <= $0.indicators },
               "\(name): the island retracts without widening or flashing the marks")
        let film = opening.dropFirst(Int(ceil(YearRecapMotion.titleStart / frame)))
        expect(film.allSatisfy { $0.hidesIsland && $0.mass == 0 && $0.indicators == 0 },
               "\(name): no island or date bar during the film, fold or finished card")
        expect(finished.hidesIsland && finished.mass == 0, "\(name): the recap keeps the island hidden until dismissal")
        expect(finished.card == layout.card && finished.content == layout.card && finished.radius == 20
               && finished.cover == 0 && finished.logo == 0, "\(name): the card settles in its place")
        expect([finished.film.gather, finished.film.axis, finished.film.overview, finished.film.summary].allSatisfy { $0 == 1 }
               && finished.film.month == 11 && finished.film.title == 0, "\(name): the whole year ends up on the card")
        expect(finished.progress == 1 && finished.controls == 1,
               "\(name): ends on the finished card with its buttons")
        checkDrop(layout, name)
        checkFilm(layout, name)
        checkFlow(opening, layout, "\(name) opening")
        expect(opening.allSatisfy { !$0.whole }, "\(name): no swap during playback")

        for start in [0.05, 0.10, 0.15, 0.18, 0.20, 0.25, 0.31, 0.40, YearRecapMotion.pinch - 0.03, YearRecapMotion.pinch + 0.1,
                      YearRecapMotion.flood + 0.3, YearRecapMotion.titleStart + 0.5, YearRecapMotion.sweepStart + 3,
                      timeline.compress + 0.3, timeline.yearEnd, timeline.openDuration] {
            let from = YearRecapMotion.opening(start, layout, timeline)
            let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map {
                YearRecapMotion.closing($0, from: from, layout)
            }
            let end = YearRecapMotion.closing(YearRecapMotion.closeDuration, from: from, layout)
            expect(end.liquid.island == layout.rest && outline(end, layout.rest.height) == outline(opening[0], layout.rest.height)
                   && end.mass == 0 && end.surface == 0, "\(name): closing at \(start)s hands back the island as it was")
            let visible = from.rim > 0 ? from.card.maxY : from.card.minY - 1
            expect(closing[0].card == from.card && closing[0].radius == from.radius && closing[0].mass == from.mass
                   && zip(outline(closing[0], visible), outline(from, visible)).allSatisfy { abs($0 - $1) < 0.5 },
                   "\(name): closing at \(start)s continues from the current shape")
            checkFlow([from] + closing, layout, "\(name) closing at \(start)s")
            expect(closing[0].indicators == from.indicators
                   && zip(closing, closing.dropFirst()).allSatisfy { $0.indicators <= $1.indicators },
                   "\(name): closing at \(start)s brings the marks back from their current opacity")
            if start <= YearRecapMotion.pinch {
                expect(closing.allSatisfy { $0.card.maxY <= from.card.maxY + 0.001 && $0.surface <= from.surface },
                       "\(name): Escape during release never sends the drop farther down")
            }
            let handoff = closing.filter { $0.indicators > 0 && $0.mass < 1 }
            expect(!handoff.isEmpty && handoff.allSatisfy { $0.indicators == 1 && $0.wings == layout.rest.width && !$0.hidesIsland },
                   "\(name): returning marks align with the live island throughout the crossfade")
            expect(closing.allSatisfy { $0.whole == (start >= timeline.yearEnd) }, "\(name): closing at \(start)s keeps the year in sight")
            expect(!end.hidesIsland && !end.backdrop, "\(name): closing at \(start)s leaves the island and the screen visible")
        }

        let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map { YearRecapMotion.closing($0, from: finished, layout) }
        let caught = closing.firstIndex { $0.liquid.drop != nil && $0.rim > 1 && neck($0) > 0 } ?? 0
        expect(caught > 0 && closing[caught].card.width < layout.drop.width * 1.2
               && closing[caught].radius >= closing[caught].card.width / 2 && neck(closing[caught]) < 12,
               "\(name): the card is a round drop again by the time the island catches it, \(closing[caught].card.width) wide with a \(neck(closing[caught])) neck")
        let emerging = closing.filter { $0.indicators > 0 && $0.indicators < 1 }
        expect(closing[caught].indicators < 0.01 && emerging.count >= 20
               && emerging.contains { $0.indicators > 0.25 && $0.wings < layout.rest.width && $0.card.maxY > layout.rest.height },
               "\(name): the marks travel outward while the drop is merging")
        expect(zip(closing, closing.dropFirst()).allSatisfy { (0...0.07).contains($1.indicators - $0.indicators) },
               "\(name): the marks brighten steadily without flashing")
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
        let fall = stride(from: YearRecapMotion.drop + 0.03, to: YearRecapMotion.drop + 0.58, by: frame).map { YearRecapMotion.opening($0, layout, timeline) }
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
            expect(abs(pose.card.midX) < 0.5, "\(name): the drop never occupies a provider slot, frame \(index)")
            expect(pose.wings >= layout.notch.width - 0.01, "\(name): the island covers the notch, frame \(index)")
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
        for time in stride(from: YearRecapMotion.titleStart + 0.3, through: timeline.compress, by: 1.0 / 30) {
            let pose = YearRecapMotion.opening(time, layout, timeline)
            expect(covers(pose, layout), "\(name): the color fills the screen at \(time)s")
        }
        let film = YearRecapFilmLayout(screen: layout.screen)
        let safe = CGRect(origin: .zero, size: layout.screen).insetBy(dx: 40, dy: 40)
        expect([film.hero, film.heading, film.number, film.tokens, film.calendar].allSatisfy { safe.contains($0) }
               && film.heading.maxY <= film.number.minY + 1 && film.heading.minX == film.number.minX && abs(film.hero.midX - layout.screen.width / 2) < 0.01,
               "\(name): the title and the number fit the screen, one above the other")
        expect(film.tokens.minX == film.number.minX && film.tokens.minY > film.number.maxY,
               "\(name): the token count sits below the value on the same leading edge")
        // On the card the year sits inside 36 pt margins.
        let stage = CGRect(x: -film.heading.width / 2, y: film.heading.minY,
                           width: film.heading.width, height: film.calendar.maxY - film.heading.minY)
        for time in stride(from: timeline.compress, through: timeline.yearEnd, by: 1.0 / 120) {
            let pose = YearRecapMotion.opening(time, layout, timeline)
            let year = YearRecapMotion.mix(stage, pose.content.insetBy(dx: 36, dy: 32), pose.film.gather)
            expect(pose.card.contains(year), "\(name): the closing edges never cut into the year, \(pose.card) \(year) at \(time)s")
        }
        let fold = stride(from: timeline.compress, through: timeline.openDuration, by: 1.0 / 120)
            .map { YearRecapMotion.opening($0, layout, timeline).card.width }
        expect(zip(fold, fold.dropFirst()).allSatisfy { $1 <= $0 + 0.001 }, "\(name): the card never shrinks too far and grows back")
    }

    static func checkPace() {
        expect(YearRecapMotion.pullBack - YearRecapMotion.titleStart > 1.8, "the title has time to rise into view")
        expect(timeline.compress - timeline.sweepEnd >= 2, "the annual total holds before the fold")
        let sparse = YearRecapTimeline(amounts: [nil, 20, nil, 0, nil, 4])
        expect(sparse.cover == 1 && sparse.readings.map(\.month) == [1, 3, 5], "skip empty months but keep an active month without priced tokens")
        expect(sparse.openDuration < timeline.openDuration, "a sparse year takes less time")
        expect(sparse.film(at: sparse.yearEnd).month == 5, "the last reading survives the transition to the year")
        let ranges = [0...0, 0...140, 140...140, 140...152, 152...152, 152...900]
        let sweep = stride(from: YearRecapMotion.sweepStart, to: sparse.arrival, by: 1.0 / 120).map { sparse.film(at: $0) }
        let counts = (sweep + [sparse.film(at: sparse.yearEnd)]).map { $0.tokenCount(in: ranges[$0.to]) }
        expect(counts.first == 0 && counts.last == 900 && zip(counts, counts.dropFirst()).allSatisfy { $0 <= $1 },
               "running tokens climb from zero to the annual total without resetting across gaps")
        expect(sweep.contains { $0.to == 3 && $0.tokenCount(in: ranges[$0.to]) == 146 },
               "tokens advance even while the API value holds through an unpriced month")
        let tie = YearRecapTimeline(amounts: [0, 7, 7])
        expect(tie.cover == 1, "the cover uses the first of two equal peaks")
        let single = YearRecapTimeline(amounts: [nil, 12, nil])
        expect(single.film(at: YearRecapMotion.sweepStart).month == 0 && single.film(at: single.arrival).month == 1,
               "even a single reading gets a climb")
        let gap = YearRecapTimeline(amounts: [1] + Array(repeating: nil, count: 10) + [12])
        for year in [timeline, sparse, gap, single] {
            let frames = stride(from: YearRecapMotion.sweepStart, through: year.arrival, by: 1.0 / 120).map { year.film(at: $0) }
            let speeds = zip(frames, frames.dropFirst()).map { $1.month - $0.month }
            expect(speeds.allSatisfy { $0 > 0 }, "the light never stops at a month or reverses across a gap")
            expect((speeds.first ?? 1) < 0.001 && (speeds.last ?? 1) < 0.001, "the sweep starts and stops gently")
            let active = year.readings.map(\.month)
            expect(frames.first?.month == Double(active[0] - 1), "the light starts at the first active month's leading edge")
            expect(frames.allSatisfy { active.contains($0.from) && active.contains($0.to) }, "only recorded months get captions")
            let rolls = frames.compactMap { frame in active.firstIndex(of: frame.to).map { Double($0) + frame.roll } }
            expect(rolls.first == 0 && rolls.last ?? 0 > Double(active.count) - 0.001
                   && zip(rolls, rolls.dropFirst()).allSatisfy { $1 > $0 && $1 - $0 < 0.04 },
                   "the counter runs continuously from zero through every month and gap")
            expect(year.film(at: year.arrival).roll == 1 && year.film(at: year.yearEnd).roll == 1,
                   "the counter stops at the annual total")
            if active.count == 12 {
                let peak = speeds.firstIndex(of: speeds.max() ?? 0) ?? 0
                expect(peak > speeds.count * 9 / 10 && speeds[peak] > 2.5 * speeds[120],
                       "the sweep picks up speed until the final approach")
                expect(zip(speeds.prefix(peak), speeds.dropFirst()).allSatisfy { $0 < $1 },
                       "crossing a month never resets the acceleration")
                let arrivals = active.compactMap { month in frames.first { $0.month >= Double(month) }?.time }
                expect(arrivals.count >= 11 && (1.10...1.18).contains(arrivals[1] - arrivals[0])
                       && (0.32...0.38).contains(arrivals[10] - arrivals[9]),
                       "the first two months have room to breathe, October to November takes about a third of a second")
            }
        }
    }

    static func checkYear(_ layout: YearRecapLayout) {
        let frames = stride(from: YearRecapMotion.flood, through: timeline.openDuration, by: 1.0 / 120).map {
            YearRecapMotion.opening($0, layout, timeline).film
        }
        for (before, after) in zip(frames, frames.dropFirst()) {
            expect(after.month >= before.month && after.month - before.month < 0.026
                   && after.axis >= before.axis && after.axis - before.axis < 0.03
                   && after.overview >= before.overview && after.overview - before.overview < 0.02,
                   "the year never jumps, \(before) \(after)")
        }
        for reading in timeline.readings {
            let caption = frames.filter { $0.summary == 0 && $0.axis == 1 && $0.caption == reading.month }
            expect(caption.count >= 36 && caption.contains { abs($0.month - Double(reading.month)) < 0.02 },
                   "each caption remains readable while the counter continues")
        }
        expect(frames.filter { $0.axis > 0.05 }.allSatisfy { $0.overview > 0.995 }, "the axis fits before it is visible")
        expect(frames.filter { $0.summary > 0 }.allSatisfy { $0.month == 11 }, "the annual total follows the last reading")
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
            ("flood", YearRecapMotion.flood, { $0.card.width }), ("title", YearRecapMotion.titleStart, { $0.film.title }),
            ("view", YearRecapMotion.pullBack, { $0.film.overview }), ("fold", timeline.compress, { $0.card.width })
        ]
        let layout = YearRecapLayout(rest: CGSize(width: 261, height: 32), notch: CGSize(width: 185, height: 32),
                                     screen: CGSize(width: 1728, height: 1117), card: CGSize(width: 540, height: 675))
        for move in moves {
            let shown = stride(from: move.start, through: move.start + 1.5, by: frame).map { move.shown(YearRecapMotion.opening($0, layout, timeline)) }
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
