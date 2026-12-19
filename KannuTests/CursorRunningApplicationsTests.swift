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

/// The rule the monitor's rescan used to apply to every running app on the main actor, and the
/// set that now answers it from NSWorkspace's launch and terminate notifications (REGRESSIONS
/// entry 11, 2026-12-18 addendum, "Cursor's running state").
final class CursorRunningApplicationsTests: XCTestCase {
    private static let cursorBuild = "com.todesktop.example123"

    func testTheBundleIdentifierRule() {
        XCTAssertTrue(CursorRunningApplications.isCursor(bundleIdentifier: Self.cursorBuild))
        XCTAssertTrue(CursorRunningApplications.isCursor(bundleIdentifier: "com.cursor.Cursor"))
        // The prefix matches any ToDesktop build, the helpers' ids included.
        XCTAssertTrue(CursorRunningApplications.isCursor(bundleIdentifier: Self.cursorBuild + ".helper"))

        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: nil))
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: ""))
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.todesktop"), "the prefix ends in a dot")
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.todesktopper.example"))
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.example.com.todesktop.app"), "a prefix, not a substring")
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.cursor.Cursor.helper"), "Cursor's own id is exact")
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.cursor.cursor"), "case-sensitive, as before")
        XCTAssertFalse(CursorRunningApplications.isCursor(bundleIdentifier: "com.example.Editor"))
    }

    /// NSWorkspace posts no launch or terminate notification for an accessory app, so a helper in
    /// the seed would never leave the set and Cursor would read as running after it quit.
    func testOnlyRegularAppsCount() {
        XCTAssertTrue(CursorRunningApplications.counts(bundleIdentifier: Self.cursorBuild, isRegular: true))
        XCTAssertFalse(CursorRunningApplications.counts(bundleIdentifier: Self.cursorBuild + ".helper", isRegular: false))
        XCTAssertFalse(CursorRunningApplications.counts(bundleIdentifier: "com.example.Editor", isRegular: true))
    }

    func testTheSeedKeepsRegularCursorAppsOnly() {
        let seeded = CursorRunningApplications(running: [
            (processID: 101, bundleIdentifier: Self.cursorBuild, isRegular: true),
            (processID: 102, bundleIdentifier: Self.cursorBuild + ".helper", isRegular: false),
            (processID: 103, bundleIdentifier: "com.example.Editor", isRegular: true),
            (processID: 104, bundleIdentifier: nil, isRegular: true),
        ])
        XCTAssertEqual(seeded.processIDs, [101])
        XCTAssertTrue(seeded.isRunning)

        XCTAssertFalse(CursorRunningApplications(running: []).isRunning)
        XCTAssertFalse(CursorRunningApplications().isRunning)
    }

    /// Cursor quits: the main app's terminate notification arrives, its helpers' never do.
    func testCursorQuittingReadsAsNotRunning() {
        var state = CursorRunningApplications(running: [
            (processID: 101, bundleIdentifier: Self.cursorBuild, isRegular: true),
            (processID: 102, bundleIdentifier: Self.cursorBuild + ".helper", isRegular: false),
        ])
        state.terminated(processID: 101)
        XCTAssertFalse(state.isRunning)
    }

    func testOneOfTwoCursorAppsQuittingKeepsCursorRunning() {
        var state = CursorRunningApplications()
        state.launched(processID: 201, bundleIdentifier: Self.cursorBuild, isRegular: true)
        state.launched(processID: 202, bundleIdentifier: "com.cursor.Cursor", isRegular: true)
        state.terminated(processID: 201)
        XCTAssertTrue(state.isRunning, "the other one still runs")
        state.terminated(processID: 202)
        XCTAssertFalse(state.isRunning)
    }

    func testLaunchesAndQuitsOfOtherAppsChangeNothing() {
        var state = CursorRunningApplications()
        state.launched(processID: 301, bundleIdentifier: "com.example.Editor", isRegular: true)
        state.launched(processID: 302, bundleIdentifier: Self.cursorBuild + ".helper", isRegular: false)
        XCTAssertFalse(state.isRunning)

        state.launched(processID: 303, bundleIdentifier: Self.cursorBuild, isRegular: true)
        state.terminated(processID: 301)
        state.terminated(processID: 999)
        XCTAssertEqual(state.processIDs, [303])
    }

    /// The monitor observes before it seeds, so one launch can reach the set twice.
    func testALaunchTheSeedAlreadySawIsNoChange() {
        var state = CursorRunningApplications(running: [
            (processID: 401, bundleIdentifier: Self.cursorBuild, isRegular: true),
        ])
        state.launched(processID: 401, bundleIdentifier: Self.cursorBuild, isRegular: true)
        state.terminated(processID: 401)
        XCTAssertFalse(state.isRunning, "one terminate ends one process, however many times it was seen")
    }
}
