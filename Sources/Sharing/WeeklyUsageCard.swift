import SwiftUI
import AppKit

extension View {
    /// Content comes into focus where it stands, the way the Dynamic Island swaps its contents.
    /// Never fully hidden, because a first drawing is slow and would stall the motion halfway.
    func materialized(_ amount: Double, anchor: UnitPoint = .center) -> some View {
        scaleEffect(0.88 + 0.12 * amount, anchor: anchor)
            .blur(radius: amount > 0 ? 8 * max(0, 1 - amount) : 0)
            .opacity(max(amount, 0.002))
    }
}

struct WeeklyUsageCard: View {
    let snapshot: WeeklyUsageSnapshot
    let format: WeeklyCardFormat
    var signature = ""
    var metric: WeeklyCardMetric = .apiValue
    var quote: CurrencyQuote = .usd
    var reveal = WeeklyCardReveal.done

    private var tier: WeeklyCardTier { snapshot.tier(for: metric, quote: quote) }
    var theme: WeeklyCardTheme { tier.theme }
    private var compact: Bool { format == .square || (format == .feed && snapshot.showsContributions) }
    private var showsFlow: Bool { format != .square || !snapshot.showsContributions }
    // On other cards the seal squeezes the title to this scale; the year card has room, so it asks for it.
    private var titleScale: CGFloat {
        snapshot.showsContributions && metric == .apiValue && snapshot.valueMilestone(for: quote) != nil ? 0.7 : 1
    }
    private var spacing: WeeklyCardSpacing {
        guard snapshot.showsContributions else { return compact ? .compact : .regular }
        switch format {
        case .square: return .yearSquare
        case .feed: return .yearFeed
        case .story: return .yearStory
        }
    }
    func headline(palette: WeeklyCardTheme? = nil) -> [Text] {
        let colors = palette ?? theme
        if metric == .apiValue {
            return [Text(money(theme: colors))]
        }
        return tokenHeadline(snapshot.totalTokens, theme: colors)
    }

    func tokenHeadline(_ count: Int, theme: WeeklyCardTheme) -> [Text] {
        let tokens = WeeklyUsageSnapshot.compactTokens(count)
        let font = Font.system(size: compact ? 94 : 112, weight: .regular, design: .rounded)
        return [Text(tokens.value).font(font).tracking(-3),
                Text(tokens.unit).font(font).tracking(-2).foregroundColor(theme.secondary)]
    }
    static let headlineSpacing: CGFloat = 4
    static func detailFont(scale: CGFloat = 1) -> Font {
        .system(size: max(0.1, 13 * scale), weight: .medium)
    }

    var title: Text {
        Text(metric == .apiValue && quote.currency == .usd ? snapshot.valueHeadline : snapshot.tokenHeadline)
            .font(.system(size: (compact ? 32 : 36) * titleScale, weight: .medium))
            .tracking(-1.1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(snapshot.isDemo ? "Demo · \(snapshot.dateLabel)" : snapshot.dateLabel)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 12)
                Text(signature.trimmingCharacters(in: .whitespacesAndNewlines))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(theme.secondary)
            .materialized(reveal.detail)

            heading
                .padding(.top, spacing.heading)

            VStack(spacing: 22) {
                if showsFlow {
                    WeeklyValueFlow(snapshot: snapshot, theme: theme, metric: metric)
                        .opacity(reveal.figures)
                }
                if snapshot.showsContributions {
                    WeeklyContributionChart(snapshot: snapshot, theme: theme, reveal: reveal)
                }
            }
                .frame(maxHeight: .infinity)
                .padding(.top, spacing.chartTop)
                .padding(.bottom, spacing.chartBottom)

            providerLegend
                .materialized(reveal.providers)
            if metric == .apiValue && !snapshot.showsContributions {
                Text(quote.currency == .usd ? "API-rate estimate, not a bill."
                     : "Converted from USD · API-rate estimate, not a bill.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .padding(.top, compact ? 8 : 12)
            }

            footer
                .materialized(reveal.footer)
                .padding(.top, spacing.footer)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, format == .story ? 88 : 32)
        .frame(width: format.size.width, height: format.size.height)
        .background(theme.background)
        .foregroundStyle(theme.foreground)
        .environment(\.colorScheme, theme == .paper ? .light : .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.shareText(metric: metric, quote: quote))
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                title
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: snapshot.showsContributions)
                    .recapSlot(.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(reveal.figures)
                if metric == .apiValue, let milestone = snapshot.valueMilestone(for: quote) {
                    WeeklyMilestoneSeal(label: milestone.label(in: quote.currency, locale: quote.locale), theme: theme, compact: compact)
                        .scaleEffect(reveal.stamp)
                        .materialized(reveal.seal)
                }
            }

            if metric == .apiValue {
                headline()[0]
                    .lineLimit(1)
                    .minimumScaleFactor(0.42)
                    .recapSlot(.headline)
                    .opacity(reveal.figures)
                    .frame(height: compact ? 82 : 126, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, compact ? 2 : 8)
                if !snapshot.showsContributions {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(snapshot.hasPartialPricing ? "Known API value" : "API value") · \(quote.currency.rawValue)")
                            .foregroundStyle(theme.secondary)
                        Spacer(minLength: 8)
                        Text(snapshot.valueQualifier)
                    }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.top, 2)
                        .padding(.bottom, compact ? 8 : 18)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Self.headlineSpacing) {
                    ForEach(Array(headline().enumerated()), id: \.offset) { $0.element }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .recapSlot(.headline)
                .padding(.vertical, compact ? 0 : 2)
                .opacity(reveal.figures)
            }

            let carriesTokens = metric == .apiValue && !reveal.whole
            HStack(spacing: 0) {
                Text(metric == .apiValue ? snapshot.tokenLabel : snapshot.totalTokens == 1 ? "token" : "tokens")
                    .foregroundStyle(theme.foreground)
                    .recapSlot(.tokens)
                    .opacity(carriesTokens ? 0 : 1)
                Text("  ·  \(snapshot.activityLabel)")
                    .foregroundStyle(theme.secondary)
                    .materialized(carriesTokens ? reveal.detail : 1, anchor: .leading)
                Spacer()
            }
            .font(Self.detailFont())
            .materialized(carriesTokens ? 1 : reveal.detail)
            .padding(.top, spacing.detail)
        }
    }

    func money(through total: WeeklyUsageSnapshot.UsageTotal? = nil, theme: WeeklyCardTheme) -> AttributedString {
        if let total, total.tokens > 0 && total.tokens == total.unpricedTokens {
            var label = AttributedString("Unpriced")
            label.font = .system(size: 78, weight: .regular, design: .rounded)
            return label
        }
        var amount = quote.attributed(usd: total?.dollars ?? snapshot.totalDollars)
        for run in Array(amount.runs) {
            let isInteger = run.numberPart == .integer || run.numberSymbol == .groupingSeparator
            let isCurrency = run.numberSymbol == .currency || String(amount[run.range].characters) == "<"
            let size: CGFloat = isInteger ? (compact ? 90 : 108)
                : isCurrency ? (compact ? 42 : 50) : (compact ? 34 : 40)
            amount[run.range].font = .system(size: size, weight: .regular, design: .rounded)
            amount[run.range].foregroundColor = isInteger ? theme.foreground : theme.secondary
        }
        let unpriced = total.map { $0.unpricedTokens > 0 } ?? snapshot.hasPartialPricing
        var suffix = AttributedString(unpriced || snapshot.hasPartialRecords ? "+" : "")
        suffix.font = .system(size: compact ? 34 : 40, weight: .regular, design: .rounded)
        suffix.foregroundColor = theme.secondary
        return amount + suffix
    }

    private var providerLegend: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .leading),
                            GridItem(.flexible(), alignment: .leading)],
                  alignment: .leading, spacing: 10) {
            ForEach(snapshot.rankedProviders(for: metric)) { item in
                HStack(spacing: 7) {
                    Circle().fill(theme.color(for: item.provider))
                        .frame(width: 7, height: 7)
                    Text(item.provider.name)
                        .foregroundStyle(theme.foreground)
                    Spacer(minLength: 8)
                    Text(providerValue(item))
                        .foregroundStyle(theme.secondary)
                        .monospacedDigit()
                }
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
    }

    private func providerValue(_ item: WeeklyUsageSnapshot.ProviderTotal) -> String {
        guard metric == .apiValue else { return snapshot.percentLabel(for: item.tokens) }
        if item.unpricedTokens == item.tokens { return "Unpriced" }
        let amount = quote.formatted(usd: item.dollars)
        return amount + (item.unpricedTokens > 0 ? "+" : "")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(theme.rule).frame(height: 0.5)
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    WeeklyCardBrandMark()
                        .frame(width: 17, height: 17)
                    Text("CodexIsland")
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(-0.3)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    if !snapshot.showsContributions {
                        HStack(spacing: 5) {
                            Text(metric == .apiValue ? snapshot.valueChallenge(for: quote) : snapshot.period.tokenCallToAction)
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                    Text("codexisland.com")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondary)
                }
            }
        }
    }

}

private struct WeeklyCardSpacing {
    let heading: CGFloat
    let detail: CGFloat
    let chartTop: CGFloat
    let chartBottom: CGFloat
    let footer: CGFloat

    static let compact = Self(heading: 12, detail: 0, chartTop: 14, chartBottom: 14, footer: 14)
    static let regular = Self(heading: 26, detail: 0, chartTop: 28, chartBottom: 24, footer: 24)
    static let yearSquare = Self(heading: 26, detail: 6, chartTop: 12, chartBottom: 12, footer: 36)
    static let yearFeed = Self(heading: 20, detail: 6, chartTop: 24, chartBottom: 32, footer: 32)
    static let yearStory = Self(heading: 36, detail: 2, chartTop: 44, chartBottom: 46, footer: 46)
}

private struct WeeklyMilestoneSeal: View {
    let label: String
    let theme: WeeklyCardTheme
    let compact: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .tracking(-0.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("CLUB")
                .font(.system(size: 8, weight: .semibold))
                .tracking(2.5)
        }
        .padding(9)
        .frame(width: compact ? 68 : 76, height: compact ? 56 : 66)
        .background {
            WeeklySealOutline().stroke(theme.foreground.opacity(0.65), lineWidth: 0.75)
            WeeklySealOutline().stroke(theme.rule, lineWidth: 0.5).padding(4)
        }
        .accessibilityLabel("\(label) API value milestone")
    }
}

private struct WeeklySealOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let cut: CGFloat = 10
        return Path { path in
            path.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
            let corners = [
                CGPoint(x: rect.maxX - cut, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY + cut),
                CGPoint(x: rect.maxX, y: rect.maxY - cut),
                CGPoint(x: rect.maxX - cut, y: rect.maxY),
                CGPoint(x: rect.minX + cut, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY - cut),
                CGPoint(x: rect.minX, y: rect.minY + cut)
            ]
            for point in corners { path.addLine(to: point) }
            path.closeSubpath()
        }
    }
}

struct WeeklyCardBrandMark: View {
    private static let image = Bundle.main.url(forResource: "codexisland_logo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).resizable().renderingMode(.template).scaledToFit()
        } else {
            Image(systemName: "curlybraces").resizable().scaledToFit()
        }
    }
}

struct WeeklyValueFlow: View {
    let snapshot: WeeklyUsageSnapshot
    let theme: WeeklyCardTheme
    let metric: WeeklyCardMetric

    var body: some View {
        let chart = WeeklyFlowChart(snapshot: snapshot, theme: theme, metric: metric)
        return VStack(alignment: .leading, spacing: 10) {
            if !snapshot.showsContributions {
                HStack {
                    Text(metric == .apiValue ? "Cumulative API value" : "Cumulative tokens")
                    Spacer()
                    Text(snapshot.durationLabel)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondary)
            }
            Canvas { context, size in
                let bounds = WeeklyFlowPlot.bounds(in: CGRect(origin: .zero, size: size), sharesAxis: snapshot.showsContributions)
                chart.draw(in: context, plot: WeeklyFlowPlot(bounds: bounds))
            }
            .recapSlot(.flow)
        }
        .accessibilityHidden(true)
    }
}

struct WeeklyFlowChart {
    private let snapshot: WeeklyUsageSnapshot
    private let theme: WeeklyCardTheme
    private let indices: [Int]
    private let bands: [(provider: IslandProvider, samples: [Double])]
    private let hasValue: Bool

    init(snapshot: WeeklyUsageSnapshot, theme: WeeklyCardTheme, metric: WeeklyCardMetric) {
        self.snapshot = snapshot
        self.theme = theme
        let total = metric == .apiValue ? snapshot.totalDollars : Double(snapshot.totalTokens)
        let maximum = max(total, 0.000001)
        let indices = snapshot.chartPointIndices
        self.indices = indices
        hasValue = total > 0
        var boundary = Array(repeating: 0.0, count: indices.count)
        bands = snapshot.rankedProviders(for: metric).map { item in
            let values = snapshot.cumulativeValues(for: item.provider, metric: metric)
            for (i, day) in indices.enumerated() { boundary[i] += values[day] }
            return (item.provider, boundary.map { $0 / maximum })
        }
    }

    func draw(in context: GraphicsContext, plot: WeeklyFlowPlot, scale: CGFloat = 1) {
        let bounds = plot.bounds
        let dayCount = Double(max(1, snapshot.days.count))
        let labels = snapshot.showsContributions ? [] : snapshot.chartLabelDayIndices
        let baseline = bounds.maxY
        var drawing = context
        drawing.opacity *= plot.detail
        var lower: [WeeklyFlowPlot.Vertex] = []
        let visible = plot.detail > 0 ? bands[...] : bands.suffix(1)
        for (provider, samples) in visible {
            let upper = zip(indices, samples).map { plot.vertex(at: Double($0) / dayCount, value: $1) }
            if plot.detail > 0 {
                var band = curve(upper)
                if let last = lower.last {
                    band.addLine(to: last.point)
                    appendCurve(Array(lower.reversed()), to: &band)
                } else {
                    band.addLine(to: CGPoint(x: bounds.maxX, y: baseline))
                    band.addLine(to: CGPoint(x: bounds.minX, y: baseline))
                }
                band.closeSubpath()
                drawing.fill(band, with: .linearGradient(theme.areaGradient(for: provider),
                    startPoint: CGPoint(x: 0, y: bounds.minY - 12 * scale), endPoint: CGPoint(x: 0, y: baseline)))
                drawing.stroke(curve(upper), with: .color(theme.color(for: provider)), lineWidth: 1.2 * scale)
            }
            lower = upper
        }

        if hasValue, let end = lower.last?.point {
            let foreground = theme.foreground
            context.stroke(curve(lower), with: .color(foreground.opacity(0.85)), lineWidth: 1.5 * scale)
            for (index, vertex) in zip(indices, lower) where labels.contains(index - 1) {
                context.fill(Path(ellipseIn: CGRect(x: vertex.point.x - 2, y: vertex.point.y - 2, width: 4, height: 4)),
                             with: .color(foreground))
            }
            let r = 4 * scale
            let centerY = min(end.y, baseline + (snapshot.showsContributions ? 1 : 24) * scale - r)
            context.fill(Path(ellipseIn: CGRect(x: end.x - r, y: centerY - r, width: r * 2, height: r * 2)),
                         with: .color(foreground))
        }
        var axis = Path()
        axis.move(to: CGPoint(x: bounds.minX, y: baseline))
        axis.addLine(to: CGPoint(x: bounds.maxX, y: baseline))
        drawing.stroke(axis, with: .color(theme.rule), lineWidth: 0.5 * scale)
        for index in labels {
            let label = Text(snapshot.chartLabel(for: snapshot.days[index]))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(theme.secondary)
            let x = bounds.minX + bounds.width * CGFloat(index + 1) / dayCount
            context.draw(label, at: CGPoint(x: x, y: baseline + 16),
                         anchor: index == snapshot.days.count - 1 ? .trailing : .center)
        }
    }

    private func curve(_ points: [WeeklyFlowPlot.Vertex]) -> Path {
        var path = Path()
        if let start = points.first { path.move(to: start.point) }
        appendCurve(points, to: &path)
        return path
    }

    private func appendCurve(_ points: [WeeklyFlowPlot.Vertex], to path: inout Path) {
        for (start, end) in zip(points, points.dropFirst()) {
            path.addCurve(to: end.point, control1: start.control(toward: end), control2: end.control(toward: start))
        }
    }
}

struct WeeklyContributionChart: View {
    let snapshot: WeeklyUsageSnapshot
    let theme: WeeklyCardTheme
    var reveal = WeeklyCardReveal.done

    var body: some View {
        let grid = WeeklyContributionGrid(snapshot: snapshot, theme: theme)
        return VStack(alignment: .leading, spacing: 7) {
            Canvas { context, size in
                let rail = WeeklyContributionGrid.rail
                let tiles = CGSize(width: size.width, height: size.height - rail)
                let pitch = grid.pitch(in: tiles)
                for month in snapshot.months {
                    let date = snapshot.days[month.lowerBound].date
                    let column = snapshot.contributionCell(at: month.lowerBound).column
                    let label = Text(snapshot.dateText(date, format: "MMM").uppercased())
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.secondary)
                    context.draw(label, at: CGPoint(x: CGFloat(column) * pitch, y: 0), anchor: .topLeading)
                }
                context.translateBy(x: 0, y: rail)
                grid.draw(in: context, size: tiles)
            }
                .frame(height: 79)
                .recapSlot(.days)
                .opacity(reveal.figures)
            HStack(spacing: 3) {
                Text("Daily tokens")
                Spacer()
                Text("Less").padding(.trailing, 2)
                ForEach([0.07, 0.26, 0.42, 0.62, 0.98], id: \.self) { opacity in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(theme.foreground.opacity(opacity))
                        .frame(width: 7, height: 7)
                }
                Text("More").padding(.leading, 2)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(theme.secondary)
            .materialized(reveal.detail)
        }
        .accessibilityHidden(true)
    }
}

/// The same seven rows travel from the landscape to the card. Resolve calendar
/// positions, token ranks and both palettes once, outside the animation clock.
struct WeeklyContributionGrid {
    private struct Cell {
        let column, row: Int
        let sky: Color?
        let card: Color
    }

    static let rail: CGFloat = 17
    private let gap: CGFloat = 1.8
    private let cells: [Cell]
    let columns: Int
    let activeSpan: ClosedRange<Double>?

    init(snapshot: WeeklyUsageSnapshot, theme: WeeklyCardTheme) {
        // Unpriced days would vanish if this followed API value, so it always shows tokens.
        let scale = UsageIntensityScale(values: snapshot.days.map(\.total))
        let empty = theme.foreground.opacity(0.07)
        cells = snapshot.days.enumerated().map { index, day in
            let cell = snapshot.contributionCell(at: index)
            guard let provider = day.leadingProvider else {
                return Cell(column: cell.column, row: cell.row, sky: nil, card: empty)
            }
            let strength = scale.opacity(for: day.total)
            let rgb = YearRecapTint.light(provider)
            let color = Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
            return Cell(column: cell.column, row: cell.row, sky: color.opacity(0.23 + 0.64 * strength),
                        card: theme.shade(for: provider, strength: max(0.24, strength)))
        }
        columns = (cells.last?.column ?? 0) + 1
        if let first = cells.first(where: { $0.sky != nil }), let last = cells.last(where: { $0.sky != nil }) {
            activeSpan = (Double(first.column) / Double(columns))...(Double(last.column + 1) / Double(columns))
        } else {
            activeSpan = nil
        }
    }

    func pitch(in size: CGSize) -> CGFloat {
        min((size.width + gap) / CGFloat(columns), (size.height + gap) / 7)
    }

    func draw(in context: GraphicsContext, size: CGSize, landscape: Double = 0, sweep: YearRecapSweep? = nil) {
        let pitch = pitch(in: size)
        let tileSize = CGSize(width: pitch - gap, height: pitch - gap)
        let quiet = Color.white.opacity(0.065)
        var sky = context, card = context
        sky.opacity *= landscape
        card.opacity *= 1 - landscape
        for cell in cells {
            let origin = CGPoint(x: CGFloat(cell.column) * pitch, y: CGFloat(cell.row) * pitch)
            let rect = CGRect(origin: origin, size: tileSize)
            let tile = Path(roundedRect: rect, cornerRadius: 1.5)
            if landscape > 0 {
                let slot = cell.column * 7 + cell.row
                let lit = cell.sky == nil ? 0 : (sweep?.brightness(slot) ?? 1)
                if lit < 1 { sky.fill(tile, with: .color(quiet.opacity(1 - lit))) }
                if let color = cell.sky, lit > 0 {
                    let lifted = sweep?.liftedFrame(rect, slot: slot)
                    let face = lifted.map { Path(roundedRect: $0, cornerRadius: 1.5) } ?? tile
                    sky.fill(face, with: .color(color.opacity(lit)))
                }
            }
            if landscape < 1 { card.fill(tile, with: .color(cell.card)) }
        }
    }
}
