import AppKit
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

/// What the recap draws of a year, worked out once instead of for every frame.
struct YearRecapYear {
    struct Month {
        let start: Date
        let amount: Double
        let label: String
        /// How much of the year is over at its end.
        let end: Double
    }
    let months: [Month]
    let busiest: Int?
    let skyline: YearRecapSkylineRenderer?
    /// The color of the card.
    let color: SIMD3<Float>

    init(card: WeeklyUsageCard) {
        let (snapshot, metric, theme) = (card.snapshot, card.metric, card.theme)
        let providers = snapshot.rankedProviders(for: metric).map(\.provider)
        let days = snapshot.months.map { snapshot.days[$0] }
        let amounts = days.map { days in providers.map { provider in days.reduce(0) { $0 + $1.value(for: provider, metric: metric) } } }
        months = zip(days, amounts).map { days, amounts in
            let amount = amounts.reduce(0, +)
            let tokens = WeeklyUsageSnapshot.compactTokens(Int(amount))
            return Month(start: days[days.startIndex].date, amount: amount,
                         label: metric == .apiValue ? card.quote.short(usd: amount) : tokens.value + tokens.unit,
                         end: Double(days.endIndex) / Double(snapshot.days.count))
        }
        let most = months.map(\.amount).max()
        busiest = months.firstIndex { $0.amount > 0 && $0.amount == most }
        color = SIMD3(theme.background)
        skyline = YearRecapSkylineRenderer(paint: amounts.map { Self.paint(zip(providers, $0), theme, over: SIMD3(theme.background)) })
    }

    /// The providers of a month on top of each other in the order of the card's curve, deeper in color toward the water.
    private static func paint(_ amounts: some Sequence<(IslandProvider, Double)>, _ theme: WeeklyCardTheme, over background: SIMD3<Float>) -> [SIMD3<Float>] {
        let used = amounts.filter { $0.1 > 0 }
        let total = used.reduce(0) { $0 + $1.1 }
        let tops = used.reduce(into: [Double]()) { $0.append(($0.last ?? 0) + $1.1 / total) }
        return (0..<512).map { row in
            let height = 1 - (Double(row) + 0.5) / 512
            return zip(used, tops).enumerated().reduce(background) { below, item in
                let (index, ((provider, _), _)) = item
                let shade = SIMD4(theme.shade(for: provider, strength: 0.45 + 0.55 * height))
                // They run into each other a little where they meet.
                let shown = index == 0 ? 1 : YearRecapMotion.ease(height, tops[index - 1] - 0.006, tops[index - 1] + 0.006)
                let color = background + (SIMD3(shade.x, shade.y, shade.z) - background) * shade.w
                return below + (color - below) * Float(shown)
            }
        }
    }
}

private extension SIMD4<Float> {
    init(_ color: Color) {
        let color = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), Float(color.alphaComponent))
    }
}

private extension SIMD3<Float> {
    init(_ color: Color) {
        let color = SIMD4<Float>(color)
        self.init(color.x, color.y, color.z)
    }
}

/// The year across the whole screen. Everything is drawn at the size it is shown, not scaled
/// up, and ends exactly where the card draws the same thing.
struct YearRecapFilm: View {
    let pose: YearRecapPose
    let year: YearRecapYear
    let card: WeeklyUsageCard
    let slots: [YearRecapSlot: CGRect]
    /// How large the card is on the screen.
    let cardScale: CGFloat
    @Environment(\.displayScale) private var displayScale

    private var film: YearRecapFilmPose { pose.film }
    fileprivate static let endless = CGSize(width: 10_000, height: 10_000)

    var body: some View {
        GeometryReader { geometry in
            if let title = slots[.title], let headline = slots[.headline], let flow = slots[.flow], let days = slots[.days] {
                let chart = WeeklyContributionChart(snapshot: card.snapshot, theme: card.theme)
                let places = chart.months(in: CGSize(width: days.width / cardScale, height: days.height / cardScale))
                let skyline = YearRecapSkyline(film, amounts: year.months.map(\.amount), screen: geometry.size, curve: flow, blocks: places.map {
                    CGRect(x: days.minX + $0.block.minX * cardScale, y: days.minY + $0.block.minY * cardScale,
                           width: $0.block.width * cardScale, height: $0.block.height * cardScale)
                }, scale: cardScale)
                ZStack {
                    YearRecapSkylineView(renderer: year.skyline, scene: scene(skyline, in: geometry.size))
                    Canvas { context, size in
                        let layout = YearRecapFilmLayout(screen: size)
                        drawCharts(in: context, flow: flow, days: days)
                        drawMonths(in: context, skyline, flow: flow, names: places.map {
                            CGPoint(x: days.minX + $0.name.x * cardScale, y: days.minY + $0.name.y * cardScale)
                        })
                        drawLegend(in: context, layout)
                        drawTitle(in: context, layout, slot: title)
                        drawNumber(in: context, layout, slot: headline)
                    }
                    .clipShape(YearRecapSurface(frame: pose.card, radius: pose.radius))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func scene(_ skyline: YearRecapSkyline, in size: CGSize) -> YearRecapSkylineRenderer.Scene? {
        // Drawn once before it is needed, because the first drawing is slow.
        guard film.time == 0 || film.settle < 1 else { return nil }
        func vector(_ values: Double...) -> SIMD4<Float> { SIMD4(values.map(Float.init)) }
        let light = YearRecapMotion.ease(film.time, 0.1, 1.2) * (1 - film.gather)
        return YearRecapSkylineRenderer.Scene(
            place: .init(screen: vector(size.width, size.height, displayScale, film.time),
                         surface: vector(size.width / 2 + pose.card.midX, pose.card.midY, pose.card.width / 2, pose.card.height / 2),
                         color: SIMD4(year.color, Float(light)),
                         finish: vector(max(pose.radius, 0), 1 - film.gather, skyline.plot.ground, film.playing ? 1 - film.gather : 0),
                         blur: film.playing ? 0 : Float(size.height * 0.012)),
            towers: skyline.towers.map {
                .init(frame: vector($0.frame.midX, $0.frame.minY, $0.frame.width / 2, $0.frame.maxY),
                      look: vector($0.radius, $0.light, $0.fresh, film.turn))
            })
    }

    private func drawCharts(in context: GraphicsContext, flow: CGRect, days: CGRect) {
        guard film.settle > 0 else { return }
        draw(in: context, flow) {
            WeeklyValueFlow(snapshot: card.snapshot, theme: card.theme, metric: card.metric,
                            sweep: YearRecapMotion.ease(film.settle, 0, 1)).draw(in: &$0, size: $1)
        }
        draw(in: context, days) {
            WeeklyContributionChart(snapshot: card.snapshot, theme: card.theme,
                                    sweep: YearRecapMotion.ease(film.settle, 0, 0.85)).draw(in: &$0, size: $1)
        }
    }

    private func draw(in context: GraphicsContext, _ slot: CGRect, chart: (inout GraphicsContext, CGSize) -> Void) {
        var context = context
        context.opacity = YearRecapMotion.ease(film.settle, 0, 0.25)
        context.translateBy(x: slot.minX, y: slot.minY)
        context.scaleBy(x: cardScale, y: cardScale)
        chart(&context, CGSize(width: slot.width / cardScale, height: slot.height / cardScale))
    }

    /// The name of each month below its tower, and what was used in it above.
    private func drawMonths(in context: GraphicsContext, _ skyline: YearRecapSkyline, flow: CGRect, names: [CGPoint]) {
        guard film.playing, film.settle < 1 else { return }
        let chart = WeeklyContributionChart(snapshot: card.snapshot, theme: card.theme)
        let (plot, step) = (skyline.plot, skyline.plot.step)
        for (index, month) in year.months.enumerated() {
            let age = film.month - Double(index)
            let here = YearRecapMotion.ease(age, 0, 0.35)
            let current = max(here * (1 - YearRecapMotion.ease(age, 1, 1.5)), index == year.busiest ? film.peak : 0)

            let name = context.resolve(chart.name(ofMonthStarting: month.start))
            let scale = YearRecapMotion.mix(min(step * 0.155, pose.content.height * 0.05) / 10, cardScale, film.gather)
            var below = context
            below.opacity = film.axis * YearRecapMotion.mix(0.45 + 0.35 * here + 0.20 * current, 1, film.gather)
                * (1 - YearRecapMotion.ease(film.settle, 0, 0.25))
            // Centered on its tower, and on the card from the first day of the month.
            let offset = names[index].x - flow.minX - (CGFloat(index) + 0.5) * flow.width / 12
            below.translateBy(x: plot.middle(of: index) + YearRecapMotion.mix(-name.measure(in: Self.endless).width * scale / 2, offset, film.gather),
                              y: plot.ground + YearRecapMotion.mix(step * 0.11, names[index].y - flow.maxY, film.gather))
            below.scaleBy(x: scale, y: scale)
            below.draw(name, at: .zero, anchor: .topLeading)

            guard month.amount > 0, here > 0 else { continue }
            let amount = context.resolve(Text(month.label).font(.system(size: 20, weight: .medium, design: .rounded)).foregroundColor(card.theme.foreground))
            let size = min(min(step * 0.165, pose.content.height * 0.055) * (1 + 0.2 * current) / 20, step * 0.86 / amount.measure(in: Self.endless).width)
            var above = context
            above.opacity = here * (0.6 + 0.4 * current) * (1 - 0.5 * film.peak * (1 - current)) * (1 - YearRecapMotion.ease(film.gather, 0, 0.35))
            above.translateBy(x: plot.middle(of: index), y: skyline.towers[index].frame.minY - 7 * size)
            above.scaleBy(x: size, y: size)
            above.draw(amount, at: .zero, anchor: .bottom)
        }
    }

    /// Whose color is whose.
    private func drawLegend(in context: GraphicsContext, _ layout: YearRecapFilmLayout) {
        var context = context
        context.opacity = film.axis * (1 - YearRecapMotion.ease(film.gather, 0, 0.35))
        guard context.opacity > 0 else { return }
        let (size, line) = (layout.heading.height * 0.40, layout.heading.midY)
        var x = layout.legend
        for item in card.snapshot.rankedProviders(for: card.metric).reversed() {
            let name = context.resolve(Text(item.provider.name).font(.system(size: size, weight: .medium)).foregroundColor(card.theme.secondary))
            context.draw(name, at: CGPoint(x: x, y: line), anchor: .trailing)
            x -= name.measure(in: Self.endless).width + size * 0.95
            context.fill(Path(ellipseIn: CGRect(x: x, y: line - size * 0.27, width: size * 0.54, height: size * 0.54)), with: .color(card.theme.color(for: item.provider)))
            x -= size * 1.5
        }
    }

    private func drawTitle(in context: GraphicsContext, _ layout: YearRecapFilmLayout, slot: CGRect) {
        guard film.words > 0 else { return }
        func style(_ text: String) -> GraphicsContext.ResolvedText { context.resolve(card.styledTitle(text).foregroundColor(card.theme.foreground)) }
        func width(_ text: String) -> CGFloat { style(text).measure(in: Self.endless).width }
        let natural = style(card.titleText).measure(in: Self.endless)
        let heading = Placement(filling: layout.heading, natural: natural)
        let hero = Placement(filling: layout.hero, natural: natural, centered: true)
        var context = context
        hero.mixed(with: heading, YearRecapMotion.zoom(film.rise, heading.scale / hero.scale))
            .mixed(with: Placement(slot, natural: natural, scale: cardScale), film.gather)
            .apply(to: &context)
        let words = card.titleText.split(separator: " ").map(String.init)
        for (index, word) in words.enumerated() {
            let clear = YearRecapMotion.glide(film.words - 0.16 * Double(index), 1.1)
            guard clear > 0 else { continue }
            var part = context
            part.opacity = clear
            if clear < 1 { part.addFilter(.blur(radius: 26 * (1 - clear))) }
            part.draw(style(word), at: CGPoint(x: width(words[...index].joined(separator: " ")) - width(word), y: natural.height * 0.10 * (1 - clear)),
                      anchor: .leading)
        }
    }

    // MARK: - The total

    private func drawNumber(in context: GraphicsContext, _ layout: YearRecapFilmLayout, slot: CGRect) {
        func line(_ month: Int) -> NumberLine {
            NumberLine(card.headline(through: month == 0 ? 0 : year.months[month - 1].end), in: context)
        }
        let total = line(12)
        let month = film.counted.rounded(.down)
        let now = month == 12 ? total : line(Int(month))
        var context = context
        // Drawn from the start, because the first drawing is slow and nothing moves yet.
        context.opacity = max(YearRecapMotion.ease(film.rise, 0.45, 1), 0.002)
        Placement(filling: layout.number, natural: total.size)
            .mixed(with: Placement(slot, natural: total.size, scale: cardScale), film.gather)
            .apply(to: &context)
        if film.counted > month {
            now.draw(in: context, becoming: line(Int(month) + 1), film.counted - month)
        } else {
            now.draw(in: context)
        }
    }

    /// The total as the card writes it, one character at a time.
    private struct NumberLine {
        private struct Glyph {
            let character: Character
            let text: GraphicsContext.ResolvedText
            let origin: CGPoint
        }
        let size: CGSize
        /// By their place in the number, so that the same place can be found in a longer one.
        private let glyphs: [Int: Glyph]

        init(_ pieces: [AttributedString], in context: GraphicsContext) {
            func measure(_ part: AttributedString) -> CGSize { context.resolve(Text(part)).measure(in: YearRecapFilm.endless) }
            var (glyphs, width, height) = ([Glyph](), CGFloat(0), CGFloat(0))
            for piece in pieces {
                let line = context.resolve(Text(piece))
                let size = line.measure(in: YearRecapFilm.endless)
                let baseline = line.firstBaseline(in: YearRecapFilm.endless) - size.height / 2
                for index in piece.characters.indices {
                    let after = piece.characters.index(after: index)
                    let part = AttributedString(piece[index..<after])
                    let text = context.resolve(Text(part))
                    let x = measure(AttributedString(piece[piece.startIndex..<after])).width - measure(part).width
                    glyphs.append(Glyph(character: piece.characters[index], text: text,
                                        origin: CGPoint(x: width + x, y: baseline - text.firstBaseline(in: YearRecapFilm.endless))))
                }
                width += size.width + WeeklyUsageCard.headlineSpacing
                height = max(height, size.height)
            }
            size = CGSize(width: width - WeeklyUsageCard.headlineSpacing, height: height)
            // Digits are counted from the end and what stands before them from the start.
            let first = glyphs.firstIndex { $0.character.isWholeNumber } ?? 0
            let count = glyphs.count
            self.glyphs = Dictionary(uniqueKeysWithValues: glyphs.enumerated().map { ($0 < first ? $0 : $0 - count, $1) })
        }

        func draw(in context: GraphicsContext) {
            for glyph in glyphs.values { context.draw(glyph.text, at: glyph.origin, anchor: .topLeading) }
        }

        /// Only the places that change are replaced, from left to right, and the others move over to make room.
        func draw(in context: GraphicsContext, becoming next: Self, _ amount: Double) {
            let places = Set(glyphs.keys).union(next.glyphs.keys)
            let order = places.filter { $0 >= 0 }.sorted() + places.filter { $0 < 0 }.sorted()
            for (index, place) in order.enumerated() {
                let (old, new) = (glyphs[place], next.glyphs[place])
                let (start, end) = (old?.origin.x ?? new?.origin.x ?? 0, new?.origin.x ?? old?.origin.x ?? 0)
                // Crossing half the screen alone would look lost.
                let far = abs(end - start) > size.height
                let wait = 0.45 * Double(index) / Double(order.count)
                let changed = YearRecapMotion.ease(amount, wait, wait + 0.55)
                let moved = YearRecapMotion.mix(start, end, YearRecapMotion.ease(amount, 0, 0.6))
                func show(_ glyph: Glyph?, _ visible: Double, from side: Double) {
                    guard let glyph, visible > 0 else { return }
                    var part = context
                    part.opacity *= visible
                    if visible < 1 { part.addFilter(.blur(radius: 9 * (1 - visible))) }
                    part.translateBy(x: far ? glyph.origin.x : moved, y: glyph.origin.y + side * size.height * 0.34 * (1 - visible))
                    part.draw(glyph.text, at: .zero, anchor: .topLeading)
                }
                if old?.character == new?.character, !far {
                    show(new, 1, from: 0)
                } else {
                    // Mostly gone before the next one is there, or the two would be a blot.
                    show(old, 1 - (far ? YearRecapMotion.ease(amount, 0, 0.3) : YearRecapMotion.ease(changed, 0, 0.7)), from: -1)
                    show(new, YearRecapMotion.ease(changed, 0.2, 1), from: 1)
                }
            }
        }
    }

    /// The left end of a line of text, halfway up.
    private struct Placement {
        let x, y, scale: CGFloat

        init(x: CGFloat, y: CGFloat, scale: CGFloat) { (self.x, self.y, self.scale) = (x, y, scale) }

        init(filling frame: CGRect, natural: CGSize, centered: Bool = false) {
            let scale = min(frame.width / natural.width, frame.height / natural.height)
            self.init(x: centered ? frame.midX - natural.width * scale / 2 : frame.minX, y: frame.midY, scale: scale)
        }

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
