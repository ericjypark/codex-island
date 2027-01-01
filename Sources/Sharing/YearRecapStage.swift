import AppKit
import SwiftUI

@MainActor
final class YearRecapStageController {
    static let shared = YearRecapStageController()
    private(set) var window: NSWindow?
    private var backdrop: NSWindow?

    /// Returns whether there was a display to show it on.
    func show(snapshot: WeeklyUsageSnapshot, island: IslandWindowController) -> Bool {
        guard window == nil, let screen = DisplayInfo.currentTarget()?.screen ?? NSScreen.main else { return false }
        let defaults = UserDefaults.standard
        let metric: WeeklyCardMetric = snapshot.hasPricedUsage
            ? defaults.string(forKey: "WeeklyCard.metric").flatMap(WeeklyCardMetric.init) ?? .apiValue : .tokens
        let currency = defaults.string(forKey: "WeeklyCard.currency").flatMap(DisplayCurrency.init)
            ?? CurrencyStore.shared.currency
        if island.model.state == .expanded {
            withAnimation(.closeMorph) { island.model.setState(.compact) }
        }
        // The blur has its own window because it only fades evenly with window opacity, not view opacity.
        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        let dim = NSHostingView(rootView: Color.black.opacity(0.45).ignoresSafeArea())
        dim.autoresizingMask = [.width, .height]
        blur.addSubview(dim)
        let backdrop = Self.overlay(on: screen, level: -1, content: blur)
        backdrop.alphaValue = 0
        // Above the island, which it covers at the same size before it starts to move.
        let stage = Self.overlay(on: screen, level: 1, content: NSHostingView(rootView: YearRecapStage(
            snapshot: snapshot, metric: metric, quote: CurrencyStore.shared.quote(for: currency) ?? .usd,
            layout: { [model = island.model] in
                YearRecapLayout(rest: model.size, notch: CGSize(width: model.notch.width, height: model.notch.height),
                                screen: screen.frame.size, card: WeeklyCardFormat.feed.size)
            },
            // Fades rather than switches, because the island's glow reaches past the black that covers it.
            // It is only ever partly visible under solid black, or the desktop would show through both.
            hideIsland: { [weak island] in Self.fade(island?.window, to: $0 ? 0 : 1, duration: $0 ? 0.1 : 0.2) },
            showBackdrop: { Self.fade(backdrop, to: $0 ? 1 : 0, duration: $0 ? 0.6 : 0.5) },
            onCustomize: { WeeklyCardWindowController.shared.show(period: .lastYear, refresh: false, on: screen) },
            onClosed: { [weak self, weak island] in
                // The closing animation has normally done this by now. If it were ever cut short, the island would stay gone.
                Self.fade(island?.window, to: 1, duration: 0)
                self?.close()
            }
        )))
        window = stage
        self.backdrop = backdrop
        backdrop.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        stage.makeKeyAndOrderFront(nil)
        return true
    }

    private static func overlay(on screen: NSScreen, level: Int, content: NSView) -> NSWindow {
        let window = BorderlessFloatingWindow(contentRect: screen.frame, styleMask: .borderless,
                                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + level)
        window.collectionBehavior = .moveToActiveSpace
        window.contentView = content
        window.setFrame(screen.frame, display: true)
        return window
    }

    private static func fade(_ window: NSWindow?, to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window?.animator().alphaValue = alpha
        }
    }

    private func close() {
        window?.orderOut(nil)
        backdrop?.orderOut(nil)
        window = nil
        backdrop = nil
        // Switching apps stalls drawing, so it waits until the windows are gone. An accessory
        // app never owns the menu bar, so its owner is the app the user was in.
        DispatchQueue.main.async {
            if !WeeklyCardWindowController.shared.isShowing {
                NSWorkspace.shared.menuBarOwningApplication?.activate(options: [])
            }
        }
    }
}

struct YearRecapStage: View {
    let snapshot: WeeklyUsageSnapshot
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote
    let layout: () -> YearRecapLayout
    let hideIsland: (Bool) -> Void
    let showBackdrop: (Bool) -> Void
    let onCustomize: () -> Void
    let onClosed: () -> Void
    @State private var began: Date?
    @State private var openClock = 0.0
    @State private var closeClock = 0.0
    @State private var closingFrom: YearRecapPose?

    var body: some View {
        YearRecapScene(openClock: openClock, closeClock: closeClock, closingFrom: closingFrom, layout: layout(),
                       snapshot: snapshot, metric: metric, quote: quote, hideIsland: hideIsland, showBackdrop: showBackdrop,
                       onCustomize: { onCustomize(); dismiss() }, onDismiss: dismiss)
            .onAppear(perform: present)
    }

    private func present() {
        began = Date()
        withAnimation(.linear(duration: YearRecapMotion.openDuration)) { openClock = YearRecapMotion.openDuration }
    }

    private func dismiss() {
        guard closingFrom == nil, let began else { return }
        let elapsed = min(Date().timeIntervalSince(began), YearRecapMotion.openDuration)
        closingFrom = YearRecapMotion.opening(elapsed, layout())
        withAnimation(.linear(duration: YearRecapMotion.closeDuration)) { closeClock = YearRecapMotion.closeDuration }
        DispatchQueue.main.asyncAfter(deadline: .now() + YearRecapMotion.closeDuration + 0.03, execute: onClosed)
    }
}

struct YearRecapScene: View, Animatable {
    var openClock: Double
    var closeClock: Double
    let closingFrom: YearRecapPose?
    let layout: YearRecapLayout
    let snapshot: WeeklyUsageSnapshot
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote
    let hideIsland: (Bool) -> Void
    let showBackdrop: (Bool) -> Void
    let onCustomize: () -> Void
    let onDismiss: () -> Void

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(openClock, closeClock) }
        set { (openClock, closeClock) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let pose = closingFrom.map { YearRecapMotion.closing(closeClock, from: $0, layout) }
            ?? YearRecapMotion.opening(openClock, layout)
        GeometryReader { geometry in
            let center = geometry.size.width / 2
            ZStack {
                // A fully clear window would let clicks through to whatever is behind it.
                Color.black.opacity(0.01)
                    .onTapGesture { if openClock >= YearRecapMotion.yearEnd { onDismiss() } }
                YearRecapLiquidShape(liquid: pose.liquid).fill(.black)
                    .opacity(pose.mass)
                surface(pose, in: geometry.size)
                ZStack {
                    // The screen fills with color behind the island, not over it.
                    if pose.islandInFront {
                        YearRecapLiquidShape(liquid: YearRecapLiquid(island: pose.liquid.island)).fill(.black)
                    }
                    Text(snapshot.dateText(snapshot.interval.start, format: "yyyy"))
                        .materialized(pose.year)
                        .position(x: center + pose.wings / 2 - YearRecapLayout.wingInset, y: layout.notch.height / 2)
                    YearRecapMonthReel(position: pose.film.sweep * 12)
                        .materialized(pose.month)
                        .position(x: center - pose.wings / 2 + YearRecapLayout.wingInset, y: layout.notch.height / 2)
                }
                .font(Typography.bodyNumber)
                .foregroundStyle(.white)
                .opacity(pose.mass)
                controls
                    .materialized(pose.controls)
                    .allowsHitTesting(pose.controls > 0.5)
                    .position(x: center, y: layout.controlsCenter)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        // Tied to the animation's own clock, because delayed dispatches may run 10% late.
        .onChange(of: pose.hidesIsland, perform: hideIsland)
        .onChange(of: pose.backdrop, perform: showBackdrop)
    }

    /// The colored surface and everything on it, laid out over the whole screen.
    private func surface(_ pose: YearRecapPose, in size: CGSize) -> some View {
        let card = WeeklyUsageCard(snapshot: snapshot, format: .feed, metric: metric, quote: quote,
                                   reveal: WeeklyCardReveal(progress: pose.progress, whole: pose.whole))
        let scale = pose.content.width / WeeklyCardFormat.feed.size.width
        let logo = pose.card.width * 0.55
        let center = CGPoint(x: size.width / 2 + pose.card.midX, y: pose.card.midY)
        let shape = YearRecapSurface(frame: pose.card, radius: pose.radius)
        return YearRecapCard(card: card)
            .equatable()
            .clipShape(RoundedRectangle(cornerRadius: max(0, pose.radius) / scale, style: .continuous))
            .scaleEffect(scale)
            .position(x: size.width / 2 + pose.content.midX, y: pose.content.midY)
            // Drawn ahead of time rather than clipped away, or its first drawing would stall the flood.
            .opacity(pose.card.insetBy(dx: -1, dy: -1).contains(pose.content) ? 1 : 0.002)
            .overlayPreferenceValue(YearRecapSlots.self) { slots in
                GeometryReader { proxy in
                    if !pose.whole, pose.film.title > 0 {
                        YearRecapFilm(pose: pose.film, card: card, slots: slots.mapValues { proxy[$0] }, cardScale: scale)
                            .clipShape(shape)
                    }
                }
            }
            .overlay {
                shape.fill(card.theme.background).opacity(pose.cover)
                WeeklyCardBrandMark().foregroundStyle(card.theme.foreground)
                    .frame(width: logo, height: logo)
                    .materialized(pose.logo)
                    .position(center)
            }
            .background {
                // Shadows of a plain shape, so they are not redrawn while the card fills in.
                shape.fill(card.theme.background)
                    .shadow(color: card.theme.background.opacity(0.55 * pose.shadow), radius: 60)
                    .shadow(color: .black.opacity(0.35 * pose.shadow), radius: 24, y: 16)
            }
            .materialized(pose.compact, anchor: UnitPoint(x: center.x / size.width, y: center.y / size.height))
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: onCustomize) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                    Text(L10n.tr("Share or customize"))
                }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: YearRecapLayout.controlsHeight)
                    .background(Capsule().fill(.white))
            }
            Button(action: onDismiss) {
                Text(L10n.tr("Close"))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 16)
                    .frame(height: YearRecapLayout.controlsHeight)
                    .background(Capsule().fill(.white.opacity(0.12)))
            }
            .keyboardShortcut(.cancelAction)
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

struct YearRecapSurface: Shape {
    let frame: CGRect
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: max(0, radius), style: .continuous).path(in: frame.offsetBy(dx: rect.midX, dy: 0))
    }
}

struct YearRecapLiquidShape: Shape {
    let liquid: YearRecapLiquid

    func path(in rect: CGRect) -> Path {
        let step: CGFloat = 0.5
        let rows = stride(from: 0, through: liquid.bottom, by: step).map { (y: $0, half: liquid.halfWidth(at: $0)) }
        // Empty rows part the island from the drop.
        return rows.split { $0.half == 0 }.reduce(into: Path()) { path, piece in
            path.addLines(piece.map { CGPoint(x: rect.midX + $0.half, y: $0.y) }
                          + piece.reversed().map { CGPoint(x: rect.midX - $0.half, y: $0.y) })
            path.closeSubpath()
        }
    }
}

/// Month names roll past like a picker while the year plays.
private struct YearRecapMonthReel: View {
    let position: Double
    private static let names: [String] = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.shortMonthSymbols
    }()

    var body: some View {
        let month = min(Int(position), 11)
        let turn = month == 11 ? 0 : YearRecapMotion.ease(position - Double(month), 0.6, 1)
        ZStack {
            Text(Self.names[month]).offset(y: -14 * turn).opacity(1 - turn).blur(radius: 2 * turn)
            if turn > 0 {
                Text(Self.names[month + 1]).offset(y: 14 * (1 - turn)).opacity(turn).blur(radius: 2 * (1 - turn))
            }
        }
    }
}

private struct YearRecapCard: View, Equatable {
    let card: WeeklyUsageCard

    // The rest never changes while the recap is up, so the card is only redrawn as it fills in.
    nonisolated static func == (left: Self, right: Self) -> Bool { left.card.reveal == right.card.reveal }

    var body: some View { card }
}
