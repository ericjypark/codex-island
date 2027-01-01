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
        let place = CGRect(x: -layout.cardSize.width * layout.scale / 2, y: layout.cardTop,
                           width: layout.cardSize.width * layout.scale, height: layout.cardSize.height * layout.scale)
        expect(layout.controlsCenter + YearRecapLayout.controlsHeight / 2 + 20 <= screen.height, "\(name): the card and buttons fit the screen")
        expect(opening[0].island.top == layout.rest.width && opening[0].island.body == layout.rest.width
               && opening[0].island.bottom == layout.rest.height && opening[0].mass == 0, "\(name): starts exactly as the island")
        expect(finished.island == YearRecapPose.rest(layout).island && finished.mass == 0, "\(name): gives the island back once the year has played")
        expect(layout.cardFrame(finished) == place, "\(name): the card settles in its place")
        expect(finished.progress == 1 && finished.controls == 1 && finished.year == 0 && finished.month == 0,
               "\(name): ends on the finished card with its buttons")

        let pour = YearRecapMotion.opening(YearRecapMotion.drop + 0.15, layout).island
        expect((pour.bottom - layout.rest.height) / (layout.pourSize.height - layout.rest.height)
               > (pour.body - layout.compactWidth) / (layout.pourSize.width - layout.compactWidth) && pour.body > pour.top,
               "\(name): pours from the bottom edge, still held by the notch")
        checkNeck(layout, name, place)
        checkFlow(opening, layout, "\(name) opening")
        for (index, pose) in opening.enumerated() where pose.neck.isEmpty && pose.compact > 0.05 {
            expect(holds(pose.island, layout.cardFrame(pose)), "\(name): the card stays inside the black until it is let go, frame \(index)")
        }

        for start in [0.05, 0.6, YearRecapMotion.drop + 0.2, YearRecapMotion.release + 0.1, 3, YearRecapMotion.openDuration] {
            let from = YearRecapMotion.opening(start, layout)
            let closing = stride(from: 0, to: YearRecapMotion.closeDuration, by: frame).map {
                YearRecapMotion.closing($0, from: from, layout)
            }
            let end = YearRecapMotion.closing(YearRecapMotion.closeDuration, from: from, layout)
            let restored = [(end.island.top, layout.rest.width), (end.island.body, layout.rest.width), (end.island.bottom, layout.rest.height)]
            expect(restored.allSatisfy { abs($0 - $1) < 0.5 } && end.mass == 0 && end.compact == 0,
                   "\(name): closing at \(start)s hands back the island as it was")
            expect(closing[0].island.bottom == from.island.bottom && layout.cardFrame(closing[0]) == layout.cardFrame(from),
                   "\(name): closing at \(start)s continues from the current shape")
            expect(closing.dropFirst(36).allSatisfy { $0.compact < 0.05 || holds($0.island, layout.cardFrame($0)) },
                   "\(name): closing at \(start)s ends with the card inside the black")
            checkFlow([from] + closing, layout, "\(name) closing at \(start)s")
            expect(!end.hidesIsland && !end.backdrop, "\(name): closing at \(start)s leaves the island and the screen visible")
        }
    }

    static func holds(_ black: YearRecapDrop, _ card: CGRect) -> Bool {
        card.maxY <= black.bottom + 0.5 && abs(card.midX) + card.width / 2 <= max(black.body, black.top) / 2
    }

    static func checkNeck(_ layout: YearRecapLayout, _ name: String, _ place: CGRect) {
        let held = YearRecapMotion.opening(YearRecapMotion.release - 0.0001, layout).island
        let letGo = YearRecapMotion.opening(YearRecapMotion.release, layout).neck[1]
        expect(abs(held.body - letGo.body) < 1 && abs(held.bottom - letGo.bottom) < 1
               && abs(held.top - letGo.top) < 1 && abs(held.shoulder - letGo.shoulder) < 1, "\(name): lets go without changing shape")
        for time in stride(from: YearRecapMotion.release, to: YearRecapMotion.pinch, by: 1.0 / 120) {
            let neck = YearRecapMotion.opening(time, layout).neck
            expect(neck[0].bottom >= neck[1].y, "\(name): the neck holds until it breaks")
        }
        let broken = YearRecapMotion.opening(YearRecapMotion.pinch + 0.03, layout).neck
        expect(broken[0].bottom < broken[1].y - 2, "\(name): then it breaks")
        let gone = YearRecapMotion.opening(YearRecapMotion.pinch + 0.3, layout)
        expect(gone.neck[0].bottom <= layout.rest.height && place.insetBy(dx: 2, dy: 4).contains(
            CGRect(x: -gone.neck[1].body / 2, y: gone.neck[1].y, width: gone.neck[1].body, height: gone.neck[1].bottom - gone.neck[1].y)),
               "\(name): and both halves end up out of sight")
    }

    static func checkFlow(_ poses: [YearRecapPose], _ layout: YearRecapLayout, _ name: String) {
        for (index, pose) in poses.enumerated() {
            expect(pose.island.bottom >= layout.rest.height - 0.01, "\(name): never uncovers the notch, frame \(index)")
            guard pose.compact > 0.15 else { continue }
            let card = layout.cardFrame(pose)
            let hidden = card.intersection(CGRect(x: -layout.notch.width / 2, y: 0, width: layout.notch.width, height: layout.notch.height))
            expect(hidden.isNull || hidden.width * hidden.height < card.width * card.height * 0.02,
                   "\(name): the notch does not cut the card, frame \(index)")
        }
        for index in poses.indices.dropFirst() where poses[index].hidesIsland != poses[index - 1].hidesIsland {
            let fade = poses[index..<min(index + (poses[index].hidesIsland ? 12 : 24), poses.count)]
            expect(fade.allSatisfy { $0.mass > 0.99 }, "\(name): stays solid black while the island swaps underneath, frame \(index)")
        }
        for (index, pair) in zip(poses, poses.dropFirst()).enumerated() {
            let (before, after) = (layout.cardFrame(pair.0), layout.cardFrame(pair.1))
            let card = max(abs(before.minY - after.minY), abs(before.maxY - after.maxY), abs(before.midX - after.midX))
            let black = pair.0.neck.isEmpty == pair.1.neck.isEmpty
                ? max(abs(pair.0.island.bottom - pair.1.island.bottom), abs(pair.0.island.body - pair.1.island.body)) : 0
            expect(max(card, black) < 48, "\(name): moves without a jump, frame \(index) moved \(max(card, black))")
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
