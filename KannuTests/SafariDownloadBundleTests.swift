/*
 * Kannu (കണ്ണ്)
 * Copyright (C) 2024-2026 Kannu Contributors
 * Copyright (C) 2024-2026 Atoll Contributors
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

/// A cancelled Safari download must clear the Downloads live activity.
///
/// Safari does not delete a cancelled download: it keeps the `.download` bundle for a resume and writes
/// the error into its Info.plist. `DownloadManager` counted every `.download` it saw as live, so the
/// activity stayed up for good (2026-12-01, `Kannu.2.0.1.dmg.download`, error -999). The plists below
/// carry the key set of that real bundle; URLs and bookmarks are left out.
final class SafariDownloadBundleTests: XCTestCase {

    private static let cancelledInfo: [String: Any] = [
        "DownloadEntryDateAddedKey": Date(timeIntervalSince1970: 1_796_042_569),
        "DownloadEntryDateFinishedKey": Date(timeIntervalSince1970: 1_796_042_578),
        "DownloadEntryErrorCodeDictionaryKey": -999,
        "DownloadEntryErrorDomainDictionaryKey": "NSURLErrorDomain",
        "DownloadEntryIdentifier": "8140E6F9-307C-40FE-98DB-E3B39318856C",
        "DownloadEntryProgressBytesSoFar": 13_410_857,
        "DownloadEntryProgressTotalToLoad": 31_021_401,
        "DownloadEntryRemoveWhenDoneKey": false,
    ]

    private static var inProgressInfo: [String: Any] {
        var info = cancelledInfo
        info["DownloadEntryErrorCodeDictionaryKey"] = nil
        info["DownloadEntryErrorDomainDictionaryKey"] = nil
        info["DownloadEntryDateFinishedKey"] = nil
        return info
    }

    func testACancelledBundleHasEnded() {
        XCTAssertTrue(SafariDownloadBundle.hasEnded(Self.cancelledInfo))
    }

    func testAnInProgressBundleHasNotEnded() {
        XCTAssertFalse(SafariDownloadBundle.hasEnded(Self.inProgressInfo))
    }

    func testTheRuleReadsTheBundleOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let bundle = dir.appendingPathComponent("Kannu.dmg.download", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let plist = bundle.appendingPathComponent("Info.plist")

        XCTAssertTrue((Self.inProgressInfo as NSDictionary).write(to: plist, atomically: true))
        XCTAssertFalse(SafariDownloadBundle.hasEnded(at: bundle), "a live download was read as ended")

        XCTAssertTrue((Self.cancelledInfo as NSDictionary).write(to: plist, atomically: true))
        XCTAssertTrue(SafariDownloadBundle.hasEnded(at: bundle), "the cancel written into Info.plist was missed")

        // A Chromium-style `.download` is a plain file with no Info.plist: never "ended" by this rule.
        let chromium = dir.appendingPathComponent("other.zip.download")
        XCTAssertTrue(FileManager.default.createFile(atPath: chromium.path, contents: Data([1, 2, 3])))
        XCTAssertFalse(SafariDownloadBundle.hasEnded(at: chromium))
    }

    // MARK: - DownloadManager consults the rule where it decides "live"

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // KannuTests/
        .deletingLastPathComponent()   // repo root

    private func body(of function: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: "private func \(function)("), "\(function) not found")
        let rest = source[start.upperBound...]
        let end = rest.range(of: "\n    private func ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    /// The scan must leave an ended bundle out of the partial set, so its disappearance closes the view;
    /// and the progress poll must notice the cancel, because Safari writes it inside the bundle and the
    /// ~/Downloads directory watcher never fires for it.
    func testDownloadManagerChecksTheRuleInTheScanAndThePoll() throws {
        let url = Self.repoRoot.appendingPathComponent("Kannu/managers/DownloadManager.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        for function in ["scanDownloadsDirectory", "refreshActiveProgress"] {
            XCTAssertTrue(
                try body(of: function, in: source).contains("SafariDownloadBundle.hasEnded(at:"),
                "\(function) no longer checks for an ended Safari bundle; a cancelled download sticks again."
            )
        }
    }
}
