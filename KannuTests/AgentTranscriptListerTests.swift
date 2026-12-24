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

/// `AgentTranscriptLister` builds, off the main actor, everything a rescan used to read from the
/// agents' history folders on it (docs/REGRESSIONS.md entry 11, 2026-12-18 addendum). These run a
/// whole listing against a made-up tree of every provider's folders and check it carries what the
/// monitor maps: the newest transcripts, their names, snippets and projects, Cursor's subagents and
/// tail analysis, Claude Desktop's logs, and Claude Code's process records.
final class AgentTranscriptListerTests: XCTestCase {
    private var base: URL!
    private var claudeProjects: URL!
    private var claudeSessions: URL!
    private var codexSessions: URL!
    private var cursorProjects: URL!
    private var desktopRoot: URL!

    private let recentClaude = "0000aaaa-bbbb-4ccc-8ddd-000000000001"
    private let idleClaude = "0000aaaa-bbbb-4ccc-8ddd-000000000002"
    private let codexID = "0000aaaa-bbbb-4ccc-8ddd-000000000011"
    private let cursorParent = "0000aaaa-bbbb-4ccc-8ddd-000000000021"
    private let cursorChild = "0000aaaa-bbbb-4ccc-8ddd-000000000022"
    private let desktopID = "0000aaaa-bbbb-4ccc-8ddd-000000000031"
    private let project = "-Users-dana-example-acme-corporation-orders-api"

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentTranscriptListerTests-\(UUID().uuidString)", isDirectory: true)
        claudeProjects = base.appendingPathComponent("claude/projects", isDirectory: true)
        claudeSessions = base.appendingPathComponent("claude/sessions", isDirectory: true)
        codexSessions = base.appendingPathComponent("codex/sessions", isDirectory: true)
        cursorProjects = base.appendingPathComponent("cursor/projects", isDirectory: true)
        desktopRoot = base.appendingPathComponent("desktop/local-agent-mode-sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: - Fixtures

    @discardableResult
    private func write(_ lines: [String], to url: URL, at date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    private func claudeTranscript(_ id: String, prompt: String, reply: String, at date: Date = Date()) throws -> URL {
        try write([
            #"{"type":"user","cwd":"/Users/dana/acme_corporation/applications/orders-api","message":{"role":"user","content":"\#(prompt)"}}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"\#(reply)"}]}}"#,
        ], to: claudeProjects.appendingPathComponent("\(project)/\(id).jsonl"), at: date)
    }

    private func cursorTranscript(_ relative: String, prompt: String, reply: String) throws -> URL {
        try write([
            #"{"role":"user","message":{"content":[{"type":"text","text":"<user_query>\#(prompt)</user_query>"}]}}"#,
            #"{"role":"assistant","message":{"content":[{"type":"text","text":"\#(reply)"}],"stop_reason":"end_turn"}}"#,
        ], to: cursorProjects.appendingPathComponent(relative))
    }

    private func makeTree() throws {
        try claudeTranscript(recentClaude, prompt: "Add a retry to the orders client", reply: "Adding the retry with a backoff now.")
        // Idle for hours, outside the window, but its process is still running.
        try claudeTranscript(idleClaude, prompt: "Investigate the slow report query", reply: "Looking at the query plan.",
                             at: Date().addingTimeInterval(-3 * 3600))
        // A subagent's transcript inside the session's own folder: never a session of its own.
        try write([#"{"type":"user","message":{"role":"user","content":"Subagent task"}}"#],
                  to: claudeProjects.appendingPathComponent("\(project)/\(recentClaude)/subagents/agent-a1.jsonl"))

        try write([#"{"pid":40001,"sessionId":"\#(idleClaude)","startedAt":1797000000000,"kind":"interactive","cwd":"/Users/dana/acme_corporation/applications/orders-api"}"#],
                  to: claudeSessions.appendingPathComponent("40001.json"))
        try write([#"{"pid":40002,"sessionId":"\#(recentClaude)","startedAt":1797000000000,"kind":"sdk-cli"}"#],
                  to: claudeSessions.appendingPathComponent("40002.json"))
        try write(["not a record"], to: claudeSessions.appendingPathComponent("notes.txt"))

        try write([
            #"{"type":"session_meta","payload":{"id":"\#(codexID)","cwd":"/Users/dana/example.com/site"}}"#,
            #"{"type":"event_msg","payload":{"type":"user_message","message":"Fix the flaky checkout test"}}"#,
        ], to: codexSessions.appendingPathComponent("2026/12/23/rollout-2026-12-23T09-00-00-\(codexID).jsonl"))

        try cursorTranscript("Users-dana-example-invoices/agent-transcripts/\(cursorParent)/\(cursorParent).jsonl",
                             prompt: "Rename the invoice exporter", reply: "Renaming the exporter and its tests.")
        try cursorTranscript("Users-dana-example-invoices/agent-transcripts/\(cursorParent)/subagents/\(cursorChild).jsonl",
                             prompt: "Find every caller of the exporter", reply: "Found four callers.")

        try write([
            #"{"type":"system","subtype":"init","model":"claude-sonnet-4-6","cwd":"/Users/dana/example.com/site","tools":["Bash"]}"#,
            #"{"type":"user","message":{"role":"user","content":"fix the bug"}}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"ls"}}],"stop_reason":"tool_use"}}"#,
        ], to: desktopRoot.appendingPathComponent("u1/o1/local_\(desktopID)/audit.jsonl"))
    }

    private func lister() -> AgentTranscriptLister {
        AgentTranscriptLister(
            claudeProjectsDirectory: claudeProjects,
            codexSessionsDirectory: codexSessions,
            cursorProjectsDirectory: cursorProjects,
            desktopRoot: desktopRoot,
            claudeSessionsDirectory: claudeSessions
        )
    }

    private func names(_ urls: [URL]?) -> [String] {
        (urls ?? []).map { $0.deletingPathExtension().lastPathComponent }
    }

    // MARK: - Tests

    func testAListingCarriesWhatTheRescanUsedToReadOnTheMainActor() async throws {
        try makeTree()
        let listing = await lister().listing(staleMinutes: 60, now: Date())

        // Claude: the newest transcripts in the window, and what their heads say.
        XCTAssertEqual(names(listing.logPaths[.claude]), [recentClaude], "the idle one is outside the window; the subagent is not a session")
        XCTAssertEqual(listing.logTitles[.claude], [recentClaude: "Add a retry to the orders client"])
        XCTAssertEqual(listing.logSnippets[.claude], [recentClaude: ["Adding the retry with a backoff now."]])
        XCTAssertEqual(listing.logProjectNames[.claude], [recentClaude: "orders-api"])
        // Every main transcript, whatever its age, for the session-to-transcript lookup.
        XCTAssertEqual(Set(listing.claudeTranscriptPathBySessionID.keys), [recentClaude, idleClaude])

        // Claude Code's process records, and the names of their transcripts: only interactive ones.
        XCTAssertEqual(listing.claudeSessionRecords?.count, 2, "the two records, never the text file")
        XCTAssertEqual(listing.claudeRecordTitles, [idleClaude: "Investigate the slow report query"],
                       "a live session outside the window still gets its name")

        // Codex.
        XCTAssertEqual(listing.logPaths[.codex]?.count, 1)
        XCTAssertEqual(listing.logTitles[.codex], [codexID: "Fix the flaky checkout test"])
        XCTAssertEqual(listing.logProjectNames[.codex], [codexID: "site"])

        // Cursor: both transcripts, the subagent folded under its parent, every one analysed.
        XCTAssertEqual(Set(names(listing.cursorPaths)), [cursorParent, cursorChild])
        XCTAssertEqual(listing.cursorTitles[cursorParent], "Rename the invoice exporter")
        XCTAssertEqual(listing.cursorSnippets[cursorParent], ["Renaming the exporter and its tests."])
        XCTAssertEqual(listing.cursorSubagentParents, [cursorChild: cursorParent])
        XCTAssertEqual(Set(listing.cursorAnalysisByPath.keys), Set(listing.cursorPaths.map(\.path)))
        XCTAssertEqual(listing.cursorAnalysisBySessionID[cursorParent]?.isDone, true)

        // Claude Desktop: read and parsed here; only the ageing is left for the main actor.
        XCTAssertEqual(listing.desktopLogs.map(\.sessionID), [desktopID])
        XCTAssertEqual(listing.desktopLogs.first?.parsed.rawState, "executing")
        XCTAssertEqual(listing.desktopLogs.first?.parsed.cwd, "/Users/dana/example.com/site")
        let sessions = ClaudeDesktopAgentSessionStore.sessions(from: listing.desktopLogs, collapseSeconds: 60,
                                                               inactiveSeconds: 60, now: Date())
        XCTAssertEqual(sessions.map(\.displayState), [.executing])
    }

    func testAWatchedTreeFollowsReportedPathsAndAResetWalksAgain() async throws {
        try makeTree()
        let lister = lister()
        lister.setWatched([claudeProjects.path, claudeSessions.path, codexSessions.path, cursorProjects.path, desktopRoot.path])
        _ = await lister.listing(staleMinutes: 60, now: Date())

        // A new chat whose event has not arrived: a watched tree is not walked again for it.
        let newID = "0000aaaa-bbbb-4ccc-8ddd-000000000003"
        let created = try claudeTranscript(newID, prompt: "Write the release notes", reply: "Drafting them now.",
                                           at: Date().addingTimeInterval(5))
        var listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(names(listing.logPaths[.claude]), [recentClaude])

        lister.note([(path: created.path, flags: TranscriptListingInvalidation.itemCreated)])
        listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(names(listing.logPaths[.claude]), [newID, recentClaude])
        XCTAssertEqual(listing.logTitles[.claude]?[newID], "Write the release notes")

        // Gone without an event: still listed until something says so, then a reset walks again.
        try FileManager.default.removeItem(at: created)
        listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(names(listing.logPaths[.claude]).first, newID)
        lister.reset()
        listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(names(listing.logPaths[.claude]), [recentClaude])
    }

    func testCursorAnalysisFollowsTheFileWhenItChanges() async throws {
        try makeTree()
        let lister = lister()
        let path = cursorProjects.appendingPathComponent(
            "Users-dana-example-invoices/agent-transcripts/\(cursorParent)/\(cursorParent).jsonl")
        var listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(listing.cursorAnalysisByPath[path.path]?.isDone, true)

        // The user writes again: a different file version, so the cached analysis does not stand.
        let handle = try FileHandle(forWritingTo: path)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((#"{"role":"user","message":{"content":[{"type":"text","text":"And the docs too"}]}}"# + "\n").utf8))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: path.path)

        listing = await lister.listing(staleMinutes: 60, now: Date())
        XCTAssertEqual(listing.cursorAnalysisByPath[path.path]?.isDone, false)
    }

    func testNoProcessFolderMeansNoRecordsAndAnEmptyTreeMeansAnEmptyListing() async {
        let listing = await lister().listing(staleMinutes: 60, now: Date())
        XCTAssertNil(listing.claudeSessionRecords, "the passive Claude builder stops early on nil, as it did on a missing folder")
        XCTAssertEqual(listing.logPaths[.claude], [])
        XCTAssertEqual(listing.cursorPaths, [])
        XCTAssertEqual(listing.desktopLogs, [])
        XCTAssertTrue(listing.claudeTranscriptPathBySessionID.isEmpty)
    }
}
