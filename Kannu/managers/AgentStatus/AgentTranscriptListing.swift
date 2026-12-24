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

/// What one rescan takes from the agents' history folders: the newest transcripts per provider,
/// what their heads say (titles, assistant snippets, project names), Cursor's tail analysis, Claude
/// Desktop's audit logs and Claude Code's process records. Built by `AgentTranscriptLister` on its
/// own queue; the monitor only applies it, on the main actor (docs/REGRESSIONS.md entry 11,
/// 2026-12-18 addendum). Every map keeps the old aggregate readers' rule: paths newest first, and
/// an older path sharing a session id wins.
struct AgentTranscriptListing {
    /// The contents of `~/.claude/sessions/*.json`, in folder order; nil when the folder is
    /// missing or unreadable.
    var claudeSessionRecords: [Data]?
    /// Every main Claude transcript the index holds, by session id, whatever its age (the newest
    /// file when two share an id).
    var claudeTranscriptPathBySessionID: [String: String] = [:]
    /// Each record's transcript's display name, for the passive Claude sessions.
    var claudeRecordTitles: [String: String] = [:]
    /// The newest session logs in the stale window, per provider, and what their heads say.
    var logPaths: [AgentSessionLogProvider: [URL]] = [:]
    var logTitles: [AgentSessionLogProvider: [String: String]] = [:]
    var logSnippets: [AgentSessionLogProvider: [String: [String]]] = [:]
    var logProjectNames: [AgentSessionLogProvider: [String: String]] = [:]
    /// The newest Cursor transcripts in the stale window, and what they say.
    var cursorPaths: [URL] = []
    var cursorTitles: [String: String] = [:]
    var cursorSnippets: [String: [String]] = [:]
    var cursorProjectNames: [String: String] = [:]
    var cursorSubagentParents: [String: String] = [:]
    /// Tail analysis of every path in `cursorPaths`, by path.
    var cursorAnalysisByPath: [String: TranscriptAnalysis] = [:]
    /// Claude Desktop's newest audit logs in the stale window, read and parsed.
    var desktopLogs: [ClaudeDesktopAgentSessionStore.AuditLog] = []

    /// Cursor's tail analysis by session id.
    var cursorAnalysisBySessionID: [String: TranscriptAnalysis] {
        var results: [String: TranscriptAnalysis] = [:]
        for path in cursorPaths {
            guard let analysis = cursorAnalysisByPath[path.path] else { continue }
            results[CursorTranscriptParser.sessionID(from: path)] = analysis
        }
        return results
    }
}

/// Builds each rescan's `AgentTranscriptListing` off the main actor.
///
/// It owns one `RecentFileIndex` per history folder, fed with every FSEvents batch, so a listing
/// costs what changed since the last one rather than a walk of everything the agents ever wrote.
/// All state lives on `queue`: events and listing requests arrive there in the order the main
/// actor sent them, so a listing always reflects every event delivered before it was asked for.
final class AgentTranscriptLister: @unchecked Sendable {
    static let queue = DispatchQueue(label: "com.kannu.transcript-listing", qos: .utility)

    private let claudeIndex: RecentFileIndex
    private let codexIndex: RecentFileIndex
    private let cursorIndex: RecentFileIndex
    private let desktopIndex: RecentFileIndex
    private let claudeSessionsDirectory: URL
    /// Cursor tail analysis per transcript, against the file version it was read from: nothing in
    /// it depends on the clock, and the listing asks for every recent transcript on every rescan.
    private var analysisCache: [String: (mtime: Date, size: Int, analysis: TranscriptAnalysis)] = [:]

    private var indexes: [RecentFileIndex] { [claudeIndex, codexIndex, cursorIndex, desktopIndex] }

    init(
        claudeProjectsDirectory: URL = AgentSessionLogParser.claudeProjectsDirectory,
        codexSessionsDirectory: URL = AgentSessionLogParser.codexSessionsDirectory,
        cursorProjectsDirectory: URL = CursorTranscriptParser.projectsDirectory,
        desktopRoot: URL = ClaudeDesktopAgentSessionStore.defaultRoot,
        claudeSessionsDirectory: URL = AgentSessionLogParser.claudeSessionsDirectory
    ) {
        claudeIndex = RecentFileIndex(layout: AgentSessionLogParser.listingLayout(for: .claude, root: claudeProjectsDirectory))
        codexIndex = RecentFileIndex(layout: AgentSessionLogParser.listingLayout(for: .codex, root: codexSessionsDirectory))
        cursorIndex = RecentFileIndex(layout: CursorTranscriptParser.listingLayout(root: cursorProjectsDirectory))
        desktopIndex = RecentFileIndex(layout: ClaudeDesktopAgentSessionStore.listingLayout(root: desktopRoot))
        self.claudeSessionsDirectory = claudeSessionsDirectory
    }

    /// One FSEvents batch, every path in it, appends included (the indexes follow file dates).
    func note(_ events: [(path: String, flags: UInt32)]) {
        Self.queue.async { for index in self.indexes { index.note(events) } }
    }

    /// The paths an FSEvents stream now covers. An index whose root is not among them walks its
    /// tree whenever its last walk is older than `RecentFileIndex.unwatchedLifetime`.
    func setWatched(_ paths: [String]) {
        Self.queue.async {
            for index in self.indexes { index.isWatched = paths.contains(index.layout.root.path) }
        }
    }

    /// Forget everything: the next listing walks every tree. For the monitor's `stop()`.
    func reset() {
        Self.queue.async {
            for index in self.indexes {
                index.isWatched = false
                index.invalidate()
            }
            self.analysisCache.removeAll()
        }
    }

    /// This rescan's listing, built on `queue`.
    func listing(staleMinutes: Int, now: Date) async -> AgentTranscriptListing {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: self.build(staleMinutes: staleMinutes, now: now))
            }
        }
    }

    // MARK: - On `queue`

    private func build(staleMinutes: Int, now: Date) -> AgentTranscriptListing {
        var listing = AgentTranscriptListing()

        for (provider, index) in [(AgentSessionLogProvider.claude, claudeIndex), (.codex, codexIndex)] {
            let paths = index.recent(maxAgeMinutes: staleMinutes, limit: AgentSessionLogParser.maxSessionsPerScan, now: now)
            listing.logPaths[provider] = paths
            listing.logTitles[provider] = AgentSessionLogParser.displayChatNamesBySessionID(paths: paths, provider: provider)
            listing.logSnippets[provider] = AgentSessionLogParser.assistantSnippetsBySessionID(paths: paths, provider: provider)
            listing.logProjectNames[provider] = AgentSessionLogParser.projectNamesBySessionID(paths: paths, provider: provider)
        }

        var newest: [String: (path: String, mtime: Date)] = [:]
        for (path, mtime) in claudeIndex.entries {
            let id = AgentSessionLogParser.sessionID(from: URL(fileURLWithPath: path), provider: .claude)
            if let known = newest[id], known.mtime > mtime || (known.mtime == mtime && known.path < path) { continue }
            newest[id] = (path, mtime)
        }
        listing.claudeTranscriptPathBySessionID = newest.mapValues(\.path)

        listing.claudeSessionRecords = readClaudeSessionRecords()
        for record in listing.claudeSessionRecords ?? [] {
            guard let json = try? JSONSerialization.jsonObject(with: record) as? [String: Any],
                  json["kind"] as? String == "interactive",
                  let sessionID = json["sessionId"] as? String,
                  let path = listing.claudeTranscriptPathBySessionID[sessionID],
                  let title = AgentSessionLogParser.displayChatName(from: URL(fileURLWithPath: path), provider: .claude)
            else { continue }
            listing.claudeRecordTitles[sessionID] = title
        }

        let cursorPaths = cursorIndex.recent(maxAgeMinutes: staleMinutes, limit: CursorTranscriptParser.maxTranscriptsPerScan, now: now)
        listing.cursorPaths = cursorPaths
        listing.cursorTitles = CursorTranscriptParser.displayChatNamesBySessionID(paths: cursorPaths)
        listing.cursorSnippets = CursorTranscriptParser.assistantSnippetsBySessionID(paths: cursorPaths)
        listing.cursorProjectNames = CursorTranscriptParser.projectNamesBySessionID(paths: cursorPaths)
        listing.cursorSubagentParents = CursorTranscriptParser.subagentToParentSessionMap(paths: cursorPaths)
        listing.cursorAnalysisByPath = analyses(of: cursorPaths)

        listing.desktopLogs = ClaudeDesktopAgentSessionStore.auditLogs(
            at: desktopIndex.recent(maxAgeMinutes: staleMinutes, limit: 24, now: now)
        )
        return listing
    }

    /// Claude Code's process records: one small file per running process, so one folder read.
    private func readClaudeSessionRecords() -> [Data]? {
        guard FileManager.default.fileExists(atPath: claudeSessionsDirectory.path),
              let files = try? FileManager.default.contentsOfDirectory(
                at: claudeSessionsDirectory,
                includingPropertiesForKeys: [.contentModificationDateKey]
              ) else { return nil }
        return files.filter { $0.pathExtension == "json" }.compactMap { try? Data(contentsOf: $0) }
    }

    private func analyses(of paths: [URL]) -> [String: TranscriptAnalysis] {
        var results: [String: TranscriptAnalysis] = [:]
        for path in paths {
            let values = try? path.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            if let mtime = values?.contentModificationDate, let size = values?.fileSize,
               let cached = analysisCache[path.path], cached.mtime == mtime, cached.size == size {
                results[path.path] = cached.analysis
                continue
            }
            let analysis = CursorTranscriptParser.analyze(path: path)
            if let mtime = values?.contentModificationDate, let size = values?.fileSize {
                if analysisCache.count > 2 * CursorTranscriptParser.maxTranscriptsPerScan { analysisCache.removeAll() }
                analysisCache[path.path] = (mtime, size, analysis)
            }
            results[path.path] = analysis
        }
        return results
    }
}
