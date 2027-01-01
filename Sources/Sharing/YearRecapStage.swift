import AppKit
import SwiftUI

@MainActor
final class YearRecapStageController {
    static let shared = YearRecapStageController()
    private(set) var window: NSWindow?
    private var backdrop: NSWindow?

    func show(snapshot: WeeklyUsageSnapshot) {
        guard window == nil, let screen = DisplayInfo.currentTarget()?.screen ?? NSScreen.main else { return }
        let defaults = UserDefaults.standard
        let metric: WeeklyCardMetric = snapshot.hasPricedUsage
            ? defaults.string(forKey: "WeeklyCard.metric").flatMap(WeeklyCardMetric.init) ?? .apiValue : .tokens
        let currency = defaults.string(forKey: "WeeklyCard.currency").flatMap(DisplayCurrency.init)
            ?? CurrencyStore.shared.currency
        // The blur has its own window because it only fades evenly with window opacity, not view opacity.
        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        let backdrop = Self.overlay(on: screen, level: -2, content: blur)
        backdrop.alphaValue = 0
        // One level below the island, so the card slides out from behind the notch.
        let stage = Self.overlay(on: screen, level: -1, content: NSHostingView(rootView: YearRecapStage(
            snapshot: snapshot, metric: metric, quote: CurrencyStore.shared.quote(for: currency) ?? .usd,
            notch: NotchInfo.detect(from: screen),
            onCustomize: { WeeklyCardWindowController.shared.show(period: .lastYear, refresh: false, on: screen) },
            onDismiss: { [weak self] in self?.dismiss() }
        )))
        window = stage
        self.backdrop = backdrop
        backdrop.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        stage.makeKeyAndOrderFront(nil)
        fadeBackdrop(to: 1, duration: 0.6)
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

    private func fadeBackdrop(to alpha: CGFloat, duration: TimeInterval, completion: (@Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            backdrop?.animator().alphaValue = alpha
        }, completionHandler: completion)
    }

    private func dismiss() {
        fadeBackdrop(to: 0, duration: 0.45) { [weak self] in
            MainActor.assumeIsolated {
                self?.window?.orderOut(nil)
                self?.backdrop?.orderOut(nil)
                self?.window = nil
                self?.backdrop = nil
            }
            // Switching apps stalls drawing, so it waits until the windows are gone. An accessory
            // app never owns the menu bar, so its owner is the app the user was in.
            DispatchQueue.main.async {
                if !WeeklyCardWindowController.shared.isShowing {
                    NSWorkspace.shared.menuBarOwningApplication?.activate(options: [])
                }
            }
        }
    }
}

struct YearRecapStage: View {
    let snapshot: WeeklyUsageSnapshot
    let metric: WeeklyCardMetric
    let quote: CurrencyQuote
    let notch: NotchInfo
    let onCustomize: () -> Void
    let onDismiss: () -> Void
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
            // Past the screen edge with its glow, so nothing shows below the notch before or after.
            let parked = -format.size.height * hidden / 2 - 60 * hidden
            let center = notch.height + (available - controlsHeight - gap) / 2
            ZStack {
                Color.black.opacity(presented ? 0.45 : 0.01)
                    .onTapGesture { if finished { dismiss() } }
                YearRecapCard(progress: progress, snapshot: snapshot, format: format, metric: metric, quote: quote)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: glow.opacity(0.55), radius: 60)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 16)
                    .scaleEffect(presented ? fit : hidden)
                    .position(x: geometry.size.width / 2,
                              y: presented ? center : parked)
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
            Button { onCustomize(); dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                    Text(L10n.tr("Share or customize"))
                }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(.white))
            }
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
        withAnimation(.spring(response: 0.80, dampingFraction: 1)) { presented = true }
        withAnimation(.linear(duration: 3.4).delay(0.45)) { progress = 1 }
        withAnimation(.easeOut(duration: 0.35).delay(3.9)) { finished = true }
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.95)) {
            presented = false
            finished = false
        }
        onDismiss()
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
