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

/// The attention alert's rules: one alert per session per yellow episode, one for several sessions at
/// once, nothing for yellows that were already showing, nothing until every gate is open, and a still
/// glow under Reduce Motion.
final class AttentionAlertTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_788_000_000)

    private func session(_ id: String, _ state: AgentTrafficLightState = .awaitingInput, visible: Bool = true,
                         provider: String = "claude", updated: TimeInterval = 0) -> AgentSessionStatus {
        AgentSessionStatus(id: "\(provider)-\(id)", provider: provider, conversationID: id, chatName: "PROJ-123 fix",
                           projectName: "acme", rawState: "awaiting_input", displayState: state,
                           updatedAt: t0.addingTimeInterval(updated),
                           isVisible: visible, executionStartedAt: nil, cwd: nil, hostPID: nil)
    }

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    // MARK: - One alert per episode

    func testASessionThatStaysYellowAlertsOnce() {
        var tracker = AttentionAlertTracker()
        XCTAssertFalse(tracker.update([session("a", .executing)], now: at(0), mayAlert: true))
        XCTAssertTrue(tracker.update([session("a")], now: at(1), mayAlert: true))
        for second in 2...120 {
            XCTAssertFalse(tracker.update([session("a")], now: at(TimeInterval(second)), mayAlert: true),
                           "still the same yellow at \(second) s")
        }
    }

    func testLeavingYellowAndComingBackIsANewEpisode() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a")], now: at(0), mayAlert: true))
        XCTAssertFalse(tracker.update([session("a", .executing)], now: at(20), mayAlert: true))
        XCTAssertTrue(tracker.update([session("a")], now: at(40), mayAlert: true), "the agent asks again")
    }

    func testHidingAndShowingAgainIsANewEpisode() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a")], now: at(0), mayAlert: true))
        XCTAssertFalse(tracker.update([session("a", visible: false)], now: at(20), mayAlert: true))
        XCTAssertTrue(tracker.update([session("a")], now: at(40), mayAlert: true))
    }

    // MARK: - Several at once

    func testSeveralSessionsTurningYellowTogetherAlertOnce() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a"), session("b"), session("c", provider: "cursor")], now: at(0), mayAlert: true))
        XCTAssertFalse(tracker.update([session("a"), session("b"), session("c", provider: "cursor")], now: at(1), mayAlert: true))
    }

    func testASecondSessionInsideTheWindowSharesTheAlert() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a")], now: at(0), mayAlert: true))
        XCTAssertFalse(tracker.update([session("a"), session("b")], now: at(AttentionAlertTracker.coalesceWindow - 0.5), mayAlert: true),
                       "b turned yellow with a: one alert")
        XCTAssertFalse(tracker.update([session("a"), session("b")], now: at(30), mayAlert: true), "b's episode was covered")
    }

    func testASecondSessionAfterTheWindowAlertsOnItsOwn() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a")], now: at(0), mayAlert: true))
        XCTAssertTrue(tracker.update([session("a"), session("b")], now: at(AttentionAlertTracker.coalesceWindow + 1), mayAlert: true))
    }

    // MARK: - Recorded, not announced

    func testYellowsSeenWhileItMayNotAlertAreNeverAnnouncedLate() {
        var tracker = AttentionAlertTracker()
        // Off, before onboarding, or in the quiet start: recorded only.
        XCTAssertFalse(tracker.update([session("a")], now: at(0), mayAlert: false))
        // The switch turns on, or the gate opens: the wait that was already open stays quiet.
        XCTAssertFalse(tracker.update([session("a")], now: at(60), mayAlert: true))
        // A new one alerts.
        XCTAssertTrue(tracker.update([session("a"), session("b")], now: at(61), mayAlert: true))
    }

    func testNothingButAVisibleRealYellowAlerts() {
        var tracker = AttentionAlertTracker()
        XCTAssertFalse(tracker.update([session("a", .executing), session("b", .thinking), session("c", .stopped),
                                       session("d", .inactive), session("e", visible: false),
                                       session("kannu-test-1")], now: at(0), mayAlert: true))
        XCTAssertEqual(tracker.yellow, [])
    }

    // MARK: - Gates

    func testItMayAlertOnlyWithEveryGateOpen() {
        XCTAssertTrue(AttentionAlertTracker.mayAlert(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: false))
        XCTAssertFalse(AttentionAlertTracker.mayAlert(enabled: false, termsAccepted: true, onboardingComplete: true, quiet: false),
                       "off")
        XCTAssertFalse(AttentionAlertTracker.mayAlert(enabled: true, termsAccepted: false, onboardingComplete: true, quiet: false),
                       "before the Terms")
        XCTAssertFalse(AttentionAlertTracker.mayAlert(enabled: true, termsAccepted: true, onboardingComplete: false, quiet: false),
                       "before onboarding")
        XCTAssertFalse(AttentionAlertTracker.mayAlert(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: true),
                       "in the quiet start")
    }

    func testTheFlashOutlastsTheSweepsAndTheQuietStartCoversTheFirstScans() {
        // `AttentionAlertFlashView` runs 2 sweeps of 1 s; the flash must not be cut off mid-sweep.
        XCTAssertGreaterThan(AttentionAlertTracker.flashDuration, 2.0)
        XCTAssertGreaterThanOrEqual(AttentionAlertTracker.quietStart, 5)
    }

    // MARK: - Reduce Motion

    func testReduceMotionGivesTheStillGlow() {
        XCTAssertEqual(AttentionAlertVisual.forReduceMotion(true), .glow)
        XCTAssertEqual(AttentionAlertVisual.forReduceMotion(false), .shimmer)
    }

    // MARK: - Sounds

    func testThePickerListsNoneThenKannuAlarmThenTheMacOSSounds() {
        XCTAssertEqual(AttentionAlertSound.allCases.map(\.rawValue), [
            "none", "kannuAlarm",
            "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi",
            "Submarine", "Tink",
        ])
    }

    /// `Defaults` stores the raw value: a sound saved by the first version of #70 must still load.
    func testStoredSystemSoundsStillLoad() {
        XCTAssertEqual(AttentionAlertSound(rawValue: "Glass"), .glass)
        XCTAssertEqual(AttentionAlertSound(rawValue: "Submarine"), .submarine)
        XCTAssertEqual(AttentionAlertSound(rawValue: "Tink"), .tink)
    }

    func testNoneIsSilentAndKannuAlarmIsTheTimersFile() {
        XCTAssertEqual(AttentionAlertSound.none.playback, .silent)
        XCTAssertEqual(AttentionAlertSound.kannuAlarm.playback, .bundled(name: "timer", fileExtension: "mp3"))
        XCTAssertEqual(AttentionAlertSound.glass.playback, .system(name: "Glass"))
    }

    func testEverySystemSoundIsInSystemLibrarySounds() {
        let system = AttentionAlertSound.allCases.compactMap { sound -> String? in
            if case .system(let name) = sound.playback { return name }
            return nil
        }
        XCTAssertEqual(system.count, 14)
        for name in system {
            XCTAssertTrue(FileManager.default.fileExists(atPath: "/System/Library/Sounds/\(name).aiff"),
                          "\(name) is not in /System/Library/Sounds")
        }
    }

    /// David: "Fade at ~2.4 s". The fade ends exactly when the flash does.
    func testTheKannuAlarmIsSilentWhenTheFlashEnds() {
        XCTAssertEqual(AttentionAlertTracker.alarmFadeStart + AttentionAlertTracker.alarmFadeDuration,
                       AttentionAlertTracker.flashDuration, accuracy: 0.0001)
        XCTAssertGreaterThan(AttentionAlertTracker.alarmFadeStart, 1.5, "most of the flash at full volume")
        XCTAssertEqual(AttentionAlertTracker.alarmFadeStart, 2.0, accuracy: 0.0001)
    }

    func testTheKannuAlarmFileIsBundled() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Kannu/timer.mp3").path))
    }

    // MARK: - The decision log

    func testTheTrackerCountsTheFreshYellows() {
        var tracker = AttentionAlertTracker()
        _ = tracker.update([session("a", .executing)], now: at(0), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshCount, 0)
        _ = tracker.update([session("a"), session("b")], now: at(1), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshCount, 2)
        _ = tracker.update([session("a"), session("b")], now: at(2), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshCount, 0, "still yellow is not fresh: a rescan decides nothing")
        _ = tracker.update([session("a"), session("b"), session("c")], now: at(30), mayAlert: false)
        XCTAssertEqual(tracker.lastFreshCount, 1, "counted with a gate shut too, so the log can say which gate")
    }

    func testEachDecisionNamesEveryGateAndItsOutcome() {
        func decision(enabled: Bool = true, quiet: Bool = false, fired: Bool) -> AttentionAlertDecision {
            AttentionAlertDecision(fresh: 1, enabled: enabled, termsAccepted: true, onboardingComplete: true,
                                   quiet: quiet, fired: fired, sound: .glass)
        }
        XCTAssertEqual(decision(fired: true).logLine,
                       "decision fresh=1 mayAlert=true enabled=true terms=true onboarding=true quiet=false outcome=fired sound=Glass")
        XCTAssertEqual(decision(quiet: true, fired: false).outcome, "gated")
        XCTAssertEqual(decision(enabled: false, fired: false).outcome, "gated")
        XCTAssertFalse(decision(enabled: false, fired: false).mayAlert)
        XCTAssertEqual(decision(fired: false).outcome, "coalesced", "every gate open, inside the last alert's window")
    }

    /// The agent an alert is for: the newest session that just turned yellow, never one that was already waiting.
    func testTheAlertIsForTheNewestFreshYellow() {
        var tracker = AttentionAlertTracker()
        _ = tracker.update([session("a", provider: "claude")], now: at(0), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshProvider, "claude")
        let newer = session("b", provider: "cursor", updated: 5)
        _ = tracker.update([session("a", provider: "claude"), newer], now: at(10), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshProvider, "cursor", "claude was already waiting")
        _ = tracker.update([session("a", provider: "claude"), newer], now: at(20), mayAlert: true)
        XCTAssertNil(tracker.lastFreshProvider, "nothing fresh, no agent")
        let older = session("c", provider: "codex", updated: -5)
        let newest = session("d", provider: "warp", updated: 30)
        _ = tracker.update([session("a", provider: "claude"), newer, older, newest], now: at(30), mayAlert: true)
        XCTAssertEqual(tracker.lastFreshProvider, "warp", "two at once: the newer one")
    }

    /// A finished agent outranks a waiting one in the aggregate light; the alert is still for the waiting one.
    func testAFinishedAgentDoesNotTakeTheAlert() {
        var tracker = AttentionAlertTracker()
        XCTAssertTrue(tracker.update([session("a", .stopped, provider: "claude"), session("b", provider: "cursor")],
                                     now: at(0), mayAlert: true))
        XCTAssertEqual(tracker.lastFreshProvider, "cursor")
    }

    func testTheGatesOpenOnlyTogether() {
        XCTAssertTrue(AttentionAlertGates(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: false).open)
        XCTAssertFalse(AttentionAlertGates(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: true).open)
        XCTAssertFalse(AttentionAlertGates(enabled: false, termsAccepted: true, onboardingComplete: true, quiet: false).open)
    }

    /// The manager's update: the same episodes as `update(_:now:mayAlert:)`, with the decision logged only
    /// when a session is freshly yellow.
    func testTheGatedUpdateDecidesLikeTheRuleItWraps() {
        let open = AttentionAlertGates(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: false)
        let quiet = AttentionAlertGates(enabled: true, termsAccepted: true, onboardingComplete: true, quiet: true)
        var tracker = AttentionAlertTracker()
        XCTAssertFalse(tracker.update([session("a")], now: at(0), gates: quiet, sound: .glass), "the quiet start")
        XCTAssertEqual(tracker.lastFreshCount, 1)
        XCTAssertFalse(tracker.update([session("a")], now: at(20), gates: open, sound: .glass), "already yellow")
        XCTAssertEqual(tracker.lastFreshCount, 0)
        XCTAssertTrue(tracker.update([session("a"), session("b")], now: at(21), gates: open, sound: .glass))
        XCTAssertFalse(tracker.update([session("a"), session("b"), session("c")], now: at(22), gates: open, sound: .none),
                       "coalesced")
    }

    func testADecisionFromTheGatesCarriesEveryGate() {
        let gates = AttentionAlertGates(enabled: true, termsAccepted: false, onboardingComplete: true, quiet: false)
        XCTAssertEqual(AttentionAlertDecision(fresh: 3, gates: gates, fired: false, sound: .tink),
                       AttentionAlertDecision(fresh: 3, enabled: true, termsAccepted: false, onboardingComplete: true,
                                              quiet: false, fired: false, sound: .tink))
    }

    /// The play and flash lines, and every log call run once (the unified log takes them; nothing is asserted
    /// about it beyond the lines' text).
    func testThePlayAndFlashLinesHoldOnlyTheSoundAndCounts() {
        XCTAssertEqual(AttentionAlertLog.playLine(.glass, started: true), "play sound=Glass result=started")
        XCTAssertEqual(AttentionAlertLog.playLine(.glass, started: false), "play sound=Glass result=failed")
        XCTAssertEqual(AttentionAlertLog.playLine(.kannuAlarm, started: nil), "play sound=kannuAlarm result=missing")
        XCTAssertEqual(AttentionAlertLog.flashLine(4, visual: .shimmer, locked: true), "flash 4 visual=shimmer locked=true")
        XCTAssertEqual(AttentionAlertLog.flashLine(5, visual: .glow, locked: false), "flash 5 visual=glow locked=false")
        AttentionAlertLog.started()
        AttentionAlertLog.played(.glass, started: true)
        AttentionAlertLog.flash(1, visual: .shimmer, locked: false)
        AttentionAlertLog.decision(AttentionAlertDecision(fresh: 1, enabled: true, termsAccepted: true,
                                                          onboardingComplete: true, quiet: false, fired: true, sound: .glass))
    }

    /// The decision holds no session, so no chat name, project, path or title can reach the log through it.
    func testADecisionHoldsOnlyCountsSwitchesAndTheSound() {
        let decision = AttentionAlertDecision(fresh: 2, enabled: true, termsAccepted: true, onboardingComplete: false,
                                              quiet: false, fired: false, sound: .kannuAlarm)
        let children = Mirror(reflecting: decision).children
        XCTAssertEqual(children.count, 7)
        for child in children {
            XCTAssertTrue(child.value is Int || child.value is Bool || child.value is AttentionAlertSound,
                          "\(child.label ?? "?") is \(type(of: child.value))")
        }
        let line = decision.logLine
        for fixture in ["PROJ-123", "acme", "claude-", "/"] {
            XCTAssertFalse(line.contains(fixture), fixture)
        }
    }

    // MARK: - Where the shimmer runs

    /// A notched MacBook's closed notch with a waiting agent: the sideways pill's two 28-pt wings beside the
    /// housing (the closed notch's width, 185 + 4), padded by the body's 14 pt on each side.
    private let pill = ClosedAgentPillLayout(closedHeight: 32, housingWidth: 189, showsShield: false)
    private let bodyPadding = 14.0
    private var notchedBody: Double { Double(pill.width) + 2 * bodyPadding }

    /// The span a band covers across the body's height, its lean included.
    private func reach(_ band: AttentionAlertBand, height: Double, at progress: Double) -> ClosedRange<Double> {
        let half = band.width / (2 * cos(AttentionAlertSweep.lean * .pi / 180)) + AttentionAlertSweep.slant(height: height)
        let centre = band.centreX(at: progress)
        return (centre - half)...(centre + half)
    }

    func testOnANotchedMacTwoMirroredBandsComeOutOfTheHousingsEdges() throws {
        let width = notchedBody, height = 32.0, cutout = 189.0
        XCTAssertEqual(width, 273, "housing 189, wings 2 × 28, padding 2 × 14")
        let bands = AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: cutout)
        XCTAssertEqual(bands.count, 2)
        let left = try XCTUnwrap(bands.first), right = try XCTUnwrap(bands.last)
        let housingLeft = (width - cutout) / 2, housingRight = (width + cutout) / 2
        // Each starts centred on the housing's edge, so the light comes out of the camera...
        XCTAssertEqual(left.fromX, housingLeft, accuracy: 0.001)
        XCTAssertEqual(right.fromX, housingRight, accuracy: 0.001)
        // ...runs outward, and ends wholly beyond the body, so nothing is left on screen.
        XCTAssertLessThan(left.toX, left.fromX)
        XCTAssertGreaterThan(right.toX, right.fromX)
        XCTAssertEqual(reach(left, height: height, at: 1).upperBound, 0, accuracy: 0.001)
        XCTAssertEqual(reach(right, height: height, at: 1).lowerBound, width, accuracy: 0.001)
        // Mirror images of each other.
        XCTAssertEqual(left.fromX, width - right.fromX, accuracy: 0.001)
        XCTAssertEqual(left.toX, width - right.toX, accuracy: 0.001)
        XCTAssertEqual(left.width, right.width)
        XCTAssertTrue(left.mirrored)
        XCTAssertFalse(right.mirrored)
    }

    func testEachBandCrossesAllOfItsVisibleEdgeTheDotAndTheIcon() throws {
        let width = notchedBody, height = 32.0, cutout = 189.0
        let bands = AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: cutout)
        let left = try XCTUnwrap(bands.first), right = try XCTUnwrap(bands.last)
        let edge = (width - cutout) / 2
        XCTAssertEqual(edge, 42, "a 28-pt wing and 14 pt of padding")
        // The band's centre passes every point of its edge.
        XCTAssertLessThanOrEqual(left.toX, 0)
        XCTAssertGreaterThanOrEqual(left.fromX, edge)
        XCTAssertLessThanOrEqual(right.fromX, width - edge)
        XCTAssertGreaterThanOrEqual(right.toX, width)
        // The dot is on the left edge and the icon on the right one.
        let dot = pill.leftContentRect.offsetBy(dx: bodyPadding, dy: 0)
        let icon = pill.iconRect.offsetBy(dx: bodyPadding, dy: 0)
        XCTAssertTrue(dot.minX >= 0 && Double(dot.maxX) <= edge, "\(dot)")
        XCTAssertTrue(Double(icon.minX) >= width - edge && Double(icon.maxX) <= width, "\(icon)")
        // Narrower than the edge, so it reads as a band passing, not the edge lighting at once.
        XCTAssertLessThan(left.width, edge)
    }

    /// SwiftUI's `.easeInOut`, cubic-bezier(0.42, 0, 0.58, 1): the progress at a point of the sweep's time.
    private func easeInOut(_ time: Double) -> Double {
        func bezier(_ s: Double, _ p1: Double, _ p2: Double) -> Double {
            3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s
        }
        var low = 0.0, high = 1.0
        for _ in 0..<50 {
            let mid = (low + high) / 2
            if bezier(mid, 0.42, 0.58) < time { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0, 1)
    }

    /// Why the change, measured through a sweep at its real easing. One band across the whole body lit the dot's
    /// side for about a fifth of the sweep and spent its fast middle behind the housing; the two bands light it
    /// for about half, both sides at once, with more light on the sides on average.
    func testTheBandsLightTheSidesLongerThanTheOldBand() {
        let width = notchedBody, height = 32.0, cutout = 189.0
        let edge = (width - cutout) / 2
        let dot = Double(pill.leftContentRect.midX) + bodyPadding
        func measure(_ bands: [AttentionAlertBand]) -> (dotLit: Double, meanLight: Double) {
            let samples = 1000
            var dotLit = 0, light = 0.0
            for step in 0...samples {
                let progress = easeInOut(Double(step) / Double(samples))
                for band in bands {
                    let half = band.width / (2 * cos(AttentionAlertSweep.lean * .pi / 180))
                    let low = band.centreX(at: progress) - half, high = band.centreX(at: progress) + half
                    if low <= dot && dot <= high { dotLit += 1 }
                    light += max(0, min(high, edge) - max(low, 0)) + max(0, min(high, width) - max(low, width - edge))
                }
            }
            return (Double(dotLit) / Double(samples + 1), light / Double(samples + 1))
        }
        let before = measure(AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: nil))
        let after = measure(AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: cutout))
        XCTAssertEqual(before.dotLit, 0.20, accuracy: 0.03)
        XCTAssertGreaterThan(after.dotLit, 2 * before.dotLit, "before \(before.dotLit), after \(after.dotLit)")
        XCTAssertGreaterThan(after.meanLight, 1.5 * before.meanLight, "before \(before.meanLight), after \(after.meanLight)")
    }

    /// The lock-screen pill (`LockScreenLiveActivityOverlay`): the housing in the middle, a `height − 12` wing
    /// for the dot or lock icon and one for the app icon, and 14 pt of padding on each side.
    func testOnTheLockScreenPillTheBandsCrossTheDotAndTheIcon() throws {
        let height = 32.0, housing = 189.0, wing = height - 12, padding = 14.0
        let width = housing + 2 * wing + 2 * padding
        let bands = AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: housing)
        XCTAssertEqual(bands.count, 2)
        let left = try XCTUnwrap(bands.first), right = try XCTUnwrap(bands.last)
        XCTAssertLessThanOrEqual(left.toX, padding)
        XCTAssertGreaterThanOrEqual(left.fromX, padding + wing)
        XCTAssertLessThanOrEqual(right.fromX, width - padding - wing)
        XCTAssertGreaterThanOrEqual(right.toX, width - padding)
    }

    /// No notch, or the Dynamic Island: the body is all pixels, and one band crosses it on the path it always
    /// took (its leading edge from `-band` to the body's width).
    func testWithoutAHousingOneBandCrossesAsBefore() {
        let width = 249.0, height = 32.0
        let band = max(height * 2.5, width * 0.3)
        XCTAssertEqual(AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: nil),
                       [AttentionAlertBand(fromX: -band / 2, toX: width + band / 2, width: band, mirrored: false)])
        XCTAssertEqual(AttentionAlertSweep.bands(width: width, height: height, cutoutWidth: 0).count, 1,
                       "a zero housing is no housing")
    }

    func testNothingIsDrawnWhereNothingCanBeSeen() {
        XCTAssertEqual(AttentionAlertSweep.bands(width: 189, height: 32, cutoutWidth: 189), [], "all housing")
        XCTAssertEqual(AttentionAlertSweep.bands(width: 189, height: 32, cutoutWidth: 400), [])
        XCTAssertEqual(AttentionAlertSweep.bands(width: 0, height: 32, cutoutWidth: nil), [])
        XCTAssertEqual(AttentionAlertSweep.bands(width: 273, height: 0, cutoutWidth: 189), [])
    }

    // MARK: - The lock-screen pill

    /// With the lock-screen live activity on, each flash arms the pill's agent reveal; off, the pill shows for
    /// the flash with the agent already in it (`flashForAttentionAlert`) and nothing is armed.
    func testTheLockPillShowsTheFlashsAgentWhileLocked() {
        XCTAssertTrue(AttentionAlertLockPill.showsFlashAgent(agentFeatureOn: true, locked: true))
        XCTAssertFalse(AttentionAlertLockPill.showsFlashAgent(agentFeatureOn: true, locked: false))
        XCTAssertFalse(AttentionAlertLockPill.showsFlashAgent(agentFeatureOn: false, locked: true))
    }

    func testTheLockPillArmsItsRevealOnAFlash() {
        XCTAssertTrue(AttentionAlertLockPill.armsReveal(agentFeatureOn: true, locked: true, liveActivityOn: true))
        XCTAssertFalse(AttentionAlertLockPill.armsReveal(agentFeatureOn: false, locked: true, liveActivityOn: true))
        XCTAssertFalse(AttentionAlertLockPill.armsReveal(agentFeatureOn: true, locked: false, liveActivityOn: true))
        XCTAssertFalse(AttentionAlertLockPill.armsReveal(agentFeatureOn: true, locked: true, liveActivityOn: false))
        XCTAssertEqual(AttentionAlertLockPill.revealDeadline(now: t0, hold: 7), at(7), "the notch's 7 s reveal")
        XCTAssertEqual(AttentionAlertLockPill.revealDeadline(now: t0, hold: 1), at(AttentionAlertTracker.flashDuration),
                       "never ends before the flash")
    }
}
