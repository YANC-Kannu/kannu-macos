import AppKit
import Foundation
import Defaults
import SwiftUI

struct NotchAgentStatusView: View {
    @Environment(\.notchForeground) private var notchForeground
    @EnvironmentObject private var vm: KannuViewModel
    @ObservedObject private var monitor = CursorAgentStatusMonitor.shared
    @ObservedObject private var skinManager = NotchSkinManager.shared
    @ObservedObject private var caffeinate = CaffeinateManager.shared
    @ObservedObject private var findingsStore = SecurityFindingsStore.shared
    @ObservedObject private var usageAlerts = UsageAlertManager.shared
    @ObservedObject private var adrConnection = ADRConnection.shared
    @Default(.adrDetectionEnabled) private var detectionEnabled
    @Default(.adrDetectionConfirmEachRun) private var detectionConfirmEachRun
    /// Defaults-backed, not @State: this tab is torn down and rebuilt on every tab switch.
    @Default(.caffeinateEnabled) private var caffeinateEnabled
    @Default(.smartCaffeinate) private var smartCaffeinate
    @Default(.agentActiveColor) private var activePaletteColor
    @Default(.agentAwaitingInputColor) private var awaitingPaletteColor
    @Default(.agentStoppedColor) private var stoppedPaletteColor
    @State private var isSuppressingScrollGesture = false
    @State private var redBlinkStartTimes: [String: Date] = [:]
    /// The pinned finding whose "Copy for agent" was just pressed; cleared after 2 s.
    @State private var copiedFindingID: String?
    /// Bumped once when a red badge's blink window ends, so the 10 Hz blink stops on time.
    @State private var blinkWake = Date.distantPast
    /// The empty state's tools, checked as it appears.
    @State private var detectedTools: [AgentToolDetector.Tool] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let scrollSuppressionToken = UUID()

    private var hasSkin: Bool { skinManager.selectedSkinImage != nil }

#if DEBUG
    /// Snapshot boards only (`DebugSnapshots`): fixture sessions instead of the live ones.
    var snapshotSessions: [AgentSessionStatus]? = nil
    private var sourceSessions: [AgentSessionStatus] { snapshotSessions ?? monitor.sessions }
#else
    private var sourceSessions: [AgentSessionStatus] { monitor.sessions }
#endif

    private var dedupedSessions: [AgentSessionStatus] {
        AgentTrafficLightMapper.latestSessions(sourceSessions)
    }

    private var visibleSessions: [AgentSessionStatus] {
        dedupedSessions.filter(\.isVisible)
    }

    private var allSessions: [AgentSessionStatus] {
        visibleSessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var recentChats: [AgentSessionStatus] {
        guard let primaryID = primarySession?.id else { return allSessions }
        return allSessions.filter { $0.id != primaryID }
    }

    private var primarySession: AgentSessionStatus? {
        AgentTrafficLightMapper.primarySession(from: visibleSessions)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NotchMetrics.cardGap) {
                caffeinateRow

                if let pinned = findingsStore.groupRanking.pinned {
                    securityPinnedCard(pinned)
                }

                if let primary = primarySession {
                    clickableSession(primary) { primaryCard(primary) }
                } else if dedupedSessions.isEmpty {
                    emptyStateView
                }

                if !recentChats.isEmpty {
                    ForEach(recentChats) { session in
                        clickableSession(session) { sessionRow(session) }
                    }
                } else if !allSessions.isEmpty, primarySession == nil {
                    ForEach(allSessions) { session in
                        clickableSession(session) { sessionRow(session) }
                    }
                }

            }
            .padding(.horizontal, NotchMetrics.tabInset)
            .padding(.vertical, 8)
        }
        .ownsVerticalScroll()
        .onHover { hovering in
            updateScrollGestureSuppression(for: hovering)
        }
        .onDisappear {
            updateScrollGestureSuppression(for: false)
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Text("Your agents are taking a coffee break ☕")
                .font(SettingsTheme.font(size: NotchMetrics.captionSize, weight: .medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
            Text("Fire up Cursor, Claude Code, Codex, Antigravity, Warp, or Claude Desktop and start a session — we'll watch the lights for you.")
                .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 0) {
                ForEach(detectedTools) { status in
                    HStack(spacing: 5) {
                        AgentProviderIconView(source: .init(rawProvider: status.provider), size: 14)
                            .opacity(status.detected ? 1 : 0.3)
                        Text(status.shortName)
                            .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                            .foregroundStyle(status.detected ? .primary : .tertiary)
                            .lineLimit(1)
                        // No dot: a detected tool is drawn at full strength and the others dimmed, and
                        // green in the notch means an agent is working (docs/NOTCH-DESIGN.md, rule 2).
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 6)
            .background {
                RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius)
                    .fill(hasSkin ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(notchForeground.opacity(0.05)))
                if hasSkin {
                    RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius)
                        .fill(notchForeground.opacity(0.1))
                    RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius)
                        .strokeBorder(notchForeground.opacity(0.18), lineWidth: 0.5)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        // A visit's file checks, never a render's (`AgentToolDetector`). Here, not on the whole view: while an agent
        // works, every hover-open lands on Agent Status, and the empty state is not shown.
        .onAppear { detectedTools = AgentToolDetector.detect() }
    }

    /// Top-right caffeinate control, visible in every panel state. Two faces:
    /// - Smart mode on: a status-only indicator (cup + sparkle) — the Mac stays awake
    ///   automatically while agents run; clicking opens Settings to change the mode.
    /// - Smart mode off: the cup itself is the switch — on keeps the Mac awake right now, until off.
    /// In both faces the cup fills and warms only while the assertion is actually held,
    /// so the icon reports truth, not the switch position.
    @ViewBuilder
    private var caffeinateRow: some View {
        HStack(spacing: 6) {
            // The chat-list label lives on this line now — it fills the gap left of the
            // caffeinate control instead of costing its own row. Hidden in the empty state:
            // a "Recent chats" heading over the coffee-break message would label nothing.
            if !allSessions.isEmpty {
                Text("Recent chats")
                    .font(SettingsTheme.font(size: NotchMetrics.labelSize, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            // Medium findings never interrupt: one count, one click to Settings.
            if openFindingCount > 0 {
                Button {
                    SettingsWindowController.shared.showWindow(
                        navigatingToAgentStatusHighlight: SettingsDeepLink.securityFindingsHighlightID
                    )
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.shield").font(.system(size: 9))
                        Text(openFindingCount == 1 ? String(localized: "1 finding") : String(localized: "\(openFindingCount) findings"))
                    }
                    .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .hoverTooltip(String(localized: "Security findings — click to open Brain"), edge: .below, pointingHandCursor: true)
            }
            Spacer(minLength: 0)
            if smartCaffeinate {
                Button {
                    SettingsWindowController.shared.showWindow(
                        navigatingToAgentStatusHighlight: SettingsDeepLink.smartCaffeinateHighlightID
                    )
                } label: {
                    HStack(spacing: 3) {
                        // The bare image: a tooltip of its own would sit inside this Button's hit
                        // area and shadow the Button-level tooltip below.
                        cupImage
                        // The sparkle marks "smart mode is on" — it stays lit whenever the
                        // mode is enabled, independent of whether an assertion is currently
                        // held. Before, an idle smart mode looked identical to everything-off.
                        Image(systemName: "sparkles")
                            .font(.system(size: 10))
                            // Literal colors only: `Color.accentColor` is `controlAccentColor`,
                            // which AppKit renders gray while the app is inactive — and this
                            // LSUIElement app's non-activating notch panel is almost never
                            // active, so the sparkle would sit permanently desaturated.
                            .foregroundStyle(caffeinate.isKeepingAwake ? Color.orange : Color.blue)
                        // The word says which mode this is: a switch here means manual, "Auto" means
                        // Kannu decides (David, 2026-11-29: "no way to distinguish").
                        Text(String(localized: "Auto"))
                            .font(SettingsTheme.font(size: NotchMetrics.labelSize, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .hoverTooltip(
                    caffeinate.isKeepingAwake
                        ? String(localized: "Keeping awake — agent running. Click to open Brain.")
                        : String(localized: "Smart caffeinate on. Click to open Brain.")
                , edge: .below, pointingHandCursor: true)
                .accessibilityLabel("Smart caffeinate is on")
                .accessibilityHint("Opens caffeinate settings")
            } else {
                // Manual mode: the cup shows the truth (it fills only while the assertion is held)
                // and the switch shows the intent. The switch is back after a cup-only version hid
                // both the state and the difference from smart mode (David, 2026-11-29). It is drawn
                // in plain ink, not orange, so it does not compete with the lights. A custom capsule,
                // not an NSSwitch, which draws its tint only in a key window.
                cupImage
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        caffeinateEnabled.toggle()
                    }
                } label: {
                    Capsule()
                        .fill(notchForeground.opacity(caffeinateEnabled ? 0.55 : 0.18))
                        .frame(width: 26, height: 16)
                        .overlay(alignment: caffeinateEnabled ? .trailing : .leading) {
                            Circle()
                                .fill(.white)
                                .frame(width: 12, height: 12)
                                .padding(2)
                                .shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
                        }
                }
                .buttonStyle(.plain)
                .hoverTooltip(
                    caffeinate.isKeepingAwake
                        ? String(localized: "Keeping awake — click to allow sleep")
                        : String(localized: "Keep the Mac awake")
                , edge: .below, pointingHandCursor: true)
                .accessibilityLabel("Keep the Mac awake")
                .accessibilityValue(caffeinateEnabled ? String(localized: "On") : String(localized: "Off"))
                .accessibilityAddTraits(.isToggle)
            }
        }
        .frame(maxWidth: .infinity)
        // Above the cards that follow: this row's tooltips open downward, over the first card,
        // which is drawn later and painted over them.
        .zIndex(1)
    }

    /// Open findings other than the pinned one (which has its own card).
    private var openFindingCount: Int {
        let groups = findingsStore.groupRanking
        return groups.visible.count - (groups.pinned == nil ? 0 : 1)
    }

    /// The one high finding that owns the closed-notch cue, pinned above the primary session.
    /// Monochrome shield; the severity word is text, so nothing here competes with the lights.
    @ViewBuilder
    private func securityPinnedCard(_ row: SecurityFindingGroups.Row) -> some View {
        let finding = row.group.representative
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(finding.title)
                        .font(SettingsTheme.font(size: NotchMetrics.captionSize, weight: .semibold))
                        .lineLimit(1)
                    Text(finding.severity.label)
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize, weight: .semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(notchForeground.opacity(0.12)))
                }
                Text(finding.summary)
                    .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let evidence = finding.displayedEvidence.first {
                    Text(evidence)
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                // Details is the card's one filled control; the other two are plain text
                // (docs/NOTCH-DESIGN.md, rule 1).
                HStack(spacing: 12) {
                    Button(String(localized: "Details")) {
                        SettingsWindowController.shared.showWindow(
                            navigatingToAgentStatusHighlight: SettingsDeepLink.securityFindingsHighlightID
                        )
                    }
                    Button(String(localized: "Acknowledge")) {
                        // The card speaks for a group, so it must settle the group. Writing a single
                        // legacy finding id did nothing visible whenever the group had more than one
                        // member — 21 rotated keys, say — because a legacy acknowledgement only
                        // counts when it covers every member. The shield and pill just stayed up.
                        let projects = row.group.projects
                        findingsStore.acknowledgeGroup(row.group,
                                                       projects: projects.isEmpty ? nil : projects)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    Button {
                        findingsStore.copyAgentPrompt(for: finding)
                        let id = finding.id
                        copiedFindingID = id
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            if copiedFindingID == id { copiedFindingID = nil }
                        }
                    } label: {
                        // The hidden label keeps the width while "Copied" shows.
                        Text(String(localized: "Copy for agent"))
                            .opacity(copiedFindingID == finding.id ? 0 : 1)
                            .overlay { if copiedFindingID == finding.id { Text(String(localized: "Copied")) } }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .font(SettingsTheme.font(size: NotchMetrics.captionSize, weight: .medium))
                .controlSize(.small)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(NotchMetrics.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                .fill(hasSkin ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(notchForeground.opacity(0.08)))
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                .strokeBorder(notchForeground.opacity(0.22), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Security finding, \(finding.severity.label): \(finding.title). \(finding.summary)")
    }

    /// Bare cup glyph, no tooltip: each of its two buttons supplies its own.
    private var cupImage: some View {
        Image(systemName: caffeinate.isKeepingAwake ? "cup.and.saucer.fill" : "cup.and.saucer")
            .font(.caption)
            .foregroundStyle(caffeinate.isKeepingAwake ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            .symbolRenderingMode(.hierarchical)
    }

    /// Wraps a card/row in a click-through Button when the session's hosting app can be
    /// located — otherwise returns the content untouched: no hand cursor, no tooltip, no
    /// dead click. Help text lives on the Button only (a nested .help would shadow it).
    @ViewBuilder
    private func clickableSession<Content: View>(_ session: AgentSessionStatus, @ViewBuilder content: () -> Content) -> some View {
        if let target = AgentSessionOpener.target(for: session) {
            Button {
                if AgentSessionOpener.open(session) {
                    // The user is leaving for the other app; get the notch out of the way.
                    vm.close()
                }
            } label: {
                content()
            }
            .buttonStyle(.plain)
            .hoverTooltip(target.actionLabel, pointingHandCursor: true)
            .accessibilityHint("Opens \(target.appName)")
            .contextMenu { analysisMenu(for: session) }
        } else {
            content()
                .contextMenu { analysisMenu(for: session) }
        }
    }

    // MARK: - ADR Detection (explicit request only)

    private func canAnalyze(_ session: AgentSessionStatus) -> Bool {
        detectionEnabled && adrConnection.detection.isReady
            && session.provider.lowercased() == "claude"
            && !session.displayState.isActiveRun
            && !findingsStore.isAnalyzing(session.conversationID)
    }

    @ViewBuilder
    private func analysisMenu(for session: AgentSessionStatus) -> some View {
        if canAnalyze(session) {
            Button(String(localized: "Analyze with ADR Detection…")) { requestAnalysis(session) }
        }
        if let analysis = findingsStore.analysis(for: session.conversationID) {
            // No `fileExists` here: this is a view body, and a stat per render is exactly the
            // filesystem work AGENTS.md keeps out of views. Finder simply shows nothing for a path
            // that is gone.
            if let path = analysis.reportPath {
                Button(String(localized: "Reveal ADR report in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            Button(String(localized: "Forget this analysis")) { findingsStore.forgetAnalysis(for: session.conversationID) }
        }
    }

    /// "ADR: clean · 0.08" under the status line, once a chat has been analysed.
    @ViewBuilder
    private func analysisLine(for session: AgentSessionStatus) -> some View {
        if findingsStore.isAnalyzing(session.conversationID) {
            Text("ADR: analysing…").font(SettingsTheme.font(size: NotchMetrics.labelSize)).foregroundStyle(.secondary)
        } else if let analysis = findingsStore.analysis(for: session.conversationID) {
            Text("ADR: \(analysis.shortLabel)")
                .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                .foregroundStyle(analysis.isMalicious ? .primary : .secondary)
        }
    }

    /// The consent moment: names what leaves the Mac and where, every time unless the user
    /// turned that off. Nothing runs without this click.
    private func requestAnalysis(_ session: AgentSessionStatus) {
        switch findingsStore.analysisPlan(for: session) {
        case .failure(let failure):
            let alert = NSAlert()
            alert.messageText = String(localized: "Cannot analyse this chat")
            alert.informativeText = failure.message
            ModalPresenter.present(alert)
        case .success(let plan):
            // An unchanged chat always confirms, even with per-chat confirmation off: silently
            // re-spending a full reasoning run on the same bytes is never what the click meant.
            guard detectionConfirmEachRun || plan.unchangedSinceLastVerdict else { findingsStore.runAnalysis(plan); return }
            let options = SecurityFindingsStore.analysisOptions()
            let alert = NSAlert()
            alert.messageText = String(localized: "Send this chat to ADR Detection?")
            var lines = [String(localized: "The transcript \"\(session.displayChatName)\" (up to \(options.maxMessages) messages) leaves this Mac:")]
            if plan.unchangedSinceLastVerdict, let previous = findingsStore.analysis(for: session.conversationID) {
                lines.insert(String(localized: "This chat has not changed since its last analysis (\(previous.shortLabel)) — analysing again re-sends the same transcript."), at: 0)
            }
            lines.append(String(localized: "• Anthropic, via \(Defaults[.adrDetectionUseAnthropicAPIKey] ? "your API key" : "your Claude Code login (uses your quota)"), model \(options.reasoningModel)"))
            if options.triageEnabled { lines.append(String(localized: "• OpenAI, via your API key, model \(options.triageModel) (triage first)")) }
            lines.append(String(localized: "ADR runs an unattended Claude session on this Mac to reason about it (file edits disallowed). Nothing else is sent, and nothing runs automatically."))
            alert.informativeText = lines.joined(separator: "\n")
            alert.addButton(withTitle: String(localized: "Analyze"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            alert.showsSuppressionButton = detectionConfirmEachRun
            alert.suppressionButton?.title = String(localized: "Don't ask again for each chat")
            // The notch window sits at `.mainMenu + 3`, so an alert at the default level rendered
            // behind it: a stopped app and no dialog. `runAppModal` activates and raises first.
            guard ModalPresenter.runAppModal(alert) == .alertFirstButtonReturn else { return }
            if alert.suppressionButton?.state == .on { detectionConfirmEachRun = false }
            findingsStore.runAnalysis(plan)
        }
    }

    @ViewBuilder
    private func primaryCard(_ session: AgentSessionStatus) -> some View {
        HStack(spacing: 12) {
            AgentProviderIconView(source: .init(rawProvider: session.provider), size: 28)
            VStack(alignment: .leading, spacing: 4) {
                AgentChatNameLabel(
                    text: session.providerLabel,
                    secondarySuffix: session.displayProjectName,
                    font: SettingsTheme.font(size: NotchMetrics.titleSize, weight: .semibold),
                    nsFont: .headline,
                    textColor: .primary,
                    secondaryTextColor: .secondary
                )
                statusText(for: session, font: SettingsTheme.font(size: NotchMetrics.captionSize))
                analysisLine(for: session)
                AgentChatNameLabel(text: session.displayChatName)
            }
            // The names take the room the numbers leave: the numbers keep their own width, so a
            // long name truncates instead of pushing them out.
            Spacer(minLength: 8)
            AgentTurnMetricsView(session: session, prominent: true,
                                 font: SettingsTheme.font(size: NotchMetrics.captionSize))
                .fixedSize(horizontal: true, vertical: false)
            stateBadge(session.displayState, sessionId: session.id, large: true)
        }
        .padding(NotchMetrics.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                .fill(hasSkin ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(notchForeground.opacity(0.06)))
            if hasSkin {
                RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                    .fill(notchForeground.opacity(0.12))
                RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                    .strokeBorder(notchForeground.opacity(0.2), lineWidth: 0.5)
            }
        }
    }

    @ViewBuilder
    private func sessionRow(_ session: AgentSessionStatus) -> some View {
        HStack(spacing: 10) {
            AgentProviderIconView(source: .init(rawProvider: session.provider), size: 20)
            VStack(alignment: .leading, spacing: 2) {
                AgentChatNameLabel(
                    text: session.providerLabel,
                    secondarySuffix: session.displayProjectName,
                    font: SettingsTheme.font(size: NotchMetrics.rowTitleSize, weight: .semibold),
                    nsFont: .caption1,
                    textColor: .primary,
                    secondaryTextColor: .secondary
                )
                statusText(for: session, font: SettingsTheme.font(size: NotchMetrics.captionSize))
                analysisLine(for: session)
                AgentChatNameLabel(text: session.displayChatName)
            }
            Spacer(minLength: 8)
            AgentTurnMetricsView(session: session, font: SettingsTheme.font(size: NotchMetrics.labelSize))
                .fixedSize(horizontal: true, vertical: false)
            stateBadge(session.displayState, sessionId: session.id, large: false)
        }
        .padding(NotchMetrics.cardPadding)
        .background {
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                .fill(hasSkin ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(notchForeground.opacity(0.04)))
            if hasSkin {
                RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                    .fill(notchForeground.opacity(0.08))
                RoundedRectangle(cornerRadius: NotchMetrics.cardRadius)
                    .strokeBorder(notchForeground.opacity(0.14), lineWidth: 0.5)
            }
        }
    }

    /// The state word and why it stopped. The run time sits in the trailing column
    /// (`AgentTurnMetricsView`).
    private func statusText(for session: AgentSessionStatus, font: Font) -> some View {
        let suffix = session.runOutcomeSuffix + session.backgroundWorkSuffix + resumeSuffix(for: session)
        return statusLine(session, suffix: suffix, font: font)
    }

    private func statusLine(_ session: AgentSessionStatus, suffix: String, font: Font) -> some View {
        (
            // Plain ink: the light beside it carries the state's colour, once per row
            // (docs/NOTCH-DESIGN.md, rule 3).
            Text(session.displayState.displayName)
                .foregroundStyle(session.displayState == .inactive ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            + Text(suffix)
                .foregroundStyle(.secondary)
        )
        .font(font)
        .monospacedDigit()
    }

    /// " · resumes 3:40 PM" on a chat that stopped on a rate limit — only when the matching usage
    /// window really is full, since a 429 can also be short-term throttling.
    private func resumeSuffix(for session: AgentSessionStatus) -> String {
        guard session.displayState == .stopped || session.displayState == .inactive else { return "" }
        let now = Date()
        guard let resume = UsageAlertPolicy.resumeDate(provider: session.provider, runError: session.runError,
                                                       rawState: session.rawState, readings: usageAlerts.readings, now: now)
        else { return "" }
        return " · " + String(localized: "resumes \(UsageForecast.clock(resume, now: now))")
    }

    // Neon variants come from the user's palette choices; the defaults reproduce the
    // hand-tuned values this panel always used (see AgentTrafficLightPaletteColor.neonColor).
    private var neonRed: Color { stoppedPaletteColor.neonColor }
    private var neonYellow: Color { awaitingPaletteColor.neonColor }
    private var neonGreen: Color { activePaletteColor.neonColor }

    @ViewBuilder
    private func stateBadge(_ state: AgentTrafficLightState, sessionId: String, large: Bool) -> some View {
        let width: CGFloat = large ? 28 : 20
        let height: CGFloat = large ? 36 : 28
        let dotSize: CGFloat = large ? 8 : 6
        let _ = blinkWake
        let blinkStart = redBlinkStartTimes[sessionId]
        let now = Date()
        // Bounded to its 5 s window by the one-shot wake below (the 10 Hz timeline used to keep
        // ticking until something else redrew the panel), and off under Reduce Motion.
        let shouldBlink = !reduceMotion && state.showsRedTrafficLight && AgentTrafficLightAttention.blinks(startedAt: blinkStart, now: now)
        let blinkEnd = state.showsRedTrafficLight ? AgentTrafficLightAttention.blinkChange(startedAt: blinkStart, now: now) : nil

        VStack(spacing: 3) {
            if shouldBlink {
                TimelineView(.periodic(from: .now, by: 0.1)) { context in
                    let elapsed = context.date.timeIntervalSince(blinkStart ?? .now)
                    let pulse = (sin(elapsed * .pi * 4) + 1) / 2 // smooth 0...1 pulse, ~2 blinks/sec
                    neonDot(neonRed, size: dotSize, opacity: 0.35 + pulse * 0.65, glowRadius: 2 + pulse * (large ? 7 : 5))
                }
            } else {
                neonDot(neonRed, size: dotSize, opacity: state.showsRedTrafficLight ? 1 : 0.2, glowRadius: state.showsRedTrafficLight ? (large ? 5 : 3.5) : 0)
            }
            neonDot(neonYellow, size: dotSize, opacity: state.showsYellowTrafficLight ? 1 : 0.2, glowRadius: state.showsYellowTrafficLight ? (large ? 5 : 3.5) : 0)
            neonDot(neonGreen, size: dotSize, opacity: state.showsGreenTrafficLight ? 1 : 0.2, glowRadius: state.showsGreenTrafficLight ? (large ? 5 : 3.5) : 0)
        }
        .frame(width: width, height: height)
        .task(id: blinkEnd) {
            guard let blinkEnd else { return }
            try? await Task.sleep(for: .seconds(max(0, blinkEnd.timeIntervalSinceNow) + 0.05))
            if !Task.isCancelled { blinkWake = Date() }
        }
        .onChange(of: state.showsRedTrafficLight) { _, isRed in
            if isRed && (blinkStart == nil || Date().timeIntervalSince(blinkStart!) > 5) {
                redBlinkStartTimes[sessionId] = Date()
            }
        }
    }

    private func neonDot(_ color: Color, size: CGFloat, opacity: Double, glowRadius: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: size, height: size)
            .shadow(color: color.opacity(opacity * 0.9), radius: glowRadius)
            .shadow(color: color.opacity(opacity * 0.5), radius: glowRadius * 2)
    }

    private func updateScrollGestureSuppression(for hovering: Bool) {
        guard hovering != isSuppressingScrollGesture else { return }
        isSuppressingScrollGesture = hovering
        vm.setScrollGestureSuppression(hovering, token: scrollSuppressionToken)
    }
}
