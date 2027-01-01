import CoreGraphics
import Foundation

@main
struct YearRecapMotionTests {
    static var assertions = 0

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() {
        let displays: [(name: String, rest: CGSize, notch: CGSize, screen: CGSize)] = [
            ("notched display", CGSize(width: 261, height: 32), CGSize(width: 185, height: 32), CGSize(width: 1512, height: 982)),
            ("small display", CGSize(width: 226, height: 24), CGSize(width: 150, height: 24), CGSize(width: 1280, height: 720)),
            ("island pinned open", CGSize(width: 373, height: 38), CGSize(width: 185, height: 38), CGSize(width: 1728, height: 1117))
        ]
        for display in displays {
            let layout = YearRecapLayout(rest: display.rest, notch: display.notch, screen: display.screen,
                                         card: CGSize(width: 540, height: 675))
            check(layout, on: display.name, screen: display.screen)
        }
        checkSpring()
        print("Year recap motion tests passed (\(assertions) assertions).")
    }

    static func check(_ layout: YearRecapLayout, on name: String, screen: CGSize) {
        let frame = 1.0 / 120
        let opening = stride(from: 0, through: YearRecapMotion.openDuration, by: frame).map { YearRecapMotion.opening($0, layout) }
        let finished = YearRecapMotion.opening(YearRecapMotion.openDuration, layout)
        expect(layout.fullHeight <= screen.height - 40, "\(name): the open recap fits the screen")
        expect(opening[0] == .rest(layout), "\(name): starts exactly as the island")
        expect(finished.top == layout.panelWidth && finished.body == layout.panelWidth && finished.height == layout.fullHeight,
               "\(name): settles on the panel size")
        expect(layout.cardFrame(finished) == CGRect(x: -layout.cardSize.width * layout.scale / 2, y: layout.cardTop,
                                                    width: layout.cardSize.width * layout.scale,
                                                    height: layout.cardSize.height * layout.scale),
               "\(name): the card settles in its place")
        expect(finished.progress == 1 && finished.controls == 1 && finished.year == 0 && finished.month == 0,
               "\(name): ends on the finished card with its buttons")

        let pour = YearRecapMotion.opening(YearRecapMotion.drop + 0.15, layout)
        expect((pour.height - layout.rest.height) / (layout.panelHeight - layout.rest.height)
               > (pour.body - layout.compactWidth) / (layout.panelWidth - layout.compactWidth) && pour.body > pour.top,
               "\(name): pours from the bottom edge, with the notch letting go last")
        checkFlow(opening, layout, "\(name) opening")

        for start in [0.05, 0.6, YearRecapMotion.drop + 0.2, 3, YearRecapMotion.openDuration] {
            let from = YearRecapMotion.opening(start, layout)
            let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map {
                YearRecapMotion.closing($0, from: from, layout)
            }
            let end = YearRecapMotion.closing(YearRecapMotion.closeDuration, from: from, layout)
            let restored = [(end.top, layout.rest.width), (end.body, layout.rest.width), (end.height, layout.rest.height)]
            expect(restored.allSatisfy { abs($0 - $1) < 0.5 } && end.mass == 0 && end.compact == 0,
                   "\(name): closing at \(start)s hands back the island as it was")
            expect(abs(closing[0].height - from.height) < 1 && abs(closing[0].body - from.body) < 1,
                   "\(name): closing at \(start)s continues from the current shape")
            checkFlow([from] + closing, layout, "\(name) closing at \(start)s")
        }
    }

    static func checkFlow(_ poses: [YearRecapPose], _ layout: YearRecapLayout, _ name: String) {
        for (index, pose) in poses.enumerated() {
            expect(pose.height >= layout.rest.height - 0.01, "\(name): never uncovers the notch, frame \(index)")
            guard pose.compact > 0.05 else { continue }
            let card = layout.cardFrame(pose)
            expect(card.maxY <= pose.height + 0.5 && abs(card.midX) + card.width / 2 <= max(pose.body, pose.top) / 2,
                   "\(name): the card stays inside the black, frame \(index)")
            let hidden = card.intersection(CGRect(x: -layout.notch.width / 2, y: 0, width: layout.notch.width, height: layout.notch.height))
            expect(hidden.isNull || hidden.width * hidden.height < card.width * card.height * 0.02,
                   "\(name): the notch does not cut the card, frame \(index)")
        }
        for (index, pair) in zip(poses, poses.dropFirst()).enumerated() {
            let jump = max(abs(pair.0.height - pair.1.height), abs(pair.0.body - pair.1.body), abs(pair.0.top - pair.1.top))
            expect(jump < 40, "\(name): moves without a jump, frame \(index) moved \(jump)")
        }
    }

    static func checkSpring() {
        for damping in [0.58, 0.74, 1] {
            expect(YearRecapMotion.spring(-1, response: 0.4, damping: damping) == 0
                   && YearRecapMotion.spring(5, response: 0.4, damping: damping) == 1, "a spring starts at 0 and settles at 1")
            expect(abs(YearRecapMotion.spring(1.1999, response: 0.4, damping: damping) - 1) < 0.0001,
                   "a spring has no visible step when it settles")
        }
    }
}
