import AppKit

@main
struct IslandHitAreaTests {
    static func main() {
        var checks = 0
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            checks += 1
        }
        func hit(_ x: CGFloat, _ y: CGFloat) -> Bool {
            IslandHitArea.contains(NSPoint(x: x, y: y), island: CGSize(width: 300, height: 40), window: CGSize(width: 900, height: 360))
        }
        check(hit(450, 360), "The top row of the screen belongs to the island")
        check(hit(450, 359), "The second row belongs to the island")
        check(hit(450, 321), "The island's bottom row belongs to it")
        check(!hit(450, 320), "The row below the island lets clicks through")
        check(hit(300, 360) && !hit(299, 360), "The island starts at its left edge")
        check(hit(599, 360) && !hit(600, 360), "The island ends at its right edge")
        print("PASS \(checks) island hit area checks")
    }
}
