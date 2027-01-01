import AppKit
import SwiftUI

@MainActor
final class YearRecapStageController {
    static let shared = YearRecapStageController()
    private(set) var window: NSWindow?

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
        let stage = BorderlessFloatingWindow(contentRect: screen.frame, styleMask: .borderless,
                                             backing: .buffered, defer: false)
        stage.isOpaque = false
        stage.backgroundColor = .clear
        stage.hasShadow = false
        stage.isReleasedWhenClosed = false
        // Above the island, which it covers at the same size before it starts to move.
        stage.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        stage.collectionBehavior = .moveToActiveSpace
        stage.contentView = NSHostingView(rootView: YearRecapStage(
            snapshot: snapshot, metric: metric, quote: CurrencyStore.shared.quote(for: currency) ?? .usd,
            layout: { [model = island.model] in
                YearRecapLayout(rest: model.size, notch: CGSize(width: model.notch.width, height: model.notch.height),
                                screen: screen.frame.size, card: WeeklyCardFormat.feed.size)
            },
            // Fades rather than switches, because the island's glow reaches past the black that covers it.
            hideIsland: { [weak island] hidden in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.25
                    island?.window.animator().alphaValue = hidden ? 0 : 1
                }
            },
            onCustomize: { WeeklyCardWindowController.shared.show(period: .lastYear, refresh: false, on: screen) },
            onClosed: { [weak self] in self?.close() }
        ))
        stage.setFrame(screen.frame, display: true)
        window = stage
        NSApp.activate(ignoringOtherApps: true)
        stage.makeKeyAndOrderFront(nil)
    }

    private func close() {
        window?.orderOut(nil)
        window = nil
        // Switching apps stalls drawing, so it waits until the window is gone. An accessory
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
    let onCustomize: () -> Void
    let onClosed: () -> Void
    @State private var began: Date?
    @State private var openClock = 0.0
    @State private var closeClock = 0.0
    @State private var closingFrom: YearRecapPose?

    var body: some View {
        YearRecapScene(openClock: openClock, closeClock: closeClock, closingFrom: closingFrom, layout: layout(),
                       snapshot: snapshot, metric: metric, quote: quote,
                       onCustomize: { onCustomize(); dismiss() }, onDismiss: dismiss)
            .onAppear(perform: present)
    }

    private func present() {
        began = Date()
        withAnimation(.linear(duration: YearRecapMotion.openDuration)) { openClock = YearRecapMotion.openDuration }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { if closingFrom == nil { hideIsland(true) } }
    }

    private func dismiss() {
        guard closingFrom == nil, let began else { return }
        let elapsed = min(Date().timeIntervalSince(began), YearRecapMotion.openDuration)
        closingFrom = YearRecapMotion.opening(elapsed, layout())
        withAnimation(.linear(duration: YearRecapMotion.closeDuration)) { closeClock = YearRecapMotion.closeDuration }
        DispatchQueue.main.asyncAfter(deadline: .now() + YearRecapMotion.closeDuration - 0.25) { hideIsland(false) }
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
    let onCustomize: () -> Void
    let onDismiss: () -> Void

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(openClock, closeClock) }
        set { (openClock, closeClock) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let pose = closingFrom.map { YearRecapMotion.closing(closeClock, from: $0, layout) }
            ?? YearRecapMotion.opening(openClock, layout)
        let shape = YearRecapSilhouette(pose: pose)
        GeometryReader { geometry in
            let center = geometry.size.width / 2
            let frame = layout.cardFrame(pose)
            ZStack {
                // A fully clear window would let clicks through to whatever is behind it.
                Color.black.opacity(max(0.01, 0.22 * pose.open))
                    .onTapGesture { if openClock >= YearRecapMotion.yearEnd { onDismiss() } }
                shape.fill(.black)
                    .shadow(color: .black.opacity(0.45 * pose.open), radius: 30, y: 14)
                ZStack {
                    card(pose)
                        .position(x: center + frame.midX, y: frame.midY)
                    Text(snapshot.dateText(snapshot.interval.start, format: "yyyy"))
                        .materialized(pose.year)
                        .position(x: center + pose.top / 2 - YearRecapLayout.wingInset, y: layout.notch.height / 2)
                    YearRecapMonthReel(position: WeeklyCardReveal(progress: pose.progress).sweep * 12)
                        .materialized(pose.month)
                        .position(x: center - pose.top / 2 + YearRecapLayout.wingInset, y: layout.notch.height / 2)
                    controls
                        .materialized(pose.controls)
                        .position(x: center, y: layout.cardBottom + 14 + YearRecapLayout.controlsHeight / 2)
                }
                .font(Typography.bodyNumber)
                .foregroundStyle(.white)
                .clipShape(shape)
                // Keeps the edge readable over dark windows, as the Dynamic Island does.
                shape.stroke(.white.opacity(0.13 * pose.open), lineWidth: 1)
            }
            .opacity(pose.mass)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private func card(_ pose: YearRecapPose) -> some View {
        let scale = layout.cardScale(pose)
        let radius = YearRecapMotion.mix(4.5, 22, pose.card)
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
            // Drawn from the first frame for the same reason as the charts inside it.
            .materialized(max(pose.compact, 0.002))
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
                    .background(Capsule().fill(.white.opacity(0.16)))
            }
            .keyboardShortcut(.cancelAction)
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

/// One black outline from the screen edge down: island width at the top, card width below,
/// with curved shoulders while the two differ.
struct YearRecapSilhouette: Shape {
    let pose: YearRecapPose

    func path(in rect: CGRect) -> Path {
        let (top, body, height, radius) = (pose.top / 2, pose.body / 2, pose.height, pose.radius)
        let ear = 10 * pose.open
        let shoulder = max(ear, min(height - radius, 70 + abs(body - top) * 1.6))
        let middle = (ear + shoulder) / 2
        let curve = radius * 0.36
        func right(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.midX + x, y: y) }
        func left(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.midX - x, y: y) }
        return Path { path in
            path.move(to: right(top + ear, 0))
            path.addQuadCurve(to: right(top, ear), control: right(top, 0))
            path.addCurve(to: right(body, shoulder), control1: right(top, middle), control2: right(body, middle))
            path.addLine(to: right(body, height - radius))
            path.addCurve(to: right(body - radius, height),
                          control1: right(body, height - curve), control2: right(body - curve, height))
            path.addLine(to: left(body - radius, height))
            path.addCurve(to: left(body, height - radius),
                          control1: left(body - curve, height), control2: left(body, height - curve))
            path.addLine(to: left(body, shoulder))
            path.addCurve(to: left(top, ear), control1: left(body, middle), control2: left(top, middle))
            path.addQuadCurve(to: left(top + ear, 0), control: left(top, 0))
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
