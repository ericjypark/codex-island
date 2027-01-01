import CoreGraphics
import Foundation

/// Where things sit on one display. Coordinates start at the top center of the screen.
struct YearRecapLayout: Equatable {
    static let inset: CGFloat = 12
    static let wingInset: CGFloat = 32
    static let controlsHeight: CGFloat = 34

    let rest: CGSize
    let notch: CGSize
    let cardSize: CGSize
    let scale: CGFloat

    init(rest: CGSize, notch: CGSize, screen: CGSize, card: CGSize) {
        self.rest = rest
        self.notch = notch
        cardSize = card
        scale = min(1, (screen.height - notch.height - 8 - Self.controlsHeight - 28 - 40) / card.height)
    }

    var compactWidth: CGFloat { rest.width + 52 }
    var panelWidth: CGFloat { (cardSize.width * scale + Self.inset * 2).rounded() }
    var cardTop: CGFloat { notch.height + 8 }
    var cardBottom: CGFloat { cardTop + cardSize.height * scale }
    var panelHeight: CGFloat { cardBottom + Self.inset }
    var fullHeight: CGFloat { cardBottom + 14 + Self.controlsHeight + 14 }
    private var tileScale: CGFloat { notch.height * 0.7 / cardSize.height }

    func cardScale(_ pose: YearRecapPose) -> CGFloat { YearRecapMotion.mix(tileScale, scale, pose.card) }

    func cardFrame(_ pose: YearRecapPose) -> CGRect {
        let size = CGSize(width: cardSize.width * cardScale(pose), height: cardSize.height * cardScale(pose))
        let center = YearRecapMotion.mix(Self.wingInset - pose.wings / 2, 0, pose.travel)
        let top = YearRecapMotion.mix((notch.height - cardSize.height * tileScale) / 2, cardTop, pose.fall)
        return CGRect(x: center - size.width / 2, y: top, width: size.width, height: size.height)
    }
}

/// Everything the recap draws at one instant. Each pose is a pure function of time, so the
/// motion can be rendered frame by frame and tested without a clock.
struct YearRecapPose: Equatable {
    var mass = 0.0
    var wings: CGFloat
    var top: CGFloat
    var body: CGFloat
    var height: CGFloat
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

    var radius: CGFloat {
        let settled = 14 + 20 * open
        let roundest = settled + 44 * max(0, 4 * open * (1 - open))
        return min(roundest, height * 0.48, body * 0.5)
    }

    static func rest(_ layout: YearRecapLayout) -> Self {
        Self(wings: layout.rest.width, top: layout.rest.width, body: layout.rest.width, height: layout.rest.height)
    }
}

enum YearRecapMotion {
    static let drop = 1.25
    static let yearStart = drop + 0.28
    static let yearDuration = 3.2
    static let yearEnd = yearStart + yearDuration
    static let openDuration = yearEnd + 1.6
    static let closeDuration = 0.80

    static func opening(_ time: Double, _ layout: YearRecapLayout) -> YearRecapPose {
        var pose = YearRecapPose.rest(layout)
        pose.mass = ease(time, 0, 0.12)
        pose.compact = spring(time - 0.22, response: 0.42, damping: 0.72)
        pose.wings = mix(layout.rest.width, layout.compactWidth, spring(time - 0.10, response: 0.42, damping: 0.48))
            - 14 * bump(time, drop - 0.20, drop + 0.10)

        // The bottom edge leads, the sides follow and the shoulders come last, so the
        // black pours out of the notch instead of scaling up.
        pose.top = mix(pose.wings, layout.panelWidth, spring(time - drop - 0.11, response: 0.50, damping: 0.86))
        pose.body = mix(pose.wings, layout.panelWidth, spring(time - drop - 0.03, response: 0.50, damping: 0.76))
        pose.height = mix(layout.rest.height, layout.panelHeight, spring(time - drop, response: 0.50, damping: 0.74))
            + mix(0, layout.fullHeight - layout.panelHeight, spring(time - yearEnd + 0.1, response: 0.46, damping: 0.66))
            + 6 * bump(time, 0.10, 0.40)
        pose.open = clamp(spring(time - drop, response: 0.50, damping: 1))
        pose.fall = spring(time - drop, response: 0.24, damping: 0.90)
        pose.travel = spring(time - drop - 0.07, response: 0.32, damping: 0.90)
        pose.card = spring(time - drop - 0.07, response: 0.50, damping: 0.80)
        pose.cover = 1 - ease(time, drop + 0.16, drop + 0.46)

        pose.progress = clamp((time - yearStart) / yearDuration)
        let played = ease(time, yearEnd - 0.25, yearEnd + 0.05)
        pose.year = pose.compact * (1 - played)
        pose.month = ease(time, yearStart, yearStart + 0.3) * (1 - played)
        pose.controls = spring(time - yearEnd, response: 0.42, damping: 0.74)
        return pose
    }

    /// Runs the same path backwards from wherever the opening was: the card becomes a tile
    /// again, the notch takes the black back, and the island is left as it was found.
    static func closing(_ time: Double, from start: YearRecapPose, _ layout: YearRecapLayout) -> YearRecapPose {
        var pose = start
        let settle = spring(time - 0.42, response: 0.26, damping: 0.74)
        pose.wings = mix(mix(start.wings, layout.compactWidth, ease(time, 0, 0.2)), layout.rest.width, settle)
        pose.top = mix(start.top, pose.wings, spring(time, response: 0.36, damping: 0.78))
        pose.body = mix(start.body, pose.wings, spring(time - 0.04, response: 0.36, damping: 0.78))
        pose.height = max(layout.rest.height,
                          mix(start.height, layout.rest.height, spring(time - 0.05, response: 0.40, damping: 0.88)))
        pose.open = start.open * (1 - clamp(spring(time, response: 0.34, damping: 1)))
        // Smaller first, then back up into the wing, so the notch never cuts the card.
        pose.card = start.card * (1 - spring(time, response: 0.33, damping: 0.95))
        pose.travel = start.travel * (1 - spring(time - 0.05, response: 0.28, damping: 0.95))
        pose.fall = start.fall * (1 - spring(time - 0.18, response: 0.18, damping: 1))
        pose.cover = mix(start.cover, 1, ease(time, 0, 0.16))
        let leaving = 1 - ease(time, 0.42, 0.56)
        pose.compact = start.compact * leaving
        pose.year = max(start.year, start.compact * ease(time, 0.16, 0.30)) * leaving
        pose.month = start.month * (1 - ease(time, 0, 0.1))
        pose.controls = start.controls * (1 - ease(time, 0, 0.07))
        pose.mass = start.mass * (1 - ease(time, closeDuration - 0.24, closeDuration))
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
