import CoreGraphics
import Foundation

/// Where things sit on one display. Coordinates start at the top center of the screen.
struct YearRecapLayout: Equatable {
    static let wingInset: CGFloat = 32
    static let controlsHeight: CGFloat = 34
    private static let gap: CGFloat = 28

    let rest: CGSize
    let notch: CGSize
    let pillSlotWidth: CGFloat
    let screen: CGSize
    let card: CGRect

    init(rest: CGSize, notch: CGSize, screen: CGSize, card: CGSize, pillSlotWidth: CGFloat = 0) {
        self.rest = rest
        self.notch = notch
        self.pillSlotWidth = pillSlotWidth
        self.screen = screen
        let available = screen.height - notch.height - Self.controlsHeight - Self.gap
        let scale = min(1, (available - Self.gap * 2) / card.height)
        let size = CGSize(width: card.width * scale, height: card.height * scale)
        self.card = CGRect(x: -size.width / 2, y: (notch.height + (available - size.height) / 2).rounded(),
                           width: size.width, height: size.height)
    }

    /// The drop grown until the whole display is inside it, and some more, so that it is still moving fast at the corners.
    var flood: CGRect {
        let reach = hypot(screen.width / 2, screen.height - drop.midY) * 1.15
        return CGRect(x: -reach, y: drop.midY - reach, width: reach * 2, height: reach * 2)
    }
    /// What the card shrinks from. Larger than the display, so the edges arrive already moving.
    var stage: CGRect {
        CGRect(x: -screen.width / 2, y: 0, width: screen.width, height: screen.height)
            .insetBy(dx: -screen.width * 0.18, dy: -screen.height * 0.18)
    }
    var compactWidth: CGFloat { rest.width + 52 }
    var controlsCenter: CGFloat { card.maxY + Self.gap + Self.controlsHeight / 2 }
    /// The card while it is small enough to live in the island.
    var tile: CGSize { CGSize(width: notch.height * 0.56, height: notch.height * 0.7) }
    /// The card as a round drop that has just left the island.
    var drop: CGRect { CGRect(x: -34, y: rest.height + 46, width: 68, height: 68) }

    func tileFrame(x: CGFloat) -> CGRect {
        CGRect(x: x - tile.width / 2, y: (notch.height - tile.height) / 2, width: tile.width, height: tile.height)
    }
}

struct YearRecapFilmLayout {
    let hero, heading, number, tokens, calendar: CGRect
    let readout: CGRect
    let axis: CGFloat

    init(screen: CGSize, showsTokenDetail: Bool = true) {
        let w = screen.width, h = screen.height
        let top = showsTokenDetail ? 0.09 : 0.11
        hero = CGRect(x: 0.08 * w, y: 0.105 * h, width: 0.84 * w, height: 0.465 * h)
        heading = CGRect(x: 0.07 * w, y: top * h, width: 0.86 * w, height: 0.044 * h)
        number = CGRect(x: 0.07 * w, y: (top + 0.05) * h, width: 0.86 * w, height: 0.16 * h)
        tokens = CGRect(x: number.minX, y: number.maxY + 0.008 * h, width: min(number.width, 0.28 * h), height: 0.036 * h)
        readout = showsTokenDetail ? tokens : CGRect(x: number.minX, y: number.minY,
                                                      width: min(number.width, 0.68 * h), height: number.height)
        axis = h * 0.73
        calendar = CGRect(x: heading.minX, y: axis + h * 0.03, width: heading.width,
                          height: min(heading.width * 7 / 53, h * 0.18))
    }
}

/// The island and the drop as one liquid: they bulge toward each other when close, share a
/// neck while it can hold, and part on their own when the distance gets too large.
struct YearRecapLiquid: Equatable {
    var island: CGSize
    var drop: CGRect?
    var dropRadius: CGFloat = 0
    /// How far the pull between the two reaches.
    var pull: CGFloat = 0

    /// The distance between the two, along the middle.
    var gap: CGFloat { max((drop?.minY ?? 0) - island.height, 0) }
    var bottom: CGFloat { max(island.height + pull, (drop?.maxY ?? 0) + pull / 4) }

    /// Half the width of the black at this height, or 0 where there is none.
    func halfWidth(at y: CGFloat) -> CGFloat {
        // The edge itself counts, or the black would end a pixel short of the island.
        let edge: CGFloat = 0.001
        guard distance(0, y) < edge else { return 0 }
        var (inside, outside) = (CGFloat(0), max(island.width, drop?.width ?? 0) / 2 + pull)
        for _ in 0..<16 {
            let middle = (inside + outside) / 2
            if distance(middle, y) < edge { inside = middle } else { outside = middle }
        }
        return inside
    }

    private func distance(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        // Runs past the screen edge, where the island has no corners.
        let island = box(x, y, CGRect(x: -island.width / 2, y: -60, width: island.width, height: island.height + 60), 14)
        guard let drop else { return island }
        let other = box(x, y, drop, dropRadius)
        guard pull > 0 else { return min(island, other) }
        let blend = max(pull - abs(island - other), 0) / pull
        return min(island, other) - blend * blend * pull / 4
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ rect: CGRect, _ radius: CGFloat) -> CGFloat {
        let corner = min(radius, rect.width / 2, rect.height / 2)
        let dx = abs(x - rect.midX) - rect.width / 2 + corner
        let dy = abs(y - rect.midY) - rect.height / 2 + corner
        return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - corner
    }
}

/// Everything the recap draws at one instant. Each pose is a pure function of time, so the
/// motion can be rendered frame by frame and tested without a clock.
struct YearRecapPose: Equatable {
    var mass = 0.0
    var liquid: YearRecapLiquid
    /// The colored surface: a tile, then a drop, then the whole screen, then the card.
    var card: CGRect
    /// Where the finished card's contents sit, whatever size the surface is.
    var content: CGRect
    var radius: CGFloat = 4.5
    /// Black still wrapped around the card.
    var rim: CGFloat = 0
    /// The card's own color over its contents, and the logo that stands in for them while it is small.
    var cover = 0.0
    var logo = 1.0
    var compact = 0.0
    var shadow = 0.0
    var introYear = 0.0
    var indicators = 0.0
    var controls = 0.0
    var film = YearRecapFilmPose()
    /// What the card adds to the film once it has landed.
    var progress = 0.0
    /// The card has taken the rest over from the film. Only on the way out, where the switch does not show.
    var whole = false
    /// The real island fades out and in only while the black over it is solid.
    var hidesIsland = false
    var backdrop = false

    var wings: CGFloat { liquid.island.width }
}

struct YearRecapFilmPose: Equatable {
    var time = 0.0
    var title = 0.0
    var overview = 0.0
    var axis = 0.0
    var month = 0.0
    var from = 0
    var to = 0
    /// Fraction of the distance between active months, including the initial climb from zero.
    var roll = 1.0
    var caption: Int { roll < 0.5 ? from : to }
    var summary = 0.0
    var gather = 0.0

    /// Feather the leading edge over one week, stopping at the actual month
    /// boundary so the last days are fully lit before the next reading.
    func dayLight(_ index: Int, in days: Range<Int>) -> Double {
        if index < days.lowerBound { return 1 }
        if index >= days.upperBound { return 0 }
        let position = Double(days.lowerBound) + Double(days.count) * roll
        return YearRecapMotion.ease(position, Double(max(days.lowerBound, index - 3)),
                                    Double(min(days.upperBound, index + 4)))
    }

    func tokenCount(in range: ClosedRange<Int>) -> Int {
        guard roll < 1 else { return range.upperBound }
        return range.lowerBound + Int(Double(range.upperBound - range.lowerBound) * roll)
    }
}

struct YearRecapTimeline {
    struct Reading {
        let month: Int
        let distance: Double
    }

    let readings: [Reading]
    let cover: Int
    private let boost = 0.09
    private var distance: Double { readings.last?.distance ?? 0 }
    private var travel: Double { 0.50 + 0.76 * distance * (1 - boost) }
    var arrival: Double { YearRecapMotion.sweepStart + travel }
    var sweepEnd: Double { arrival + 0.48 }
    var compress: Double { sweepEnd + 2.05 }
    var landed: Double { compress + 1.15 }
    var yearEnd: Double { landed + 1.8 }
    var openDuration: Double { yearEnd + 1.3 }

    init(amounts: [Double?]) {
        let active = amounts.indices.filter { amounts[$0] != nil }
        cover = active.max { (amounts[$0] ?? 0) < (amounts[$1] ?? 0) } ?? 0
        let lead = active.count == 1 ? 1.0 : 0.38
        readings = active.enumerated().map { index, month in
            // Keep the calendar spacing on screen, but give an empty month a quarter of the time.
            let skipped = month - active[0] - index
            return Reading(month: month, distance: lead + Double(index) + 0.25 * Double(skipped))
        }
    }

    /// Shorten the sequence as the light accelerates. Keep several frames per
    /// turn on a 60 Hz display, even in the last third of a second.
    func steps(through month: Int) -> Int {
        guard let index = readings.firstIndex(where: { $0.month == month }) else { return 1 }
        let end = readings[index].distance
        let span = end - (index == 0 ? 0 : readings[index - 1].distance)
        return max(3, Int(((6 - 3 * end / distance) * span).rounded()))
    }

    /// Ease the clock only at takeoff and landing. The light and the counter share this clock.
    private func progress(_ elapsed: Double) -> Double {
        guard elapsed > 0 else { return 0 }
        guard elapsed < travel else { return 1 }
        let ramp = min(0.50, travel / 2)
        let start = max(0, ramp - elapsed)
        let end = max(0, elapsed - (travel - ramp))
        let clock = elapsed - ramp / 2 + (start * start - end * end) / (2 * ramp)
        // Keep the opening pace. The extra distance ramps in after halfway with zero initial slope.
        let phase = clock / (travel - ramp)
        let finish = max(0, (phase - 0.55) / 0.45)
        let paced = YearRecapMotion.mix(phase, finish * finish, boost)
        return YearRecapMotion.zoom(paced, 3.4)
    }

    func film(at time: Double) -> YearRecapFilmPose {
        let progress = progress(time - YearRecapMotion.sweepStart)
        let traveled = distance * progress
        let previous = readings.last { $0.distance <= traveled }
        let next = readings.first { $0.distance > traveled }
        let from = previous?.month ?? next?.month ?? 0
        let to = next?.month ?? from
        let remaining = (next?.distance ?? traveled) - traveled
        let length = (next?.distance ?? traveled) - (previous?.distance ?? 0)
        var position = Double(to) - remaining
        if previous != nil, next != nil {
            // Ease through the extra space in a gap so the light enters and leaves at the same speed.
            let extra = Double(to - from) - length
            position -= extra * YearRecapMotion.ease(remaining, 0, length)
        }
        return YearRecapFilmPose(
            time: max(time - YearRecapMotion.flood, 0),
            title: YearRecapMotion.glide(time - YearRecapMotion.titleStart, 1.45)
                * (1 - YearRecapMotion.ease(time, YearRecapMotion.pullBack, YearRecapMotion.pullBack + 0.65)),
            overview: YearRecapMotion.ease(time, YearRecapMotion.pullBack, YearRecapMotion.sweepStart - 0.40),
            axis: YearRecapMotion.ease(time, YearRecapMotion.sweepStart - 0.46, YearRecapMotion.sweepStart + 0.12),
            month: position, from: from, to: to,
            roll: length > 0 ? YearRecapMotion.clamp(1 - remaining / length) : 1,
            summary: YearRecapMotion.ease(time, sweepEnd, sweepEnd + 0.75))
    }
}

enum YearRecapMotion {
    static let drop = 1.25
    static let pinch = drop + 0.42
    static let flood = pinch + 0.10
    static let titleStart = flood + 0.62
    static let pullBack = titleStart + 1.94
    static let sweepStart = pullBack + 1.55
    static let closeDuration = 0.96
    private static let caught = 0.28
    private static let rim: CGFloat = 10

    static func opening(_ time: Double, _ layout: YearRecapLayout, _ timeline: YearRecapTimeline) -> YearRecapPose {
        let (compress, landed, yearEnd) = (timeline.compress, timeline.landed, timeline.yearEnd)
        // The island rebounds as the drop breaks free, then retracts behind the opening film.
        let gather = ease(time, drop - 0.24, drop)
        let rebound = spring(time - pinch, response: 0.40, damping: 0.46)
        let widen = spring(time - 0.10, response: 0.42, damping: 0.48)
        let width = mix(layout.rest.width, layout.compactWidth, widen) - 58 * (gather - rebound)
        let wings = mix(width, layout.notch.width, ease(time, pinch + 0.06, flood + 0.37))
        let swell = 6 * bump(time, 0.10, 0.40)

        // The drop hangs, then floods the screen. The second move starts before the first is over, so it never stops in the air.
        let hang = glide(time - drop, 0.72)
        let flooding = glide(time - flood, 1.10)
        let open = time - flood
        let tile = layout.tileFrame(x: (YearRecapLayout.wingInset - wings / 2) * (1 - gather))
        let hanging = mix(tile, layout.drop, hang)
        // Both cover the display, so it does not show that one takes over from the other.
        let flooded = time < compress ? mix(hanging, layout.flood, zoom(flooding, layout.flood.width / layout.drop.width)) : layout.stage
        // The color and the figures shrink as one, so nothing is cut off on the way.
        let folded = zoom(glide(time - compress, 1.4), layout.card.width / layout.stage.width)

        let card = mix(flooded, layout.card, folded)
        var pose = YearRecapPose(liquid: YearRecapLiquid(island: CGSize(width: wings, height: layout.rest.height + swell)),
                                 card: card, content: layout.card)
        pose.mass = ease(time, 0, 0.12) * (1 - ease(open, 0.26, 0.42))
        let round = mix(4.5, layout.drop.width / 2, ease(time, drop, drop + 0.19))
        pose.radius = time < compress ? max(round, min(card.width, card.height) / 2 * ease(open, 0, 0.1))
            : 20 * card.width / layout.card.width
        pose.rim = rim * ease(time, drop, drop + 0.10) * (1 - ease(open, 0.04, 0.30))
        if time > drop, pose.rim > 0 {
            pose.wrap(neck: 90 * ease(time, drop, drop + 0.17) * (1 - ease(time, drop + 0.17, pinch)),
                      reach: 1 - ease(time, pinch, pinch + 0.12))
        }
        pose.logo = 1 - ease(open, 0.02, 0.34)
        pose.compact = spring(time - 0.22, response: 0.42, damping: 0.72)
        pose.shadow = ease(time, compress + 0.20, compress + 1.1)
        pose.introYear = pose.compact * (1 - clamp(2.5 * gather))
        pose.controls = spring(time - yearEnd, response: 0.42, damping: 0.74)
        pose.film = timeline.film(at: time)
        pose.film.gather = folded
        pose.progress = clamp((time - landed) / (yearEnd - landed))
        pose.hidesIsland = time >= 0.12
        pose.backdrop = time >= drop + 0.10
        return pose
    }

    /// The card shrinks back to a drop, rises until the island catches it, and the island is
    /// left as it was found. Starts from wherever the opening was.
    static func closing(_ time: Double, from start: YearRecapPose, _ layout: YearRecapLayout) -> YearRecapPose {
        var pose = start
        let hasDropped = start.card.maxY > layout.rest.height
        if hasDropped {
            let shrink = spring(time, response: 0.32, damping: 0.94)
            let rise = spring(time - 0.24, response: 0.36, damping: 0.96)
            pose.card = mix(mix(start.card, layout.drop, shrink), layout.tileFrame(x: 0), rise)
            pose.content = mix(mix(start.content, layout.drop, shrink), layout.tileFrame(x: 0), rise)
            pose.radius = mix(start.radius, layout.drop.width / 2, shrink)
            pose.rim = mix(start.rim, rim, ease(time, 0.03, 0.15)) * (1 - ease(time, 0.44, 0.60))
            let held = start.liquid.pull > 2 * start.liquid.gap
            pose.wrap(neck: 90 * (held ? 1 : ease(time, caught, caught + 0.09)) * (1 - ease(time, 0.48, 0.64)),
                      reach: held ? 1 : ease(time, caught - 0.10, caught))
            pose.liquid.pull = mix(start.liquid.pull, pose.liquid.pull, ease(time, 0, 0.12))
        }
        // Contact pushes the sides apart. The marks travel with them and settle before the window handoff.
        let spread = ease(time, caught - 0.06, caught + (layout.pillSlotWidth > 0 ? 0.16 : 0.20))
        let rebound = bump(time, caught + 0.14, caught + 0.44)
        pose.liquid.island = CGSize(
            width: mix(start.wings, layout.rest.width, spread) + 12 * rebound,
            height: mix(start.liquid.island.height, layout.rest.height, ease(time, 0, 0.2)))
        pose.indicators = ease(time, caught, caught + 0.22)
        // The film has been still for a while by now, and waking it up would stall the first frames.
        pose.whole = start.film.gather == 1
        pose.cover = mix(start.cover, 1, ease(time, 0, 0.09))
        pose.logo = mix(start.logo, 1, ease(time, 0.05, 0.17))
        // Cancelling before the drop leaves the tile in the left mark's slot.
        pose.compact = start.compact * (1 - (hasDropped ? ease(time, 0.50, 0.64) : ease(time, 0, caught)))
        pose.shadow = start.shadow * (1 - ease(time, 0, 0.18))
        pose.introYear = start.introYear * (1 - ease(time, 0, 0.1))
        pose.controls = start.controls * (1 - ease(time, 0, 0.1))
        let catchUp = ease(time, 0, start.hidesIsland ? 0.22 : 0.05)
        pose.mass = mix(start.mass, 1, catchUp) * (1 - ease(time, closeDuration - 0.22, closeDuration))
        pose.hidesIsland = (start.hidesIsland || time >= 0.06) && time < closeDuration - 0.48
        pose.backdrop = false
        return pose
    }

    /// For moves that nothing pushed. A spring is at full speed within a few frames, which feels
    /// right under a finger but looks like a jolt here. This gathers speed first, then lands without overshooting.
    static func glide(_ time: Double, _ duration: Double) -> Double {
        let phase = 10 * time / duration
        guard phase > 0 else { return 0 }
        guard phase < 20 else { return 1 }
        return 1 - exp(-phase) * (1 + phase + phase * phase / 2 + phase * phase * phase / 6)
    }

    /// Growing from 10 to 20 looks as fast as growing from 100 to 200, so an even zoom multiplies
    /// the size rather than adding to it.
    static func zoom(_ amount: Double, _ ratio: Double) -> Double { (pow(ratio, amount) - 1) / (ratio - 1) }

    static func spring(_ time: Double, response: Double, damping: Double) -> Double {
        guard time > 0 else { return 0 }
        // Settles exactly, so the card comes to rest on whole pixels.
        guard time < response * 3 else { return 1 }
        let frequency = 2 * Double.pi / response
        let decay = exp(-damping * frequency * time)
        guard damping < 1 else { return 1 - decay * (1 + frequency * time) }
        let damped = frequency * (1 - damping * damping).squareRoot()
        return 1 - decay * (cos(damped * time) + damping * frequency / damped * sin(damped * time))
    }

    static func ease(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let position = clamp((time - start) / (end - start))
        return position * position * (3 - 2 * position)
    }

    private static func bump(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let wave = sin(.pi * clamp((time - start) / (end - start)))
        return wave * wave
    }

    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    // Exact at both ends, unlike adding the difference.
    static func mix(_ from: CGFloat, _ to: CGFloat, _ amount: Double) -> CGFloat { from * (1 - amount) + to * amount }

    static func mix(_ from: CGRect, _ to: CGRect, _ amount: Double) -> CGRect {
        edges(width: mix(from.width, to.width, amount), middle: mix(from.midX, to.midX, amount),
              top: mix(from.minY, to.minY, amount), bottom: mix(from.maxY, to.maxY, amount))
    }

    private static func edges(width: CGFloat, middle: CGFloat, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: middle - width / 2, y: top, width: width, height: bottom - top)
    }
}

private extension YearRecapPose {
    /// Sets the pull that makes the neck this wide: the two shapes touch when it is twice the
    /// gap, and the rest follows from the curve of the drop. A reach below 1 lets them part.
    mutating func wrap(neck: CGFloat, reach: CGFloat) {
        liquid.drop = card.insetBy(dx: -rim, dy: -rim)
        liquid.dropRadius = radius + rim
        liquid.pull = 2 * liquid.gap * reach + neck * neck / 176
    }
}
