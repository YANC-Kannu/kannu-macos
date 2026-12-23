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

/// Whether Cursor is running, as the agent monitor's rescan reads it: kept from NSWorkspace's
/// launch and terminate notifications and seeded once when the monitor starts. The rescan used to
/// scan every running app and read each one's bundle identifier on the main actor, which cost about
/// 1 s of main-thread time per 30 s at a full rescan every 0.5 s (docs/REGRESSIONS.md entry 11,
/// 2026-12-18 addendum, "Cursor's running state").
///
/// Only **regular** apps count. NSWorkspace lists Cursor's Electron helpers (`.accessory`) among the
/// running apps, but posts neither a launch nor a terminate notification for an accessory app
/// (measured on macOS 27.2, whether `open` or its parent started it). Seeded with the helpers, the
/// set would keep their ids after Cursor quit, and Cursor would read as running forever. A helper
/// runs only under a Cursor app, so leaving them out changes no answer.
///
/// A set of process ids, not one flag: the bundle-id rule matches more than one app (any ToDesktop
/// build), and one of them quitting must not hide another that still runs.
struct CursorRunningApplications: Equatable {
    /// The bundle-id rule: ToDesktop's builds of Cursor, or Cursor's own identifier.
    static func isCursor(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return bundleIdentifier.hasPrefix("com.todesktop.") || bundleIdentifier == "com.cursor.Cursor"
    }

    /// What the set tracks: the bundle-id rule, for an app NSWorkspace reports both ends of.
    static func counts(bundleIdentifier: String?, isRegular: Bool) -> Bool {
        isRegular && isCursor(bundleIdentifier: bundleIdentifier)
    }

    private(set) var processIDs: Set<Int32> = []

    var isRunning: Bool { !processIDs.isEmpty }

    init() {}

    /// The seed: every app NSWorkspace lists as running when the monitor starts.
    init(running apps: [(processID: Int32, bundleIdentifier: String?, isRegular: Bool)]) {
        for app in apps where Self.counts(bundleIdentifier: app.bundleIdentifier, isRegular: app.isRegular) {
            processIDs.insert(app.processID)
        }
    }

    /// A launch the seed already saw (the monitor observes before it seeds) is no change.
    mutating func launched(processID: Int32, bundleIdentifier: String?, isRegular: Bool) {
        guard Self.counts(bundleIdentifier: bundleIdentifier, isRegular: isRegular) else { return }
        processIDs.insert(processID)
    }

    /// Drops the process whatever it reports now: a process id enters only through the rule.
    mutating func terminated(processID: Int32) {
        processIDs.remove(processID)
    }
}
