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

import CoreServices
import XCTest

/// The transcript listing's cost follows recent activity, not the size of the user's history
/// (docs/REGRESSIONS.md entry 11, 2026-12-18 addendum). Each rescan used to walk the whole of
/// `~/.claude/projects` on the main actor: 5,000 files on a long-used Mac, nearly all of them inside
/// session folders the listing never returns. The index walks only what a listing can return, and
/// between walks looks only at the paths FSEvents reported. Fixtures are a made-up tree.
final class RecentFileIndexTests: XCTestCase {
    private var base: URL!
    private var root: URL!
    private let t0 = Date(timeIntervalSince1970: 1_797_500_000)
    private let project = "-Users-dana-example-acme-corporation-orders-api"
    private let otherProject = "-Users-dana-example-example-com-site"
    private let modified = UInt32(kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemIsFile)

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecentFileIndexTests-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("projects", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: - Fixtures

    @discardableResult
    private func write(_ relative: String, at date: Date, under folder: URL? = nil) throws -> URL {
        let url = (folder ?? root).appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"type\":\"user\"}\n".utf8).write(to: url)
        try touch(url, at: date)
        return url
    }

    private func touch(_ url: URL, at date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    /// A Claude session as it lies on disk: the main transcript, and the session's own folder of
    /// subagent transcripts and tool-output spills, which the listing never returns.
    private func writeSession(_ id: String, in project: String, at date: Date, deepFiles: Int) throws {
        try write("\(project)/\(id).jsonl", at: date)
        for n in 0..<deepFiles {
            try write("\(project)/\(id)/subagents/agent-a\(n).jsonl", at: date)
            try write("\(project)/\(id)/tool-results/toolu_\(n).txt", at: date)
        }
    }

    private func sessionID(_ n: Int) -> String {
        String(format: "0000aaaa-bbbb-4ccc-8ddd-%012d", n)
    }

    private func claudeIndex(watched: Bool = true) -> RecentFileIndex {
        let index = RecentFileIndex(layout: AgentSessionLogParser.listingLayout(for: .claude, root: root))
        index.isWatched = watched
        return index
    }

    private func names(_ urls: [URL]) -> [String] {
        urls.map { $0.deletingPathExtension().lastPathComponent }
    }

    private func event(_ url: URL, _ flags: UInt32? = nil) -> (path: String, flags: UInt32) {
        (url.path, flags ?? modified)
    }

    // MARK: - The walk

    func testAWalkNeverEntersASessionsFolderSoDeepHistoryCostsNothing() throws {
        for (p, name) in [project, otherProject, "-Users-dana-example-notes"].enumerated() {
            for s in 0..<4 {
                try writeSession(sessionID(p * 10 + s), in: name, at: t0.addingTimeInterval(-Double(p * 10 + s) * 60), deepFiles: 20)
            }
        }
        let index = claudeIndex()
        let listed = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)

        XCTAssertEqual(names(listed), [0, 1, 2, 3, 10, 11, 12, 13, 20, 21, 22, 23].map(sessionID), "newest first")
        XCTAssertEqual(index.walkCount, 1)
        // 3 project folders + 12 transcripts + 12 session folders, never their 480 deep files.
        XCTAssertEqual(index.visitCount, 27)

        // Five times the deep history: the next walk costs exactly the same.
        for s in 0..<4 {
            for n in 20..<100 { try write("\(project)/\(sessionID(s))/subagents/agent-b\(n).jsonl", at: t0) }
        }
        index.invalidate()
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        XCTAssertEqual(index.walkCount, 2)
        XCTAssertEqual(index.visitCount, 54)
    }

    func testTheListingKeepsTheWindowTheCapAndTheOrder() throws {
        for s in 0..<30 { try write("\(project)/\(sessionID(s)).jsonl", at: t0.addingTimeInterval(-Double(s) * 60)) }
        try write("\(project)/\(sessionID(99)).jsonl", at: t0.addingTimeInterval(-3 * 3600))
        try write("\(project)/agent-a1.jsonl", at: t0)
        try write("\(project)/notes.txt", at: t0)

        let index = claudeIndex()
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), (0..<24).map(sessionID))
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 5, limit: 24, now: t0)), (0...5).map(sessionID),
                       "only the stale window, which the old walk's cutoff kept too")
        XCTAssertEqual(index.entries.count, 31, "every transcript, whatever its age; never another agent's file")
    }

    // MARK: - Between walks

    func testBetweenWalksAListingLooksOnlyAtTheReportedPaths() throws {
        let old = t0.addingTimeInterval(-2 * 86_400)
        for s in 0..<30 { try write("\(project)/\(sessionID(s)).jsonl", at: old) }
        try write("\(project)/\(sessionID(40)).jsonl", at: t0)
        let index = claudeIndex()
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), [sessionID(40)])
        let afterWalk = index.visitCount

        // An old chat comes back to life: its folder's date does not move, FSEvents names the file.
        let revived = root.appendingPathComponent("\(project)/\(sessionID(7)).jsonl")
        try touch(revived, at: t0.addingTimeInterval(10))
        index.note([event(revived)])
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(11))),
                       [sessionID(7), sessionID(40)])
        XCTAssertEqual(index.walkCount, 1, "no walk")
        XCTAssertEqual(index.visitCount, afterWalk + 1, "one look, at the one path reported")

        // History that grows without an event costs the listing nothing.
        for s in 100..<400 { try write("\(otherProject)/\(sessionID(s)).jsonl", at: old) }
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(12))
        XCTAssertEqual(index.walkCount, 1)
        XCTAssertEqual(index.visitCount, afterWalk + 1)
    }

    func testANewTranscriptAppearsAndARemovedOrRenamedOneGoes() throws {
        let index = claudeIndex()
        XCTAssertEqual(index.recent(maxAgeMinutes: 60, limit: 24, now: t0), [])

        let created = try write("\(project)/\(sessionID(1)).jsonl", at: t0)
        index.note([event(created, TranscriptListingInvalidation.itemCreated)])
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), [sessionID(1)])

        let renamed = root.appendingPathComponent("\(project)/\(sessionID(2)).jsonl")
        try FileManager.default.moveItem(at: created, to: renamed)
        index.note([event(created, TranscriptListingInvalidation.itemRenamed),
                    event(renamed, TranscriptListingInvalidation.itemRenamed)])
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), [sessionID(2)])

        try FileManager.default.removeItem(at: renamed)
        index.note([event(renamed, TranscriptListingInvalidation.itemRemoved)])
        XCTAssertEqual(index.recent(maxAgeMinutes: 60, limit: 24, now: t0), [])
        XCTAssertEqual(index.walkCount, 1)
    }

    func testAFolderMovedInBringsItsTranscriptsAndOneMovedOutTakesThem() throws {
        let index = claudeIndex()
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)

        let outside = base.appendingPathComponent("elsewhere", isDirectory: true)
        try write("\(otherProject)/\(sessionID(1)).jsonl", at: t0, under: outside)
        try write("\(otherProject)/\(sessionID(2)).jsonl", at: t0.addingTimeInterval(-60), under: outside)
        let movedIn = root.appendingPathComponent(otherProject, isDirectory: true)
        try FileManager.default.moveItem(at: outside.appendingPathComponent(otherProject), to: movedIn)
        index.note([event(movedIn, TranscriptListingInvalidation.itemRenamed)])
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), [sessionID(1), sessionID(2)])

        try FileManager.default.moveItem(at: movedIn, to: outside.appendingPathComponent("gone"))
        index.note([event(movedIn, TranscriptListingInvalidation.itemRenamed)])
        XCTAssertEqual(index.recent(maxAgeMinutes: 60, limit: 24, now: t0), [])
        XCTAssertEqual(index.walkCount, 1)
    }

    func testReportsInsideASessionsFolderOrOutsideTheRootChangeNothing() throws {
        try write("\(project)/\(sessionID(1)).jsonl", at: t0)
        let index = claudeIndex()
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        let entries = index.entries

        let deep = try write("\(project)/\(sessionID(1))/subagents/agent-a1.jsonl", at: t0)
        let spill = try write("\(project)/\(sessionID(1))/tool-results/toolu_1.jsonl", at: t0)
        let sibling = try write("\(project)/\(sessionID(3)).jsonl", at: t0, under: base.appendingPathComponent("projects-old"))
        let hidden = try write(".cache/\(sessionID(4)).jsonl", at: t0)
        index.note([event(deep), event(spill), event(sibling), event(hidden),
                    (path: "/Users/dana/.kannu/agent-status/claude-\(sessionID(1)).json", flags: modified)])
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        XCTAssertEqual(index.entries, entries)
        XCTAssertEqual(index.walkCount, 1)
    }

    // MARK: - When it walks again

    func testLostEventsOrAChangeToTheRootMakeTheNextListingWalk() throws {
        let index = claudeIndex()
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        var walks = 1
        for flag in [TranscriptListingInvalidation.mustScanSubDirs, TranscriptListingInvalidation.userDropped,
                     TranscriptListingInvalidation.kernelDropped, TranscriptListingInvalidation.rootChanged] {
            index.note([(path: "/Users/dana/.kannu/agent-status", flags: flag)])
            _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
            walks += 1
            XCTAssertEqual(index.walkCount, walks, "lost events say nothing about where the change was")
        }
        index.note([event(root, TranscriptListingInvalidation.itemRemoved)])
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        XCTAssertEqual(index.walkCount, walks + 1)
    }

    func testAWatchedTreeIsStillWalkedEveryFiveMinutes() throws {
        let index = claudeIndex()
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        // A file whose event never came.
        try write("\(project)/\(sessionID(1)).jsonl", at: t0)
        XCTAssertEqual(index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(299)), [])
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(300))), [sessionID(1)])
        XCTAssertEqual(index.walkCount, 2)
    }

    func testAnUnwatchedTreeIsWalkedAsOftenAsTheOldListingCacheExpired() throws {
        let index = claudeIndex(watched: false)
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(1.9))
        XCTAssertEqual(index.walkCount, 1)
        _ = index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(2))
        XCTAssertEqual(index.walkCount, 2)
    }

    // MARK: - Paths

    /// A `~/.claude` kept in a dotfiles folder: FSEvents reports the real path, `/private` and all.
    func testARootBehindASymlinkedFolderTakesThePathsFSEventsReports() throws {
        let realParent = base.appendingPathComponent("dotfiles-claude", isDirectory: true)
        try write("projects/\(project)/\(sessionID(1)).jsonl", at: t0, under: realParent)
        let link = base.appendingPathComponent("dot-claude")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: realParent)
        let linkedRoot = link.appendingPathComponent("projects", isDirectory: true)
        let index = RecentFileIndex(layout: AgentSessionLogParser.listingLayout(for: .claude, root: linkedRoot))
        index.isWatched = true
        XCTAssertEqual(names(index.recent(maxAgeMinutes: 60, limit: 24, now: t0)), [sessionID(1)])

        let second = try write("projects/\(project)/\(sessionID(2)).jsonl", at: t0.addingTimeInterval(5), under: realParent)
        let third = try write("projects/\(project)/\(sessionID(3)).jsonl", at: t0.addingTimeInterval(6), under: realParent)
        let real = try XCTUnwrap(realpath(third.path, nil))
        defer { free(real) }
        index.note([(path: second.resolvingSymlinksInPath().path, flags: TranscriptListingInvalidation.itemCreated),
                    (path: String(cString: real), flags: TranscriptListingInvalidation.itemCreated)])
        let listed = index.recent(maxAgeMinutes: 60, limit: 24, now: t0.addingTimeInterval(7))
        XCTAssertEqual(names(listed), [sessionID(3), sessionID(2), sessionID(1)])
        XCTAssertTrue(listed.allSatisfy { $0.path.hasPrefix(linkedRoot.path + "/") }, "spelled from the root the index was given")
        XCTAssertEqual(index.walkCount, 1)
    }

    func testTheDesktopLayoutListsWhatItsWalkLists() throws {
        let desktop = base.appendingPathComponent("local-agent-mode-sessions", isDirectory: true)
        try write("user-1/org-1/local_aaaa1111/audit.jsonl", at: t0, under: desktop)
        try write("user-1/org-1/local_ditto_bbbb2222/audit.jsonl", at: t0.addingTimeInterval(-60), under: desktop)
        try write("user-1/org-1/scratch/audit.jsonl", at: t0, under: desktop)
        try write("user-1/org-1/local_cccc3333/notes.jsonl", at: t0, under: desktop)
        try write("a/b/c/d/local_dddd4444/audit.jsonl", at: t0, under: desktop)
        try write("a/b/c/d/e/local_eeee5555/audit.jsonl", at: t0, under: desktop)

        let walked = ClaudeDesktopAgentSessionStore.listRecentAuditLogs(root: desktop, maxAgeMinutes: 60, now: t0)
        let index = RecentFileIndex(layout: ClaudeDesktopAgentSessionStore.listingLayout(root: desktop))
        let listed = index.recent(maxAgeMinutes: 60, limit: 24, now: t0)
        XCTAssertEqual(Set(listed.map { $0.resolvingSymlinksInPath().path }),
                       Set(walked.map { $0.resolvingSymlinksInPath().path }))
        XCTAssertEqual(listed.count, 3, "two session logs and the one at the deepest level looked at")
    }
}
