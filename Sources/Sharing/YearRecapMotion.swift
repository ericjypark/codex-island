import CoreGraphics
import Foundation

/// Where things sit on one display. Coordinates start at the top center of the screen.
struct YearRecapLayout: Equatable {
    static let wingInset: CGFloat = 32
    static let controlsHeight: CGFloat = 34
    static let gap: CGFloat = 28
    private static let inset: CGFloat = 12

    let rest: CGSize
    let notch: CGSize
    let cardSize: CGSize
    let scale: CGFloat
    let cardTop: CGFloat

    init(rest: CGSize, notch: CGSize, screen: CGSize, card: CGSize) {
        self.rest = rest
        self.notch = notch
        cardSize = card
        let available = screen.height - notch.height - Self.controlsHeight - Self.gap
        scale = min(1, (available - Self.gap * 2) / card.height)
        cardTop = (notch.height + (available - card.height * scale) / 2).rounded()
    }

    var compactWidth: CGFloat { rest.width + 52 }
    var cardBottom: CGFloat { cardTop + cardSize.height * scale }
    var controlsCenter: CGFloat { cardBottom + Self.gap + Self.controlsHeight / 2 }
    /// The black at its largest, just before it lets go of the card.
    var pourSize: CGSize { CGSize(width: cardSize.width * scale + Self.inset * 2, height: cardBottom + Self.inset) }
    private var tileScale: CGFloat { notch.height * 0.7 / cardSize.height }

    func cardScale(_ pose: YearRecapPose) -> CGFloat { YearRecapMotion.mix(tileScale, scale, pose.card) }

    func cardFrame(_ pose: YearRecapPose) -> CGRect {
        let size = CGSize(width: cardSize.width * cardScale(pose), height: cardSize.height * cardScale(pose))
        let center = YearRecapMotion.mix(Self.wingInset - pose.wings / 2, 0, pose.travel)
        let top = YearRecapMotion.mix((notch.height - cardSize.height * tileScale) / 2, cardTop, pose.fall)
        return CGRect(x: center - size.width / 2, y: top, width: size.width, height: size.height)
    }
}

/// A piece of the black: one width at the top, another below, joined by curved shoulders.
struct YearRecapDrop: Equatable {
    var y: CGFloat = 0
    var top: CGFloat
    var body: CGFloat
    var bottom: CGFloat
    var radius: CGFloat = 14
    /// Where it flares out to meet the screen edge.
    var ear: CGFloat = 0
    /// How far down the shoulders end, when something other than the widths decides it.
    var shoulderLimit = CGFloat.infinity

    var corner: CGFloat { min(radius, (bottom - y) * 0.48, body * 0.5) }
    var shoulder: CGFloat { max(y + ear, min(bottom - corner, y + 40 + abs(body - top) * 0.7, shoulderLimit)) }
}

/// Everything the recap draws at one instant. Each pose is a pure function of time, so the
/// motion can be rendered frame by frame and tested without a clock.
struct YearRecapPose: Equatable {
    var mass = 0.0
    var wings: CGFloat
    var island: YearRecapDrop
    /// The two halves of the neck between the island and the card, once the notch lets go of it.
    var neck: [YearRecapDrop] = []
    var open = 0.0
    /// The tile turning into the card: down out of the notch, across to the center, up to size.
    var fall = 0.0
    var travel = 0.0
    var card = 0.0
    /// The logo that stands in for the card's contents while it is small.
    var cover = 1.0
    var compact = 0.0
    var year = 0.0
    var month = 0.0
    var controls = 0.0
    var progress = 0.0
    var released = 0.0
    /// The real island fades out and in only while the black over it is solid.
    var hidesIsland = false
    var backdrop = false

    static func rest(_ layout: YearRecapLayout) -> Self {
        Self(wings: layout.rest.width, island: YearRecapDrop(top: layout.rest.width, body: layout.rest.width, bottom: layout.rest.height))
    }
}

enum YearRecapMotion {
    static let drop = 1.25
    static let release = drop + 0.40
    static let pinch = release + 0.17
    static let yearStart = drop + 0.36
    static let yearDuration = 3.2
    static let yearEnd = yearStart + yearDuration
    static let openDuration = yearEnd + 1.3
    static let closeDuration = 0.84

    static func opening(_ time: Double, _ layout: YearRecapLayout) -> YearRecapPose {
        var pose = YearRecapPose.rest(layout)
        let played = ease(time, yearEnd - 0.30, yearEnd - 0.05)
        pose.mass = ease(time, 0, 0.12) * (1 - ease(time, yearEnd + 0.04, yearEnd + 0.22))
        pose.compact = spring(time - 0.22, response: 0.42, damping: 0.72)
        pose.wings = mix(layout.rest.width, layout.compactWidth,
                         spring(time - 0.10, response: 0.42, damping: 0.48) - spring(time - yearEnd + 0.20, response: 0.30, damping: 0.82))
            - 14 * bump(time, drop - 0.20, drop + 0.10)

        pose.open = clamp(spring(time - drop, response: 0.50, damping: 1)) * (1 - ease(time, release - 0.12, release))
        pose.released = clamp(spring(time - pinch, response: 0.44, damping: 1))
        if time < release {
            pose.island = pour(time, pose, layout)
            pose.island.bottom += 6 * bump(time, 0.10, 0.40)
        } else {
            (pose.island, pose.neck) = split(time, pose, layout)
        }

        // Dips as the neck breaks, as if it had been holding the card up.
        pose.fall = spring(time - drop, response: 0.34, damping: 0.90) + 0.06 * bump(time, pinch - 0.02, pinch + 0.34)
        pose.travel = spring(time - drop - 0.07, response: 0.32, damping: 0.90)
        pose.card = spring(time - drop - 0.07, response: 0.50, damping: 0.80)
        pose.cover = 1 - ease(time, drop + 0.20, drop + 0.50)

        pose.progress = clamp((time - yearStart) / yearDuration)
        pose.year = pose.compact * (1 - played)
        pose.month = ease(time, yearStart + 0.1, yearStart + 0.4) * (1 - played)
        pose.controls = spring(time - yearEnd, response: 0.42, damping: 0.74)
        pose.hidesIsland = time >= 0.12 && time < yearEnd - 0.20
        pose.backdrop = time >= drop
        return pose
    }

    /// The black runs out of the notch bottom edge first, with the card inside it.
    private static func pour(_ time: Double, _ pose: YearRecapPose, _ layout: YearRecapLayout) -> YearRecapDrop {
        let open = clamp(spring(time - drop, response: 0.50, damping: 1))
        return YearRecapDrop(
            top: pose.wings,
            body: mix(pose.wings, layout.pourSize.width, spring(time - drop - 0.04, response: 0.48, damping: 0.80)),
            bottom: mix(layout.rest.height, layout.pourSize.height, spring(time - drop, response: 0.50, damping: 0.78)),
            radius: 14 + 18 * open + 44 * max(0, 4 * open * (1 - open)),
            ear: 10 * open, shoulderLimit: layout.cardTop - 10)
    }

    /// The neck thins until it breaks. Then the upper half springs back into the island and the
    /// lower half sinks behind the card.
    private static func split(_ time: Double, _ pose: YearRecapPose, _ layout: YearRecapLayout) -> (YearRecapDrop, [YearRecapDrop]) {
        let full = pour(time, pose, layout)
        let thinning = clamp((time - release) / (pinch - release))
        let waist = mix(pose.wings, 6, pow(thinning, 1.5))
        let waistY = mix(full.ear, layout.rest.height + (layout.cardTop - layout.rest.height) * 0.42, ease(thinning, 0, 0.8))
        let snap = spring(time - pinch, response: 0.24, damping: 0.90)
        let hide = spring(time - release, response: 0.30, damping: 1)

        let island = YearRecapDrop(top: pose.wings, body: pose.wings, bottom: layout.rest.height, ear: full.ear * (1 - thinning))
        let drip = max(0, mix(waistY - layout.rest.height + min(14, waist / 2), 0, spring(time - pinch, response: 0.18, damping: 0.90)))
        let upper = YearRecapDrop(
            y: layout.rest.height - 14, top: pose.wings - 2, body: mix(waist, 22, snap),
            bottom: layout.rest.height - 1 + drip, radius: min(14, drip * 0.5))
        let lower = YearRecapDrop(
            y: mix(waistY, layout.cardTop + 22, snap),
            top: mix(waist, 12, snap),
            body: mix(full.body, layout.cardSize.width * layout.scale - 6, hide),
            bottom: mix(full.bottom, layout.cardBottom - 6, hide),
            radius: full.radius,
            shoulderLimit: mix(mix(full.shoulder, layout.cardTop + 10, ease(thinning, 0, 1)), layout.cardTop + 30, snap))
        return (island, [upper, lower])
    }

    /// The black reaches out of the notch again, takes the card back as a tile, and leaves the
    /// island as it was found. Starts from wherever the opening was.
    static func closing(_ time: Double, from start: YearRecapPose, _ layout: YearRecapLayout) -> YearRecapPose {
        var pose = start
        let settle = spring(time - 0.46, response: 0.26, damping: 0.74)
        let reach = pow(bump(time, 0.03, 0.45), 1.4) * (1 - start.open)
        pose.wings = mix(mix(start.wings, layout.compactWidth, ease(time, 0, 0.2)), layout.rest.width, settle)
        pose.neck = []
        pose.island.top = pose.wings
        pose.island.body = mix(start.island.body, pose.wings, spring(time - 0.04, response: 0.36, damping: 0.78)) + 90 * reach
        pose.island.bottom = max(layout.rest.height, mix(start.island.bottom, layout.rest.height,
                                                        spring(time - 0.05, response: 0.40, damping: 0.88))) + 180 * reach
        pose.open = max(start.open * (1 - clamp(spring(time, response: 0.34, damping: 1))), 0.5 * reach)
        pose.island.radius = max(mix(start.island.radius, 14, ease(time, 0, 0.4)), 14 + 40 * reach)
        pose.island.ear = 10 * pose.open
        pose.released = start.released * (1 - ease(time, 0, 0.2))
        // Smaller first, then back up into the wing, so the notch never cuts the card.
        pose.card = start.card * (1 - spring(time, response: 0.33, damping: 0.95))
        pose.travel = start.travel * (1 - spring(time - 0.05, response: 0.28, damping: 0.95))
        pose.fall = start.fall * (1 - spring(time - 0.10, response: 0.28, damping: 1))
        pose.cover = mix(start.cover, 1, ease(time, 0, 0.16))
        let leaving = 1 - ease(time, 0.46, 0.60)
        pose.compact = start.compact * leaving
        pose.year = max(start.year, start.compact * ease(time, 0.16, 0.30)) * leaving
        pose.month = start.month * (1 - ease(time, 0, 0.1))
        pose.controls = start.controls * (1 - ease(time, 0, 0.1))
        pose.mass = mix(start.mass, 1, ease(time, 0, 0.05)) * (1 - ease(time, closeDuration - 0.24, closeDuration))
        pose.hidesIsland = (start.hidesIsland || time >= 0.06) && time < closeDuration - 0.46
        pose.backdrop = false
        return pose
    }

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
        sin(.pi * clamp((time - start) / (end - start)))
    }

    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    static func mix(_ from: CGFloat, _ to: CGFloat, _ amount: Double) -> CGFloat { from + (to - from) * amount }
}
