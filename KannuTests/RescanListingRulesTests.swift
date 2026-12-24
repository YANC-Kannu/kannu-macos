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

/// REGRESSIONS entry 11, 2026-12-18 addendum: the rescan's folder listing and transcript-head
/// reads run on `AgentTranscriptLister`'s queue, and the main actor only applies the result. A
/// `sample` of a running build found 1.2 s of every 30 in the main-actor rescan, nearly all of it
/// walking `~/.claude/projects` and `~/.cursor/projects` to keep the newest two dozen transcripts.
/// The monitor (all of it `@MainActor`) is not in the logic target, so its wiring is read from source
/// (the `ClaudeUsageReadRulesTests` idiom); the listing itself is `RecentFileIndexTests`.
final class RescanListingRulesTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        let text = try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
        // Comments may name the readers; only code counts.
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

    private static let monitorPath = "Kannu/managers/AgentStatus/CursorAgentStatusMonitor.swift"
    private static let listerPath = "Kannu/managers/AgentStatus/AgentTranscriptListing.swift"

    /// Folder walks, and every reader that lists a history folder or reads a transcript's head.
    /// None belongs in the monitor: `AgentTranscriptLister` calls them, on its queue.
    private static let offMainOnly = [
        "enumerator(at:", "enumerator(atPath:", "subpathsOfDirectory(", "subpaths(atPath:",
        "listRecent", "RecentFileIndex(", ".recent(maxAgeMinutes:",
        "displayChatNamesBySessionID(", "assistantSnippetsBySessionID(", "projectNamesBySessionID(",
        "subagentToParentSessionMap(", "readLeadingLines(",
        "AgentSessionLogParser.displayChatName(", "AgentSessionLogParser.assistantSnippets(",
        "AgentSessionLogParser.projectResolution(", "AgentSessionLogParser.displayProjectName(",
        "CursorTranscriptParser.analyze(", "CursorTranscriptParser.displayChatName(",
        "CursorTranscriptParser.assistantSnippets(", "CursorTranscriptParser.displayProjectName(",
        "ClaudeDesktopAgentSessionStore.auditLogs(",
    ]

    func testTheMonitorNeitherWalksAFolderNorReadsATranscriptsHead() throws {
        let monitor = try Self.source(Self.monitorPath)
        for offender in Self.offMainOnly {
            XCTAssertFalse(monitor.contains(offender), "the monitor calls \(offender) — on the main actor")
        }
        // Claude Desktop's sessions come from the listing's logs, never from a walk of their root.
        let desktopCalls = monitor.components(separatedBy: "ClaudeDesktopAgentSessionStore.sessions(").dropFirst()
        XCTAssertFalse(desktopCalls.isEmpty)
        for call in desktopCalls {
            XCTAssertTrue(call.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("from: transcriptListing."),
                          "Desktop sessions mapped from anything but the rescan's listing")
        }
        // Claude Code's process records and their transcripts' names come with the listing too.
        let passive = try Self.body(of: "private func buildClaudeSessions(", in: monitor)
        for reader in ["contentsOfDirectory(", "Data(contentsOf:", "displayChatName("] {
            XCTAssertFalse(passive.contains(reader), "the passive Claude builder reads with \(reader)")
        }
        XCTAssertTrue(passive.contains("transcriptListing.claudeSessionRecords"))
    }

    func testTheRescanAwaitsItsListingOnceBeforeItReadsAnyState() throws {
        let rescan = try Self.body(of: "private func rescan(", in: Self.source(Self.monitorPath))
        XCTAssertEqual(rescan.components(separatedBy: "await ").count - 1, 1,
                       "one suspension: after it, the rescan reads and writes the monitor's state in one piece")
        let await_ = try XCTUnwrap(rescan.range(of: "await transcriptLister.listing("))
        let applied = try XCTUnwrap(rescan.range(of: "transcriptListing = listing"))
        let stillRunning = try XCTUnwrap(rescan.range(of: "guard isRunning", range: await_.upperBound..<rescan.endIndex),
                                         "stop() may run during the await")
        XCTAssertLessThan(stillRunning.lowerBound, applied.lowerBound)
        for state in ["latestDisplayStateByConversationID(", "buildClaudeSessions(", "parseHookSessions(",
                      "cachedTranscriptAnalysis(", "buildExtraPassiveSessions(", "enrichChatNames("] {
            let use = try XCTUnwrap(rescan.range(of: state), state)
            XCTAssertLessThan(applied.upperBound, use.lowerBound, "\(state) before this rescan's listing is applied")
        }
    }

    func testEveryFSEventsBatchFeedsTheListingAndRescansStayFiltered() throws {
        let install = try Self.body(of: "private func installWatchers(", in: Self.source(Self.monitorPath))
        let note = try XCTUnwrap(install.range(of: "transcriptLister.note(allEvents)"),
                                 "every path, appends included: the index follows file dates")
        let filter = try XCTUnwrap(install.range(of: "AgentWatchEvents.worthARescan("))
        XCTAssertLessThan(note.lowerBound, filter.lowerBound, "the listing sees what the rescan filter drops")
        XCTAssertTrue(install.contains("listingOnlyRoots: [AgentSessionLogParser.codexSessionsDirectory.path]"))
        XCTAssertTrue(install.contains("transcriptLister.setWatched("))
    }

    func testTheListingIsBuiltOnTheListersOwnQueue() throws {
        let lister = try Self.source(Self.listerPath)
        XCTAssertTrue(lister.contains("static let queue = DispatchQueue(label: \"com.kannu.transcript-listing\""),
                      "a serial queue of its own: events and listings in the order the main actor sent them")
        let listing = try Self.body(of: "func listing(staleMinutes:", in: lister)
        let hop = try XCTUnwrap(listing.range(of: "Self.queue.async"))
        let build = try XCTUnwrap(listing.range(of: "self.build("))
        XCTAssertLessThan(hop.lowerBound, build.lowerBound, "built inside the worker block")
        for function in ["func note(", "func setWatched(", "func reset("] {
            XCTAssertTrue(try Self.body(of: function, in: lister).contains("Self.queue.async"),
                          "\(function) touches the indexes off their queue")
        }
    }

    /// The main actor's half of Claude Desktop's sessions is pure: it ages what the worker read.
    func testDesktopSessionsAreMappedWithoutReadingAFile() throws {
        let store = try Self.source("Kannu/managers/AgentStatus/ClaudeDesktopAgentSessionStore.swift")
        let mapping = try Self.body(of: "from logs: [AuditLog],", in: store)
        for reader in ["resourceValues(", "readLeadingLines(", "readTrailingLines(", "cachedParse(", "FileManager", "auditLogs("] {
            XCTAssertFalse(mapping.contains(reader), "the main-actor mapping reads with \(reader)")
        }
    }
}
