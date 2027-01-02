import SwiftUI

/// The wheels slow to a stop from left to right. Limit the visible steps so even
/// the last few months have several frames per digit on a 60 Hz display.
struct YearRecapReel {
    let outgoing, incoming: Int
    let fraction: Double

    init(from: Int, to: Int, order: Double, progress: Double) {
        let distance = (to - from + 10) % 10
        let steps = min(distance, 3)
        let turn = YearRecapMotion.ease(progress, 0.1 * order, 0.78 + 0.22 * order) * Double(steps)
        let index = Int(turn)
        func value(_ step: Int) -> Int {
            guard steps > 0 else { return from }
            let advance = Double(min(step, steps) * distance) / Double(steps)
            return (from + Int(advance.rounded())) % 10
        }
        outgoing = value(index)
        incoming = value(index + 1)
        fraction = turn - Double(index)
    }
}

/// A reel for each digit in the card's formatted amount. The decimal point, grouping
/// separators and affixes keep their own type and never travel with a reel.
struct YearRecapCounter {
    private struct Column {
        let through: Text
        let glyph: Text
        let digit: Int?
        let style: AttributeContainer
        let zero: Int

        init(_ amount: AttributedString, at i: AttributedString.Index) {
            let character = amount.characters[i]
            let part = AttributedString(amount[i...i])
            through = Text(AttributedString(amount[...i]))
            glyph = Text(part)
            digit = character.wholeNumberValue
            style = part.runs.first?.attributes ?? AttributeContainer()
            zero = Int(character.unicodeScalars.first?.value ?? 48) - (digit ?? 0)
        }

        func text(_ value: Int) -> Text {
            guard value != digit, let scalar = Unicode.Scalar(zero + value) else { return glyph }
            return Text(AttributedString(String(scalar), attributes: style))
        }
    }

    private struct Amount {
        let line: Text
        let prefix, suffix: Text
        let columns: [Column]
        let trailingCurrency: Bool

        init(_ amount: AttributedString) {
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
            lines = amounts.map { Line($0, in: context) }
            before = lines.map(\.anchor).max() ?? 0
            after = lines.map { $0.size.width - $0.anchor }.max() ?? 0
        }
    }

    private let amounts: [Amount]
    private let cache = NSCache<NSNumber, Typesetting>()
    private static let endless = CGSize(width: 10_000, height: 10_000)

    init(_ values: [AttributedString]) {
        amounts = values.map(Amount.init)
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
        let old = amounts[film.from], new = amounts[film.to], current = amounts[film.caption]
        let p = film.roll
        let scale = frame.width / last.size.width
        var layer = context
        layer.translateBy(x: frame.minX, y: frame.midY)
        layer.scaleBy(x: scale, y: scale)
        layer.translateBy(x: last.anchor, y: 0)
        let line = lines[film.caption]
        guard !current.columns.isEmpty else {
            layer.draw(current.line, at: .zero, anchor: .leading)
            return
        }
        let rolling = p > 0 && p < 1 && !old.columns.isEmpty && !new.columns.isEmpty && old.line != new.line
        let a = rolling ? lines[film.from].edges : line.edges
        let b = rolling ? lines[film.to].edges : line.edges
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
        for (i, column) in new.columns.enumerated() {
            let j = i + old.columns.count - count
            let x = (b[i] + b[i + 1]) / 2
            guard old.columns.indices.contains(j) else {
                let appear = YearRecapMotion.ease(p, 0.36, 0.86)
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
            let order = Double(i) / Double(max(1, count - 1))
            let reel = YearRecapReel(from: from, to: to, order: order, progress: p)
            let slot = YearRecapMotion.mix(a[j + 1] - a[j], b[i + 1] - b[i], ease)
            paint(column.text(reel.outgoing), x: center, width: slot, turn: -reel.fraction)
            paint(column.text(reel.incoming), x: center, width: slot, turn: 1 - reel.fraction)
        }
    }
}
