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
    /// The headline number with this much of the period played, in pieces set side by side.
    func headline(through sweep: Double = 1) -> [AttributedString] {
        guard metric == .tokens else { return [money(through: sweep)] }
        let tokens = WeeklyUsageSnapshot.compactTokens(sweep < 1
            ? Int(snapshot.cumulativeTotal(through: sweep, metric: .tokens)) : snapshot.totalTokens)
        let font = Font.system(size: compact ? 94 : 112, weight: .regular, design: .rounded)
        return [(tokens.value, -3.0, theme.foreground), (tokens.unit, -2.0, theme.secondary)].map {
            var piece = AttributedString($0.0)
            piece.font = font
            piece.tracking = $0.1
            piece.foregroundColor = $0.2
            return piece
        }
    }
    static let headlineSpacing: CGFloat = 4

    var title: Text { styledTitle(titleText) }
    var titleText: String {
        metric == .apiValue && quote.currency == .usd ? snapshot.valueHeadline : snapshot.tokenHeadline
    }
    func styledTitle(_ text: String) -> Text {
        Text(text)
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

            VStack(spacing: 8) {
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
                Text(headline()[0])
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
                    ForEach(Array(headline().enumerated()), id: \.offset) { Text($0.element) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .recapSlot(.headline)
                .padding(.vertical, compact ? 0 : 2)
                .opacity(reveal.figures)
            }

            HStack(spacing: 0) {
                Text(metric == .apiValue ? snapshot.tokenLabel : snapshot.totalTokens == 1 ? "token" : "tokens")
                    .foregroundStyle(theme.foreground)
                Text("  ·  \(snapshot.activityLabel)")
                    .foregroundStyle(theme.secondary)
                Spacer()
            }
            .font(.system(size: 13, weight: .medium))
            .materialized(reveal.detail)
            .padding(.top, spacing.detail)
        }
    }

    private func money(through sweep: Double) -> AttributedString {
        var amount = quote.attributed(usd: sweep < 1
            ? snapshot.cumulativeTotal(through: sweep, metric: .apiValue) : snapshot.totalDollars)
        for run in Array(amount.runs) {
            let isInteger = run.numberPart == .integer || run.numberSymbol == .groupingSeparator
            let isCurrency = run.numberSymbol == .currency || String(amount[run.range].characters) == "<"
            let size: CGFloat = isInteger ? (compact ? 90 : 108)
                : isCurrency ? (compact ? 42 : 50) : (compact ? 34 : 40)
            amount[run.range].font = .system(size: size, weight: .regular, design: .rounded)
            amount[run.range].foregroundColor = isInteger ? theme.foreground : theme.secondary
        }
        var suffix = AttributedString(snapshot.valueSuffix)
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
    var sweep = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !snapshot.showsContributions {
                HStack {
                    Text(metric == .apiValue ? "Cumulative API value" : "Cumulative tokens")
                    Spacer()
                    Text(snapshot.durationLabel)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondary)
            }
            Canvas { context, size in draw(in: &context, size: size) }
                .recapSlot(.flow)
        }
        .accessibilityHidden(true)
    }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        // The contribution chart below supplies the month axis and spans the full width.
        let sharesAxis = snapshot.showsContributions
        let baseline = max(16, size.height - (sharesAxis ? 1 : 24))
        let inset: CGFloat = sharesAxis ? 4 : 12
        let height = max(1, baseline - 12)
        let width = max(1, size.width - inset * 2)
        let total = metric == .apiValue ? snapshot.totalDollars : Double(snapshot.totalTokens)
        let maximum = max(total, 0.000001)
        let dayCount = max(1, snapshot.days.count)
        let indices = snapshot.chartPointIndices
        func points(_ values: [Double]) -> [CGPoint] {
            indices.map { index in
                CGPoint(x: inset + width * CGFloat(index) / CGFloat(dayCount),
                        y: baseline - height * CGFloat(values[index] / maximum))
            }
        }
        var drawing = context
        if sweep < 1 {
            drawing.clip(to: Path(CGRect(x: 0, y: 0, width: inset + width * sweep, height: size.height)))
        }
        var boundary = Array(repeating: 0.0, count: dayCount + 1)
        for item in snapshot.rankedProviders(for: metric) {
            let values = snapshot.cumulativeValues(for: item.provider, metric: metric)
            let upper = zip(boundary, values).map(+)
            let lowerPoints = points(boundary)
            let upperPoints = points(upper)
            var band = curve(upperPoints)
            if let last = lowerPoints.last { band.addLine(to: last) }
            appendCurve(Array(lowerPoints.reversed()), to: &band)
            band.closeSubpath()
            let color = theme.color(for: item.provider)
            drawing.fill(band, with: .linearGradient(
                theme.areaGradient(for: item.provider),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: baseline)))
            drawing.stroke(curve(upperPoints), with: .color(color), lineWidth: 1.2)
            boundary = upper
        }

        let ridge = points(boundary)
        if total > 0 {
            drawing.stroke(curve(ridge), with: .color(theme.foreground.opacity(0.85)), lineWidth: 1.5)
            let markerIndices = sharesAxis ? [] : Set(snapshot.chartLabelDayIndices.map { $0 + 1 })
            for (index, point) in zip(indices, ridge) where markerIndices.contains(index) {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)),
                             with: .color(theme.foreground))
            }
            if let end = tip(of: ridge, at: inset + width * sweep) {
                context.fill(Path(ellipseIn: CGRect(x: end.x - 4, y: min(end.y, size.height - 4) - 4, width: 8, height: 8)),
                             with: .color(theme.foreground))
            }
        }
        var axis = Path()
        axis.move(to: CGPoint(x: inset, y: baseline))
        axis.addLine(to: CGPoint(x: size.width - inset, y: baseline))
        context.stroke(axis, with: .color(theme.rule), lineWidth: 0.5)
        for index in sharesAxis ? [] : snapshot.chartLabelDayIndices {
            let label = Text(snapshot.chartLabel(for: snapshot.days[index]))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(theme.secondary)
            context.draw(label, at: CGPoint(x: inset + width * CGFloat(index + 1) / CGFloat(dayCount), y: baseline + 16),
                         anchor: index == dayCount - 1 ? .trailing : .center)
        }
    }

    private func tip(of ridge: [CGPoint], at x: CGFloat) -> CGPoint? {
        guard sweep < 1, let next = ridge.firstIndex(where: { $0.x >= x }) else { return ridge.last }
        guard next > 0 else { return ridge.first }
        let (start, end) = (ridge[next - 1], ridge[next])
        let position = (x - start.x) / (end.x - start.x)
        return CGPoint(x: x, y: start.y + (end.y - start.y) * position * position * (3 - 2 * position))
    }

    private func curve(_ points: [CGPoint]) -> Path {
        var path = Path()
        if let start = points.first { path.move(to: start) }
        appendCurve(points, to: &path)
        return path
    }

    private func appendCurve(_ points: [CGPoint], to path: inout Path) {
        for (start, end) in zip(points, points.dropFirst()) {
            // Shared interpolation keeps cumulative bands ordered, with no overshoot.
            let middle = (start.x + end.x) / 2
            path.addCurve(to: end, control1: CGPoint(x: middle, y: start.y),
                          control2: CGPoint(x: middle, y: end.y))
        }
    }
}

struct WeeklyContributionChart: View {
    let snapshot: WeeklyUsageSnapshot
    let theme: WeeklyCardTheme
    var sweep = 1.0
    var reveal = WeeklyCardReveal.done
    private let rail: CGFloat = 17
    private let gap: CGFloat = 1.8

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Canvas { context, size in draw(in: &context, size: size) }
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

    private func pitch(in size: CGSize) -> CGFloat {
        min((size.width + gap) / CGFloat(snapshot.contributionCell(at: snapshot.days.count - 1).column + 1), (size.height - rail + gap) / 7)
    }

    /// The days of each month as one block, and where its name starts.
    func months(in size: CGSize) -> [(block: CGRect, name: CGPoint)] {
        let pitch = pitch(in: size)
        return snapshot.months.map { days in
            let cell = snapshot.contributionCell(at: days.lowerBound)
            let left = CGFloat(cell.column) + CGFloat(cell.row) / 7
            return (CGRect(x: left * pitch, y: rail, width: CGFloat(days.count) / 7 * pitch - gap, height: 7 * pitch - gap),
                    CGPoint(x: CGFloat(cell.column) * pitch, y: 0))
        }
    }

    /// The name of a month as it stands above its days.
    func name(ofMonthStarting date: Date) -> Text {
        Text(snapshot.dateText(date, format: "MMM").uppercased())
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundColor(theme.secondary)
    }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        // Unpriced days would vanish if this followed API value, so it always shows tokens.
        let scale = UsageIntensityScale(values: snapshot.days.map(\.total))
        let columns = snapshot.contributionCell(at: snapshot.days.count - 1).column + 1
        let pitch = pitch(in: size)
        for (index, day) in snapshot.days.enumerated() {
            let cell = snapshot.contributionCell(at: index)
            let origin = CGPoint(x: CGFloat(cell.column) * pitch, y: rail + CGFloat(cell.row) * pitch)
            let tile = Path(roundedRect: CGRect(origin: origin, size: CGSize(width: pitch - gap, height: pitch - gap)),
                            cornerRadius: 1.5)
            let empty = theme.foreground.opacity(0.07)
            let fill = day.leadingProvider.map { theme.shade(for: $0, strength: max(0.24, scale.opacity(for: day.total))) }
                ?? empty
            let lit = min(max((sweep * Double(columns + 3) - Double(cell.column)) / 3, 0), 1)
            if lit < 1 { context.fill(tile, with: .color(empty.opacity(1 - lit))) }
            context.fill(tile, with: .color(fill.opacity(lit)))
            if snapshot.calendar.component(.day, from: day.date) == 1 {
                context.draw(name(ofMonthStarting: day.date), at: CGPoint(x: origin.x, y: 0), anchor: .topLeading)
            }
        }
    }
}
