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

/// REGRESSIONS entry 11, 2026-12-18 addendum, "Cursor's running state": the rescan reads Cursor's
/// running state from `CursorRunningApplications`, kept from NSWorkspace's notifications, instead
/// of scanning `NSWorkspace.shared.runningApplications` and reading every app's bundle id on the
/// main actor. A 30 s sample at a full rescan every 0.5 s put about 1 s of main-thread time in that
/// scan. The monitor is not in the logic target, so its wiring is read from source (the
/// `ClaudeUsageReadRulesTests` idiom); the set itself is `CursorRunningApplicationsTests`.
final class CursorRunningRulesTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let monitorPath = "Kannu/managers/AgentStatus/CursorAgentStatusMonitor.swift"

    private static func source(_ path: String) throws -> String {
        let text = try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
        // Comments may name the scan; only code counts.
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    private static func body(of function: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: function), "\(function) not found")
        let open = try XCTUnwrap(text.range(of: "{", range: start.upperBound..<text.endIndex))
        var depth = 0
        var index = open.lowerBound
        repeat {
            if text[index] == "{" { depth += 1 } else if text[index] == "}" { depth -= 1 }
            index = text.index(after: index)
        } while index < text.endIndex && depth > 0
        return String(text[start.lowerBound..<index])
    }

    func testTheRescanReadsTheKeptState() throws {
        let rescan = try Self.body(of: "private func rescan(", in: Self.source(Self.monitorPath))
        XCTAssertFalse(rescan.contains("runningApplications"), "the rescan scans every running app on the main actor")
        XCTAssertTrue(rescan.contains("} else if cursorApplications.isRunning {"),
                      "Cursor's transcript branch must read the kept state, not ask NSWorkspace")
    }

    /// The seed is the one Cursor scan, once per `start()`. Warp's check still scans on every full
    /// rescan (`isWarpRunning`, from `buildExtraPassiveSessions`): a known item, named here so the
    /// list cannot grow. Moving it shrinks this list; nothing may be added to it.
    func testOnlyTheSeedScansRunningAppsForCursor() throws {
        var monitor = try Self.source(Self.monitorPath)
        for allowed in ["private func observeCursorApplications(", "private func isWarpRunning("] {
            let body = try Self.body(of: allowed, in: monitor)
            monitor = monitor.replacingOccurrences(of: body, with: "")
        }
        XCTAssertFalse(monitor.contains("runningApplications"),
                       "a running-app scan outside the seed; the rescan reaches it on the main actor")
        XCTAssertFalse(monitor.contains("func isCursorRunning("), "the per-rescan scan is back")
    }

    func testTheStateFollowsBothNotificationsFromStartToStop() throws {
        let monitor = try Self.source(Self.monitorPath)
        let observe = try Self.body(of: "private func observeCursorApplications(", in: monitor)
        let launch = try XCTUnwrap(observe.range(of: "NSWorkspace.didLaunchApplicationNotification"))
        let terminate = try XCTUnwrap(observe.range(of: "NSWorkspace.didTerminateApplicationNotification"))
        let seed = try XCTUnwrap(observe.range(of: "NSWorkspace.shared.runningApplications"), "seeded once")
        XCTAssertLessThan(launch.lowerBound, seed.lowerBound, "observe before seeding, or a launch in between is lost")
        XCTAssertLessThan(terminate.lowerBound, seed.lowerBound, "observe before seeding, or a quit in between is lost")
        XCTAssertTrue(observe.contains("cursorApplicationObservers = ["), "the tokens are kept for stop()")

        let start = try Self.body(of: "func start(", in: monitor)
        XCTAssertTrue(start.contains("observeCursorApplications()"))

        let stop = try Self.body(of: "func stop(", in: monitor)
        XCTAssertTrue(stop.contains("NSWorkspace.shared.notificationCenter.removeObserver(observer)"),
                      "stop() leaves the observers behind; a second start() would add another pair")
        XCTAssertTrue(stop.contains("cursorApplicationObservers.removeAll()"))
        XCTAssertTrue(stop.contains("cursorApplications = CursorRunningApplications()"),
                      "a stopped monitor forgets what it saw; start() seeds again")
    }
}
