/*
 * Kannu (കണ്ണ്)
 * Copyright (C) 2024-2026 Kannu Contributors
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <https://www.gnu.org/licenses/>.
 */

import XCTest

/// The attention alert's wiring, which is AppKit and SwiftUI, so its text is read: on by default,
/// started only by the bridge inside `continueLaunch()`, gated on the Terms and onboarding, drawn on
/// the notch and on the lock-screen pill, a shimmer that ends by itself, and Reduce Motion's glow.
/// `AttentionAlertTests` pins the rules themselves.
final class AttentionAlertRulesTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The code without its comment lines, so a comment that names a banned API is no offender.
    private static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// The body of `func name(`, by brace matching from its first `{`.
    private static func body(ofFunction name: String, in text: String) -> String? {
        guard let start = text.range(of: "func \(name)("),
              let open = text[start.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var index = open
        while index < text.endIndex {
            switch text[index] {
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { return String(text[open...index]) }
            default: break
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func appSources() throws -> [String: String] {
        let base = root.appendingPathComponent("Kannu")
        var result: [String: String] = [:]
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            result[String(url.path.dropFirst(root.path.count + 1))] = try String(contentsOf: url, encoding: .utf8)
        }
        return result
    }

    // MARK: - On by default

    /// On since 2.0.1 (David, 2026-11-29: "lets make the sound for agent notification default"), for
    /// everyone who never chose: nothing but the switch ever stores the key. The gates below still hold.
    func testTheAlertIsOnByDefault() throws {
        let constants = try Self.source("Kannu/models/Constants.swift")
        XCTAssertTrue(constants.contains(#"static let attentionAlertEnabled = Key<Bool>("attentionAlertEnabled", default: true)"#))
    }

    // MARK: - Nothing before the Terms and onboarding

    func testOnlyTheBridgeStartsTheAlertAndOnlyContinueLaunchStartsTheBridge() throws {
        let sources = try Self.appSources()
        XCTAssertGreaterThan(sources.count, 100, "the scan read too few files")
        let starters = sources.filter { Self.code($0.value).contains("AttentionAlertManager.shared.start()") }.keys
        XCTAssertEqual(Set(starters), ["Kannu/managers/AgentStatus/AgentStatusNotificationBridge.swift"])
        let feeders = sources.filter { Self.code($0.value).contains("AttentionAlertManager.shared.handle(") }.keys
        XCTAssertEqual(Set(feeders), ["Kannu/managers/AgentStatus/AgentStatusNotificationBridge.swift"])

        let app = try XCTUnwrap(sources["Kannu/KannuApp.swift"])
        let launch = try XCTUnwrap(Self.body(ofFunction: "continueLaunch", in: app))
        let all = Self.code(app).components(separatedBy: "AgentStatusNotificationBridge.shared.start()").count - 1
        let inLaunch = Self.code(launch).components(separatedBy: "AgentStatusNotificationBridge.shared.start()").count - 1
        XCTAssertGreaterThan(all, 0)
        XCTAssertEqual(all, inLaunch, "the bridge, and with it the alert, starts only inside continueLaunch()")
    }

    func testTheManagerAsksEveryGate() throws {
        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        let handle = try XCTUnwrap(Self.body(ofFunction: "handle", in: manager))
        for gate in ["Defaults[.attentionAlertEnabled]",
                     "TermsOfUse.isAccepted(acceptedVersion: Defaults[.termsAcceptedVersion])",
                     "LaunchPermissionManager.isOnboardingComplete",
                     "now < quietUntil"] {
            XCTAssertTrue(handle.contains(gate), "handle(_:) no longer checks \(gate)")
        }
        XCTAssertTrue(manager.contains("private var quietUntil: Date = .distantFuture"), "silent until start()")
    }

    // MARK: - Where it draws

    func testItDrawsOnTheNotchAndOnTheLockScreenPill() throws {
        let content = try Self.source("Kannu/ContentView.swift")
        let fill = try XCTUnwrap(content.range(of: "private var notchBodyFill: some View {"))
        let afterFill = content[fill.upperBound...]
        let end = try XCTUnwrap(afterFill.range(of: "private var mainLayoutBase"))
        XCTAssertTrue(afterFill[..<end.lowerBound].contains("AttentionAlertOverlay(cutoutWidth: attentionAlertCutoutWidth)"),
                      "the notch's body fill draws the alert")

        let lock = Self.code(try Self.source("Kannu/components/LockScreen/LockScreenLiveActivityOverlay.swift"))
        let overlay = try XCTUnwrap(lock.range(of: ".overlay { AttentionAlertOverlay("))
        let clip = try XCTUnwrap(lock.range(of: ".clipShape("))
        XCTAssertLessThan(overlay.lowerBound, clip.lowerBound, "the pill clips the alert to its shape")
    }

    /// The camera housing has no pixels: on a notched MacBook's built-in display, outside Dynamic Island mode,
    /// the notch and the lock-screen pill tell the overlay where it is, so the bands run out of its edges
    /// (`AttentionAlertSweep`). Only the closed notch: the open body reaches far below the housing.
    func testTheNotchAndThePillTellTheOverlayWhereTheHousingIs() throws {
        let content = Self.code(try Self.source("Kannu/ContentView.swift"))
        let squeezed = content.filter { !$0.isWhitespace }
        XCTAssertTrue(squeezed.contains("privatevarcentreIsHardware:Bool{isPhysicalNotchScreen&&!isDynamicIslandMode}"))
        XCTAssertTrue(squeezed.contains("centreIsHardware&&vm.notchState==.closed?vm.closedNotchSize.width:nil"),
                      "the closed notch's width, which the sideways pill's wings sit beside")
        XCTAssertTrue(content.contains("centreIsHardware: isPhysicalNotchScreen && !isDynamicIslandMode,"),
                      "the eye is given the same rule")

        let lock = Self.code(try Self.source("Kannu/components/LockScreen/LockScreenLiveActivityOverlay.swift"))
        XCTAssertTrue(lock.contains(".overlay { AttentionAlertOverlay(cutoutWidth: centreIsHardware ? notchSize.width : nil, preview: attentionPreview) }"))
        let window = Self.code(try Self.source("Kannu/managers/LockScreenLiveActivityWindowManager.swift"))
        let built = window.components(separatedBy: "LockScreenLiveActivityOverlay(model:").count - 1
        XCTAssertEqual(built, 2)
        XCTAssertEqual(window.components(separatedBy: "screen.safeAreaInsets.top > 0 && !isDynamicIslandMode)").count - 1, built,
                       "every pill the manager builds knows whether its middle is the housing")
        // Entry 17: the window's size is the pill's, never the alert's.
        let size = try XCTUnwrap(Self.body(ofFunction: "windowSize", in: window))
        XCTAssertFalse(size.contains("centreIsHardware") || size.contains("Attention"))
    }

    // MARK: - Who watches the manager

    /// Observing the manager re-renders a view twice per alert, and ContentView re-rendering is the notch
    /// (docs/REGRESSIONS.md entry 10). Only the overlay, a leaf, observes it. The notch and the lock-screen
    /// pill subscribe to the flash's id; nothing else touches its publisher.
    static func watchers(in sources: [String: String]) -> (observers: Set<String>, subscribers: Set<String>) {
        var observers: Set<String> = []
        var subscribers: Set<String> = []
        for (path, text) in sources {
            for line in Self.code(text).split(separator: "\n") where line.contains("AttentionAlertManager") {
                if ["@ObservedObject", "@StateObject", "@EnvironmentObject", ".environmentObject(", "objectWillChange"]
                    .contains(where: line.contains) {
                    observers.insert(path)
                }
                if line.contains("AttentionAlertManager.shared.$") { subscribers.insert(path) }
            }
        }
        return (observers, subscribers)
    }

    func testOnlyTheOverlayObservesTheManagerAndOnlyTheNotchAndThePillSubscribe() throws {
        let sources = try Self.appSources()
        XCTAssertGreaterThan(sources.count, 100, "the scan read too few files")
        let found = Self.watchers(in: sources)
        XCTAssertEqual(found.observers, ["Kannu/components/AgentStatus/AttentionAlertOverlay.swift"])
        XCTAssertEqual(found.subscribers, ["Kannu/ContentView.swift",
                                           "Kannu/components/LockScreen/LockScreenLiveActivityOverlay.swift"])
    }

    func testTheWatcherScanCatchesPlantedOffenders() {
        let overlay = ["Kannu/components/AgentStatus/AttentionAlertOverlay.swift":
                        "@ObservedObject private var manager = AttentionAlertManager.shared"]
        func scan(_ planted: String) -> (observers: Set<String>, subscribers: Set<String>) {
            Self.watchers(in: overlay.merging(["Kannu/components/Planted.swift": planted]) { $1 })
        }
        XCTAssertEqual(scan("@ObservedObject var alert = AttentionAlertManager.shared").observers.count, 2)
        XCTAssertEqual(scan("@StateObject private var alert = AttentionAlertManager.shared").observers.count, 2)
        XCTAssertEqual(scan(".environmentObject(AttentionAlertManager.shared)").observers.count, 2)
        XCTAssertEqual(scan(".onReceive(AttentionAlertManager.shared.objectWillChange) { _ in }").observers.count, 2)
        XCTAssertEqual(scan(".onReceive(AttentionAlertManager.shared.$flash) { _ in }").subscribers,
                       ["Kannu/components/Planted.swift"])
        XCTAssertEqual(scan("// @ObservedObject var alert = AttentionAlertManager.shared").observers.count, 1,
                       "a comment is no offender")
        XCTAssertEqual(scan("AttentionAlertManager.shared.playSound(.glass)").observers.count, 1, "Play sound only plays")
    }

    // MARK: - The lock-screen pill shows the agent

    /// Each flash arms the pill's agent reveal (`AttentionAlertLockPill`), through the same subscription to
    /// the flash's id that the notch uses, so the band crosses the agent's dot and icon, not a bare lock. It
    /// moves a deadline and nothing else: no window size (entry 17), no opening (entry 18), no repeat (entry 22).
    func testEachFlashArmsTheLockPillsAgentReveal() throws {
        let lock = Self.code(try Self.source("Kannu/components/LockScreen/LockScreenLiveActivityOverlay.swift"))
        let squeezed = lock.filter { !$0.isWhitespace }
        XCTAssertTrue(squeezed.contains(
            ".onReceive(AttentionAlertManager.shared.$flash.compactMap{$0}.removeDuplicates()){flashinshowAgentForAttentionFlash(flash)}"))
        let arm = try XCTUnwrap(Self.body(ofFunction: "showAgentForAttentionFlash", in: lock))
        let squeezedArm = arm.filter { !$0.isWhitespace }
        XCTAssertTrue(squeezedArm.contains("guardAttentionAlertLockPill.showsFlashAgent(agentFeatureOn:enableAgentStatusFeature,"
            + "locked:LockScreenManager.shared.isLocked)else{return}flashAgentProvider=flash.agentProvider"))
        XCTAssertTrue(squeezedArm.contains("guardAttentionAlertLockPill.armsReveal(agentFeatureOn:enableAgentStatusFeature,"
            + "locked:LockScreenManager.shared.isLocked,liveActivityOn:Defaults[.enableLockScreenLiveActivity])else{return}"))
        XCTAssertTrue(squeezedArm.contains(
            "agentRevealDeadline=AttentionAlertLockPill.revealDeadline(now:Date(),hold:notchRevealHoldSeconds)"))
        XCTAssertEqual(Self.reachesOutside(arm), [])
        XCTAssertTrue(lock.contains(".task(id: agentRevealDeadline)"), "the reveal ends by the one sleep it already had")
        XCTAssertEqual(Self.reachesOutside(try XCTUnwrap(Self.body(ofFunction: "revealForAttentionFlash",
                                                                 in: Self.code(try Self.source("Kannu/ContentView.swift"))))), [])
    }

    /// CodeRabbit on #102: the aggregate light ranks a finished agent's red above a waiting one, so a flash's
    /// reveal showed the finished agent's red dot and icon. The flash carries the agent that asked, the pill
    /// draws it yellow for the flash's reveal, and a state switch's reveal goes back to the aggregate.
    func testTheLockPillShowsTheAgentTheFlashIsFor() throws {
        let lock = Self.code(try Self.source("Kannu/components/LockScreen/LockScreenLiveActivityOverlay.swift"))
        let squeezed = lock.filter { !$0.isWhitespace }
        XCTAssertTrue(squeezed.contains("}elseifletflashAgentProvider{AgentLockPillRow(wingWidth:indicatorSize,"
            + "housingWidth:notchSize.width,height:notchSize.height,iconSource:AgentProviderIconSource(rawProvider:flashAgentProvider),"))
        XCTAssertTrue(squeezed.contains("AgentTrafficLightDots(state:.awaitingInput,isPulsing:true,live:true)"))
        let stateSwitch = try XCTUnwrap(Self.body(ofFunction: "armAgentReveal", in: lock))
        XCTAssertTrue(stateSwitch.contains("flashAgentProvider = nil"), "a state switch's reveal shows the aggregate")

        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        let alert = try XCTUnwrap(Self.body(ofFunction: "alert", in: manager))
        let publish = try XCTUnwrap(alert.range(of: "flash = AttentionAlertFlash(id: flashCount, visual: visual, agentProvider: tracker.lastFreshProvider)"))
        let pill = try XCTUnwrap(alert.range(of: "if LockScreenManager.shared.isLocked {"))
        XCTAssertLessThan(publish.lowerBound, pill.lowerBound, "the pill's first frame already knows the agent")
    }

    /// What a flash handler must not do: size a window, open the notch, start a clock.
    static func reachesOutside(_ handler: String) -> [String] {
        ["setFrame", "setContentSize", "windowSize", ".open", "notchState =", "Timer.", "repeatForever", "asyncAfter"]
            .filter(handler.contains)
    }

    func testTheReachCheckCatchesPlantedOffenders() {
        XCTAssertEqual(Self.reachesOutside("{ agentRevealDeadline = deadline }"), [])
        XCTAssertEqual(Self.reachesOutside("{ vm.open() }"), [".open"])
        XCTAssertEqual(Self.reachesOutside("{ vm.notchState = .open }"), [".open", "notchState ="])
        XCTAssertEqual(Self.reachesOutside("{ window.setFrame(frame, display: true) }"), ["setFrame"])
        XCTAssertEqual(Self.reachesOutside("{ Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in } }"), ["Timer."])
    }

    // MARK: - The decision log

    /// Every call that starts with `prefix`, from the `(` after it to the matching `)`.
    static func calls(of prefix: String, in text: String) -> [String] {
        var calls: [String] = []
        var rest = Self.code(text)[...]
        while let start = rest.range(of: prefix), let open = rest[start.upperBound...].firstIndex(of: "(") {
            var depth = 1
            var index = rest.index(after: open)
            while index < rest.endIndex, depth > 0 {
                if rest[index] == "(" { depth += 1 } else if rest[index] == ")" { depth -= 1 }
                index = rest.index(after: index)
            }
            calls.append(String(rest[start.lowerBound..<index]))
            rest = rest[index...]
        }
        return calls
    }

    /// A name, a path or a title in what reaches the alert's log: anything that is not a count, a switch or
    /// the sound. Both the log's own calls and every call into `AttentionAlertLog` are read.
    static func logProblems(in text: String) -> [String] {
        let banned = ["chatName", "projectName", "cwd", "conversationID", "session", "path", "url", "URL", "title",
                      "Title", "name:", ".id", "(name", " name"]
        let reaching = calls(of: "logger.log", in: text) + calls(of: "AttentionAlertLog.", in: text)
        return reaching.flatMap { call in banned.filter(call.contains).map { "\($0) in \(call)" } }
    }

    /// The log lives in the logic target (`AttentionAlertLog`), where KannuTests runs every line of it. The
    /// manager only calls it, with counts, switches and the sound.
    func testTheDecisionLogHoldsNoNamesOrPaths() throws {
        let rules = try Self.source("Kannu/managers/AgentStatus/AttentionAlert.swift")
        XCTAssertTrue(rules.contains(#"os.Logger(subsystem: "com.kannu.app", category: "AttentionAlert")"#))
        XCTAssertEqual(Self.calls(of: "logger.log", in: rules).count, 4, "the start, a decision, a play and a flash")
        XCTAssertEqual(Self.logProblems(in: rules), [])
        let update = try XCTUnwrap(Self.body(ofFunction: "update", in: Self.code(rules)
            .components(separatedBy: "extension AttentionAlertTracker {").last ?? ""))
        XCTAssertTrue(update.contains("if lastFreshCount > 0 {"), "one line per decision, none per rescan")
        XCTAssertTrue(update.contains("AttentionAlertLog.decision(AttentionAlertDecision(fresh: lastFreshCount, gates: gates,"))

        let manager = try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift")
        XCTAssertFalse(Self.code(manager).contains("logger"), "the manager logs only through AttentionAlertLog")
        XCTAssertEqual(Self.calls(of: "AttentionAlertLog.", in: manager).count, 6,
                       "the start, two plays of a system sound, two of Kannu alarm and the flash")
        XCTAssertEqual(Self.logProblems(in: manager), [])
        let handle = try XCTUnwrap(Self.body(ofFunction: "handle", in: Self.code(manager)))
        XCTAssertTrue(handle.contains("guard tracker.update(sessions, now: now, gates: gates, sound: Defaults[.attentionAlertSound]) else { return }"))
    }

    func testTheLogCheckCatchesPlantedOffenders() {
        let good = #"Self.logger.log("\(decision.logLine, privacy: .public)")"#
        XCTAssertEqual(Self.logProblems(in: good), [])
        XCTAssertEqual(Self.logProblems(in: "AttentionAlertLog.played(sound, started: player.play())"), [])
        XCTAssertEqual(Self.logProblems(in: #"Self.logger.log("chat \(session.chatName, privacy: .public)")"#).count, 2)
        XCTAssertEqual(Self.logProblems(in: #"Self.logger.log("file \(url.path, privacy: .public)")"#).count, 2)
        XCTAssertEqual(Self.logProblems(in: #"Self.logger.log("sound \(name, privacy: .public)")"#).count, 1)
        XCTAssertEqual(Self.logProblems(in: "Self.logger.log(\"id \\(fresh.id)\")").count, 1)
        XCTAssertEqual(Self.logProblems(in: "AttentionAlertLog.flash(sessions.count, visual: visual, locked: true)").count, 1)
        XCTAssertEqual(Self.logProblems(in: "AttentionAlertLog.played(sound, started: url.path.isEmpty)").count, 2)
        XCTAssertEqual(Self.logProblems(in: #"// Self.logger.log("chat \(session.chatName)")"#), [], "a comment is no offender")
    }

    /// CodeRabbit on #70: a second session turning yellow while another already is alerts without
    /// changing the aggregate light, and the reveal re-arms only on a light change, so a hide-until-hover
    /// island kept the flash off screen. Each flash reveals it, without observing the manager or
    /// touching the activity latch (docs/REGRESSIONS.md entry 10).
    func testEachFlashRevealsAHiddenIsland() throws {
        let content = Self.code(try Self.source("Kannu/ContentView.swift"))
        XCTAssertTrue(content.contains(".onReceive(AttentionAlertManager.shared.$flash.compactMap { $0?.id }.removeDuplicates()) { _ in\n                revealForAttentionFlash()"))
        XCTAssertFalse(content.contains("@ObservedObject private var attention"), "a subscription, not an observation")
        let reveal = try XCTUnwrap(Self.body(ofFunction: "revealForAttentionFlash", in: content))
        for step in ["agentLightDeadline = deadline", "revealHoldDeadline = deadline", "armRevealCountdown()",
                     "AttentionAlertTracker.flashDuration"] {
            XCTAssertTrue(reveal.contains(step), step)
        }
        XCTAssertFalse(reveal.contains("lastRevealedLightState"), "independent of the light's transitions")
        XCTAssertFalse(reveal.contains("consumeActivityPulseWasHeartbeatOnly"), "the latch keeps its one consumer")
    }

    // MARK: - Ends by itself; Reduce Motion

    /// Every way a flash could keep ticking with nothing on screen (docs/REGRESSIONS.md entry 22).
    static func problems(in overlay: String) -> [String] {
        let code = Self.code(overlay)
        var found: [String] = []
        for banned in ["repeatForever", "TimelineView", "Timer.", "CADisplayLink"] where code.contains(banned) {
            found.append(banned)
        }
        if !code.contains(".repeatCount(Self.sweeps, autoreverses: false)") { found.append("no finite repeatCount") }
        return found
    }

    func testTheShimmerEndsByItself() throws {
        let overlay = try Self.source("Kannu/components/AgentStatus/AttentionAlertOverlay.swift")
        XCTAssertEqual(Self.problems(in: overlay), [])
        // Two sweeps of 1.0 s, both bands on the one clock, inside the 2.4 s flash.
        XCTAssertTrue(overlay.contains("static let sweepDuration: TimeInterval = 1.0"))
        XCTAssertTrue(overlay.contains("static let sweeps = 2"))
        XCTAssertEqual(Self.code(overlay).components(separatedBy: "withAnimation(").count - 1, 1, "one clock for every band")
        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        XCTAssertFalse(manager.contains("Timer."), "one sleep per alert, never a timer")
    }

    func testTheCheckCatchesPlantedOffenders() {
        let good = "withAnimation(.easeInOut(duration: 1).repeatCount(Self.sweeps, autoreverses: false)) { phase = 1 }"
        XCTAssertEqual(Self.problems(in: good), [])
        XCTAssertEqual(Self.problems(in: good + "\n.animation(.linear.repeatForever(), value: phase)"), ["repeatForever"])
        XCTAssertEqual(Self.problems(in: good + "\nTimelineView(.animation) { _ in }"), ["TimelineView"])
        XCTAssertEqual(Self.problems(in: "withAnimation(.linear) { phase = 1 }"), ["no finite repeatCount"])
        XCTAssertEqual(Self.problems(in: good + "\n// never repeatForever"), [], "a comment is no offender")
    }

    func testReduceMotionIsReadAtTheAlert() throws {
        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        XCTAssertTrue(manager.contains("AttentionAlertVisual.forReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)"))
        let overlay = Self.code(try Self.source("Kannu/components/AgentStatus/AttentionAlertOverlay.swift"))
        XCTAssertTrue(overlay.contains("case .glow: glow"))
    }

    // MARK: - The sound

    func testNonePlaysNothingAndKannuAlarmStopsWhenTheFlashEnds() throws {
        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        let play = try XCTUnwrap(Self.body(ofFunction: "playSound", in: manager))
        XCTAssertTrue(play.contains("case .silent:\n            return"), "None plays nothing")
        XCTAssertTrue(play.contains("playAlarm(name: name, fileExtension: fileExtension)"))

        // David: "Fade at ~2.4 s". Once, faded, stopped by the flash's end, restarted by the next play.
        let alarm = try XCTUnwrap(Self.body(ofFunction: "playAlarm", in: manager))
        XCTAssertTrue(alarm.hasPrefix("{\n        stopAlarm()"), "a new play cancels the pending fade first")
        XCTAssertTrue(alarm.contains("player.numberOfLoops = 0"), "never looped")
        XCTAssertTrue(alarm.contains("player.volume = 1"), "a restart is at full volume")
        XCTAssertTrue(alarm.contains("Task.sleep(for: .seconds(AttentionAlertTracker.alarmFadeStart))"))
        XCTAssertTrue(alarm.contains("player.setVolume(0, fadeDuration: AttentionAlertTracker.alarmFadeDuration)"))
        XCTAssertTrue(alarm.contains("player.stop()"))
        XCTAssertEqual(alarm.components(separatedBy: "Task {").count - 1, 1, "one task per play")
        for banned in ["Timer.", "repeatForever", "asyncAfter", "numberOfLoops = -1"] {
            XCTAssertFalse(alarm.contains(banned), banned)
        }
        let stop = try XCTUnwrap(Self.body(ofFunction: "stopAlarm", in: manager))
        XCTAssertTrue(stop.contains("alarmFadeTask?.cancel()") && stop.contains("alarmPlayer?.stop()"))
        let settings = try Self.source("Kannu/components/Settings/AgentStatusSettings.swift")
        XCTAssertTrue(settings.contains(".disabled(attentionAlertSound == .none)"), "Play sound is off for None")
    }

    // MARK: - The pill while locked with the live activity off

    func testThePillShowsForTheAlertOnlyWhileLockedAndGoesAfterOneSleep() throws {
        let window = Self.code(try Self.source("Kannu/managers/LockScreenLiveActivityWindowManager.swift"))
        let flash = try XCTUnwrap(Self.body(ofFunction: "flashForAttentionAlert", in: window))
        XCTAssertTrue(flash.contains("guard LockScreenManager.shared.isLocked, !Defaults[.enableLockScreenLiveActivity] else { return }"),
                      "only while locked, and only when the live activity has no pill up")
        XCTAssertTrue(flash.contains("present(notchSize: context.notchSize, on: context.screen, forAttentionAlert: true)"))
        XCTAssertEqual(flash.components(separatedBy: "Task.sleep").count - 1, 1, "one sleep")
        for banned in ["Timer.", "repeatForever", "asyncAfter"] {
            XCTAssertFalse(flash.contains(banned), banned)
        }
        // Nothing else lifts the live-activity guard.
        XCTAssertEqual(window.components(separatedBy: "forAttentionAlert: true").count - 1, 1)

        // Unlocking cancels the pending hide, on both unlock paths.
        let unlock = try XCTUnwrap(Self.body(ofFunction: "showUnlockAndScheduleHide", in: window))
        XCTAssertTrue(unlock.contains("cancelAttentionFlash()"))
        let hide = try XCTUnwrap(Self.body(ofFunction: "hideImmediately", in: window))
        XCTAssertTrue(hide.contains("cancelAttentionFlash()"))

        // A hide's delayed orderOut never removes a pill presented since.
        let hideWithAnimation = try XCTUnwrap(Self.body(ofFunction: "hideWithAnimation", in: window))
        XCTAssertTrue(hideWithAnimation.contains("guard self.presentGeneration == generation else { return }"))

        let manager = Self.code(try Self.source("Kannu/managers/AgentStatus/AttentionAlertManager.swift"))
        let alert = try XCTUnwrap(Self.body(ofFunction: "alert", in: manager))
        XCTAssertTrue(alert.contains("if LockScreenManager.shared.isLocked {"))
        XCTAssertTrue(alert.contains("flashForAttentionAlert(duration: AttentionAlertTracker.flashDuration)"))
    }

    // MARK: - The setting

    func testTheSettingRowsAndTheirSearchEntriesShareIDs() throws {
        let settings = try Self.source("Kannu/components/Settings/AgentStatusSettings.swift")
        let index = try Self.source("Kannu/components/Settings/SettingsView.swift")
        for title in ["Alert when an agent needs you", "Alert sound"] {
            XCTAssertTrue(settings.contains(".settingsHighlight(id: highlightID(\"\(title)\"))"), title)
            XCTAssertTrue(index.contains("highlightID: SettingsTab.agentStatus.highlightID(for: \"\(title)\")"), title)
        }
    }
}
