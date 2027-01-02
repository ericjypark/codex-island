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

struct YearRecapYear {
    struct Month {
        let name, tick: String
        let headline: [Text]
        let active: Bool
        let daysToDate: Int
    }

    let label: String
    let months: [Month]
    let timeline: YearRecapTimeline
    let ridge: YearRecapRidge
    let renderer: YearRecapLandscapeRenderer?

    init(card: WeeklyUsageCard) {
        let snapshot = card.snapshot
        let totals = snapshot.monthlyTotals
        let amounts = totals.map { $0.usage.activeDays > 0 ? $0.usage.amount(for: card.metric) : nil }
        let timeline = YearRecapTimeline(amounts: amounts)
        self.timeline = timeline
        label = snapshot.dateText(snapshot.interval.start, format: "yyyy")
        months = totals.enumerated().map { index, month in
            Month(name: snapshot.dateText(month.start, format: "MMMM"), tick: snapshot.dateText(month.start, format: "MMM"),
                  headline: card.headline(through: index == timeline.readings.last?.month ? nil : month.toDate, palette: .midnight),
                  active: month.usage.activeDays > 0, daysToDate: month.toDate.activeDays)
        }
        ridge = YearRecapRidge(monthly: amounts.map { $0 ?? 0 }, cumulative: totals.map { $0.toDate.amount(for: card.metric) })
        renderer = YearRecapLandscapeRenderer(ridge: ridge)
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
        YearRecapMotion.ease(film.time, 0.08, 0.43) * (1 - YearRecapMotion.ease(film.gather, 0.18, 0.99))
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let layout = YearRecapFilmLayout(screen: size)
            let plot = YearRecapLandscape(screen: size, peak: year.timeline.cover, overview: film.overview,
                                          landing: slots[.flow] ?? .zero, gather: film.gather)
            let shape = YearRecapSurface(frame: pose.card, radius: pose.radius)
            ZStack {
                shape.fill(Color(red: 0.018, green: 0.026, blue: 0.073)).opacity(landscapeOpacity)
                YearRecapLandscapeView(renderer: year.renderer, scene: scene(plot, in: size))
                Canvas { context, size in
                    if year.renderer == nil && landscapeOpacity > 0 {
                        context.stroke(ridgePath(plot, in: size), with: .color(.white.opacity(landscapeOpacity * 0.7)), lineWidth: 1)
                    }
                    if film.title > 0 { drawCover(in: context, layout, plot, size) }
                    if film.axis > 0 && film.gather < 1 {
                        drawAxis(in: context, layout, plot)
                        drawMonth(in: context, layout)
                    }
                    drawSummary(in: context, layout)
                    if film.axis > 0 && film.gather < 0.5 {
                        var metric = context
                        metric.opacity = 0.63 * film.axis * (1 - YearRecapMotion.ease(film.gather, 0, 0.5))
                        let label = card.metric == .tokens ? "Tokens" : "API value · " + card.quote.currency.rawValue
                        metric.draw(Text(label).font(.system(size: min(layout.heading.height * 0.56, size.width * 0.02), weight: .medium))
                            .foregroundColor(.white), at: CGPoint(x: layout.heading.maxX, y: layout.heading.midY), anchor: .trailing)
                    }
                }
                .clipShape(shape)
            }
        }
        .accessibilityHidden(true)
    }

    private func scene(_ plot: YearRecapLandscape, in size: CGSize) -> YearRecapLandscapeRenderer.Scene? {
        guard landscapeOpacity > 0, size.width > 0, size.height > 0 else { return nil }
        let focus = film.overview < 0.5 ? Double(year.timeline.cover) : film.month
        let sun = plot.point(focus, on: year.ridge)
        func vector(_ values: Double...) -> SIMD4<Float> { SIMD4(values.map(Float.init)) }
        return .init(screen: vector(size.width, size.height, displayScale, film.time),
                     plot: vector(plot.left, plot.step, plot.ground, plot.height),
                     surface: vector(size.width / 2 + pose.card.midX, pose.card.midY, pose.card.width / 2, pose.card.height / 2),
                     edge: SIMD2(Float(pose.radius), Float(landscapeOpacity)),
                     light: vector(sun.x, sun.y, film.overview, film.summary))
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

    private func drawAxis(in context: GraphicsContext, _ layout: YearRecapFilmLayout, _ plot: YearRecapLandscape) {
        let unit = min(plot.step / 110, layout.axis / 760)
        let opacity = film.axis * (1 - YearRecapMotion.ease(film.gather, 0, 0.35))
        guard opacity > 0 else { return }
        let y = layout.axis + 16 * unit * (1 - film.axis)
        let light = plot.point(film.month, on: year.ridge)
        var guide = Path()
        guide.move(to: light)
        guide.addLine(to: CGPoint(x: light.x, y: y - 27 * unit))
        context.stroke(guide, with: .color(.white.opacity(0.52 * opacity * (1 - film.summary))),
                       style: StrokeStyle(lineWidth: 1, dash: [1.5, 4]))
        for (index, month) in year.months.enumerated() {
            let stop = Double(index)
            let point = plot.point(stop, on: year.ridge)
            let focus = month.active ? 1 - YearRecapMotion.ease(abs(film.month - stop), 0, 0.8) : 0
            let passed = max(film.summary, YearRecapMotion.ease(film.month - stop, -0.5, 0))
            var tick = context
            tick.opacity = opacity
            let color = Color.white.opacity(0.44 + 0.23 * passed + 0.33 * focus)
            let label = Text(month.tick.uppercased()).font(.system(size: 18 * unit, weight: .medium, design: .monospaced))
                .tracking(1.4 * unit).foregroundColor(color)
            tick.draw(label, at: CGPoint(x: point.x, y: y))
            if month.active {
                let r = (2.8 + 3.6 * focus) * unit
                let dot = CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)
                tick.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.23 + passed * 0.77)))
            }
        }
    }

    private func drawMonth(in context: GraphicsContext, _ layout: YearRecapFilmLayout) {
        let show = film.axis * (1 - YearRecapMotion.ease(film.summary, 0, 0.5))
        guard show > 0 else { return }
        func roll(_ lines: [Text], in frame: CGRect, by offset: Double) {
            var part = context
            part.opacity = show * (1 - YearRecapMotion.ease(abs(offset), 0.05, 0.86))
            guard part.opacity > 0 else { return }
            if offset != 0 {
                part.clipToLayer { mask in
                    let fade = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.17),
                                                .init(color: .white, location: 0.83), .init(color: .clear, location: 1)])
                    mask.fill(Path(frame.insetBy(dx: -8, dy: -2)), with: .linearGradient(fade,
                        startPoint: CGPoint(x: 0, y: frame.minY - 2), endPoint: CGPoint(x: 0, y: frame.maxY + 2)))
                }
                part.addFilter(.blur(radius: 8 * abs(offset)))
            }
            let entry = 0.55 * layout.heading.height * (1 - film.axis - film.summary)
            part.translateBy(x: 0, y: frame.height * 0.76 * offset + entry)
            paint(lines, in: part, frame: frame)
        }
        func draw(_ index: Int, _ side: Double) {
            guard year.months.indices.contains(index) else { return }
            let month = year.months[index]
            let heading = Text("Through " + month.name).font(.system(size: 35, weight: .medium)).tracking(-0.9).foregroundColor(.white)
            let info = "\(month.daysToDate) active \(month.daysToDate == 1 ? "day" : "days")"
            let detail = Text("   /   " + info).font(.system(size: 24, weight: .regular))
                .foregroundColor(.white.opacity(0.6))
            var headingFrame = layout.heading
            headingFrame.size.width *= 0.76
            roll([heading + detail], in: headingFrame, by: side - YearRecapMotion.ease(film.transition, 0, 0.88))
            if film.summary == 0 {
                roll(month.headline.map { $0.foregroundColor(.white) }, in: layout.number, by: side - YearRecapMotion.ease(film.transition, 0.12, 1))
            }
        }
        if film.transition < 1 { draw(film.from, 0) }
        if film.transition > 0 { draw(film.to, 1) }
    }

    private func drawSummary(in context: GraphicsContext, _ layout: YearRecapFilmLayout) {
        guard let title = slots[.title], let headline = slots[.headline], let flow = slots[.flow], let days = slots[.days],
              film.summary > 0 else { return }
        func summary(_ theme: WeeklyCardTheme, opacity: Double) {
            guard opacity > 0 else { return }
            // The last running total is already the annual total. Only the title changes.
            var layer = context
            layer.opacity = opacity
            let total = card.headline(palette: theme).map { $0.foregroundColor(theme.foreground) }
            paint(total, in: layer, frame: layout.number, slot: headline)
            let reveal = YearRecapMotion.ease(film.summary, 0.36, 1)
            layer.opacity *= reveal
            layer.translateBy(x: 0, y: layout.heading.height * (1 - reveal))
            var headingFrame = layout.heading
            headingFrame.size.width *= 0.76
            paint([card.title.foregroundColor(theme.foreground)], in: layer, frame: headingFrame, slot: title)
        }
        if card.theme == .paper { summary(.midnight, opacity: landscapeOpacity) }
        summary(card.theme, opacity: card.theme == .paper ? 1 - landscapeOpacity : 1)

        guard film.settle > 0 else { return }
        func chart(_ slot: CGRect, draw: (inout GraphicsContext, CGSize) -> Void) {
            var plot = context
            plot.opacity = YearRecapMotion.ease(film.settle, 0, 0.45)
            plot.translateBy(x: slot.minX, y: slot.minY)
            plot.scaleBy(x: cardScale, y: cardScale)
            draw(&plot, CGSize(width: slot.width / cardScale, height: slot.height / cardScale))
        }
        chart(flow) {
            WeeklyValueFlow(snapshot: card.snapshot, theme: card.theme, metric: card.metric, sweep: film.settle).draw(in: &$0, size: $1)
        }
        chart(days) {
            WeeklyContributionChart(snapshot: card.snapshot, theme: card.theme, sweep: film.settle).draw(in: &$0, size: $1)
        }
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
