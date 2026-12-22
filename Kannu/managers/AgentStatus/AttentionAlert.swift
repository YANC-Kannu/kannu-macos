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

import Foundation
import os

/// The attention alert's rules, with no AppKit in them so the logic target can pin them.
/// `AttentionAlertManager` applies them; `AttentionAlertOverlay` draws what they decide.

/// What an alert draws. Reduce Motion swaps the moving sweep for a still glow.
enum AttentionAlertVisual: Equatable {
    case shimmer
    case glow

    static func forReduceMotion(_ reduceMotion: Bool) -> AttentionAlertVisual {
        reduceMotion ? .glow : .shimmer
    }
}

/// What an alert sound is, to play it.
enum AttentionAlertPlayback: Equatable {
    /// None: the shimmer alone.
    case silent
    /// A file in the app bundle, played once.
    case bundled(name: String, fileExtension: String)
    /// A macOS system sound, by the name `NSSound(named:)` takes.
    case system(name: String)
}

/// The alert's sound: None, Kannu's own alarm, then the macOS system sounds in `/System/Library/Sounds`.
/// The fourteen system sounds ship from macOS 14 to 27; their raw values are what `Defaults` stores, so they
/// never change (a saved "Glass" still loads). They are proper names, shown as macOS shows them.
enum AttentionAlertSound: String, CaseIterable, Identifiable {
    case none
    case kannuAlarm
    case basso = "Basso"
    case blow = "Blow"
    case bottle = "Bottle"
    case frog = "Frog"
    case funk = "Funk"
    case glass = "Glass"
    case hero = "Hero"
    case morse = "Morse"
    case ping = "Ping"
    case pop = "Pop"
    case purr = "Purr"
    case sosumi = "Sosumi"
    case submarine = "Submarine"
    case tink = "Tink"

    var id: String { rawValue }

    /// None and Kannu alarm are catalog text. A system sound shows its own name, untranslated, as macOS does.
    var localizedName: String {
        switch self {
        case .none: return String(localized: "None")
        case .kannuAlarm: return String(localized: "Kannu alarm")
        default: return rawValue
        }
    }

    /// Kannu alarm is the timer's own `timer.mp3`, never looped here (only the timer's alarm loops) and cut
    /// to the flash: it fades out and stops at `AttentionAlertTracker.flashDuration`.
    var playback: AttentionAlertPlayback {
        switch self {
        case .none: return .silent
        case .kannuAlarm: return .bundled(name: "timer", fileExtension: "mp3")
        default: return .system(name: rawValue)
        }
    }
}

/// One alert per session per yellow episode.
///
/// An episode starts when a visible, non-simulated session is first seen `awaitingInput`, and ends
/// when it leaves yellow or stops being visible; coming back is a new episode. Every update records
/// the yellow set, whether or not it may alert, so yellows that were already showing when the alert
/// is switched on, or when Kannu starts, are never announced late. Sessions that turn yellow within
/// `coalesceWindow` of an alert share it: several agents asking at once are one alert.
struct AttentionAlertTracker: Equatable {
    /// Yellows this close behind an alert are covered by it.
    static let coalesceWindow: TimeInterval = 3
    /// After start, yellows are recorded, not announced: a relaunch never alerts for a wait that
    /// was already open, and the monitor's first scans land inside this.
    static let quietStart: TimeInterval = 10
    /// How long a flash stays on the notch. The shimmer's sweeps finish inside it.
    static let flashDuration: TimeInterval = 2.4
    /// Kannu alarm is a 12 s file: it fades over this long and stops as the flash ends.
    static let alarmFadeDuration: TimeInterval = 0.4
    /// When the Kannu alarm starts to fade, so it is silent exactly at `flashDuration`.
    static var alarmFadeStart: TimeInterval { flashDuration - alarmFadeDuration }

    private(set) var yellow: Set<String> = []
    private(set) var lastAlertAt: Date?
    /// How many sessions the last update found freshly yellow: zero for most rescans, which decide nothing.
    private(set) var lastFreshCount = 0
    /// The provider of the newest session the last update found freshly yellow: the agent an alert is for.
    /// The lock-screen pill shows it, because the aggregate light can rank another agent's red above it.
    private(set) var lastFreshProvider: String?

    /// Whether the alert may sound at all. The source only starts inside `continueLaunch()`, after
    /// the Terms, and the terms are checked here too so the rule does not lean on call order.
    static func mayAlert(enabled: Bool, termsAccepted: Bool, onboardingComplete: Bool, quiet: Bool) -> Bool {
        enabled && termsAccepted && onboardingComplete && !quiet
    }

    /// Records the sessions now yellow; true when this update should alert.
    mutating func update(_ sessions: [AgentSessionStatus], now: Date, mayAlert: Bool) -> Bool {
        let waiting = sessions
            .filter { $0.isVisible && $0.displayState == .awaitingInput && !AgentTrafficLightMapper.isSimulationSession($0) }
        let current = Set(waiting.map(\.id))
        let fresh = current.subtracting(yellow)
        yellow = current
        lastFreshCount = fresh.count
        lastFreshProvider = waiting.filter { fresh.contains($0.id) }
            .max { ($0.updatedAt, $0.id) < ($1.updatedAt, $1.id) }?.provider
        guard mayAlert, !fresh.isEmpty else { return false }
        if let lastAlertAt, now.timeIntervalSince(lastAlertAt) < Self.coalesceWindow { return false }
        lastAlertAt = now
        return true
    }
}

/// Every gate's value at one update, as `AttentionAlertManager.handle` reads them.
struct AttentionAlertGates: Equatable {
    let enabled: Bool
    let termsAccepted: Bool
    let onboardingComplete: Bool
    let quiet: Bool

    var open: Bool {
        AttentionAlertTracker.mayAlert(enabled: enabled, termsAccepted: termsAccepted,
                                       onboardingComplete: onboardingComplete, quiet: quiet)
    }
}

extension AttentionAlertTracker {
    /// One update with the gates as read: records the yellows, logs the decision when a session is freshly
    /// yellow (a rescan that decides nothing logs nothing), and says whether to alert.
    mutating func update(_ sessions: [AgentSessionStatus], now: Date, gates: AttentionAlertGates,
                         sound: AttentionAlertSound) -> Bool {
        let fired = update(sessions, now: now, mayAlert: gates.open)
        if lastFreshCount > 0 {
            AttentionAlertLog.decision(AttentionAlertDecision(fresh: lastFreshCount, gates: gates, fired: fired, sound: sound))
        }
        return fired
    }
}

/// One alert decision, for the `AttentionAlert` log: an update that found a fresh yellow, what every gate
/// said, and what came of it. Counts, switches and the sound's stored name only. It holds no session, so
/// no chat name, project, path or title can reach the log through it.
struct AttentionAlertDecision: Equatable {
    let fresh: Int
    let enabled: Bool
    let termsAccepted: Bool
    let onboardingComplete: Bool
    let quiet: Bool
    let fired: Bool
    let sound: AttentionAlertSound

    var mayAlert: Bool {
        AttentionAlertTracker.mayAlert(enabled: enabled, termsAccepted: termsAccepted,
                                       onboardingComplete: onboardingComplete, quiet: quiet)
    }

    /// Fired; gated (a gate was shut); or coalesced (inside the window of the alert before it).
    var outcome: String {
        if fired { return "fired" }
        return mayAlert ? "coalesced" : "gated"
    }

    var logLine: String {
        "decision fresh=\(fresh) mayAlert=\(mayAlert) enabled=\(enabled) terms=\(termsAccepted) "
            + "onboarding=\(onboardingComplete) quiet=\(quiet) outcome=\(outcome) sound=\(sound.rawValue)"
    }
}

extension AttentionAlertDecision {
    init(fresh: Int, gates: AttentionAlertGates, fired: Bool, sound: AttentionAlertSound) {
        self.init(fresh: fresh, enabled: gates.enabled, termsAccepted: gates.termsAccepted,
                  onboardingComplete: gates.onboardingComplete, quiet: gates.quiet, fired: fired, sound: sound)
    }
}

/// The `AttentionAlert` log: when the alert starts, each decision, each sound it plays and each flash. Counts,
/// switches and the sound's stored name only, never a chat name, project, path or title. Read with
/// `/usr/bin/log show --predicate 'category == "AttentionAlert"' --last 15m`.
enum AttentionAlertLog {
    private static let logger = os.Logger(subsystem: "com.kannu.app", category: "AttentionAlert")

    static func started() {
        logger.log("start quietSeconds=\(Int(AttentionAlertTracker.quietStart), privacy: .public)")
    }

    static func decision(_ decision: AttentionAlertDecision) {
        logger.log("\(decision.logLine, privacy: .public)")
    }

    /// `started` is what the player's `play()` answered, or nil when the sound could not be loaded.
    static func played(_ sound: AttentionAlertSound, started: Bool?) {
        logger.log("\(playLine(sound, started: started), privacy: .public)")
    }

    static func flash(_ count: Int, visual: AttentionAlertVisual, locked: Bool) {
        logger.log("\(flashLine(count, visual: visual, locked: locked), privacy: .public)")
    }

    static func playLine(_ sound: AttentionAlertSound, started: Bool?) -> String {
        let result = started.map { $0 ? "started" : "failed" } ?? "missing"
        return "play sound=\(sound.rawValue) result=\(result)"
    }

    static func flashLine(_ count: Int, visual: AttentionAlertVisual, locked: Bool) -> String {
        "flash \(count) visual=\(visual == .shimmer ? "shimmer" : "glow") locked=\(locked)"
    }
}

/// One band of the shimmer: where its centre is when a sweep starts and when it ends, in points from the
/// body's leading edge, and how wide it is. A mirrored band leans the other way.
struct AttentionAlertBand: Equatable {
    let fromX: Double
    let toX: Double
    let width: Double
    let mirrored: Bool

    func centreX(at progress: Double) -> Double { fromX + (toX - fromX) * progress }
}

/// Where the shimmer runs across a notch's body (`AttentionAlertFlashView`).
///
/// On a notched MacBook's built-in display the middle of the closed notch is the camera housing, which has
/// no pixels. One band crossing the whole body passed behind it, and lit each side for about a fifth of a
/// sweep. There two mirrored bands start on the housing's edges, so the light comes out of the camera, and
/// run outward across each side until they are past the notch's ends: each side is lit for about half of
/// every sweep, both at once, and a sweep ends with nothing left on screen. Without a notch, and in
/// Dynamic Island mode, the body is all pixels, and one band crosses it from side to side, as before.
enum AttentionAlertSweep {
    /// The band's lean, in degrees.
    static let lean: Double = 18

    /// `cutoutWidth` is the housing's width, centred in the body, or nil where there is none.
    static func bands(width: Double, height: Double, cutoutWidth: Double?) -> [AttentionAlertBand] {
        guard width > 0, height > 0 else { return [] }
        guard let cutoutWidth, cutoutWidth > 0 else {
            let band = max(height * 2.5, width * 0.3)
            return [AttentionAlertBand(fromX: -band / 2, toX: width + band / 2, width: band, mirrored: false)]
        }
        let edge = (width - min(cutoutWidth, width)) / 2
        guard edge > 0 else { return [] }
        let band = edgeBandWidth(edge: edge, height: height)
        // Centred on the housing's edge at the start; wholly past the notch's end, the lean included, at the end.
        let past = band / (2 * cos(lean * .pi / 180)) + slant(height: height)
        let left = AttentionAlertBand(fromX: edge, toX: -past, width: band, mirrored: true)
        let right = AttentionAlertBand(fromX: width - edge, toX: width + past, width: band, mirrored: false)
        return [left, right]
    }

    /// As wide as the notch is tall, and narrower than the side it crosses, so it reads as a band passing,
    /// not the side lighting at once.
    static func edgeBandWidth(edge: Double, height: Double) -> Double {
        max(12, min(edge * 0.8, height))
    }

    /// How far the leaning band reaches sideways beyond its width, across the body's height.
    static func slant(height: Double) -> Double {
        height * tan(lean * .pi / 180) / 2
    }
}

/// The lock-screen pill on an attention flash (`LockScreenLiveActivityOverlay`).
///
/// With the lock-screen live activity on, the pill is already on screen with its lock icon: each flash arms
/// the same agent reveal a switch of the light arms, so the band crosses the agent's dot and app icon, never a
/// bare lock. With it off, `flashForAttentionAlert` shows the pill for the flash alone with the agent already
/// in it, and nothing is armed.
enum AttentionAlertLockPill {
    static func armsReveal(agentFeatureOn: Bool, locked: Bool, liveActivityOn: Bool) -> Bool {
        agentFeatureOn && locked && liveActivityOn
    }

    /// Whichever way the pill shows for a flash, it shows the agent the flash is for, yellow, and not the
    /// aggregate light, which ranks a finished agent's red above a waiting one.
    static func showsFlashAgent(agentFeatureOn: Bool, locked: Bool) -> Bool {
        agentFeatureOn && locked
    }

    /// The reveal holds for `hold` (the notch's 7 s), and never ends before the flash does.
    static func revealDeadline(now: Date, hold: TimeInterval) -> Date {
        now.addingTimeInterval(max(hold, AttentionAlertTracker.flashDuration))
    }
}
