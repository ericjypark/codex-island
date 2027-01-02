import SwiftUI

/// The parts of the card that play across the whole screen before they settle on it.
enum YearRecapSlot { case title, headline, tokens, flow, days }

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

struct YearRecapYear {
    struct Month {
        let name, tick: String
        let column: Int
        let tokenHeadline: [Text]
        let tokenRange: ClosedRange<Int>
        let active: Bool
        let daysToDate: Int
    }

    let label: String
    let months: [Month]
    let counter: YearRecapCounter?
    let tokenLabel: Text
    let flow: WeeklyFlowChart
    let grid: WeeklyContributionGrid
    let timeline: YearRecapTimeline
    let ridge: YearRecapRidge
    let titleTint: YearRecapTint
    let fallback: Gradient
    let renderer: YearRecapLandscapeRenderer?

    init(card: WeeklyUsageCard) {
        let snapshot = card.snapshot
        let totals = snapshot.monthlyTotals
        let amounts = totals.map { $0.usage.activeDays > 0 ? $0.usage.amount(for: card.metric) : nil }
        let timeline = YearRecapTimeline(amounts: amounts)
        self.timeline = timeline
        label = snapshot.dateText(snapshot.interval.start, format: "yyyy")
        counter = card.metric == .apiValue ? YearRecapCounter(card: card, totals: totals, timeline: timeline) : nil
        tokenLabel = Text(snapshot.tokenLabel).font(WeeklyUsageCard.detailFont())
        flow = WeeklyFlowChart(snapshot: snapshot, theme: card.theme, metric: card.metric)
        grid = WeeklyContributionGrid(snapshot: snapshot, theme: card.theme)
        months = zip(totals, snapshot.months).map { month, range in
            Month(name: snapshot.dateText(month.start, format: "MMMM"), tick: snapshot.dateText(month.start, format: "MMM"),
                  column: snapshot.contributionCell(at: range.lowerBound).column,
                  tokenHeadline: card.metric == .tokens ? card.tokenHeadline(month.toDate.tokens, theme: .midnight) : [],
                  tokenRange: month.tokenRange,
                  active: month.usage.activeDays > 0, daysToDate: month.toDate.activeDays)
        }
        ridge = YearRecapRidge(monthly: amounts.map { $0 ?? 0 }, cumulative: totals.map { $0.toDate.amount(for: card.metric) })
        switch card.theme {
        case .cobalt: titleTint = .cobalt
        case .midnight: titleTint = .midnight
        case .paper: titleTint = .paper
        }
        let tints = YearRecapTint.year(totals.map(\.tokensByProvider))
        renderer = YearRecapLandscapeRenderer(ridge: ridge, tints: tints)
        fallback = Gradient(colors: tints.map { tint in
            let light = (tint.sky + tint.land) * 0.5
            return Color(red: Double(light.x), green: Double(light.y), blue: Double(light.z))
        })
    }
}

private extension YearRecapCounter {
    init(card: WeeklyUsageCard, totals: [WeeklyUsageSnapshot.Month], timeline: YearRecapTimeline) {
        var prior = WeeklyUsageSnapshot.UsageTotal()
        var start = card.money(through: prior, theme: .midnight)
        var months = Array(repeating: [AttributedString](), count: totals.count)
        for reading in timeline.readings {
            let index = reading.month
            let current = totals[index].toDate
            let end = card.money(through: index == timeline.readings.last?.month ? nil : current, theme: .midnight)
            if current.tokens == current.unpricedTokens {
                start = end
            } else if current.dollars > prior.dollars, prior.tokens == 0 || prior.tokens > prior.unpricedTokens {
                // Interpolate the amount before formatting, so a new leading digit
                // and every digit it carries roll over in the same step.
                let count = timeline.steps(through: index)
                for step in 1..<count {
                    var total = current
                    total.dollars = YearRecapMotion.mix(prior.dollars, current.dollars, Double(step) / Double(count))
                    months[index].append(card.money(through: total, theme: .midnight))
                }
            }
            months[index].append(end)
            prior = current
        }
        self.init(start: start, months: months)
    }
}

struct YearRecapFilm: View {
    let pose: YearRecapPose
    let year: YearRecapYear
    let card: WeeklyUsageCard
    let slots: [YearRecapSlot: CGRect]
    let cardScale: CGFloat
    @Environment(\.displayScale) private var displayScale

    private var film: YearRecapFilmPose { pose.film }
    private static let endless = CGSize(width: 10_000, height: 10_000)
    private var landscapeOpacity: Double {
        YearRecapMotion.ease(film.time, 0.08, 0.43) * (1 - YearRecapMotion.ease(film.gather, 0.18, 0.86))
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let layout = YearRecapFilmLayout(screen: size, showsTokenDetail: year.counter != nil)
            let landing = WeeklyFlowPlot.bounds(in: slots[.flow] ?? .zero, scale: cardScale)
            let plot = YearRecapLandscape(screen: size, peak: year.timeline.cover, overview: film.overview,
                                          landing: landing, gather: film.gather,
                                          readout: (layout.readout, year.ridge))
            let light = plot.light(film, on: year.ridge, timeline: year.timeline, activeSpan: year.grid.activeSpan)
            let shape = YearRecapSurface(frame: pose.card, radius: pose.radius)
            ZStack {
                shape.fill(Color(red: 0.018, green: 0.026, blue: 0.073)).opacity(landscapeOpacity)
                YearRecapLandscapeView(renderer: year.renderer, scene: scene(plot, light: light, in: size))
                Canvas { context, size in
                    if year.renderer == nil && landscapeOpacity > 0 {
                        var layer = context
                        layer.opacity = landscapeOpacity
                        let path = ridgePath(plot, in: size)
                        let reveal = YearRecapMotion.ease(film.overview, 0.12, 0.88)
                        let sun = year.titleTint.sun
                        let title = Color(red: Double(sun.x), green: Double(sun.y), blue: Double(sun.z))
                        layer.stroke(path, with: .color(title.opacity(1 - reveal)), lineWidth: 1.5)
                        layer.opacity *= reveal
                        layer.stroke(path, with: .linearGradient(year.fallback,
                            startPoint: CGPoint(x: plot.x(0), y: 0), endPoint: CGPoint(x: plot.x(11), y: 0)), lineWidth: 1.5)
                    }
                    if film.title > 0 { drawCover(in: context, layout, plot, size) }
                    let number = year.counter?.annualFrame(in: context, bounds: layout.number) ?? layout.number
                    guard film.axis > 0 else { return }
                    drawChart(in: context, layout, plot, light: light)
                    if film.gather < 1 {
                        drawMonth(in: context, layout, number)
                        if year.counter != nil, film.summary < 1 { drawTokens(in: context, layout) }
                    }
                    drawSummary(in: context, layout, number)
                }
                .clipShape(shape)
            }
        }
        .accessibilityHidden(true)
    }

    private func scene(_ plot: YearRecapLandscape, light: CGPoint, in size: CGSize) -> YearRecapLandscapeRenderer.Scene? {
        guard landscapeOpacity > 0, size.width > 0, size.height > 0 else { return nil }
        func vector(_ values: Double...) -> SIMD4<Float> { SIMD4(values.map(Float.init)) }
        return .init(screen: vector(size.width, size.height, displayScale, film.time),
                     plot: vector(plot.left, plot.step, plot.ground, plot.height),
                     surface: vector(size.width / 2 + pose.card.midX, pose.card.midY, pose.card.width / 2, pose.card.height / 2),
                     edge: SIMD2(Float(pose.radius), Float(landscapeOpacity)),
                     light: vector(light.x, light.y, film.overview, film.summary), title: year.titleTint)
    }

    private func ridgePath(_ plot: YearRecapLandscape, in size: CGSize) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: min(0, plot.left - plot.step), y: plot.ground))
        path.addLine(to: CGPoint(x: plot.left - plot.step, y: plot.ground))
        for (index, c) in year.ridge.segments(at: film.overview).enumerated() {
            let x = plot.x(Double(index) - 1)
            let y = plot.ground - CGFloat(c.x) * plot.height
            let end = plot.point(Double(index), on: year.ridge)
            let slope = CGFloat(c.y + 2 * c.z + 3 * c.w)
            path.addCurve(to: end, control1: CGPoint(x: x + plot.step / 3, y: y - CGFloat(c.y) * plot.height / 3),
                          control2: CGPoint(x: end.x - plot.step / 3, y: end.y + slope * plot.height / 3))
        }
        let end = plot.point(12, on: year.ridge)
        path.addLine(to: CGPoint(x: max(size.width, end.x), y: end.y))
        return path
    }

    private func drawCover(in context: GraphicsContext, _ layout: YearRecapFilmLayout, _ plot: YearRecapLandscape, _ size: CGSize) {
        var sky = ridgePath(plot, in: size)
        sky.addLine(to: CGPoint(x: max(size.width, plot.x(12)), y: 0))
        sky.addLine(to: CGPoint(x: min(0, plot.left - plot.step), y: 0))
        sky.closeSubpath()
        var cover = context
        cover.clip(to: sky)
        cover.opacity = film.title
        let type = Text(year.label).font(.system(size: 300, weight: .medium)).tracking(-19)
        let text = cover.resolve(type)
        let natural = text.measure(in: Self.endless)
        let scale = min(layout.hero.width / natural.width, layout.hero.height / natural.height)
        cover.translateBy(x: layout.hero.midX, y: layout.hero.midY + size.height * 0.23 * (1 - film.title))
        cover.scaleBy(x: scale, y: scale)
        var digits = text
        digits.shading = .linearGradient(Gradient(colors: [.white, Color(red: 0.99, green: 0.97, blue: 1.0), .white.opacity(0.63)]),
                                         startPoint: CGPoint(x: 0, y: -65), endPoint: CGPoint(x: 0, y: 113))
        cover.draw(digits, at: .zero)
    }

    private func drawChart(in context: GraphicsContext, _ layout: YearRecapFilmLayout, _ plot: YearRecapLandscape, light: CGPoint) {
        guard let days = slots[.days], cardScale > 0 else { return }
        if film.gather > 0 {
            // Pick up the lit edge while it still matches the landscape. As the glow
            // recedes, the same line gains day-level detail and splits into bands.
            var chart = context
            chart.opacity = card.theme == .paper ? YearRecapMotion.ease(film.gather, 0.30, 0.53)
                                                 : YearRecapMotion.ease(film.gather, 0.04, 0.46)
            let detail = YearRecapMotion.ease(film.gather, 0.55, 0.99)
            let flow = WeeklyFlowPlot(bounds: plot.bounds, ridge: year.ridge, detail: detail)
            year.flow.draw(in: chart, plot: flow, scale: cardScale)
        }

        let unit = min(layout.heading.width / (12 * 100), layout.axis / 660)
        let dots = film.axis * (1 - YearRecapMotion.ease(film.gather, 0.12, 0.55))
        let rail = WeeklyContributionGrid.rail * cardScale
        let landing = CGRect(x: days.minX, y: days.minY + rail, width: days.width, height: days.height - rail)
        let grid = CGSize(width: landing.width / cardScale, height: landing.height / cardScale)
        let pitch = year.grid.pitch(in: grid) * cardScale
        let y = YearRecapMotion.mix(layout.axis, days.minY, film.gather)
        let fontSize = YearRecapMotion.mix(18 * unit, 10 * cardScale, film.gather)
        let anchor = UnitPoint(x: 0.5 * (1 - film.gather), y: 0.5 * (1 - film.gather))
        if film.summary < 1 {
            var guide = Path()
            guide.move(to: light)
            guide.addLine(to: CGPoint(x: light.x, y: y - 27 * unit))
            context.stroke(guide, with: .color(.white.opacity(0.52 * film.axis * (1 - film.summary))),
                           style: StrokeStyle(lineWidth: 1, dash: [1.5, 4]))
        }
        for (index, month) in year.months.enumerated() {
            let stop = Double(index)
            let focus = month.active ? 1 - YearRecapMotion.ease(abs(film.month - stop), 0, 0.8) : 0
            let passed = max(film.summary, YearRecapMotion.ease(film.month - stop, -0.5, 0))
            let x = YearRecapMotion.mix(layout.calendar.minX + (stop + 0.5) * layout.calendar.width / 12,
                                        days.minX + CGFloat(month.column) * pitch, film.gather)
            let label = Text(month.tick.uppercased()).font(.system(size: fontSize, weight: .medium, design: .monospaced))
                .tracking(1.4 * unit * (1 - film.gather))
            let color = Color.white.opacity(0.44 + 0.23 * passed + 0.33 * focus)
            var tick = context
            if landscapeOpacity > 0 {
                tick.opacity = film.axis * landscapeOpacity
                tick.draw(label.foregroundColor(color), at: CGPoint(x: x, y: y), anchor: anchor)
            }
            if landscapeOpacity < 1 {
                tick.opacity = 1 - landscapeOpacity
                tick.draw(label.foregroundColor(card.theme.secondary), at: CGPoint(x: x, y: y), anchor: anchor)
            }
            if month.active && dots > 0 {
                let point = plot.point(stop, on: year.ridge)
                let r = (2.8 + 3.6 * focus) * unit
                let dot = CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(dots * (0.23 + passed * 0.77))))
            }
        }

        guard grid.width > 0, grid.height > 0 else { return }
        let frame = YearRecapMotion.mix(layout.calendar, landing, film.gather)
        var cells = context
        cells.opacity = film.axis
        cells.translateBy(x: frame.minX, y: frame.minY)
        cells.scaleBy(x: frame.width / grid.width, y: frame.height / grid.height)
        var trail: CGFloat?
        if film.summary == 0 {
            // Use the guide's earlier position so the lift stays brief as the graph accelerates.
            let earlier = year.timeline.film(at: film.time + YearRecapMotion.flood - YearRecapSweep.liftDuration)
            trail = plot.light(earlier, on: year.ridge, timeline: year.timeline, activeSpan: year.grid.activeSpan).x
        }
        let sweep = YearRecapSweep(light: light, frame: frame, columns: year.grid.columns, summary: film.summary, trail: trail)
        year.grid.draw(in: cells, size: grid, landscape: landscapeOpacity, sweep: sweep)
    }

    private func drawMonth(in context: GraphicsContext, _ layout: YearRecapFilmLayout, _ number: CGRect) {
        let show = film.axis * (1 - YearRecapMotion.ease(film.summary, 0, 0.5))
        guard show > 0 else { return }
        let month = year.months[film.caption]
        var layer = context
        layer.opacity = show
        let heading = Text("Through " + month.name).font(.system(size: 35, weight: .medium)).tracking(-0.9).foregroundColor(.white)
        let info = "\(month.daysToDate) active \(month.daysToDate == 1 ? "day" : "days")"
        let detail = Text("   /   " + info).font(.system(size: 24, weight: .regular)).foregroundColor(.white.opacity(0.6))
        paint([heading + detail], in: layer, frame: layout.heading)
        guard film.summary == 0 else { return }
        if let counter = year.counter {
            counter.draw(in: layer, frame: number, film: film)
        } else {
            paint(month.tokenHeadline.map { $0.foregroundColor(.white) }, in: layer, frame: number)
        }
    }

    private func drawTokens(in context: GraphicsContext, _ layout: YearRecapFilmLayout) {
        // Follow the money's clock, including the first climb from zero and months with unpriced usage.
        let count = film.tokenCount(in: year.months[film.to].tokenRange)
        let parts = WeeklyUsageSnapshot.compactTokens(count)
        let color = WeeklyCardTheme.midnight.foreground
        let ink = color.opacity(0.9 + 0.1 * film.summary)
        var digits = Text(parts.value)
        if film.summary == 0 { digits = digits.monospacedDigit() }
        // Hold a decimal place as the digits turn, then close it up for the card's compact label.
        if !parts.unit.isEmpty && !parts.value.contains(".") {
            let space = 1 - film.summary
            digits = digits + Text(".0").font(WeeklyUsageCard.detailFont(scale: space).monospacedDigit())
                .foregroundColor(ink.opacity(space))
        }
        let value = (digits + Text(parts.unit)).foregroundColor(ink)
        let unit = Text(count == 1 ? " token" : " tokens").foregroundColor(color.opacity(0.60 + 0.40 * film.summary))
        var layer = context
        layer.opacity = film.axis
        paint([(value + unit).font(WeeklyUsageCard.detailFont())], in: layer, frame: layout.tokens)
    }

    private func drawSummary(in context: GraphicsContext, _ layout: YearRecapFilmLayout, _ number: CGRect) {
        guard let title = slots[.title], let headline = slots[.headline], film.summary > 0 else { return }
        func summary(_ theme: WeeklyCardTheme, opacity: Double) {
            guard opacity > 0 else { return }
            // The last running total is already the annual total. Only the title changes.
            var layer = context
            layer.opacity = opacity
            let total = card.headline(palette: theme).map { $0.foregroundColor(theme.foreground) }
            paint(total, in: layer, frame: number, slot: headline)
            if year.counter != nil, film.summary == 1, let slot = slots[.tokens] {
                paint([year.tokenLabel.foregroundColor(theme.foreground)], in: layer, frame: layout.tokens, slot: slot)
            }
            let reveal = YearRecapMotion.ease(film.summary, 0.36, 1)
            layer.opacity *= reveal
            paint([card.title.foregroundColor(theme.foreground)], in: layer, frame: layout.heading, slot: title)
        }
        if card.theme == .paper { summary(.midnight, opacity: landscapeOpacity) }
        summary(card.theme, opacity: card.theme == .paper ? 1 - landscapeOpacity : 1)
    }

    private func paint(_ parts: [Text], in context: GraphicsContext, frame: CGRect, slot: CGRect? = nil) {
        let lines = parts.map { context.resolve($0) }
        let sizes = lines.map { $0.measure(in: Self.endless) }
        let width = sizes.map(\.width).reduce(WeeklyUsageCard.headlineSpacing * CGFloat(lines.count - 1), +)
        let height = sizes.map(\.height).max() ?? 1
        let large = min(frame.width / width, frame.height / height)
        let end = slot ?? frame
        let scale = YearRecapMotion.mix(large, min(cardScale, end.width / width), film.gather)
        let place = YearRecapMotion.mix(frame, end, film.gather)
        var part = context
        part.translateBy(x: place.minX, y: place.midY)
        part.scaleBy(x: scale, y: scale)
        for (line, size) in zip(lines, sizes) {
            part.draw(line, at: .zero, anchor: .leading)
            part.translateBy(x: size.width + WeeklyUsageCard.headlineSpacing, y: 0)
        }
    }
}
