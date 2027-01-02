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
        for places in 0...9 {
            for carry in [true, false] {
                let turns = (0...120).map { YearRecapReel.turn(progress: Double($0) / 120, places: places, carry: carry) }
                precondition(turns.first == 0 && turns.last == 1 && zip(turns, turns.dropFirst()).allSatisfy { $1 > $0 },
                             "every changing wheel runs upward without pausing")
                if carry {
                    precondition(abs(turns[60] - 0.5) < 0.00001, "a carry crosses as one, even when several digits roll over")
                }
                if places == 0 {
                    precondition(turns[1] == 1 / 120.0 && turns[119] == 119 / 120.0, "the last wheel never brakes between steps")
                }
            }
        }
        let counter = YearRecapCounter(start: "0", months: [["1", "2", "2", "3"], [], ["4", "5"], ["5"]])
        for month in [0, 2] {
            let positions = (0...120).map { i -> Double in
                let step = counter.step(YearRecapFilmPose(to: month, roll: Double(i) / 120))
                return Double(step.from) + step.progress
            }
            precondition(positions.first == (month == 0 ? 0 : 3) && positions.last == (month == 0 ? 3 : 5)
                         && zip(positions, positions.dropFirst()).allSatisfy { $1 > $0 },
                         "duplicate rounded values do not introduce holds between readings")
        }
        let flat = counter.step(YearRecapFilmPose(to: 3, roll: 0.4))
        precondition(flat.from == 5 && flat.to == 5, "no invented increase for unchanged amounts")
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
        let counter = YearRecapCounter(start: amounts[0], months: amounts.map { [$0] })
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
