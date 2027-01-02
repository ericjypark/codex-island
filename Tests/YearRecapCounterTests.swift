import SwiftUI

@main
struct YearRecapCounterTests {
    @MainActor static func main() {
        checkReels()
        for (code, locale) in [("KRW", "ko_KR"), ("USD", "en_US"), ("EUR", "de_DE"), ("CAD", "fr_CA"),
                               ("GBP", "en_GB"), ("JPY", "ja_JP"), ("CNY", "zh_CN"), ("AUD", "en_AU"),
                               ("CHF", "de_CH"), ("SEK", "sv_SE")] {
            checkCurrency(code, locale: locale)
        }
        print("Year recap counter tests passed.")
    }

    static func checkReels() {
        for from in 0...9 {
            for to in 0...9 {
                let steps = (0...60).map { YearRecapReel(from: from, to: to, order: 0.5, progress: Double($0) / 60) }
                precondition(steps.first?.outgoing == from && steps.first?.fraction == 0
                    && steps.last?.outgoing == to && steps.last?.fraction == 0, "every reel starts and lands on the formatted digit")
                let positions = steps.map { Double(($0.outgoing - from + 10) % 10) + $0.fraction }
                precondition(positions == positions.sorted() && (from != to || positions.allSatisfy { $0 == 0 }),
                       "digits always roll up through nine and zero, unchanged digits stay still")
            }
        }
        let left = YearRecapReel(from: 9, to: 0, order: 0, progress: 0.8)
        let right = YearRecapReel(from: 9, to: 0, order: 1, progress: 0.8)
        precondition(left.outgoing == 0 && right.outgoing == 9 && right.incoming == 0 && right.fraction > 0,
               "the left reel lands while the right one is still turning")
    }

    @MainActor static func checkCurrency(_ code: String, locale: String) {
        // Only the currency is visible. Its pixels must stay put through carries and at rest.
        let style = FloatingPointFormatStyle<Double>.Currency(code: code).locale(Locale(identifier: locale))
        let amounts = [9.99, 325.29, 1_298.05, 45_188.60].map { value in
            var label = value.formatted(style.attributed)
            for run in Array(label.runs) {
                let symbol = run.numberSymbol == .currency
                label[run.range].font = .system(size: symbol ? 42 : run.numberPart == .integer ? 90 : 34, design: .rounded)
                label[run.range].foregroundColor = symbol ? .white : .clear
            }
            return label
        }
        let counter = YearRecapCounter(amounts)
        let bounds = CGRect(x: 0, y: 0, width: 640, height: 128)
        var first: Data?
        for index in amounts.indices.dropLast() {
            for progress in [0.0, 0.1, 0.33, 0.65, 0.95, 1.0] {
                let film = YearRecapFilmPose(from: index, to: index + 1, roll: progress)
                let canvas = Canvas { context, _ in
                    let frame = counter.annualFrame(in: context, bounds: bounds)
                    counter.draw(in: context, frame: frame, film: film)
                }.frame(width: bounds.width, height: bounds.height)
                guard let bytes = ImageRenderer(content: canvas).cgImage?.dataProvider?.data else {
                    fatalError("Could not render the counter for \(code)")
                }
                let pixels = bytes as Data
                if let first {
                    precondition(first == pixels, "\(code) moved during the roll at \(progress)")
                } else {
                    precondition(pixels.contains { $0 > 0 }, "Missing currency symbol for \(code)")
                    first = pixels
                }
            }
        }
    }
}
