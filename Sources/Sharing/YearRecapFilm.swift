import SwiftUI

/// The parts of the card that play across the whole screen before they settle on it.
enum YearRecapSlot { case title, headline, flow, days }

struct YearRecapSlots: PreferenceKey {
    static var defaultValue: [YearRecapSlot: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [YearRecapSlot: Anchor<CGRect>], nextValue: () -> [YearRecapSlot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func recapSlot(_ slot: YearRecapSlot) -> some View {
        anchorPreference(key: YearRecapSlots.self, value: .bounds) { [slot: $0] }
    }
}

/// The year across the whole screen. Everything is drawn at the size it is shown, not scaled
/// up, and ends exactly where the card draws the same thing.
struct YearRecapFilm: View {
    let pose: YearRecapFilmPose
    let card: WeeklyUsageCard
    let slots: [YearRecapSlot: CGRect]
    /// How large the card is on the screen.
    let cardScale: CGFloat

    var body: some View {
        Canvas { context, size in
            guard let title = slots[.title], let headline = slots[.headline], let flow = slots[.flow], let days = slots[.days]
            else { return }
            let stage = YearRecapFilmLayout(screen: size, days: CGSize(width: days.width / cardScale, height: days.height / cardScale))
            drawTitle(in: context, stage, size, slot: title)
            // Drawn from the start, because the first drawing is slow and nothing moves yet.
            var figures = context
            figures.opacity = max(pose.figures, 0.002)
            figures.translateBy(x: 0, y: size.height * 0.04 * (1 - pose.figures))
            drawChart(in: figures, from: stage.flow, to: flow) {
                WeeklyValueFlow(snapshot: card.snapshot, theme: card.theme, metric: card.metric, sweep: pose.sweep).draw(in: &$0, size: $1)
            }
            drawChart(in: figures, from: stage.days, to: days) {
                WeeklyContributionChart(snapshot: card.snapshot, theme: card.theme, sweep: pose.sweep).draw(in: &$0, size: $1)
            }
            drawHeadline(in: figures, stage, slot: headline)
        }
        .accessibilityHidden(true)
    }

    private func drawChart(in context: GraphicsContext, from stage: CGRect, to slot: CGRect,
                           draw: (inout GraphicsContext, CGSize) -> Void) {
        let frame = YearRecapMotion.mix(stage, slot, pose.gather)
        let scale = frame.width / (slot.width / cardScale)
        var context = context
        context.translateBy(x: frame.minX, y: frame.minY)
        context.scaleBy(x: scale, y: scale)
        draw(&context, CGSize(width: frame.width / scale, height: frame.height / scale))
    }

    private func drawTitle(in context: GraphicsContext, _ stage: YearRecapFilmLayout, _ size: CGSize, slot: CGRect) {
        let text = context.resolve(card.title.foregroundColor(card.theme.foreground))
        let natural = text.measure(in: CGSize(width: 10_000, height: 10_000))
        let large = min(size.width * 0.62 / natural.width, size.height * 0.16 / natural.height)
        let middle = Placement(x: (size.width - natural.width * large) / 2, y: size.height * 0.48, scale: large)
        let above = Placement(x: stage.days.minX, y: stage.titleMiddle, scale: stage.titleHeight / natural.height)
        let place = middle.mixed(with: above, YearRecapMotion.zoom(pose.rise, above.scale / large))
            .mixed(with: Placement(slot, natural: natural, scale: cardScale), pose.gather)
        var context = context
        context.opacity = pose.title
        if pose.title < 1 { context.addFilter(.blur(radius: 14 * (1 - pose.title))) }
        place.apply(to: &context)
        context.draw(text, at: .zero, anchor: .leading)
    }

    private func drawHeadline(in context: GraphicsContext, _ stage: YearRecapFilmLayout, slot: CGRect) {
        func pieces(_ sweep: Double) -> [(text: GraphicsContext.ResolvedText, size: CGSize)] {
            card.headline(through: sweep).map {
                // Equal digits keep the number from shaking while it counts. The card's own take over on the move.
                let text = context.resolve((pose.gather < 0.3 ? $0.monospacedDigit() : $0).foregroundColor(card.theme.foreground))
                return (text, text.measure(in: CGSize(width: 10_000, height: 10_000)))
            }
        }
        let total = pieces(1)
        let natural = CGSize(width: total.map(\.size.width).reduce(WeeklyUsageCard.headlineSpacing * CGFloat(total.count - 1), +),
                             height: total.map(\.size.height).max() ?? 1)
        let large = min(stage.headlineSize.width / natural.width, stage.headlineSize.height / natural.height)
        var context = context
        Placement(x: stage.days.minX, y: stage.headlineMiddle, scale: large)
            .mixed(with: Placement(slot, natural: natural, scale: cardScale), pose.gather)
            .apply(to: &context)
        _ = pieces(pose.sweep).reduce(CGFloat(0)) { x, piece in
            context.draw(piece.text, at: CGPoint(x: x, y: 0), anchor: .leading)
            return x + piece.size.width + WeeklyUsageCard.headlineSpacing
        }
    }

    /// The left end of a line of text, halfway up.
    private struct Placement {
        let x, y, scale: CGFloat

        init(x: CGFloat, y: CGFloat, scale: CGFloat) { (self.x, self.y, self.scale) = (x, y, scale) }

        /// On the card, where a long line may have been shrunk to fit.
        init(_ slot: CGRect, natural: CGSize, scale: CGFloat) {
            self.init(x: slot.minX, y: slot.midY, scale: min(scale, slot.width / natural.width))
        }

        func mixed(with other: Self, _ amount: Double) -> Self {
            Self(x: YearRecapMotion.mix(x, other.x, amount), y: YearRecapMotion.mix(y, other.y, amount),
                 scale: YearRecapMotion.mix(scale, other.scale, amount))
        }

        func apply(to context: inout GraphicsContext) {
            context.translateBy(x: x, y: y)
            context.scaleBy(x: scale, y: scale)
        }
    }
}
