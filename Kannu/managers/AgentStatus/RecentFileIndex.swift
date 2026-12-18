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

/// The files under one folder that a newest-first listing can return, kept current from the paths
/// FSEvents reports instead of by walking the folder for every listing (docs/REGRESSIONS.md
/// entry 11, 2026-12-18 addendum).
///
/// A rescan wants the newest couple of dozen transcripts, but a walk of `~/.claude/projects`
/// visits every file the user's agents ever wrote: thousands on a Mac with a long history, every
/// two seconds while agents worked. A folder's modification date cannot narrow that walk, because
/// appending to a file does not change its folder's date. So the index walks the whole tree only on
/// its first listing, after FSEvents says events were lost, and every `fullWalkInterval` as a
/// safety net. Between walks it looks only at the paths FSEvents reported: one stat for a file, or
/// a walk of just the folder that appeared. A tree no stream watches is walked again whenever its
/// last walk is older than `unwatchedLifetime`, which is what every listing cost before.
///
/// Not thread-safe: one serial queue owns each index (`AgentTranscriptLister`), and tests drive
/// one synchronously.
final class RecentFileIndex {
    struct Layout {
        let root: URL
        /// Whether a walk enters a folder `depth` levels below the root (the root's children are 1).
        /// A folder the walk does not enter holds nothing the listing returns, so a reported path
        /// inside one is ignored too.
        let descends: (_ directory: URL, _ depth: Int) -> Bool
        /// Whether a file is one the listing returns.
        let includes: (_ file: URL) -> Bool
    }

    /// Safety net for an event FSEvents never delivered without saying so.
    static let fullWalkInterval: TimeInterval = 300
    /// How long a walk of a tree no stream watches stands for: the old listing caches' lifetime.
    static let unwatchedLifetime: TimeInterval = 2

    let layout: Layout
    /// Whether an FSEvents stream reports changes under the root. Until one does, every listing
    /// older than `unwatchedLifetime` walks the tree.
    var isWatched = false

    /// Every file the listing could return, whatever its age, with its modification date.
    private(set) var entries: [String: Date] = [:]
    /// Test hooks: how many full walks ran, and how many items every walk and every reported path
    /// cost together (one per item a walk enumerated, one per reported path looked at).
    private(set) var walkCount = 0
    private(set) var visitCount = 0

    /// The root as the layout gives it: every path the index holds and returns is spelled from it.
    private let rootPath: String
    /// Every other spelling of the root a reported path may use: FSEvents reports real paths
    /// (`realpath`, `/private/var/...` for a temporary folder, a symlinked root's target).
    private var otherRootSpellings: [String] = []
    private var reportedPaths: Set<String> = []
    private var walkNeeded = true
    private var lastWalkAt: Date?

    init(layout: Layout) {
        self.layout = layout
        // The other spellings touch the filesystem, so they wait for the first walk, which runs
        // on the lister's queue: the monitor builds its lister on the main actor.
        rootPath = Self.trimmed(layout.root.path)
    }

    /// Takes a batch of FSEvents events. Paths outside the root are ignored; lost events, or a
    /// change to the root itself, make the next listing walk the whole tree.
    func note(_ events: [(path: String, flags: UInt32)]) {
        for event in events {
            if event.flags & TranscriptListingInvalidation.lostEventFlags != 0 {
                walkNeeded = true
                continue
            }
            let path = Self.trimmed(event.path)
            if path == rootPath || otherRootSpellings.contains(path) {
                walkNeeded = true
                continue
            }
            guard let local = pathUnderRoot(path) else { continue }
            reportedPaths.insert(local)
        }
    }

    /// Makes the next listing walk the whole tree.
    func invalidate() {
        walkNeeded = true
        reportedPaths.removeAll()
    }

    /// The newest files modified within `maxAgeMinutes`, newest first, at most `limit` of them.
    /// Always fresh `URL`s: a `URL` keeps the resource values it has read, and a reader keyed on
    /// a file's (mtime, size) would never see a reused one change (entry 11, 2026-10-04 addendum).
    func recent(maxAgeMinutes: Int, limit: Int, now: Date) -> [URL] {
        refresh(now: now)
        let cutoff = now.addingTimeInterval(-TimeInterval(maxAgeMinutes * 60))
        return entries
            .filter { $0.value >= cutoff }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { URL(fileURLWithPath: $0.key) }
    }

    /// Brings `entries` up to date: a full walk when one is due, else one look at each reported path.
    func refresh(now: Date) {
        let lifetime = isWatched ? Self.fullWalkInterval : Self.unwatchedLifetime
        let walkDue = walkNeeded || lastWalkAt.map { now < $0 || now.timeIntervalSince($0) >= lifetime } ?? true
        if walkDue {
            walkCount += 1
            walkNeeded = false
            lastWalkAt = now
            reportedPaths.removeAll()
            otherRootSpellings = Self.otherSpellings(of: rootPath, root: layout.root)
            var found: [String: Date] = [:]
            walk(layout.root, path: rootPath, depth: 0, into: &found)
            entries = found
            return
        }
        let paths = reportedPaths.sorted()
        reportedPaths.removeAll()
        for path in paths { look(at: path) }
    }

    // MARK: - Private

    private func look(at path: String) {
        visitCount += 1
        guard let depth = reachableDepth(of: path) else { return }
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]) else {
            // Gone: the file, or a folder and everything the index held under it.
            entries[path] = nil
            removeEntries(under: path)
            return
        }
        if values.isDirectory == true {
            // A folder that appeared or moved in: no event names the files it brought one by one.
            removeEntries(under: path)
            guard layout.descends(url, depth) else { return }
            var found: [String: Date] = [:]
            walk(url, path: path, depth: depth, into: &found)
            entries.merge(found) { _, new in new }
            return
        }
        if layout.includes(url), let mtime = values.contentModificationDate {
            entries[path] = mtime
        } else {
            entries[path] = nil
        }
    }

    /// Walks `directory`, spelled `path` from the root. The enumerator may spell the items it
    /// returns differently (it gives `/private/var/...` for `/var/...`), so each item is keyed by
    /// its last `level` components under `path`.
    private func walk(_ directory: URL, path: String, depth: Int, into found: inout [String: Date]) {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for case let url as URL in enumerator {
            visitCount += 1
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            if values?.isDirectory == true {
                if !layout.descends(url, depth + enumerator.level) { enumerator.skipDescendants() }
                continue
            }
            guard layout.includes(url), let mtime = values?.contentModificationDate else { continue }
            let relative = url.pathComponents.suffix(enumerator.level).joined(separator: "/")
            found[path + "/" + relative] = mtime
        }
    }

    /// The path spelled from `rootPath`, for a path under any spelling of the root.
    private func pathUnderRoot(_ path: String) -> String? {
        if path.hasPrefix(rootPath + "/") { return path }
        for spelling in otherRootSpellings where path.hasPrefix(spelling + "/") {
            return rootPath + path.dropFirst(spelling.count)
        }
        return nil
    }

    private static func otherSpellings(of rootPath: String, root: URL) -> [String] {
        var spellings: [String] = []
        if let real = realpath(rootPath, nil) {
            spellings.append(trimmed(String(cString: real)))
            free(real)
        }
        spellings.append(trimmed(root.resolvingSymlinksInPath().path))
        return spellings.reduce(into: []) { unique, spelling in
            if spelling != rootPath, !unique.contains(spelling) { unique.append(spelling) }
        }
    }

    /// How deep `path` sits below the root, or nil when a walk could never reach it: a hidden
    /// component, or a folder on the way that the layout does not enter.
    private func reachableDepth(of path: String) -> Int? {
        let components = path.dropFirst(rootPath.count + 1).split(separator: "/")
        guard !components.isEmpty, !components.contains(where: { $0.hasPrefix(".") }) else { return nil }
        var ancestor = layout.root
        for (index, component) in components.dropLast().enumerated() {
            ancestor.appendPathComponent(String(component), isDirectory: true)
            guard layout.descends(ancestor, index + 1) else { return nil }
        }
        return components.count
    }

    private func removeEntries(under path: String) {
        let prefix = path + "/"
        guard entries.keys.contains(where: { $0.hasPrefix(prefix) }) else { return }
        entries = entries.filter { !$0.key.hasPrefix(prefix) }
    }

    private static func trimmed(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
