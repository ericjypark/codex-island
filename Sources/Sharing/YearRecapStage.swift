import AppKit
import SwiftUI

@MainActor
final class YearRecapStageController {
    static let shared = YearRecapStageController()
    private(set) var window: NSWindow?

    func show(snapshot: WeeklyUsageSnapshot) {
        guard window == nil, let screen = DisplayInfo.currentTarget()?.screen ?? NSScreen.main else { return }
        let defaults = UserDefaults.standard
        let metric: WeeklyCardMetric = snapshot.hasPricedUsage
            ? defaults.string(forKey: "WeeklyCard.metric").flatMap(WeeklyCardMetric.init) ?? .apiValue : .tokens
        let currency = defaults.string(forKey: "WeeklyCard.currency").flatMap(DisplayCurrency.init)
            ?? CurrencyStore.shared.currency
        let stage = BorderlessFloatingWindow(contentRect: screen.frame, styleMask: .borderless,
                                             backing: .buffered, defer: false)
        stage.isOpaque = false
        stage.backgroundColor = .clear
        stage.hasShadow = false
        stage.isReleasedWhenClosed = false
        // One level below the island, so the card slides out from behind the notch.
        stage.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        stage.collectionBehavior = .moveToActiveSpace
        stage.contentView = NSHostingView(rootView: YearRecapStage(
            snapshot: snapshot, metric: metric, quote: CurrencyStore.shared.quote(for: currency) ?? .usd,
            notch: NotchInfo.detect(from: screen),
            onCustomize: { [weak self] in
                self?.close()
                WeeklyCardWindowController.shared.show(period: .lastYear, refresh: false)
            },
            onClose: { [weak self] in self?.close() }
        ))
        stage.setFrame(screen.frame, display: true)
        window = stage
        NSApp.activate(ignoringOtherApps: true)
        stage.makeKeyAndOrderFront(nil)
    }

    private func close() {
        window?.orderOut(nil)
        window = nil
    }
}

struct YearRecapStage: View {
    let snapshot: WeeklyUsageSnapshot
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote
    let notch: NotchInfo
    let onCustomize: () -> Void
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presented = false
    @State private var progress = 0.0
    @State private var finished = false

    private let format = WeeklyCardFormat.feed
    private let controlsHeight: CGFloat = 34
    private let gap: CGFloat = 28

    var body: some View {
        GeometryReader { geometry in
            let available = geometry.size.height - notch.height
            let fit = min(1, (available - controlsHeight - gap * 3) / format.size.height)
            let hidden = min(fit, notch.width * 0.9 / format.size.width)
            let center = notch.height + (available - controlsHeight - gap) / 2
            ZStack {
                StageBackdrop()
                    .overlay(Color.black.opacity(0.45))
                    .opacity(presented ? 1 : 0)
                    .onTapGesture { if finished { dismiss() } }
                YearRecapCard(progress: progress, snapshot: snapshot, format: format, metric: metric, quote: quote)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: glow.opacity(0.55), radius: 60)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 16)
                    .scaleEffect(presented || reduceMotion ? fit : hidden)
                    .opacity(presented || !reduceMotion ? 1 : 0)
                    .position(x: geometry.size.width / 2,
                              y: presented || reduceMotion ? center : notch.height - format.size.height * hidden / 2)
                controls
                    .opacity(finished ? 1 : 0)
                    .position(x: geometry.size.width / 2, y: center + format.size.height * fit / 2 + gap + controlsHeight / 2)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear(perform: present)
    }

    private var glow: Color { snapshot.tier(for: metric, quote: quote).theme.background }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: onCustomize) {
                Label(L10n.tr("Share or customize"), systemImage: "square.and.arrow.up")
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(.white))
            }
            .keyboardShortcut(.defaultAction)
            Button(action: dismiss) {
                Text(L10n.tr("Close"))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(.white.opacity(0.12)))
            }
            .keyboardShortcut(.cancelAction)
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    private func present() {
        guard !reduceMotion else {
            progress = 1
            withAnimation(.easeOut(duration: 0.3)) { presented = true; finished = true }
            return
        }
        withAnimation(.spring(response: 0.75, dampingFraction: 0.80)) { presented = true }
        withAnimation(.linear(duration: 3.4).delay(0.45)) { progress = 1 }
        withAnimation(.easeOut(duration: 0.35).delay(3.9)) { finished = true }
    }

    private func dismiss() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.95)) {
            presented = false
            finished = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: onClose)
    }
}

private struct YearRecapCard: View, Animatable {
    var progress: Double
    let snapshot: WeeklyUsageSnapshot
    let format: WeeklyCardFormat
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        WeeklyUsageCard(snapshot: snapshot, format: format, metric: metric, quote: quote,
                        reveal: WeeklyCardReveal(progress: progress))
    }
}

private struct StageBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
