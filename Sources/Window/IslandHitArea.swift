import AppKit

/// The part of the window that takes clicks: the island, centered at the
/// window's top edge. Everything else lets them through.
enum IslandHitArea {
    /// `point` is in window coordinates, with the origin at the bottom left.
    static func contains(_ point: NSPoint, island: CGSize, window: CGSize) -> Bool {
        let rect = NSRect(
            x: window.width / 2 - island.width / 2,
            y: window.height - island.height,
            width: island.width,
            height: island.height
        )
        // On the top row of the screen the cursor is at maxY, which
        // rect.contains leaves out.
        return NSMouseInRect(point, rect, false)
    }
}
