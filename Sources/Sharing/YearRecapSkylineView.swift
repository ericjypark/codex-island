import AppKit
import IOSurface
import Metal
import SwiftUI

/// The months on the screen. No scene means there is nothing to show.
struct YearRecapSkylineView: NSViewRepresentable {
    let renderer: YearRecapSkylineRenderer?
    let scene: YearRecapSkylineRenderer.Scene?

    func makeNSView(context: Context) -> Surface { Surface(renderer: renderer) }
    func updateNSView(_ view: Surface, context: Context) { view.show(scene) }

    final class Surface: NSView {
        private let renderer: YearRecapSkylineRenderer?
        // A CAMetalLayer shows its picture one frame after SwiftUI shows the edge around it, even when it
        // presents with the transaction. The contents of a plain layer change together with everything else.
        private let picture = CALayer()
        private var canvases: [YearRecapSkylineRenderer.Canvas] = []
        private var drawn: YearRecapSkylineRenderer.Scene?

        init(renderer: YearRecapSkylineRenderer?) {
            self.renderer = renderer
            super.init(frame: .zero)
            picture.actions = ["contents": NSNull()]
            layer = picture
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ scene: YearRecapSkylineRenderer.Scene?) {
            isHidden = scene == nil
            guard let scene, scene != drawn, let renderer else { return }
            drawn = scene
            if canvases.first?.size != scene.pixels {
                // One on the screen, one on its way there, and one to draw on.
                canvases = (0..<3).compactMap { _ in renderer.canvas(scene.pixels) }
            }
            guard let canvas = canvases.first else { return }
            renderer.draw(scene, on: canvas.texture)
            picture.contents = canvas.surface
            canvases = Array(canvases.dropFirst()) + [canvas]
        }
    }
}
