import AppKit
import SwiftUI

@MainActor
final class YearRecapStageController {
    static let shared = YearRecapStageController()
    private(set) var window: NSWindow?
    private var backdrop: NSWindow?

    func show(snapshot: WeeklyUsageSnapshot, island: IslandWindowController) {
        guard window == nil, let screen = DisplayInfo.currentTarget()?.screen ?? NSScreen.main else { return }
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
            onClosed: { [weak self] in self?.close() }
        )))
        window = stage
        self.backdrop = backdrop
        backdrop.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        stage.makeKeyAndOrderFront(nil)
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
        let shape = YearRecapSilhouette(drops: pose.neck + [pose.island])
        GeometryReader { geometry in
            let center = geometry.size.width / 2
            let frame = layout.cardFrame(pose)
            ZStack {
                // A fully clear window would let clicks through to whatever is behind it.
                Color.black.opacity(0.01)
                    .onTapGesture { if openClock >= YearRecapMotion.yearEnd { onDismiss() } }
                ZStack {
                    shape.fill(.black)
                        .shadow(color: .black.opacity(0.45 * pose.open), radius: 30, y: 14)
                    // Keeps the edge readable over dark windows, as the Dynamic Island does.
                    shape.stroke(.white.opacity(0.13 * pose.open), lineWidth: 1)
                    Text(snapshot.dateText(snapshot.interval.start, format: "yyyy"))
                        .materialized(pose.year)
                        .position(x: center + pose.wings / 2 - YearRecapLayout.wingInset, y: layout.notch.height / 2)
                    YearRecapMonthReel(position: WeeklyCardReveal(progress: pose.progress).sweep * 12)
                        .materialized(pose.month)
                        .position(x: center - pose.wings / 2 + YearRecapLayout.wingInset, y: layout.notch.height / 2)
                }
                .font(Typography.bodyNumber)
                .foregroundStyle(.white)
                .opacity(pose.mass)
                card(pose)
                    .position(x: center + frame.midX, y: frame.midY)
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

    private func card(_ pose: YearRecapPose) -> some View {
        let scale = layout.cardScale(pose)
        let radius = YearRecapMotion.mix(4.5, 20, pose.card)
        let theme = snapshot.tier(for: metric, quote: quote).theme
        return YearRecapCard(progress: pose.progress, snapshot: snapshot, metric: metric, quote: quote)
            .equatable()
            .overlay {
                // The card's own blue hides its contents before the logo shows, so they never overlap.
                theme.background.opacity(YearRecapMotion.clamp(pose.cover * 2))
                WeeklyCardBrandMark().foregroundStyle(theme.foreground).frame(width: 300, height: 300)
                    .opacity(YearRecapMotion.clamp(pose.cover * 2 - 1))
            }
            .clipShape(RoundedRectangle(cornerRadius: radius / scale, style: .continuous))
            .scaleEffect(scale)
            .frame(width: layout.cardSize.width * scale, height: layout.cardSize.height * scale)
            .background {
                // Shadows of a plain shape, so they are not redrawn while the year plays.
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(theme.background)
                    .shadow(color: theme.background.opacity(0.55 * pose.released), radius: 60)
                    .shadow(color: .black.opacity(0.35 * pose.released), radius: 24, y: 16)
            }
            .materialized(pose.compact)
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

struct YearRecapSilhouette: Shape {
    let drops: [YearRecapDrop]

    func path(in rect: CGRect) -> Path {
        drops.reduce(into: Path()) { $0.addPath(outline($1, center: rect.midX)) }
    }

    private func outline(_ drop: YearRecapDrop, center: CGFloat) -> Path {
        let (top, body, corner) = (drop.top / 2, drop.body / 2, drop.corner)
        let neck = drop.y + drop.ear
        let middle = (neck + drop.shoulder) / 2
        let curve = corner * 0.36
        func right(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: center + x, y: y) }
        func left(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: center - x, y: y) }
        return Path { path in
            path.move(to: right(top + drop.ear, drop.y))
            path.addQuadCurve(to: right(top, neck), control: right(top, drop.y))
            path.addCurve(to: right(body, drop.shoulder), control1: right(top, middle), control2: right(body, middle))
            path.addLine(to: right(body, drop.bottom - corner))
            path.addCurve(to: right(body - corner, drop.bottom),
                          control1: right(body, drop.bottom - curve), control2: right(body - curve, drop.bottom))
            path.addLine(to: left(body - corner, drop.bottom))
            path.addCurve(to: left(body, drop.bottom - corner),
                          control1: left(body - curve, drop.bottom), control2: left(body, drop.bottom - curve))
            path.addLine(to: left(body, drop.shoulder))
            path.addCurve(to: left(top, neck), control1: left(body, middle), control2: left(top, middle))
            path.addQuadCurve(to: left(top + drop.ear, drop.y), control: left(top, drop.y))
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
    let progress: Double
    let snapshot: WeeklyUsageSnapshot
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote

    // The rest never changes while the recap is up, so the card is only redrawn as the year plays.
    nonisolated static func == (left: Self, right: Self) -> Bool { left.progress == right.progress }

    var body: some View {
        WeeklyUsageCard(snapshot: snapshot, format: .feed, metric: metric, quote: quote,
                        reveal: WeeklyCardReveal(progress: progress))
    }
}
