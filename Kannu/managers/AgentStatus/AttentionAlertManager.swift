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

import AppKit
import AVFoundation
import Defaults
import os
import SwiftUI

extension AttentionAlertSound: Defaults.Serializable {}

/// One flash of the attention alert: what the notch and the lock-screen pill draw while it lasts.
struct AttentionAlertFlash: Equatable, Identifiable {
    let id: Int
    let visual: AttentionAlertVisual
}

/// The attention alert: a system sound and one shimmer across the notch when an agent turns yellow.
///
/// `AgentStatusNotificationBridge` feeds it the session list from the subscription it already holds,
/// so it starts and stops with the bridge, inside `continueLaunch()` and never before the Terms. The
/// rules live in `AttentionAlertTracker`. `flash` publishes twice per alert, on and off, and the only
/// observer is `AttentionAlertOverlay`, a leaf.
@MainActor
final class AttentionAlertManager: ObservableObject {
    static let shared = AttentionAlertManager()

    /// One line per decision and per play: counts, gates and the sound's name, never a session's name or
    /// path (`AttentionAlertDecision`). Read with
    /// `/usr/bin/log show --predicate 'category == "AttentionAlert"'`.
    private static let logger = os.Logger(subsystem: "com.kannu.app", category: "AttentionAlert")

    @Published private(set) var flash: AttentionAlertFlash?

    private var tracker = AttentionAlertTracker()
    /// Silent until `start()`, then for `AttentionAlertTracker.quietStart` after it.
    private var quietUntil: Date = .distantFuture
    private var flashCount = 0
    private var clearTask: Task<Void, Never>?

    private init() {}

    func start(now: Date = Date()) {
        tracker = AttentionAlertTracker()
        quietUntil = now.addingTimeInterval(AttentionAlertTracker.quietStart)
        Self.logger.log("start quietSeconds=\(Int(AttentionAlertTracker.quietStart), privacy: .public)")
    }

    func stop() {
        clearTask?.cancel()
        clearTask = nil
        stopAlarm()
        flash = nil
        tracker = AttentionAlertTracker()
        quietUntil = .distantFuture
        Self.logger.log("stop")
    }

    /// Every publish of the monitor's session list. Cheap: one set of ids per call.
    func handle(_ sessions: [AgentSessionStatus], now: Date = Date()) {
        let enabled = Defaults[.attentionAlertEnabled]
        let termsAccepted = TermsOfUse.isAccepted(acceptedVersion: Defaults[.termsAcceptedVersion])
        let onboardingComplete = LaunchPermissionManager.isOnboardingComplete
        let quiet = now < quietUntil
        let mayAlert = AttentionAlertTracker.mayAlert(enabled: enabled, termsAccepted: termsAccepted,
                                                      onboardingComplete: onboardingComplete, quiet: quiet)
        let fired = tracker.update(sessions, now: now, mayAlert: mayAlert)
        // A decision is an update with a fresh yellow; the rescans in between decide nothing and log nothing.
        if tracker.lastFreshCount > 0 {
            let decision = AttentionAlertDecision(fresh: tracker.lastFreshCount, enabled: enabled,
                                                  termsAccepted: termsAccepted, onboardingComplete: onboardingComplete,
                                                  quiet: quiet, fired: fired, sound: Defaults[.attentionAlertSound])
            Self.logger.log("\(decision.logLine, privacy: .public)")
        }
        guard fired else { return }
        alert()
    }

    /// The setting's preview button, and the alert itself. None plays nothing.
    func playSound(_ sound: AttentionAlertSound) {
        switch sound.playback {
        case .silent:
            return
        case .bundled(let name, let fileExtension):
            playAlarm(name: name, fileExtension: fileExtension)
        case .system(let name):
            guard let player = NSSound(named: NSSound.Name(name)) else {
                Self.logger.log("play sound=\(sound.rawValue, privacy: .public) result=missing")
                return
            }
            // `NSSound(named:)` hands back one shared instance per name: restart it if it is still playing.
            player.stop()
            let started = player.play()
            Self.logger.log("play sound=\(sound.rawValue, privacy: .public) result=\(started ? "started" : "failed", privacy: .public)")
        }
    }

    private var alarmPlayer: AVAudioPlayer?
    private var alarmFadeTask: Task<Void, Never>?

    /// Kannu alarm: the timer's 12 s file, cut to the flash. It plays once at full volume, fades over
    /// `alarmFadeDuration` from `alarmFadeStart`, and stops at `flashDuration`, in one task that the next
    /// play (an alert, Play sound) cancels and restarts. `NSSound` has no fade; `TimerManager` uses
    /// `AVAudioPlayer` for the same file.
    private func playAlarm(name: String, fileExtension: String) {
        stopAlarm()
        guard let url = Bundle.main.url(forResource: name, withExtension: fileExtension),
              let player = try? AVAudioPlayer(contentsOf: url) else {
            Self.logger.log("play sound=kannuAlarm result=missing")
            return
        }
        player.numberOfLoops = 0
        player.volume = 1
        let started = player.play()
        Self.logger.log("play sound=kannuAlarm result=\(started ? "started" : "failed", privacy: .public)")
        alarmPlayer = player
        alarmFadeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(AttentionAlertTracker.alarmFadeStart))
            guard !Task.isCancelled else { return }
            player.setVolume(0, fadeDuration: AttentionAlertTracker.alarmFadeDuration)
            try? await Task.sleep(for: .seconds(AttentionAlertTracker.alarmFadeDuration))
            guard !Task.isCancelled else { return }
            player.stop()
            self?.alarmPlayer = nil
            self?.alarmFadeTask = nil
        }
    }

    private func stopAlarm() {
        alarmFadeTask?.cancel()
        alarmFadeTask = nil
        alarmPlayer?.stop()
        alarmPlayer = nil
    }

    private func alert() {
        playSound(Defaults[.attentionAlertSound])
        // Locked, the notch windows are hidden. With the lock-screen live activity on its pill is already
        // there and the overlay shimmers it; with it off, the pill shows for this one flash.
        if LockScreenManager.shared.isLocked {
            LockScreenLiveActivityWindowManager.shared.flashForAttentionAlert(duration: AttentionAlertTracker.flashDuration)
        }
        flashCount += 1
        let visual = AttentionAlertVisual.forReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        Self.logger.log("flash \(self.flashCount, privacy: .public) visual=\(visual == .shimmer ? "shimmer" : "glow", privacy: .public) locked=\(LockScreenManager.shared.isLocked, privacy: .public)")
        withAnimation(.easeOut(duration: 0.2)) {
            flash = AttentionAlertFlash(id: flashCount, visual: visual)
        }
        // One sleep per alert, not a timer: the flash ends by itself.
        clearTask?.cancel()
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(AttentionAlertTracker.flashDuration))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) {
                self?.flash = nil
            }
        }
    }
}
