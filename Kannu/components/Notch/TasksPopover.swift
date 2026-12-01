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

import Defaults
import SwiftUI

/// The notch's Tasks popover, opened by `TasksHeaderButton` (the `TimerPopover` pattern):
///
/// - a header with the notch-only filter menu (`TaskSourceMenu`), Refresh with what each source's
///   last sync found, and a Brain glyph that opens Brain › Tasks at Sources;
/// - **Now**: the task being timed, with its live time, Pause and Stop;
/// - **Log time?**: the Time to log cards still asking (`WorklogDraftCard`, the very card Brain
///   shows, so Log goes the same one way it does there);
/// - **Up next**: Add a task… (a local task, at the top of the order, whatever the filter), then
///   the task order narrowed by Show in notch and its Tag filter (`TaskOrdering.viewFilter`), at
///   most `TaskOrdering.upNextLimit` rows, each with its key, title, "42m of 2h" and ▶; or an empty
///   state. While the filter hides a source or picks a tag, one quiet line says "Filtered · Show all";
/// - **Show all in Brain**.
///
/// Live time ticks through a `TimelineView`, once a second, only while the Now card is on screen
/// and running; the manager never publishes every second. Appearing asks each source for a sync
/// only when its last one is stale, and never with the Keychain dialog (`SourceSync.syncIfStale`). This
/// view reads no secret: titles and keys are the sources' own text and render verbatim.
struct TasksPopover: View {
    @ObservedObject private var manager = TasksManager.shared
    @Default(.enableTimerFeature) private var enableTimerFeature
    // Show in notch (`TaskSourceMenu`): what Up next shows, and nothing else.
    @ObservedObject private var preferences = TaskSourcePreferences.shared
    @State private var newTitle = ""
    /// Closes the popover: `TasksHeaderButton` owns whether it is shown.
    let close: () -> Void

    /// Log time? cards shown; the rest wait in Brain › Tasks › Time to log.
    private static let maxCards = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            switch manager.loadState {
            case .loading:
                loadingRow
            case .failed(let reason):
                failureRow(reason)
            case .ready:
                readyContent
            }

            Divider()
                .padding(.horizontal, -8)

            Button("Show all in Brain") { openBrain(.taskList) }
                .buttonStyle(.link)
                .font(SettingsTheme.font(size: 12, weight: .medium))
        }
        .padding(16)
        .frame(width: 320)
        // The header's own font and grey reach into a popover's content; start from the defaults.
        .font(SettingsTheme.font(size: 13))
        .foregroundStyle(.primary)
        .background(
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .cornerRadius(12)
        )
        .onAppear {
            manager.syncAllIfStale()
        }
        // A source's Sync switched on: its first sync, now.
        .onChange(of: manager.syncOnSources) { old, new in
            if !new.subtracting(old).isEmpty { manager.syncAllIfStale() }
        }
    }

    // MARK: - Show in notch

    /// A source that is not connected has no check item in the menu, so its kept tasks always show
    /// (`TaskSourcePreferences.hiddenInNotch`).
    private var isFiltered: Bool { preferences.isNarrowing }

    /// Show in notch and its Tag filter over the connected baseline (`TasksManager.activeTasks`). The
    /// task being timed always passes.
    private var notchFilter: TaskOrdering.Listed {
        TaskOrdering.viewFilter(hidden: preferences.hiddenInNotch, tag: preferences.tagFilter, alwaysListed: manager.timing?.taskID)
    }

    /// The Tag submenu's choices: the tags of every task Show in notch lists, whatever tag is picked,
    /// so a choice never vanishes from its own menu.
    private var tagChoices: [String] {
        TaskFacets.filterTags(in: TaskOrdering.active(manager.activeTasks, listed: TaskOrdering.viewFilter(
            hidden: preferences.hiddenInNotch, alwaysListed: manager.timing?.taskID)))
    }

    /// Show all: every source back in the notch, and no Tag filter.
    private func showAllSources() {
        preferences.showAll()
    }

    /// Closes the popover, then opens Brain › Tasks at `destination`.
    private func openBrain(_ destination: TasksBrainDestination) {
        close()
        destination.open()
    }

    // MARK: - Header

    private var header: some View {
        // Redraws once when a rate limit ends, so Refresh comes back on time; no polling.
        TimelineView(.explicit(rateLimitEnds)) { context in
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tasks")
                        .font(SettingsTheme.font(size: 14, weight: .semibold))
                    ForEach(syncLines(at: context.date), id: \.self) { line in
                        Text(verbatim: line)
                            .font(SettingsTheme.font(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                TaskSourceMenu(openBrain: openBrain, tags: tagChoices)
                if !manager.syncStates.isEmpty {
                    refreshButton(at: context.date)
                }
                Button {
                    openBrain(.sources)
                } label: {
                    Image(systemName: "brain")
                        .imageScale(.large)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Manage tasks in Brain")
                .hoverTooltip(String(localized: "Manage tasks in Brain"), edge: .below)
            }
        }
    }

    private var rateLimitEnds: [Date] {
        TaskSyncSummary.rateLimitEnds(manager.syncStates)
    }

    /// "Jira · Synced 10:42", "GitLab · Offline": one line per source that is synced.
    private func syncLines(at date: Date) -> [String] {
        TaskSyncSummary.lines(manager.syncStates, now: date)
    }

    @ViewBuilder
    private func refreshButton(at date: Date) -> some View {
        if manager.isAnySyncing {
            ProgressView()
                .controlSize(.small)
                .frame(width: 20, height: 20)
        } else {
            // The user asked: each source may ask macOS for its Keychain item, and a source that
            // is off, syncing or rate limited is skipped by the manager.
            Button {
                manager.refreshAll()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.large)
            }
            .buttonStyle(.borderless)
            .disabled(!canRefresh(at: date))
            .accessibilityLabel("Refresh tasks")
            .hoverTooltip(String(localized: "Refresh every source"), edge: .below)
        }
    }

    private func canRefresh(at date: Date) -> Bool {
        TaskSyncSummary.canRefresh(isReady: manager.isReady, manager.syncStates, at: date)
    }

    // MARK: - Loading

    private var loadingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Loading tasks…")
                .font(SettingsTheme.font(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func failureRow(_ reason: String) -> some View {
        Text(verbatim: String(localized: "Couldn't read the task list, so it can't change. \(reason)"))
            .font(SettingsTheme.font(size: 11))
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Ready

    @ViewBuilder
    private var readyContent: some View {
        let timed = timedTask
        let asking = manager.openDrafts.filter(WorklogDrafts.isAskingNow)
        let cards = min(asking.count, Self.maxCards)
        let rows = TaskOrdering.upNextRows(showingNow: timed != nil, cards: cards)
        let shown = TaskOrdering.active(manager.activeTasks, listed: notchFilter)
        let waitingNext = TaskOrdering.upNext(shown, excluding: manager.timing?.taskID, limit: .max)

        if let timed, let timing = manager.timing {
            nowSection(timed, isPaused: timing.isPaused)
        }
        if cards > 0 {
            logTimeSection(asking)
        }
        // Always: Add a task stays whatever the filter shows.
        upNextSection(Array(waitingNext.prefix(rows)), total: waitingNext.count, showsEmptyState: waitingNext.isEmpty && timed == nil)
    }

    private var timedTask: TaskItem? {
        guard let id = manager.timing?.taskID else { return nil }
        return manager.tasks.first { $0.id == id }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(SettingsTheme.font(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    /// The task's short key ("PROJ-123", "app !12", `TaskDetailSummary.shortKey`) over the title;
    /// both verbatim. The raw key ("group/sub/app!12") filled the line before its number.
    private func taskName(_ task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let key = TaskDetailSummary.shortKey(for: task) {
                Text(verbatim: key)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(verbatim: task.title)
                .font(SettingsTheme.font(size: 14, weight: .semibold))
                .lineLimit(2)
        }
    }

    // MARK: - Now

    private func nowSection(_ task: TaskItem, isPaused: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Now")
            VStack(alignment: .leading, spacing: 8) {
                taskName(task)
                if isPaused {
                    nowTime(task, at: Date(), isPaused: true)
                } else {
                    // Once a second, and only while this card is on screen.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        nowTime(task, at: context.date, isPaused: false)
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        if isPaused {
                            manager.resumeTiming()
                        } else {
                            manager.pauseTiming()
                        }
                    } label: {
                        Label(isPaused ? String(localized: "Resume") : String(localized: "Pause"),
                              systemImage: isPaused ? "play.fill" : "pause.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        manager.stopTiming()
                    } label: {
                        Label(String(localized: "Stop"), systemImage: "stop.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TaskGlassBackground(color: manager.color(of: task), base: 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    /// All the time recorded on the task, as a running clock, then "42m of 2h" and "10m over".
    private func nowTime(_ task: TaskItem, at date: Date, isPaused: Bool) -> some View {
        let tracked = manager.trackedSeconds(of: task, now: date)
        // Nil while it would say nothing: the clock beside it already counts the first minute.
        let progress = TaskTimeMath.caption(tracked: tracked, estimate: task.effectiveEstimateSeconds)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: WorkDuration.clock(tracked))
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .foregroundStyle(progress?.over == nil ? Color.primary : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                if let text = progress?.text {
                    Text(verbatim: isPaused ? String(localized: "Paused · \(text)") : text)
                } else if isPaused {
                    Text(verbatim: String(localized: "Paused"))
                }
                if let over = progress?.over {
                    Text(verbatim: String(localized: "\(WorkDuration.format(over)) over"))
                        .foregroundStyle(.orange)
                }
            }
            .font(SettingsTheme.font(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Log time?

    private func logTimeSection(_ asking: [WorklogDraft]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Log time?")
            LogTimeCards(asking: asking, maxCards: Self.maxCards, openBrain: openBrain)
        }
    }

    // MARK: - Up next

    private func upNextSection(_ tasks: [TaskItem], total: Int, showsEmptyState: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle("Up next")
                Spacer(minLength: 0)
                if total > tasks.count {
                    Text(verbatim: String(localized: "\(tasks.count) of \(total)"))
                        .font(SettingsTheme.font(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if isFiltered {
                filteredLine
            }
            addTaskField
            if !enableTimerFeature && !tasks.isEmpty {
                Text("Turn on the timer in Brain to time tasks.")
                    .font(SettingsTheme.font(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsEmptyState {
                emptyState
            }
            ForEach(tasks) { task in
                upNextRow(task)
            }
        }
    }

    /// "Filtered · Show all": Show in notch hides a source or picks a tag. Show all puts every source
    /// back and clears the tag.
    private var filteredLine: some View {
        HStack(spacing: 4) {
            Text("Filtered")
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.secondary)
            Button("Show all", action: showAllSources)
                .buttonStyle(.link)
        }
        .font(SettingsTheme.font(size: 11, weight: .medium))
    }

    /// A local task, added at the top of the order. Return adds it; nothing here sends anything.
    private var addTaskField: some View {
        HStack(spacing: 8) {
            TextField(String(localized: "Add a task…"), text: $newTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit(addTask)
                // `#tag` and `@time` (`TaskQuickAdd`), shown inside the field's end.
                .overlay(alignment: .trailing) {
                    TaskQuickAddChips(text: newTitle, trailingInset: 6)
                        .allowsHitTesting(false)
                }
            Button(action: addTask) {
                Image(systemName: "plus")
                    .imageScale(.large)
            }
            .buttonStyle(.borderless)
            .disabled(!manager.isReady || TaskItem.cleanedTitle(TaskQuickAdd.title(of: newTitle)) == nil)
            .accessibilityLabel("Add task")
            .hoverTooltip(String(localized: "Add to the top"), edge: .above)
        }
    }

    /// The new task is always local, and may lack the tag picked: hidden by either it would vanish as
    /// it is added, so adding one puts Local back in the notch and clears a Tag filter that would hide
    /// it (`TasksManager.showInNotch`, as the timer tab's adds do).
    private func addTask() {
        if let id = manager.addTask(title: newTitle, estimateSeconds: nil) {
            newTitle = ""
            manager.showInNotch(id)
        }
    }

    private func upNextRow(_ task: TaskItem) -> some View {
        let progress = TaskTimeMath.caption(tracked: manager.trackedSeconds(of: task), estimate: task.effectiveEstimateSeconds)
        let caption = [TaskDetailSummary.shortKey(for: task), progress?.text].compactMap { $0 }.joined(separator: " · ")
        let isTicked = manager.doneTicks.isTicked(task.id)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: task.title)
                    .font(SettingsTheme.font(size: 13, weight: .medium))
                    .lineLimit(1)
                (Text(verbatim: caption) + overText(progress?.over))
                    .font(SettingsTheme.font(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // Ticked done and waiting out the undo window.
            .opacity(isTicked ? 0.45 : 1)
            Spacer(minLength: 0)
            // The tick by ▶ itself (David, 2026-10-29), left of it so ▶ keeps its place in every
            // row; apart enough that neither is clicked for the other.
            HStack(spacing: 6) {
                if TaskDoneTicks.canTick(task) {
                    TaskDoneTick(title: task.title, isTicked: isTicked, isEnabled: manager.isReady) {
                        manager.toggleDone(task.id)
                    }
                }
                Button {
                    manager.start(task.id)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(6)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!enableTimerFeature || !manager.isReady)
                .accessibilityLabel(Text(verbatim: String(localized: "Start timing \(task.title)")))
                .hoverTooltip(String(localized: "Start timing"), edge: .above)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(TaskGlassBackground(color: manager.color(of: task)))
    }

    /// " · 10m over", in orange, once a task is a minute or more past its estimate.
    private func overText(_ over: Int?) -> Text {
        guard let over else { return Text(verbatim: "") }
        return Text(verbatim: " · ")
            + Text(verbatim: String(localized: "\(WorkDuration.format(over)) over")).foregroundStyle(.orange)
    }

    private var emptyState: some View {
        let connected = !preferences.connected.isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: emptyTitle(connected: connected))
                .font(SettingsTheme.font(size: 13, weight: .semibold))
            Text(emptyMessage(connected: connected))
                .font(SettingsTheme.font(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !connected {
                Button("Add a source…") { openBrain(.sources) }
                    .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Whether the filter is what empties Up next: it hides a source or picks a tag, and without it an
    /// open task would show. With no open task anywhere the plain empty state is the true one.
    private var filterHidesEveryTask: Bool {
        isFiltered && !TaskOrdering.upNext(manager.activeTasks, excluding: manager.timing?.taskID, limit: 1).isEmpty
    }

    private func emptyTitle(connected: Bool) -> String {
        if filterHidesEveryTask { return String(localized: "Nothing to show") }
        return connected ? String(localized: "Nothing to do") : String(localized: "No tasks yet")
    }

    private func emptyMessage(connected: Bool) -> LocalizedStringKey {
        if filterHidesEveryTask { return "The filter hides every open task." }
        return connected ? "No open tasks. Add one above." : "Add a source in Brain, or add a task above."
    }
}

