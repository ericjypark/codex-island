import SwiftUI
import AppKit

struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    var tracksHover: Bool = true
    @ObservedObject private var alwaysShow = AlwaysShowUsageStore.shared
    @State private var hovering = false
    @State private var contentVisible = false
    @State private var pillsVisible = false
    @State private var pulseToken: UUID?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(model: IslandModel, tracksHover: Bool = true, initialContentVisible: Bool = false) {
        self.model = model
        self.tracksHover = tracksHover
        _contentVisible = State(initialValue: initialContentVisible)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Only the rotating loading sweep needs per-frame re-renders
            // (its angle is a function of time). Everything else animates
            // via withAnimation springs paced by display sync, so wrapping
            // the whole tree in TimelineView would re-build every overlay
            // and every gesture closure 120 times per second — competing
            // with the spring for main-thread budget and showing up as
            // hover-spring jank.
            ZStack {
                if model.state == .expanded {
                    ExpandedView(model: model)
                        .opacity(contentVisible ? 1 : 0)
                        // Slide down from -8 → 0 on enter pairs with the
                        // 100ms→180ms opacity delay set in onHover. On
                        // exit the offset never matters because the
                        // content fully fades before the shape shrinks.
                        .offset(y: contentVisible ? 0 : -8)
                        .allowsHitTesting(contentVisible)
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: ExpandedHeightKey.self, value: geometry.size.height)
                            }
                        }
                } else {
                    Color.clear.frame(height: model.notch.height)
                }
            }
                .frame(width: model.size.width)
                .onPreferenceChange(ExpandedHeightKey.self) { model.updateExpandedHeight($0) }
                .overlay {
                    if model.state != .expanded {
                        IslandIndicators(height: model.notch.height, pillSlotWidth: model.state == .peek ? model.pillSlotWidth : 0)
                    }
                }
                .contentShape(IslandShape())
                .onTapGesture {
                    // Cmd-click cycles the visualization style of whichever
                    // page is active. Usage rotates Rails/Ring/Grid/
                    // History/Stepped; cost rotates USD/VALUE/TOKENS/TREND. Overview
                    // is fixed to year-to-date.
                    if NSEvent.modifierFlags.contains(.command) {
                        switch ScreenPref.shared.screen {
                        case .usage: StylePref.shared.cycle()
                        case .cost:  CostStylePref.shared.cycle()
                        case .overview: return
                        }
                        return
                    }
                    // Plain click: enter the full panel. Works from .peek
                    // (the common case after hover) or .compact (cold click).
                    // Pills travel outward with the growing shape under the
                    // single openMorph spring, then quietly retire after the
                    // expanded content has settled.
                    guard model.state == .peek || model.state == .compact else { return }
                    withAnimation(.openMorph) {
                        model.setState(.expanded)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                        guard model.state == .expanded else { return }
                        withAnimation(.strongEaseOut) {
                            contentVisible = true
                        }
                    }
                    // Guard against a hover-out landing inside the 250ms
                    // wait: under always-show it restores the pills at peek,
                    // and this stale callback would hide them again — leaving
                    // the rest state pill-less until the next hover cycle.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        guard model.state == .expanded else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            pillsVisible = false
                        }
                    }
                }
                .onHover { h in
                    guard tracksHover else { return }
                    hovering = h
                    if h {
                        // Trackpad tap on hover-in. .levelChange is closer to
                        // a volume-key tick than the .generic notification
                        // pattern. No-op if haptics are off.
                        NSHapticFeedbackManager.defaultPerformer.perform(
                            .levelChange, performanceTime: .now
                        )
                        // PEEK ENTER: shape morphs out to peek width. Pills
                        // fade in 60ms later so the eye sees the shape commit
                        // first, then content arrives. Hover does NOT open
                        // the full panel — that requires a click.
                        if model.state == .compact {
                            withAnimation(.openMorph) {
                                model.setState(.peek)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                guard model.state == .peek else { return }
                                withAnimation(.easeOut(duration: 0.18)) {
                                    pillsVisible = true
                                }
                            }
                        }
                    } else {
                        // EXIT: pills fade first (unless we're pinning peek),
                        // then the shape settles at the rest state — `.compact`
                        // normally, `.peek` under always-show.
                        if !alwaysShow.enabled {
                            withAnimation(.easeOut(duration: 0.08)) {
                                pillsVisible = false
                            }
                        }
                        withAnimation(.easeOut(duration: 0.10)) {
                            contentVisible = false
                        }
                        // Start the shape morph after only 20ms — overlapping
                        // with the content fade — so the silhouette begins
                        // shrinking while the content is still fading out.
                        // The original 100ms wait caused a visible "flash black"
                        // because the full-size black shape was exposed for the
                        // entire fade before the closeMorph fired.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                            guard !hovering else { return }
                            // Re-read restState here — the user may have flipped
                            // the always-show toggle during the 20ms wait, and
                            // a captured-at-creation-time `target` would settle
                            // at the wrong state for them.
                            let target = restState
                            if model.state != target {
                                withAnimation(.closeMorph) {
                                    model.setState(target)
                                }
                            }
                            // Coming out of `.expanded` under always-show, the
                            // pills were hidden by the open-panel branch — bring
                            // them back as the shape resettles at peek.
                            if alwaysShow.enabled && !pillsVisible {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    pillsVisible = true
                                }
                            }
                        }
                    }
                }
                .modifier(RecapDisclosure(height: model.recapHeight, model: model))
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { model.renderedSize.send($0) }
                .background {
                    GlowLayer(isExpanded: model.state == .expanded, hovering: hovering)
                        .allowsHitTesting(false)
                }
                .background {
                    // Frosted halo. ultraThinMaterial is a backdrop blur of
                    // whatever desktop content is behind the window. Lives
                    // in .background AFTER .frame so it doesn't push the
                    // ZStack's layout box larger than model.size — earlier
                    // attempts that put the halo as a sibling inside the
                    // ZStack with its own oversized .frame ended up
                    // expanding the parent bounds, throwing the logo
                    // overlays off and breaking the compact pill alignment
                    // with the physical notch.
                    //
                    // .padding(-9) extends only the rendering by 9pt past
                    // the silhouette on every side, no layout impact.
                    // Opacity tied to contentVisible so it fades alongside
                    // the panel content (220ms after hover-in, immediately
                    // on hover-out) and the .frame here tracks model.size,
                    // so the halo grows/shrinks with the spring morph.
                    //
                    // Purely decorative, so Reduce Transparency drops it
                    // entirely — the solid black silhouette is the UI.
                    if !reduceTransparency {
                        IslandShape()
                            .fill(.ultraThinMaterial)
                            .padding(-9)
                            .blur(radius: 8)
                            .opacity(contentVisible ? 0.55 : 0)
                            .allowsHitTesting(false)
                    }
                }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("CodexIsland panel"))
        .accessibilityHint(accessibilityHintForState)
        .onAppear {
            // Snap to peek on launch when the user has opted into always-show.
            // No animation here — the window is just becoming visible, so the
            // user sees the silhouette appear already at peek width rather
            // than morphing out under their gaze.
            if alwaysShow.enabled && model.state == .compact {
                model.setState(.peek)
                pillsVisible = true
            }
        }
        .onChange(of: alwaysShow.enabled) { enabled in
            // Live toggle — defer to the user's current interaction. If they
            // happen to be hovering, the hover state machine owns the morph
            // and will land on the new rest state on hover-out. If the panel
            // is expanded, leave it alone for the same reason.
            guard !hovering, model.state != .expanded else { return }
            if enabled {
                if model.state == .compact {
                    withAnimation(.openMorph) {
                        model.setState(.peek)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        guard model.state == .peek, !hovering else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            pillsVisible = true
                        }
                    }
                }
            } else {
                if model.state == .peek {
                    withAnimation(.easeOut(duration: 0.08)) {
                        pillsVisible = false
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                        // Re-check `alwaysShow.enabled` — if the user toggled
                        // back on inside the 100ms wait, leave the peek state
                        // alone instead of fighting their newer intent.
                        guard !hovering, model.state == .peek, !alwaysShow.enabled else { return }
                        withAnimation(.closeMorph) {
                            model.setState(.compact)
                        }
                    }
                }
            }
        }
        .onReceive(AlertEngine.shared.$pulseEvent) { event in
            guard let event, event.id != pulseToken else { return }
            pulseToken = event.id
            handlePulse(event)
            // Consume the event so a re-emission with the same id doesn't
            // re-trigger; the engine writes a fresh PulseEvent for each new
            // crossing tick.
            AlertEngine.shared.pulseEvent = nil
        }
    }

    /// Force-extends the island into peek state for ~4s when the alert
    /// engine signals a fresh threshold crossing. Suppressed when the panel
    /// is already expanded — the user is already looking at the data.
    private func handlePulse(_ event: AlertEngine.PulseEvent) {
        guard model.state != .expanded else { return }

        if model.state == .compact {
            withAnimation(.openMorph) {
                model.setState(.peek)
            }
            // Match the hover-in cadence so the pulse looks identical to a
            // user-initiated peek: shape commits first, content follows.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                guard model.state == .peek else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    pillsVisible = true
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            // If the user is hovering or has expanded the panel meanwhile,
            // don't fight their state — let their interaction own the peek
            // lifecycle from here. Under always-show, `.peek` IS the rest
            // state, so the pulse just resolves into the steady-state pill
            // rather than collapsing back to compact.
            guard !hovering, model.state == .peek, !alwaysShow.enabled else { return }
            withAnimation(.easeOut(duration: 0.08)) {
                pillsVisible = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                // Mirror the outer 4-second guard — if always-show flipped on
                // during the tiny inner wait, leave the peek state alone.
                guard !hovering, model.state == .peek, !alwaysShow.enabled else { return }
                withAnimation(.closeMorph) {
                    model.setState(.compact)
                }
            }
        }
    }

    private var restState: IslandModel.State {
        alwaysShow.enabled ? .peek : .compact
    }

    private var accessibilityHintForState: String {
        switch model.state {
        case .compact:
            return alwaysShow.enabled
                ? L10n.tr("Click to expand.")
                : L10n.tr("Hover to peek usage. Click to expand.")
        case .peek:     return L10n.tr("Click to expand.")
        case .expanded: return L10n.tr("Swipe to change pages.")
        }
    }
}

// Interpolate the layout itself so the window can follow the row's visible height.
private struct RecapDisclosure: AnimatableModifier {
    var height: CGFloat
    let model: IslandModel

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        let visibleHeight = model.state == .expanded ? 0 : max(0, height)
        content
            .padding(.bottom, visibleHeight)
            .overlay(alignment: .bottom) {
                ZStack {
                    if let recap = model.recap, model.state != .expanded {
                        RecapInvitation(year: recap.year, respond: model.respondToRecap)
                            .onAppear(perform: recap.onPresented)
                            .transition(.opacity)
                    }
                }
                // Keep both buttons still when the pointer leaves the wider peek row.
                .frame(width: model.notch.width + model.tabWidth * 2, height: visibleHeight, alignment: .bottom)
                .clipped()
                .allowsHitTesting(model.recapHeight > 0)
            }
    }
}

private struct RecapInvitation: View {
    let year: Int
    let respond: (IslandModel.RecapAction) -> Void
    @State private var highlight = false
    @State private var closing = false

    var body: some View {
        HStack(spacing: 0) {
            Button { respond(.play) } label: {
                HStack(spacing: 0) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.66, blue: 0.48), .white,
                                                                 Color(red: 0.63, green: 0.75, blue: 1)],
                                                        startPoint: .bottomLeading, endPoint: .topTrailing))
                        .frame(width: 38)
                    ViewThatFits(in: .horizontal) {
                        Text(L10n.tr("%@ Recap is here!", String(year)))
                        Text(L10n.tr("%@ Recap", String(year)))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(highlight ? 1 : 0.88))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                }
                .frame(height: IslandModel.Recap.height)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.tr("Open %@ Recap", String(year)))
            .onHover { highlight = $0 }
            Button { respond(.dismiss) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(closing ? 1 : 0.52))
                    .frame(width: 38, height: IslandModel.Recap.height)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.tr("Close"))
            .onHover { closing = $0 }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.10)).frame(height: 0.5).padding(.horizontal, 11)
                .allowsHitTesting(false)
        }
    }
}

/// The live island and the returning recap must place the same marks and gauge on the same pixels.
struct IslandIndicators: View {
    let height: CGFloat
    let pillSlotWidth: CGFloat
    @ObservedObject private var visibility = ProviderVisibilityStore.shared

    var body: some View {
        // Each pill grows outboard of its mark, leaving the mark pinned next to the notch.
        let logoEdgePadding = pillSlotWidth + 9
        Color.clear
            .overlay(alignment: .topLeading) {
                ProviderMark(provider: visibility.left)
                    .padding(.leading, logoEdgePadding)
                    .padding(.top, max(0, (height - 20) / 2))
            }
            .overlay(alignment: .topTrailing) {
                if let right = visibility.right {
                    ProviderMark(provider: right)
                        .padding(.trailing, logoEdgePadding)
                        .padding(.top, max(0, (height - 20) / 2))
                } else {
                    PeekPillOverlay(provider: visibility.left, isLeft: false,
                        topPadding: 0, pillsVisible: true,
                        contents: .gauge, edgePadding: logoEdgePadding, slotWidth: 20,
                        availableHeight: height, gaugeProgress: pillSlotWidth > 0 ? 1 : 0)
                }
            }
            .overlay(alignment: .topLeading) {
                pill(provider: visibility.left, isLeft: true)
            }
            .overlay(alignment: .topTrailing) {
                if let right = visibility.right {
                    pill(provider: right, isLeft: false)
                }
            }
    }

    private func pill(provider: IslandProvider, isLeft: Bool) -> some View {
        PeekPillOverlay(provider: provider, isLeft: isLeft,
            topPadding: 0, pillsVisible: true,
            contents: visibility.right == nil ? .reset : .stacked, edgePadding: 9,
            slotWidth: max(0, pillSlotWidth - 14), availableHeight: height,
            showsResetCaption: height >= 32, revealProgress: pillSlotWidth > 0 ? 1 : 0)
    }
}

/// Silhouette + halo + animated sweep. Bundles every layer whose
/// appearance depends on alert severity or the Low Power Mode event
/// predicate, so a UsageStore/AlertEngine/CostStore emission only
/// invalidates this child's body — not the root view's overlays,
/// gestures, or expanded-content branch.
private struct GlowLayer: View {
    let isExpanded: Bool
    let hovering: Bool

    @ObservedObject private var usageStore = UsageStore.shared
    @ObservedObject private var costStore = CostStore.shared
    @ObservedObject private var lowPower = LowPowerModeStore.shared
    @ObservedObject private var alerts = AlertEngine.shared
    @ObservedObject private var occlusion = WindowOcclusionStore.shared

    var body: some View {
        ZStack {
            LoadingSweep(
                active: !occlusion.isOccluded
                    && (lowPower.effectiveEnabled ? glowEventActive : true),
                tint: glowColor
            )

            IslandShape()
                .fill(.black)
                .overlay {
                    IslandShape()
                        .strokeBorder(
                            .white.opacity(isExpanded ? 0.12 : 0),
                            lineWidth: 0.5
                        )
                }
                // Halo follows LPM's event predicate: under LPM it's
                // suppressed at rest and lights up only on refresh,
                // hover, or an active alert. Off-LPM it stays at the
                // ambient 0.35 the way it always has.
                .shadow(
                    color: glowColor.opacity(
                        lowPower.effectiveEnabled ? (glowEventActive ? 0.35 : 0) : 0.35
                    ),
                    radius: 14, y: 0
                )
                .animation(.easeInOut(duration: 0.25), value: glowEventActive)
                // 0.45s cross-fade so a threshold crossing (e.g. 79%→80%)
                // doesn't visibly snap the hue from cobalt to amber.
                .animation(.easeInOut(duration: 0.45), value: alerts.severity)
                .shadow(
                    color: isExpanded ? .black.opacity(0.5) : .clear,
                    radius: 20, y: 10
                )
        }
    }

    /// Under Low Power Mode the halo + sweep are gated on this predicate:
    /// the user sees glow only when something is happening (a fetch is in
    /// flight, the cursor is hovering, or an alert is active). Off-LPM it's
    /// ignored — both surfaces run continuously.
    private var glowEventActive: Bool {
        hovering
            || usageStore.loading
            || costStore.loading
            || alerts.severity != .none
    }

    /// Silhouette glow color. Cobalt is the ambient default; alert
    /// thresholds replace it with amber/red so the user gets the signal
    /// passively, even before hovering. All three share the same opacity
    /// so the glow's visual weight is constant — only the hue signals
    /// severity.
    private var glowColor: Color {
        switch alerts.severity {
        case .none:     return IslandColor.cobalt
        case .warning:  return IslandColor.alertAmber
        case .critical: return IslandColor.alertRed
        }
    }
}

/// Per-provider peek pill overlay. Observes ProviderVisibilityStore,
/// UsageStore, and AlertEngine — but not CostStore, so a Codex log
/// scan completing doesn't re-render the pill that has no cost data
/// in it.
private struct PeekPillOverlay: View {
    let provider: IslandProvider
    let isLeft: Bool
    let topPadding: CGFloat
    let pillsVisible: Bool
    var contents: NotchPeekPill.Contents = .combined
    var edgePadding: CGFloat = 14
    var slotWidth: CGFloat? = nil
    var availableHeight: CGFloat? = nil
    var gaugeProgress: CGFloat = 0
    var showsResetCaption = false
    var revealProgress: CGFloat = 1

    @ObservedObject private var visibility = ProviderVisibilityStore.shared
    @ObservedObject private var connections = ProviderConnectionStore.shared
    @ObservedObject private var quotaPreferences = ProviderQuotaPreferences.shared
    @ObservedObject private var usageStore = UsageStore.shared
    @ObservedObject private var alerts = AlertEngine.shared

    var body: some View {
        let window = currentWindow
        let pill = NotchPeekPill(
            usage: window,
            loading: provider.usesLegacyUsage ? usageStore.loading : connections.loading.contains(provider),
            tint: tint,
            alignment: isLeft ? .leading : .trailing,
            severity: severity,
            windowLengthFallback: windowLengthFallback,
            contents: contents,
            gaugeProgress: gaugeProgress,
            gaugeHeight: availableHeight ?? 38,
            showsResetCaption: showsResetCaption,
            valueWidth: slotWidth
        )
        Group {
            if contents == .reset || contents == .stacked {
                pill
                    .modifier(PeekContentReveal(progress: revealProgress, start: 0.45, end: 1))
                    .animation(PeekMotion.animation(opening: revealProgress > 0), value: revealProgress)
                    .frame(width: slotWidth, height: availableHeight, alignment: isLeft ? .trailing : .leading)
                    .mask { Rectangle().padding(isLeft ? .leading : .trailing, -edgePadding) }
            } else {
                pill.frame(width: slotWidth, height: availableHeight, alignment: isLeft ? .trailing : .leading)
            }
        }
        .padding(isLeft ? .leading : .trailing, edgePadding)
        .padding(.top, topPadding)
        // Two opacity bindings stack:
        //   - `pillsVisible` is the peek lifecycle (hover-in / hover-out).
        //   - `isVisible` is the user's settings toggle.
        // Both must be 1 to render. Animating `isVisible` with the same
        // openMorph spring as the panel layout keeps the toggle fade in
        // lockstep with the rest of the chrome.
        .opacity((pillsVisible && isVisible) ? 1 : 0)
        .animation(.openMorph, value: isVisible)
        .offset(x: pillsVisible ? 0 : (isLeft ? -6 : 6))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(peekLabel(for: window, provider: providerLabel,
                                      weekly: currentWindowIsWeekly, monthly: currentWindowIsMonthly))
        // Mirror the visual opacity gate exactly — both `pillsVisible` and
        // `isVisible` must be true for the pill to render. Keying the
        // accessibility hide on only `isVisible` lets VoiceOver reach a
        // pill that is visually invisible during the peek-out lifecycle.
        .accessibilityHidden(!(pillsVisible && isVisible) || contents == .reset || contents == .percentage
            || (contents == .stacked && revealProgress == 0))
    }

    private var isVisible: Bool {
        visibility.selected.contains(provider)
    }

    private var currentWindow: WindowUsage {
        switch provider {
        case .claude: return usageStore.claude.peekWindow
        case .codex:  return usageStore.codex.peekWindow
        case .grok, .antigravity, .muse:
            return connections.primary(provider)?.window ?? .unknown
        }
    }

    private var currentWindowIsWeekly: Bool {
        currentWindowKind == .weekly || currentWindowKind == .fableWeekly
    }

    private var currentWindowIsMonthly: Bool {
        currentWindowKind == .monthly
    }

    private var currentWindowKind: UsageWindow? {
        switch provider {
        case .claude: return usageStore.claude.peekWindowKind
        case .codex: return usageStore.codex.peekWindowKind
        case .muse:
            guard let kind = connections.primary(provider)?.kind else { return nil }
            return kind == .weekly ? .weekly : .fiveHour
        case .grok, .antigravity: return nil
        }
    }

    private var windowLengthFallback: String {
        if provider == .muse {
            guard let limit = connections.primary(provider) else { return "" }
            return currentWindowIsWeekly ? "7d" : limit.label
        }
        guard currentWindowKind != nil else { return "" }
        return currentWindowIsMonthly ? "" : currentWindowIsWeekly ? "7d" : "5h"
    }

    private var severity: AlertEngine.Severity {
        alerts.providerSeverities[provider] ?? .none
    }

    private var tint: Color { provider.color }
    private var providerLabel: String {
        currentWindowKind == .fableWeekly ? "\(provider.name) Fable" : provider.name
    }

    private func peekLabel(for window: WindowUsage, provider: String, weekly: Bool,
                           monthly: Bool) -> String {
        if !self.provider.usesLegacyUsage {
            guard window.hasReading else { return L10n.tr("%@: usage unavailable", provider) }
            let mode = UsageDisplayModeStore.shared.mode
            let label: String
            if self.provider == .muse, let limit = connections.primary(.muse) {
                label = "\(provider), \(L10n.tr(limit.label)), \(L10n.tr(mode.label))"
            } else {
                label = provider
            }
            return L10n.tr("%@: %d%%", label, window.displayedPercentInt(mode: mode))
        }
        if !window.hasReading {
            if monthly { return L10n.tr("%@: no data for monthly window", provider) }
            return weekly ? L10n.tr("%@: no data for weekly window", provider)
                : L10n.tr("%@: no data for 5-hour window", provider)
        }
        if window.isUnlimitedAmount, let amount = window.usedAmount {
            return L10n.tr("%@, %@ credits used, unlimited", provider,
                           UsageCreditDisplay.currency(amount, code: window.currencyCode))
        }
        let mode = UsageDisplayModeStore.shared.mode
        let pct = window.displayedPercentInt(mode: mode)
        guard let resetAt = window.resetAt else {
            if monthly {
                return mode == .used
                    ? L10n.tr("%@: %d percent of monthly credits used", provider, pct)
                    : L10n.tr("%@: %d percent of monthly credits remaining", provider, pct)
            }
            switch (mode, weekly) {
            case (.used, false):      return L10n.tr("%@: %d percent of 5-hour window used", provider, pct)
            case (.remaining, false): return L10n.tr("%@: %d percent of 5-hour window remaining", provider, pct)
            case (.used, true):       return L10n.tr("%@: %d percent of weekly window used", provider, pct)
            case (.remaining, true):  return L10n.tr("%@: %d percent of weekly window remaining", provider, pct)
            }
        }
        let remaining = max(0, resetAt.timeIntervalSinceNow)
        let resetPhrase: String = remaining >= 3600
            ? L10n.tr("resets in %d hours", Int((remaining / 3600).rounded(.down)))
            : L10n.tr("resets in %d minutes", max(1, Int((remaining / 60).rounded(.down))))
        if monthly {
            return mode == .used
                ? L10n.tr("%@: %d percent of monthly credits used, %@", provider, pct, resetPhrase)
                : L10n.tr("%@: %d percent of monthly credits remaining, %@", provider, pct, resetPhrase)
        }
        switch (mode, weekly) {
        case (.used, false):      return L10n.tr("%@: %d percent of 5-hour window used, %@", provider, pct, resetPhrase)
        case (.remaining, false): return L10n.tr("%@: %d percent of 5-hour window remaining, %@", provider, pct, resetPhrase)
        case (.used, true):       return L10n.tr("%@: %d percent of weekly window used, %@", provider, pct, resetPhrase)
        case (.remaining, true):  return L10n.tr("%@: %d percent of weekly window remaining, %@", provider, pct, resetPhrase)
        }
    }
}

/// Cobalt angular-gradient sweep that orbits the silhouette while data is
/// fetching. Owns its own TimelineView so the parent (IslandRootView) doesn't
/// re-render every overlay alongside the sweep — that was competing with the
/// hover spring for main-thread budget.
///
/// Tick rate is 30Hz (was 120Hz). 3.6s/revolution at 30Hz = 12° per frame,
/// indistinguishable from 120Hz to the eye for a slow continuous orbit but
/// 4× cheaper on the main thread. The bigger CPU saving comes from gating
/// `active` on `!isWindowOccluded` upstream — when a fullscreen app or
/// another window covers the menu bar entirely, the sweep stops rendering
/// (the user can't see it anyway), dropping idle CPU to ~0%.
///
/// Earlier attempts to push rotation into Core Animation (CAGradientLayer or
/// `.rotationEffect` over a static gradient) all subtly changed the glow
/// feel — SwiftUI's per-frame conic re-shading produces an alive,
/// atmospheric look that a rotated static texture loses. This is the
/// minimum-cost approach that preserves the exact original render.
private struct LoadingSweep: View {
    let active: Bool
    /// Color of the orbiting trail. Cobalt by default; switches to amber
    /// or red while the alert engine reports a tracked window above its
    /// warning/critical threshold so the entire glow shares one hue.
    let tint: Color

    var body: some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let rotation = (t * 100).truncatingRemainder(dividingBy: 360)
                IslandShape()
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(stops: [
                                .init(color: .clear, location: 0.00),
                                .init(color: tint.opacity(0.0), location: 0.55),
                                .init(color: tint, location: 0.78),
                                .init(color: .white.opacity(0.95), location: 0.92),
                                .init(color: tint.opacity(0.0), location: 1.00),
                            ]),
                            center: .center,
                            angle: .degrees(rotation)
                        ),
                        lineWidth: 4
                    )
                    .blur(radius: 3)
            }
        }
    }
}

private struct ExpandedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
