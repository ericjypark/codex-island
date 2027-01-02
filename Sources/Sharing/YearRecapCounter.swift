import SwiftUI

/// The fastest wheel runs straight through the checkpoints. The leading
/// figures spend more of each turn upright, turning together on a carry.
enum YearRecapReel {
    static func turn(progress: Double, places: Int, carry: Bool) -> Double {
        guard places > 0 else { return progress }
        let lead = min(1, Double(places) / 4)
        if carry {
            // A rollover and the digit it advances must cross the middle together.
            let inset = 0.19 * lead
            return YearRecapMotion.mix(progress, YearRecapMotion.ease(progress, inset, 1 - inset), 0.8)
        }
        // Stagger independent digits without changing their velocity at either end.
        let wave = 4 * progress * (1 - progress)
        return progress + (0.46 * lead - 0.20) * wave * wave
    }
}

/// A reel for each digit in the card's formatted amount. The decimal point, grouping
/// separators and affixes keep their own type and never travel with a reel.
struct YearRecapCounter {
    private struct Column {
        let through: Text
        let glyph: Text
        let digit: Int?

        init(_ amount: AttributedString, at i: AttributedString.Index) {
            let character = amount.characters[i]
            let part = AttributedString(amount[i...i])
            through = Text(AttributedString(amount[...i]))
            glyph = Text(part)
            digit = character.wholeNumberValue
        }
    }

    private struct Amount {
        let line: Text
        let prefix, suffix: Text
        let columns: [Column]
        let trailingCurrency: Bool
        let layoutKey: String?

        init(_ value: AttributedString, rolling: Bool) {
            var amount = value
            // Tabular digits keep separators and neighboring wheels still. The
            // last step closes the spacing to match the card's proportional type.
            if rolling {
                for run in Array(amount.runs) where run.numberPart != nil {
                    amount[run.range].font = run.font?.monospacedDigit()
                }
            }
            layoutKey = rolling ? String(amount.characters.map { $0.wholeNumberValue == nil ? $0 : "0" }) : nil
            line = Text(amount)
            let characters = amount.characters
            guard let first = characters.firstIndex(where: { $0.wholeNumberValue != nil }),
                  let last = characters.lastIndex(where: { $0.wholeNumberValue != nil }) else {
                prefix = line
                suffix = Text("")
                columns = []
                trailingCurrency = false
                return
            }
            prefix = Text(AttributedString(amount[..<first]))
            let tail = amount[characters.index(after: last)...]
            suffix = Text(AttributedString(tail))
            trailingCurrency = tail.runs.contains { $0.numberSymbol == .currency }
            columns = characters[first...last].indices.map { Column(amount, at: $0) }
        }
    }

    private struct Line {
        let size: CGSize
        let baseline, anchor: CGFloat
        let edges: [CGFloat]

        init(_ amount: Amount, in context: GraphicsContext) {
            func width(_ text: Text) -> CGFloat { context.resolve(text).measure(in: endless).width }
            let text = context.resolve(amount.line)
            size = text.measure(in: endless)
            baseline = text.firstBaseline(in: endless) - size.height / 2
            let prefix = width(amount.prefix)
            let stops = [prefix] + amount.columns.map { width($0.through) }
            // Pin the edge next to the currency, even if "<" or "+" comes and goes.
            let fixed = amount.trailingCurrency ? (stops.last ?? prefix) : prefix
            anchor = amount.columns.isEmpty ? 0 : fixed
            edges = stops.map { $0 - fixed }
        }
    }

    private final class Typesetting {
        let lines: [Line]
        let before, after: CGFloat

        init(_ amounts: [Amount], in context: GraphicsContext) {
            var layouts: [String: Line] = [:]
            lines = amounts.map { amount in
                if let key = amount.layoutKey, let line = layouts[key] { return line }
                let line = Line(amount, in: context)
                if let key = amount.layoutKey { layouts[key] = line }
                return line
            }
            before = lines.map(\.anchor).max() ?? 0
            after = lines.map { $0.size.width - $0.anchor }.max() ?? 0
        }
    }

    private let amounts: [Amount]
    private let ranges: [Range<Int>]
    private let cache = NSCache<NSNumber, Typesetting>()
    private static let endless = CGSize(width: 10_000, height: 10_000)

    init(start: AttributedString, months: [[AttributedString]]) {
        var values = [start]
        ranges = months.map { month in
            let first = values.count - 1
            for amount in month where amount != values.last {
                values.append(amount)
            }
            return first..<(values.count - 1)
        }
        amounts = values.indices.map { Amount(values[$0], rolling: $0 < values.count - 1) }
    }

    func step(_ film: YearRecapFilmPose) -> (from: Int, to: Int, progress: Double) {
        let range = ranges[film.to]
        let position = Double(range.count) * film.roll
        let from = range.lowerBound + Int(position)
        return (from, min(from + 1, range.upperBound), position - floor(position))
    }

    // The type is fixed for one recap. Only the display scale affects pixel rounding.
    private func typesetting(in context: GraphicsContext) -> Typesetting {
        let key = NSNumber(value: Double(context.environment.displayScale))
        if let value = cache.object(forKey: key) { return value }
        let value = Typesetting(amounts, in: context)
        cache.setObject(value, forKey: key)
        return value
    }

    /// A smaller amount may be wider. Fit the whole year on one scale.
    func annualFrame(in context: GraphicsContext, bounds: CGRect) -> CGRect {
        let type = typesetting(in: context)
        guard let last = type.lines.last else { return bounds }
        let scale = min(bounds.width / max(1, type.before + type.after), bounds.height / last.size.height)
        let inset = type.before - last.anchor
        return CGRect(x: bounds.minX + inset * scale, y: bounds.minY, width: last.size.width * scale, height: bounds.height)
    }

    func draw(in context: GraphicsContext, frame: CGRect, film: YearRecapFilmPose) {
        let lines = typesetting(in: context).lines
        guard let last = lines.last else { return }
        let (from, to, p) = step(film)
        let old = amounts[from], new = amounts[to]
        let index = p < 0.5 ? from : to
        let current = amounts[index]
        let scale = frame.width / last.size.width
        var layer = context
        layer.translateBy(x: frame.minX, y: frame.midY)
        layer.scaleBy(x: scale, y: scale)
        layer.translateBy(x: last.anchor, y: 0)
        let line = lines[index]
        guard !current.columns.isEmpty else {
            layer.draw(current.line, at: .zero, anchor: .leading)
            return
        }
        let rolling = p > 0 && p < 1 && !old.columns.isEmpty && !new.columns.isEmpty && old.line != new.line
        let a = rolling ? lines[from].edges : line.edges
        let b = rolling ? lines[to].edges : line.edges
        let ease = YearRecapMotion.ease(p, 0, 1)
        let left = YearRecapMotion.mix(a[0], b[0], ease)
        let end = YearRecapMotion.mix(a.last ?? left, b.last ?? left, ease)
        let size = last.size, baseline = last.baseline
        let band = CGRect(x: left, y: -size.height / 2, width: end - left, height: size.height)
        // Shape the currency separately at rest too. A trailing symbol otherwise shifts
        // by a pixel as different digit runs are rounded to screen coordinates.
        func affix(_ value: Text, x: CGFloat, anchor: UnitPoint) {
            let text = layer.resolve(value)
            layer.draw(text, at: CGPoint(x: x, y: baseline - text.firstBaseline(in: Self.endless)), anchor: anchor)
        }
        affix(current.prefix, x: left, anchor: .topTrailing)
        affix(current.suffix, x: end, anchor: .topLeading)
        guard rolling else {
            layer.clip(to: Path(band))
            layer.draw(current.line, at: CGPoint(x: -line.anchor, y: 0), anchor: .leading)
            return
        }
        var wheels = layer
        wheels.clipToLayer { mask in
            let gradient = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.16),
                                             .init(color: .white, location: 0.84), .init(color: .clear, location: 1)])
            mask.fill(Path(band), with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: band.minY),
                                                      endPoint: CGPoint(x: 0, y: band.maxY)))
        }
        func paint(_ value: Text, x: CGFloat, width: CGFloat = .infinity, turn: Double = 0, opacity: Double = 1) {
            guard abs(turn) < 1 else { return }
            var part = turn == 0 ? layer : wheels
            let text = part.resolve(value)
            let metrics = text.measure(in: Self.endless)
            // Rotate around the middle of the numeral, measured up from its baseline.
            let center = metrics.height * 0.31
            let angle = 1.45 * turn
            part.opacity *= opacity * (1 - YearRecapMotion.ease(abs(turn), 0.18, 0.90))
            part.translateBy(x: x, y: baseline - center + metrics.height * 0.50 * sin(angle))
            part.scaleBy(x: min(1, (width + 1) / max(1, metrics.width)), y: cos(angle))
            part.draw(text, at: CGPoint(x: 0, y: center - text.firstBaseline(in: Self.endless)), anchor: .top)
        }

        // Match from the units place so a carry opens a new column next to the prefix.
        let count = new.columns.count
        let added = count - old.columns.count
        func changes(_ i: Int) -> Bool {
            i < added || new.columns[i].digit != old.columns[i - added].digit
        }
        let firstChange = new.columns.indices.first(where: changes) ?? 0
        let lastChange = new.columns.indices.last(where: changes) ?? 0
        for (i, column) in new.columns.enumerated() {
            let j = i - added
            let x = (b[i] + b[i + 1]) / 2
            guard old.columns.indices.contains(j) else {
                let appear = YearRecapMotion.ease(p, 0.14, 0.86)
                let opening = (b[i + 1] - b[i]) * ease
                paint(column.glyph, x: left + (x - b[0]) * ease, width: opening,
                      turn: column.digit == nil ? 0 : 1 - appear, opacity: appear)
                continue
            }
            let center = YearRecapMotion.mix((a[j] + a[j + 1]) / 2, x, ease)
            guard let from = old.columns[j].digit, let to = column.digit, from != to else {
                paint(column.glyph, x: center)
                continue
            }
            let turn = YearRecapReel.turn(progress: p, places: lastChange - i, carry: i == firstChange || to < from)
            let slot = YearRecapMotion.mix(a[j + 1] - a[j], b[i + 1] - b[i], ease)
            paint(old.columns[j].glyph, x: center, width: slot, turn: -turn)
            paint(column.glyph, x: center, width: slot, turn: 1 - turn)
        }
    }
}
