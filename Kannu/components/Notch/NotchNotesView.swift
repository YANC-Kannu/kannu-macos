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

import SwiftUI
import Defaults

struct NotchNotesView: View {
    @Environment(\.notchForeground) private var notchForeground
    @EnvironmentObject var vm: KannuViewModel
    @ObservedObject var coordinator = KannuViewCoordinator.shared
    @FocusState private var isFocused: Bool
    @Default(.savedNotes) var savedNotes
    @Default(.clipboardDisplayMode) var clipboardDisplayMode
    @Default(.enableClipboardManager) var enableClipboardManager
    @Default(.enableAppleNotesSync) var enableAppleNotesSync
    @Default(.appleNotesSyncScope) var appleNotesSyncScope
    @Default(.enableWisprFlowMeetings) var enableWisprFlowMeetings
    @Default(.wisprMeetingTags) var wisprMeetingTags
    @Default(.enableNoteColorFiltering) var enableNoteColorFiltering
    @ObservedObject private var wisprMeetings = WisprFlowMeetingsManager.shared

    @State private var selectedNoteId: UUID?
    /// The open note is a Wispr Flow meeting's summary: shown, never saved (`NoteItem.wisprMeetingId`).
    /// Kept as state, not looked up, so a refresh that drops the meeting cannot make it savable.
    @State private var editorIsWisprMeeting = false
    @State private var isEditingNewNote = false
    
    // Editor State
    @State private var editorTitle: String = ""
    @State private var editorContent: String = ""
    @State private var editorImageData: Data? = nil
    @State private var editorColorIndex: Int = 0
    @State private var editorNoteId: UUID?
    /// Made from the clipboard and not saved yet: no autosave, and leaving drops it.
    @State private var editorIsDraft = false
    /// The open note's tags (`NoteTagsRow`), written as they are edited, never as a note opens.
    @State private var editorTags: [String] = []
    /// What is typed in "Add tag" and not added yet: Done, back and the notch closing add it.
    @State private var editorTagDraft = ""
    /// Where the open note's tags are kept, decided as it opens: a saved (or about to be saved) note,
    /// or a Wispr Flow meeting by its meeting id.
    @State private var editorTagTarget: TagTarget = .note(UUID())
    /// The title as the note opened: a `#word` already in it stays in the title (`takeTitleTags`).
    @State private var editorTitleAtOpen = ""
    @State private var autoSaveTask: Task<Void, Never>?
    @State private var scrollSuppressionToken = UUID()
    @State private var isSuppressingScroll = false

    @Default(.enableNotes) var enableNotes
    
    var showSplitView: Bool {
        return enableClipboardManager && clipboardDisplayMode == .separateTab
    }

    var body: some View {
        HStack(spacing: 0) {
            if showSplitView {
                NotchClipboardList()
                    .frame(maxWidth: .infinity)
                
                if enableNotes {
                    Divider()
                        .background(notchForeground.opacity(0.15))
                }
            }
            
            if enableNotes {
                ZStack {
                    if isEditingNewNote || selectedNoteId != nil {
                        NoteEditorView(
                            title: $editorTitle,
                            content: $editorContent,
                            imageData: $editorImageData,
                            colorIndex: $editorColorIndex,
                            onSave: saveNote,
                            onCancel: cancelEdit,
                            isNew: isEditingNewNote,
                            isReadOnly: editorIsReadOnly,
                            onOpenInNotes: openEditorNoteInNotes,
                            onDelete: editorStoredNote == nil ? nil : deleteEditorNote,
                            deletesInAppleNotes: editorDeleteReachesNotes,
                            opensInWisprFlow: editorIsWisprMeeting,
                            tags: editorTags,
                            tagDraft: $editorTagDraft,
                            onTagsEdited: tagsEdited,
                            onCommitTitle: takeTitleTags
                        )
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)))
                    } else {
                        NoteListView(
                            notes: listNotes,
                            // Beside the clipboard a card's title has no room to share with a chip.
                            showsCardTags: !showSplitView,
                            onSelect: selectNote,
                            onCreate: createNote,
                            onDeleteItem: { NotesManager.shared.delete($0) },
                            onClearAll: { NotesManager.shared.clearAll() },
                            onTogglePin: { NotesManager.shared.togglePin($0) },
                            onCreateFromClipboard: createNoteFromClipboard,
                            onSync: {
                                NotesManager.shared.syncWithAppleNotes()
                                WisprFlowMeetingsManager.shared.refresh()
                            }
                        )
                        .transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .leading)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped() // Prevent overflow during transition
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isEditingNewNote)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: selectedNoteId)
                .overlay {
                    // Hidden button for Cmd+V paste listener
                    Button("") {
                        handlePaste()
                    }
                    .keyboardShortcut("v", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(maxHeight: .infinity)
        // List, editor, split view and divider: a vertical scroll anywhere here is the notes', never
        // the notch's close gesture (docs/REGRESSIONS.md entry 21). The hover token is the second
        // guard, and the only one the editor had was none.
        .ownsVerticalScroll()
        .onHover { hovering in
            updateScrollSuppression(for: hovering)
        }
        .onAppear {
            updateLayoutState()
            NotesManager.shared.syncWithAppleNotes()
            WisprFlowMeetingsManager.shared.refresh()
        }
        .onChange(of: enableAppleNotesSync) { _, isEnabled in
            if isEnabled {
                NotesManager.shared.syncWithAppleNotes()
            }
        }
        .onChange(of: enableWisprFlowMeetings) { _, _ in
            // On: read the meetings. Off: empty the list.
            WisprFlowMeetingsManager.shared.refresh()
        }
        .onDisappear {
            updateScrollSuppression(for: false)
            // The notch closing keeps an edit and drops a draft, as "< Notes" does.
            if isEditing && !editorIsDraft {
                commitTagEdits()
                persistNote()
                keepNewNoteInView()
            }
            coordinator.notesLayoutState = .list
        }
        .onChange(of: isEditingNewNote) { _, _ in
            updateLayoutState()
        }
        .onChange(of: selectedNoteId) { _, _ in
            updateLayoutState()
        }
        .onChange(of: enableClipboardManager) { _, _ in
            updateLayoutState()
        }
        .onChange(of: clipboardDisplayMode) { _, _ in
            updateLayoutState()
        }
        .onChange(of: enableNotes) { _, _ in
            updateLayoutState()
        }
        .onChange(of: editorContent) { _, _ in
            scheduleAutoSave()
        }
        .onChange(of: editorTitle) { previous, title in
            // A `#word` leaves the title for the tags once a space typed at the end ends it. Only a space
            // just added at the end: a title that merely ends in one must not take a `#` typed elsewhere
            // in it, or the half-typed word after it.
            if title.count == previous.count + 1, title.hasPrefix(previous), let last = title.last, last.isWhitespace {
                takeTitleTags()
            }
            scheduleAutoSave()
        }
        .onChange(of: editorColorIndex) { _, _ in
            scheduleAutoSave()
        }
    }
    
    // MARK: - Actions

    private var isEditing: Bool { isEditingNewNote || selectedNoteId != nil }

    /// Kannu's notes, then Wispr Flow's meeting summaries while that setting is on, each with the tags
    /// Kannu keeps for it by meeting id. Only the list sees the meetings: every write below goes through
    /// `NotesManager`.
    private var listNotes: [NoteItem] {
        guard enableWisprFlowMeetings else { return savedNotes }
        return savedNotes + wisprMeetings.notes.map { meeting in
            var tagged = meeting
            tagged.tags = wisprMeetingTags[meeting.wisprMeetingId ?? ""] ?? []
            return tagged
        }
    }

    /// Where an open note's tags go.
    private enum TagTarget: Equatable {
        /// A note in `savedNotes`, or one about to be: `setTags` waits for its first save.
        case note(UUID)
        /// A Wispr Flow meeting, by its meeting id (`wisprMeetingTags`).
        case meeting(String)
    }

    /// The notch filter as it applies now, for what "+" starts a note with.
    private var effectiveFilter: NoteFilter {
        NoteFilter.stored.effective(offering: NoteFilter.sourceChoices(listNotes.map(\.filterFacets)),
                                    colorFiltering: enableNoteColorFiltering)
    }

    /// A tag added or removed in the editor, kept at once where the open note's tags live.
    private func tagsEdited(_ tags: [String]) {
        editorTags = tags
        switch editorTagTarget {
        case .note(let id): NotesManager.shared.setTags(tags, forNote: id)
        case .meeting(let meetingId): NotesManager.shared.setTags(tags, forWisprMeeting: meetingId)
        }
    }

    /// What "Add tag" still holds, added as Return would add it, so leaving the editor never loses it.
    private func commitPendingTag() {
        let typed = editorTagDraft
        editorTagDraft = ""
        guard TaskTagEditing.cleaned(typed) != nil else { return }
        let suggestions = TaskTagEditing.suggestions(for: typed, existing: SharedTags.inUse(), current: editorTags)
        guard let pick = TaskTagEditing.returnPick(for: typed, in: suggestions) else { return }
        tagsEdited(TaskTagEditing.adding(pick.tag, to: editorTags))
    }

    /// `#word`s typed into the title since the note opened become tags (`TaskQuickAdd.takingNewTags`):
    /// a space after one, Return, leaving the title, Done, back and the notch closing. Never from the
    /// autosave, which would take "#ac" half typed, and never on a read-only note, whose title is not
    /// a field. A word the title had when it opened stays: Apple Notes' own `#tag`s survive a sync.
    private func takeTitleTags() {
        guard isEditing, !editorIsReadOnly else { return }
        let taken = TaskQuickAdd.takingNewTags(from: editorTitle, openedWith: editorTitleAtOpen,
                                               room: TaskItem.maxTags - editorTags.count)
        guard !taken.tags.isEmpty else { return }
        editorTitle = taken.title
        tagsEdited(TaskItem.cleanedTags(editorTags + taken.tags))
    }

    /// Both before a save: the title's `#word`s, then a tag still being typed.
    private func commitTagEdits() {
        takeTitleTags()
        commitPendingTag()
    }

    /// A note just made never vanishes from the list it was made in: each part of the notch filter it
    /// fails is cleared (`NoteFilter.keeping`). Only for a new note that was saved; not on delete.
    private func keepNewNoteInView() {
        guard isEditingNewNote, let id = editorNoteId, Defaults[.savedNotes].contains(where: { $0.id == id }) else { return }
        let made = NoteFilter.Facets(source: .kannu, tags: editorTags, colorIndex: editorColorIndex)
        // Only parts that apply now: a colour kept while colour filtering is off, or a source not offered,
        // hides nothing, so it stays for when it does.
        NoteFilter.stored = NoteFilter.stored.keeping(made, activeAs: effectiveFilter)
    }

    /// The open note is a Wispr Flow meeting, or was made in Notes while sync reads the whole
    /// account: shown, not edited.
    private var editorIsReadOnly: Bool {
        if editorIsWisprMeeting { return true }
        guard let id = selectedNoteId, let note = savedNotes.first(where: { $0.id == id }) else { return false }
        return note.isReadOnlyMirror(syncEnabled: enableAppleNotesSync, scope: appleNotesSyncScope)
    }

    /// Deleting the open note also moves its original in Notes to Recently Deleted, so the editor's Delete asks
    /// first (`NoteItem.deleteReachesNotes`). A Wispr Flow summary is never deleted from here.
    private var editorDeleteReachesNotes: Bool {
        guard !editorIsWisprMeeting, let id = selectedNoteId,
              let note = savedNotes.first(where: { $0.id == id }) else { return false }
        return note.deleteReachesNotes(syncEnabled: enableAppleNotesSync)
    }

    private func openEditorNoteInNotes() {
        if editorIsWisprMeeting {
            WisprFlowMeetingsManager.shared.openWisprFlow()
            return
        }
        guard let id = selectedNoteId, let note = savedNotes.first(where: { $0.id == id }) else { return }
        NotesManager.shared.openInNotes(note)
    }

    /// The open note as stored. Nil for a draft, or a new note not saved yet: nothing to delete.
    private var editorStoredNote: NoteItem? {
        guard !editorIsDraft, let id = editorNoteId else { return nil }
        return savedNotes.first(where: { $0.id == id })
    }

    /// The editor's trash: the note goes, here and in Notes, and the editor closes without saving
    /// it back.
    private func deleteEditorNote() {
        guard let note = editorStoredNote else { return }
        closeEditor()
        NotesManager.shared.delete(note)
    }

    private func handlePaste() {
        let pasteboard = NSPasteboard.general
        // A read-only note's text and image are not edited here, but its tags are: text goes to the
        // field that has focus ("Add tag"), and nothing else is taken.
        if editorIsReadOnly {
            if pasteboard.string(forType: .string) != nil {
                NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            }
            return
        }
        
        // In the list, a field with focus (the search) takes the paste: a draft is made from the
        // clipboard only when no field has focus.
        if !isEditing, let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return
        }

        // Check for file URLs first (higher quality source than icons)
        if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif"]
            if let firstImageURL = fileURLs.first(where: { imageExtensions.contains($0.pathExtension.lowercased()) }),
               let imageData = try? Data(contentsOf: firstImageURL) {
                updateImageData(imageData)
                return
            }
        }
        
        // Then direct image data
        if let tiffData = pasteboard.data(forType: .tiff) {
            updateImageData(tiffData)
            return
        } else if let pngData = pasteboard.data(forType: .png) {
            updateImageData(pngData)
            return
        }
        
        // Handle text paste
        if let text = pasteboard.string(forType: .string) {
            if isEditing {
                // The shortcut is intercepted here, so hand the paste to whichever field has focus:
                // it lands at the cursor, in the title or the text. Only with no field focused does
                // it go to the end of the text.
                if !NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) {
                    editorContent.append(text)
                }
            } else {
                // Not in editor: a draft of a new note with the pasted text
                createDraft(content: text)
            }
        }
    }

    private func updateImageData(_ data: Data) {
        withAnimation {
            if isEditing {
                editorImageData = data
            } else {
                // If not editing, a draft of a new note with this image
                createDraft(content: "", imageData: data)
            }
        }
    }

    /// A note made from the clipboard (the button, or Cmd+V in the list) is a draft: nothing is saved
    /// until Done, and going back or closing the notch drops it.
    private func createDraft(content: String, imageData: Data? = nil) {
        editorTitle = ""
        editorContent = content
        editorImageData = imageData
        editorColorIndex = effectiveFilter.newNoteColorIndex ?? 0
        editorNoteId = UUID()
        editorIsDraft = true
        editorIsWisprMeeting = false
        openTags(of: nil)
        isEditingNewNote = true
    }
    
    private func createNote() {
        editorTitle = ""
        editorContent = ""
        editorImageData = nil
        editorColorIndex = effectiveFilter.newNoteColorIndex ?? 0 // Yellow, or the colour filtered on
        editorNoteId = UUID()
        editorIsDraft = false
        editorIsWisprMeeting = false
        openTags(of: nil)
        isEditingNewNote = true
    }
    
    private func selectNote(_ note: NoteItem) {
        editorTitle = note.title
        editorContent = note.content
        editorImageData = note.getImageData() // Load from disk
        editorColorIndex = note.colorIndex
        editorNoteId = note.id
        editorIsDraft = false
        editorIsWisprMeeting = note.isWisprMeeting
        openTags(of: note)
        selectedNoteId = note.id
        isEditingNewNote = false
    }

    /// The tag state for a note opening, `nil` for a new one: it starts with the tag filtered on, so it
    /// is listed. Writes nothing: only an edit does (`tagsEdited`).
    private func openTags(of note: NoteItem?) {
        editorTagDraft = ""
        editorTitleAtOpen = note?.title ?? ""
        if let note {
            editorTags = note.tags
            editorTagTarget = note.wisprMeetingId.map(TagTarget.meeting) ?? .note(note.id)
        } else {
            editorTags = effectiveFilter.newNoteTags
            editorTagTarget = .note(editorNoteId ?? UUID())
        }
    }

    /// Saves the editor's note. `NotesManager` writes nothing when nothing changed, so opening a note
    /// and going back no longer moves it to the top of the list. A Wispr Flow meeting is never saved:
    /// its id is not in `savedNotes`, so a save would store it as a new note of Kannu's.
    private func persistNote() {
        guard let id = editorNoteId, !editorIsWisprMeeting else { return }
        NotesManager.shared.save(NotesManager.Draft(
            id: id,
            title: editorTitle,
            content: editorContent,
            imageData: editorImageData,
            colorIndex: editorColorIndex
        ))
        // A new note's tags, once its first save has made it; no change for one already saved.
        NotesManager.shared.setTags(editorTags, forNote: id)
    }

    private func scheduleAutoSave() {
        guard isEditing, !editorIsDraft, !editorIsWisprMeeting else { return }

        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                persistNote()
            }
        }
    }

    /// Done: the one way a draft is saved.
    private func saveNote() {
        commitTagEdits()
        persistNote()
        keepNewNoteInView()
        closeEditor()
    }

    /// "< Notes": an edit is kept, a draft is dropped.
    private func cancelEdit() {
        if !editorIsDraft {
            commitTagEdits()
            persistNote()
            keepNewNoteInView()
        }
        closeEditor()
    }
    
    private func createNoteFromClipboard() {
        let pasteboard = NSPasteboard.general
        
        // Priority 1: Check for real image files (highest quality)
        if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            let imageExtensions = ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif"]
            if let firstImageURL = fileURLs.first(where: { imageExtensions.contains($0.pathExtension.lowercased()) }),
               let imageData = try? Data(contentsOf: firstImageURL) {
                createDraft(content: "", imageData: imageData)
                return
            }
        }
        
        // Priority 2: Direct image data
        if let tiffData = pasteboard.data(forType: .tiff) {
            createDraft(content: "", imageData: tiffData)
            return
        } else if let pngData = pasteboard.data(forType: .png) {
            createDraft(content: "", imageData: pngData)
            return
        }
        
        if let text = pasteboard.string(forType: .string) {
            createDraft(content: text)
        }
    }
    
    private func closeEditor() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
        isEditingNewNote = false
        selectedNoteId = nil
        editorIsDraft = false
        editorIsWisprMeeting = false
        // Tiny delay to clear state after animation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            editorTitle = ""
            editorContent = ""
        }
        updateLayoutState()
    }

    private func updateScrollSuppression(for hovering: Bool) {
        guard hovering != isSuppressingScroll else { return }
        isSuppressingScroll = hovering
        vm.setScrollGestureSuppression(hovering, token: scrollSuppressionToken)
    }

    private func updateLayoutState() {
        let newState: NotesLayoutState
        if enableNotes && (isEditingNewNote || selectedNoteId != nil) {
            newState = .editor
        } else if showSplitView {
            newState = .split
        } else {
            newState = .list
        }

        if coordinator.notesLayoutState != newState {
            coordinator.notesLayoutState = newState
        }
    }
}

// MARK: - Subviews

struct NotchClipboardList: View {
    @Environment(\.notchFill) private var notchFill
    @Environment(\.notchForeground) private var notchForeground
    @EnvironmentObject var vm: KannuViewModel
    @ObservedObject var clipboardManager = ClipboardManager.shared
    @State private var hoveredItemId: UUID?
    @State private var justCopiedId: UUID?
    @State private var suppressionToken = UUID()
    @State private var isSuppressing = false
    @State private var showClearHistoryAlert = false
    @State private var autoCloseToken = UUID()
    /// Whether the list has scrolled past its first row (`SideListEdgeFades`).
    @State private var isScrolled = false
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Clipboard")
                    .font(SettingsTheme.font(size: NotchMetrics.titleSize, weight: .semibold))
                    .foregroundStyle(notchForeground)
                
                Spacer()
                
                if !clipboardManager.clipboardHistory.isEmpty {
                    // A plain neutral glyph, as the Notes header's: the alert it opens is where
                    // Clear History is red (docs/NOTCH-DESIGN.md, rules 1 and 2).
                    Button(action: { showClearHistoryAlert = true }) {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(notchForeground.opacity(0.55))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hoverTooltip(String(localized: "Clear History"), edge: .below)
                    .accessibilityLabel(String(localized: "Clear History"))
                }
            }
            .padding(.horizontal, NotchMetrics.tabInset)
            .padding(.top, 12)
            .padding(.bottom, 12)
            
            if clipboardManager.clipboardHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary.opacity(0.3))
                    Text("No copies yet")
                        .font(SettingsTheme.font(size: NotchMetrics.titleSize, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("Copy text to see it here")
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                        .foregroundStyle(.secondary.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 30) // Add padding so it's not touching header
            } else {
                ZStack {
                    ScrollView {
                        LazyVStack(spacing: 4) { // Tighter spacing
                            ForEach(clipboardManager.clipboardHistory) { item in
                                NotchClipboardItemRow(
                                    item: item,
                                    isHovered: hoveredItemId == item.id,
                                    justCopied: justCopiedId == item.id
                                )
                                .contentShape(Rectangle())
                                .onHover { isHovered in
                                    hoveredItemId = isHovered ? item.id : nil
                                }
                                .onTapGesture {
                                    clipboardManager.copyToClipboard(item)
                                    withAnimation {
                                        justCopiedId = item.id
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        if justCopiedId == item.id {
                                            withAnimation {
                                                justCopiedId = nil
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, NotchMetrics.tabInset - 8)
                        .padding(.bottom, 20)
                        .sideListOffsetProbe()
                    }
                    .sideListScrollTracking(isScrolled: $isScrolled)

                    // The top fade only once rows have scrolled under it (the Notes list's rule).
                    SideListEdgeFades(showsTop: isScrolled)
                }
            }
        }
        .frame(maxHeight: .infinity)
        // The same smooth surface as the Notes list beside it.
        .background(
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius, style: .continuous)
                .fill(notchFill ?? (colorScheme == .dark ? Color.black : Color.white))
        )
        .onHover { hovering in
            updateSuppression(for: hovering)
        }
        .onDisappear {
            updateSuppression(for: false)
        }
        .alert("Clear Clipboard History?", isPresented: $showClearHistoryAlert) {
            Button("Clear History", role: .destructive) {
                clipboardManager.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every saved clipboard item from the notch tab.")
        }
        .onChange(of: showClearHistoryAlert) { _, isShowing in
            vm.setAutoCloseSuppression(isShowing, token: autoCloseToken)
        }
        .onAppear {
            if !clipboardManager.isMonitoring {
                clipboardManager.startMonitoring()
            }
        }
    }

    private func updateSuppression(for hovering: Bool) {
        guard hovering != isSuppressing else { return }
        isSuppressing = hovering
        vm.setScrollGestureSuppression(hovering, token: suppressionToken)
    }
}

struct NotchClipboardItemRow: View {
    @Environment(\.notchForeground) private var notchForeground
    let item: ClipboardItem
    let isHovered: Bool
    let justCopied: Bool
    
    var body: some View {
        HStack(spacing: 12) {
            if item.type == .image, let data = item.getImageData(), let nsImage = NSImage(data: data) {
                 Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(notchForeground.opacity(0.1), lineWidth: 0.5))
            } else {
                Image(systemName: justCopied ? "checkmark.circle.fill" : item.type.icon)
                    .font(.system(size: 14))
                    .foregroundColor(justCopied ? .green : .blue)
                    .frame(width: 20)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(item.preview)
                    .font(SettingsTheme.font(size: NotchMetrics.rowTitleSize))
                    .foregroundStyle(notchForeground)
                    .lineLimit(1)
                
                HStack {
                    Text(item.type.displayName)
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(timeAgoString(from: item.timestamp))
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        // Flat: a row shows a surface only under the pointer (docs/NOTCH-DESIGN.md, "surfaces are flat").
        .background(
            RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius, style: .continuous)
                .fill(notchForeground.opacity(isHovered ? 0.06 : 0))
        )
    }
    
    private func timeAgoString(from date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return String(localized: "Just now") }
        if interval < 3600 { return String(localized: "\(Int(interval/60))m") }
        return String(localized: "\(Int(interval/3600))h")
    }
}


struct NoteListView: View {
    @Environment(\.notchFill) private var notchFill
    @Environment(\.notchForeground) private var notchForeground
    @EnvironmentObject var vm: KannuViewModel
    @ObservedObject private var appleNotesSync = AppleNotesSyncManager.shared
    let notes: [NoteItem]
    /// Cards show "#first +N" after the title; not in split view, where a card is too narrow.
    var showsCardTags = true
    let onSelect: (NoteItem) -> Void
    let onCreate: () -> Void
    let onDeleteItem: (NoteItem) -> Void
    let onClearAll: () -> Void
    let onTogglePin: (NoteItem) -> Void
    let onCreateFromClipboard: () -> Void
    let onSync: () -> Void

    @Default(.enableNoteSearch) var enableNoteSearch
    @Default(.enableNoteColorFiltering) var enableNoteColorFiltering
    @Default(.enableCreateFromClipboard) var enableCreateFromClipboard
    @Default(.enableAppleNotesSync) var enableAppleNotesSync
    @Default(.appleNotesSyncScope) var appleNotesSyncScope
    /// The filter, kept so the list comes back filtered after a note, a close or a relaunch (`NoteFilter`).
    @Default(.notesNotchSourceFilter) var sourceFilter
    @Default(.notesNotchTagFilter) var tagFilter
    @Default(.notesNotchColorFilter) var colorFilter
    
    @State private var searchText = ""
    @State private var isSearchExpanded = false
    @State private var suppressionToken = UUID()
    @State private var isSuppressing = false
    @State private var showClearNotesAlert = false
    @State private var autoCloseToken = UUID()
    /// The note whose preview is open beside the list (`NotePreviewSelection`); nil is the full list.
    @State private var openNoteID: UUID?
    /// A note made in Apple Notes waiting for its delete to be confirmed, from its row or its preview.
    @State private var noteAwaitingDelete: NoteItem?
    @State private var deleteHoldToken = UUID()
    /// Whether the list has scrolled past its first row (`SideListEdgeFades`).
    @State private var isListScrolled = false
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// What the filter reads from each listed note, once per redraw.
    private var facets: [NoteFilter.Facets] { notes.map(\.filterFacets) }

    /// The kept filter as it applies now: a source not offered is every source, and the colour sleeps
    /// while colour filtering is off (`NoteFilter.effective`).
    private func effective(offering sources: [NoteSource]) -> NoteFilter {
        NoteFilter(source: sourceFilter, tag: tagFilter, colorIndex: colorFilter)
            .effective(offering: sources, colorFiltering: enableNoteColorFiltering)
    }

    func sortedNotes(_ filter: NoteFilter) -> [NoteItem] {
        let searched = searchText.isEmpty ? notes : notes.filter { 
            $0.title.localizedCaseInsensitiveContains(searchText) || 
            $0.content.localizedCaseInsensitiveContains(searchText)
        }
        // A Wispr Flow meeting has no colour of its own, so no colour filter shows it.
        let filtered = filter.isNarrowing ? searched.filter { filter.matches($0.filterFacets) } : searched
        
        return filtered.sorted { 
            if $0.isPinned != $1.isPinned {
                return $0.isPinned
            }
            return $0.modificationDate > $1.modificationDate
        }
    }

    /// The notes stored in Kannu: what Clear Notes reaches. Wispr Flow's meetings are only shown.
    private var storedNotes: [NoteItem] { notes.filter { !$0.isWisprMeeting } }

    /// The note's tags for its card, the one filtered on first, so the chip shown is that tag.
    private func chipTags(_ note: NoteItem, _ filter: NoteFilter) -> [String] {
        filter.tag == TaskFacets.anyTag ? note.tags : TaskTagEditing.movingToFront(filter.tag, in: note.tags)
    }

    /// Show all: every source, tag and colour.
    private func showAll() {
        NoteFilter.stored = .all
    }

    /// "Filtered · Show all", while the filter narrows the list, so nothing seems missing (the Tasks
    /// popover's line). On its own line: in split view the header has no room for it.
    private var filteredLine: some View {
        HStack(spacing: 4) {
            Text("Filtered")
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.secondary)
            Button(String(localized: "Show all"), action: showAll)
                .buttonStyle(.link)
        }
        .font(SettingsTheme.font(size: NotchMetrics.captionSize, weight: .medium))
        .fixedSize()
    }

    /// Search, in the header line itself: the magnifier becomes this field, so there is one search
    /// control, never a glyph and a bar. Its × clears the text, or closes the field when it is empty.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("Search notes...", text: $searchText)
                .textFieldStyle(.plain)
                .font(SettingsTheme.font(size: NotchMetrics.rowTitleSize))
                .focused($searchFocused)
                .onExitCommand(perform: closeSearch)
            Button {
                if searchText.isEmpty { closeSearch() } else { searchText = "" }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverTooltip(String(localized: "Clear Search"), edge: .below)
            .accessibilityLabel(String(localized: "Clear Search"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 3)
        .frame(height: 24)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius, style: .continuous).fill(notchForeground.opacity(0.07)))
    }

    private func openSearch() {
        if reduceMotion {
            isSearchExpanded = true
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { isSearchExpanded = true }
        }
        // After the field exists: focusing it in the same update finds nothing to focus.
        DispatchQueue.main.async { searchFocused = true }
    }

    private func closeSearch() {
        searchFocused = false
        searchText = ""
        if reduceMotion {
            isSearchExpanded = false
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { isSearchExpanded = false }
        }
    }

    /// The note's own page in Brain, and the notch out of the way. A one-shot request opens the page
    /// (`SettingsHighlightCoordinator.requestNote`), not the link's highlight, so a later visit opens on the list.
    private func openInBrain(_ note: NoteItem) {
        SettingsWindowController.shared.showWindow()
        SettingsHighlightCoordinator.shared.requestNote(note.id)
        vm.close()
    }

    /// Why the list is empty: no notes at all, a search, or the filter.
    private func emptyState(_ filter: NoteFilter) -> (symbol: String, text: String) {
        if notes.isEmpty { return ("note.text", String(localized: "No notes yet")) }
        if !searchText.isEmpty { return ("magnifyingglass", String(localized: "No results found")) }
        if filter.isNarrowing { return ("line.3.horizontal.decrease", String(localized: "No notes match the filter")) }
        return ("note.text", String(localized: "No notes yet"))
    }

    var body: some View {
        let facets = facets
        let sources = NoteFilter.sourceChoices(facets)
        let filter = effective(offering: sources)
        let tagChoices = filter.tagChoices(facets)
        let sortedNotes = sortedNotes(filter)
        // Something to pick, or a filter to clear.
        // Create from Clipboard and Clear Notes live in the menu too, so it shows for them as well.
        let showsFilterMenu = !sources.isEmpty || !tagChoices.isEmpty
            || (enableNoteColorFiltering && !notes.isEmpty) || filter.isNarrowing
            || enableCreateFromClipboard || !storedNotes.isEmpty
        let openNote = NotePreviewSelection.listed(openNoteID, in: sortedNotes.map(\.id))
            .flatMap { id in sortedNotes.first { $0.id == id } }
        return VStack(spacing: 0) {
            // Header. The "+" is the panel's one filled control and stands alone at the header's right end, the
            // top-right power point of the panel's golden triangle; the rest are plain glyphs grouped before it, and
            // nothing in the header is red or yellow, which in the notch mean an agent stopped or needs input.
            HStack(spacing: 8) {
                Text("Notes")
                    .font(SettingsTheme.font(size: NotchMetrics.titleSize, weight: .semibold))
                    .foregroundStyle(notchForeground)

                if enableAppleNotesSync {
                    // The sync's state and its button in one: the Apple logo, or the arrows turning while it runs.
                    Button(action: onSync) {
                        Image(systemName: appleNotesSync.isSyncing ? "arrow.triangle.2.circlepath" : "apple.logo")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(appleNotesSync.isSyncing ? SettingsTheme.accent : notchForeground.opacity(0.45))
                            .rotationEffect(.degrees(appleNotesSync.isSyncing ? 360 : 0))
                            .animation(
                                appleNotesSync.isSyncing
                                    ? .linear(duration: 1).repeatForever(autoreverses: false)
                                    : .default,
                                value: appleNotesSync.isSyncing
                            )
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(appleNotesSync.isSyncing)
                    .hoverTooltip(String(localized: "Sync with Apple Notes"), edge: .below)
                    .accessibilityLabel(String(localized: "Sync with Apple Notes"))
                }

                // Beside the title while the tab is the notes' alone; beside the Clipboard list the header is
                // half as wide, and the words keep a line of their own below.
                if filter.isNarrowing && showsCardTags {
                    filteredLine
                }

                if showsSearchField {
                    searchField
                } else {
                    Spacer(minLength: 0)
                }

                HStack(spacing: 2) {
                    // First: it comes and goes, and pushes nothing to its right.
                    if showsFilterMenu {
                        NoteFilterMenu(
                            sources: sources,
                            tags: tagChoices,
                            showsColors: enableNoteColorFiltering,
                            isNarrowing: filter.isNarrowing,
                            source: Binding(get: { filter.source }, set: { sourceFilter = $0 }),
                            tag: Binding(get: { filter.tag }, set: { tagFilter = $0 }),
                            colorIndex: Binding(get: { filter.colorIndex }, set: { colorFilter = $0 }),
                            showAll: showAll,
                            createFromClipboard: enableCreateFromClipboard ? onCreateFromClipboard : nil,
                            clearNotes: storedNotes.isEmpty ? nil : { showClearNotesAlert = true }
                        )
                    }

                    // The glyph while search is closed; open, it is the field in this same line.
                    if enableNoteSearch && !notes.isEmpty && !showsSearchField {
                        Button(action: openSearch) {
                            headerGlyph("magnifyingglass")
                        }
                        .buttonStyle(PlainButtonStyle())
                        .hoverTooltip(String(localized: "Search Notes"), edge: .below)
                        .accessibilityLabel(String(localized: "Search Notes"))
                    }
                }

                Button(action: onCreate) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 14, height: 14)
                        .foregroundStyle(notchFill ?? .black)
                        .padding(4)
                        .background(notchForeground.opacity(0.9))
                        .clipShape(Circle())
                }
                .buttonStyle(PlainButtonStyle())
                .hoverTooltip(String(localized: "New Note"), edge: .below)
                .accessibilityLabel(String(localized: "New Note"))
            }
            .padding(.horizontal, 16) // Reduced from 20
            .padding(.top, 8)
            .padding(.bottom, 6)

            if filter.isNarrowing && !showsCardTags {
                HStack(spacing: 0) {
                    filteredLine
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }

            if sortedNotes.isEmpty {
                let empty = emptyState(filter)
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: empty.symbol)
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary.opacity(0.4))
                        Text(empty.text)
                            .font(SettingsTheme.font(size: NotchMetrics.rowTitleSize, weight: .medium))
                            .foregroundStyle(.secondary.opacity(0.8))
                    }
                    .padding(.top, 10)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { area in
                    HStack(spacing: 0) {
                        noteList(sortedNotes, filter: filter, openID: openNote?.id)
                            .frame(width: openNote == nil ? area.size.width
                                   : (area.size.width * NoteListMetrics.listShare).rounded(.down))
                        if let openNote {
                            Rectangle()
                                .fill(notchForeground.opacity(0.1))
                                .frame(width: 0.5)
                                .padding(.vertical, 4)
                            NotePreviewPane(
                                note: openNote,
                                tags: chipTags(openNote, filter),
                                onClose: { setOpenNote(nil) },
                                onEdit: { onSelect(openNote) },
                                onOpenInBrain: { openInBrain(openNote) },
                                onTogglePin: { onTogglePin(openNote) },
                                onDelete: { requestDelete(openNote) }
                            )
                            .id(openNote.id)
                            .transition(.opacity)
                        }
                    }
                }
                .onExitCommand { setOpenNote(nil) }
            }
        }
        .frame(maxHeight: .infinity)
        // One smooth surface under the whole list (docs/NOTCH-DESIGN.md, "surfaces are flat"): the
        // notch's own fill, so over a plain notch nothing shows, and over a skin the notes sit on a
        // calm panel with the skin left to the header and the margins. Dark under light text, light
        // under dark text.
        .background(
            RoundedRectangle(cornerRadius: NotchMetrics.cardRadius, style: .continuous)
                .fill(notchFill ?? (colorScheme == .dark ? Color.black : Color.white))
        )
        .onHover { hovering in
            updateSuppression(for: hovering)
        }
        .onDisappear {
            updateSuppression(for: false)
            vm.setAutoCloseSuppression(false, token: deleteHoldToken)
        }
        // A note the results no longer hold closes its preview for good: a search that hides it, cleared
        // again, shows the list, not that note (`NotePreviewSelection.listed`).
        .onChange(of: sortedNotes.map(\.id)) { _, ids in
            if openNoteID != nil, NotePreviewSelection.listed(openNoteID, in: ids) == nil { setOpenNote(nil) }
        }
        // One confirmation for a note made in Apple Notes, whether its row or its preview asked. On the
        // list, not on a hover-only button, which goes away with the pointer and would take the alert.
        .alert("Delete This Note?", isPresented: Binding(get: { noteAwaitingDelete != nil },
                                                          set: { if !$0 { noteAwaitingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let note = noteAwaitingDelete { onDeleteItem(note) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It was made in Apple Notes, and it also moves to Recently Deleted there.")
        }
        .onChange(of: noteAwaitingDelete?.id) { _, id in
            vm.setAutoCloseSuppression(id != nil, token: deleteHoldToken)
        }
        // Left empty, the search field goes back to being the glyph.
        .onChange(of: searchFocused) { _, focused in
            if !focused, searchText.isEmpty, isSearchExpanded { closeSearch() }
        }
        .alert("Delete All Notes?", isPresented: $showClearNotesAlert) {
            Button("Delete", role: .destructive) {
                onClearAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearNotesMessage)
        }
        .onChange(of: showClearNotesAlert) { _, isShowing in
            vm.setAutoCloseSuppression(isShowing, token: autoCloseToken)
        }
    }

    /// Search shows as the field: it is on, it was opened, and there is something to search.
    private var showsSearchField: Bool {
        enableNoteSearch && isSearchExpanded && !notes.isEmpty
    }

    /// The notes, one flat line each with a hairline between, never boxes. The top fade shows only once
    /// rows have scrolled under it; at rest it darkened the first row, which read as a stray shadow.
    private func noteList(_ notes: [NoteItem], filter: NoteFilter, openID: UUID?) -> some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                        VStack(spacing: 0) {
                            if index > 0 {
                                Rectangle()
                                    .fill(notchForeground.opacity(0.07))
                                    .frame(height: 0.5)
                                    .padding(.horizontal, NoteListMetrics.rowInset)
                            }
                            NoteRow(
                                note: note,
                                isOpen: note.id == openID,
                                isNarrow: openID != nil,
                                tags: showsCardTags ? chipTags(note, filter) : [],
                                onOpen: { setOpenNote(NotePreviewSelection.afterClick(on: note.id, open: openID)) },
                                onEdit: { onSelect(note) },
                                onOpenInBrain: { openInBrain(note) },
                                onDelete: { requestDelete(note) },
                                onTogglePin: { onTogglePin(note) }
                            )
                        }
                    }
                }
                .padding(.horizontal, NotchMetrics.tabInset - NoteListMetrics.rowInset)
                .padding(.bottom, 16)
                .sideListOffsetProbe()
            }
            .sideListScrollTracking(isScrolled: $isListScrolled)

            SideListEdgeFades(showsTop: isListScrolled)
        }
    }

    /// Opens a note's preview beside the list, switches it, or closes it (nil).
    private func setOpenNote(_ id: UUID?) {
        if reduceMotion {
            openNoteID = id
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { openNoteID = id }
        }
    }

    /// Delete from a row or the preview: at once, or after the confirmation for a note that also
    /// leaves Apple Notes.
    private func requestDelete(_ note: NoteItem) {
        if note.deleteReachesNotes(syncEnabled: enableAppleNotesSync) {
            noteAwaitingDelete = note
        } else {
            onDeleteItem(note)
        }
    }

    /// A secondary header control: a plain glyph, no circle, so only "+" reads as a button from across the panel.
    private func headerGlyph(_ systemName: String, weight: Font.Weight = .medium, tint: Color? = nil) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: weight))
            .foregroundStyle(tint ?? notchForeground.opacity(0.55))
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }

    private func updateSuppression(for hovering: Bool) {
        guard hovering != isSuppressing else { return }
        isSuppressing = hovering
        vm.setScrollGestureSuppression(hovering, token: suppressionToken)
    }

    /// Says what Clear Notes reaches: synced notes go to Notes' Recently Deleted too, and notes made in
    /// Notes (shown read-only) stay.
    private var clearNotesMessage: String {
        let counts = NotesManager.shared.clearAllCounts()
        var message = String(localized: "This permanently removes \(counts.removed) notes and their attachments.")
        if counts.inAppleNotes > 0 {
            message += " " + String(localized: "\(counts.inAppleNotes) of them also move to Recently Deleted in Apple Notes.")
        }
        if counts.removed < storedNotes.count {
            message += " " + String(localized: "Notes made in Apple Notes stay.")
        }
        return message
    }
}

/// The list's own sizes; the shared ones are `NotchMetrics`.
private enum NoteListMetrics {
    static let rowHeight: CGFloat = 30
    /// A row's content, in from the row's own edges; the hover highlight fills the row.
    static let rowInset: CGFloat = 8
    /// The list's share of the tab while a note's preview is open.
    static let listShare: CGFloat = 0.4
    static let tagMaxWidth: CGFloat = 120
    /// Room for the three hover glyphs, kept whatever the row's end shows, so nothing shifts.
    static let trailingWidth: CGFloat = 66
    static let glyphSize: CGFloat = 22
}

/// "Just now", "5m", "3h", or a date.
private func noteTimeAgo(_ date: Date) -> String {
    let interval = Date().timeIntervalSince(date)
    if interval < 60 { return String(localized: "Just now") }
    if interval < 3600 { return String(localized: "\(Int(interval/60))m") }
    if interval < 86400 { return String(localized: "\(Int(interval/3600))h") }
    return date.formatted(.dateTime.day().month())
}

/// The note's text, and its image if it has one, on the pasteboard.
private func copyToPasteboard(_ note: NoteItem) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(note.content, forType: .string)
    if let imageData = note.getImageData(), let tiffData = NSImage(data: imageData)?.tiffRepresentation {
        pasteboard.setData(tiffData, forType: .tiff)
    }
}

/// A plain glyph for a row's or the preview's action: no circle, no capsule, no shadow.
private struct NoteActionGlyph: View {
    @Environment(\.notchForeground) private var notchForeground
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(notchForeground.opacity(0.6))
            .frame(width: NoteListMetrics.glyphSize, height: NoteListMetrics.glyphSize)
            .contentShape(Rectangle())
    }
}

/// One note in the notch's list: a single flat line. Its colour is a dot, its title leads, its preview
/// takes the room left, then its first tag and its time. A click opens the note's preview beside the
/// list; a double click goes to the editor. While the pointer is on the row its time gives way to pin,
/// copy and delete. Beside an open preview the row is its dot and title alone.
struct NoteRow: View {
    @Environment(\.notchForeground) private var notchForeground
    let note: NoteItem
    /// The row of the note the preview shows.
    var isOpen = false
    /// Beside the preview: the dot and the title only.
    var isNarrow = false
    /// The note's tags, the one filtered on first.
    var tags: [String] = []
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onOpenInBrain: () -> Void
    let onDelete: () -> Void
    let onTogglePin: () -> Void
    @State private var isHovered = false
    @State private var isCopied = false
    @Default(.enableNotePinning) var enableNotePinning

    private var pinTooltip: String {
        note.isPinned ? String(localized: "Unpin Note") : String(localized: "Pin Note")
    }

    /// A note left as "Untitled Note" shows its first line instead (`NoteDisplayText`).
    private var shownTitle: String {
        NoteDisplayText.title(title: note.title, content: note.content, untitled: String(localized: "Untitled Note"))
    }

    /// The text after that title, without a first line that only says the title again.
    private var shownPreview: String {
        NoteDisplayText.preview(title: shownTitle, content: note.content)
    }

    var body: some View {
        HStack(spacing: 10) {
            marker
            Text(shownTitle)
                .font(SettingsTheme.font(size: NotchMetrics.rowTitleSize, weight: .semibold))
                .foregroundStyle(notchForeground)
                .lineLimit(1)
                .layoutPriority(1)
            if isNarrow {
                Spacer(minLength: 0)
            } else {
                Text(shownPreview)
                    .font(SettingsTheme.font(size: NotchMetrics.captionSize))
                    .foregroundStyle(notchForeground.opacity(0.5))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let first = tags.first {
                    Text(verbatim: tags.count > 1 ? "#\(first) +\(tags.count - 1)" : "#\(first)")
                        .font(SettingsTheme.font(size: NotchMetrics.labelSize, weight: .medium))
                        .foregroundStyle(notchForeground.opacity(0.55))
                        .lineLimit(1)
                        .frame(maxWidth: NoteListMetrics.tagMaxWidth, alignment: .trailing)
                        .accessibilityLabel(Text(verbatim: tags.map { "#\($0)" }.joined(separator: ", ")))
                }
                trailing
                    .frame(width: NoteListMetrics.trailingWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, NoteListMetrics.rowInset)
        .frame(height: NoteListMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius, style: .continuous)
                .fill(notchForeground.opacity(isOpen ? 0.12 : (isHovered ? 0.06 : 0)))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .simultaneousGesture(TapGesture(count: 2).onEnded(onEdit))
        .onHover { isHovered = $0 }
        // Everything a note can do, without opening its preview first.
        .contextMenu {
            // A Wispr Flow summary is shown, never saved, so Brain has no page for it.
            if !note.isWisprMeeting {
                Button(String(localized: "Open in Brain"), action: onOpenInBrain)
            }
            Button(String(localized: "Edit"), action: onEdit)
            Divider()
            if enableNotePinning && !note.isWisprMeeting {
                Button(pinTooltip, action: onTogglePin)
            }
            Button(String(localized: "Copy")) { copyToPasteboard(note) }
            if !note.isWisprMeeting {
                Divider()
                Button(String(localized: "Delete Note"), role: .destructive, action: onDelete)
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(verbatim: String(localized: "Preview")))
    }

    /// The note's colour as a dot, or a Wispr Flow meeting's waveform, which has no colour of its own.
    @ViewBuilder
    private var marker: some View {
        if note.isWisprMeeting {
            Image(systemName: "waveform")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(notchForeground.opacity(0.55))
                .frame(width: 7)
                .accessibilityLabel(String(localized: "From Wispr Flow"))
        } else {
            Circle()
                .fill(note.color)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
    }

    /// The row's end: its actions while hovered, else a pin for a pinned note, else its time.
    @ViewBuilder
    private var trailing: some View {
        if isHovered {
            HStack(spacing: 0) {
                // A Wispr Flow meeting is only shown: Copy, no pin and no delete.
                if enableNotePinning && !note.isWisprMeeting {
                    Button(action: onTogglePin) {
                        NoteActionGlyph(systemName: note.isPinned ? "pin.slash" : "pin")
                    }
                    .buttonStyle(.plain)
                    // `.below`: rows sit in a ScrollView, and the first rows are the most hovered.
                    .hoverTooltip(pinTooltip, edge: .below)
                    .accessibilityLabel(pinTooltip)
                }
                Button {
                    copyToPasteboard(note)
                    isCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isCopied = false }
                } label: {
                    NoteActionGlyph(systemName: isCopied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.plain)
                .hoverTooltip(String(localized: "Copy"), edge: .below)
                .accessibilityLabel(String(localized: "Copy"))
                if !note.isWisprMeeting {
                    Button(action: onDelete) {
                        NoteActionGlyph(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                    .hoverTooltip(String(localized: "Delete Note"), edge: .below)
                    .accessibilityLabel(String(localized: "Delete Note"))
                }
            }
        } else if note.isPinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 9))
                .foregroundStyle(notchForeground.opacity(0.45))
                .accessibilityLabel(String(localized: "Pinned"))
        } else {
            Text(noteTimeAgo(note.modificationDate))
                .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                .foregroundStyle(notchForeground.opacity(0.45))
        }
    }
}

/// The open note, beside the list. One line of chrome: the title, its date and its first tag, then a
/// "…" menu (pin, copy, delete), Edit, Open in Brain and Close. Everything under that line is the
/// note's text, from its top. The title, the date and a row of actions used to take a line each, and
/// left the text two.
struct NotePreviewPane: View {
    @Environment(\.notchForeground) private var notchForeground
    let note: NoteItem
    let tags: [String]
    let onClose: () -> Void
    let onEdit: () -> Void
    let onOpenInBrain: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void
    /// Read once per image, off the main thread.
    @State private var thumbnail: NSImage?
    @Default(.enableNotePinning) var enableNotePinning

    private var shownTitle: String {
        NoteDisplayText.title(title: note.title, content: note.content, untitled: String(localized: "Untitled Note"))
    }

    private var pinTooltip: String {
        note.isPinned ? String(localized: "Unpin Note") : String(localized: "Pin Note")
    }

    private var thumbnailKey: String {
        "\(note.imageFileName ?? "")|\(note.modificationDate.timeIntervalSince1970)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(shownTitle)
                    .font(SettingsTheme.font(size: NotchMetrics.titleSize, weight: .semibold))
                    .foregroundStyle(notchForeground)
                    .lineLimit(1)
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(notchForeground.opacity(0.45))
                        .accessibilityLabel(String(localized: "Pinned"))
                }
                Text(verbatim: noteTimeAgo(note.modificationDate))
                    .font(SettingsTheme.font(size: NotchMetrics.labelSize))
                    .foregroundStyle(notchForeground.opacity(0.5))
                    .fixedSize()
                if let first = tags.first {
                    SideChip(tags.count > 1 ? "#\(first) +\(tags.count - 1)" : "#\(first)", truncates: true)
                        .frame(maxWidth: NoteListMetrics.tagMaxWidth, alignment: .leading)
                        .accessibilityLabel(Text(verbatim: tags.map { "#\($0)" }.joined(separator: ", ")))
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    moreMenu
                    Button(action: onEdit) {
                        NoteActionGlyph(systemName: "pencil")
                    }
                    .buttonStyle(.plain)
                    .hoverTooltip(String(localized: "Edit"), edge: .below)
                    .accessibilityLabel(String(localized: "Edit"))
                    // A Wispr Flow summary is shown, never saved, so Brain has no page for it.
                    if !note.isWisprMeeting {
                        Button(action: onOpenInBrain) {
                            NoteActionGlyph(systemName: "arrow.up.left.and.arrow.down.right")
                        }
                        .buttonStyle(.plain)
                        .hoverTooltip(String(localized: "Open in Brain"), edge: .below)
                        .accessibilityLabel(String(localized: "Open in Brain"))
                    }
                    Button(action: onClose) {
                        NoteActionGlyph(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .hoverTooltip(String(localized: "Close"), edge: .below)
                    .accessibilityLabel(String(localized: "Close"))
                }
            }
            .frame(height: NoteListMetrics.glyphSize)
            // Drawn above the text below it, so the glyphs' tooltips are never painted over.
            .zIndex(1)

            ScrollView {
                HStack(alignment: .top, spacing: 10) {
                    Text(note.content)
                        .font(SettingsTheme.font(size: NotchMetrics.rowTitleSize))
                        .foregroundStyle(notchForeground.opacity(0.85))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: NotchMetrics.fieldRadius, style: .continuous))
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.top)
        }
        .padding(.leading, 14)
        .padding(.trailing, NotchMetrics.tabInset - 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: thumbnailKey) {
            guard let fileName = note.imageFileName else {
                thumbnail = nil
                return
            }
            let url = NoteItem.noteImageDataDirectory.appendingPathComponent(fileName)
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            thumbnail = data.flatMap { NSImage(data: $0) }
        }
    }

    /// Pin, copy and delete, and every tag when the line shows only the first: a menu, since they are
    /// the note's secondary actions (docs/NOTCH-DESIGN.md, the admission test).
    private var moreMenu: some View {
        Menu {
            if enableNotePinning && !note.isWisprMeeting {
                Button(pinTooltip, action: onTogglePin)
            }
            Button(String(localized: "Copy")) { copyToPasteboard(note) }
            if !note.isWisprMeeting {
                Divider()
                Button(String(localized: "Delete Note"), role: .destructive, action: onDelete)
            }
            if tags.count > 1 {
                Section {
                    ForEach(tags, id: \.self) { tag in
                        Text(verbatim: "#\(tag)")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(notchForeground.opacity(0.6))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        // A borderless menu may draw its label in the control's own colour; the tint carries ours.
        .tint(notchForeground.opacity(0.6))
        .frame(width: NoteListMetrics.glyphSize, height: NoteListMetrics.glyphSize)
        .contentShape(Rectangle())
        .accessibilityLabel(String(localized: "More"))
        .hoverTooltip(String(localized: "More"), edge: .below)
    }
}

struct NoteEditorView: View {
    @EnvironmentObject var vm: KannuViewModel
    @Environment(\.notchFill) private var notchFill
    @Environment(\.notchForeground) private var notchForeground
    @Environment(\.colorScheme) private var colorScheme

    /// Under a skin the editor paints its own black surface, so its text stays white there.
    private var editorForeground: Color { notchFill == nil ? .white : notchForeground }

    @Binding var title: String
    @Binding var content: String
    @Binding var imageData: Data?
    @Binding var colorIndex: Int
    let onSave: () -> Void
    let cancelAction: () -> Void
    let isNew: Bool
    /// A note made in Notes, shown while sync reads the whole account: its text is shown, not
    /// edited, and "Open in Notes" takes the user to where it is (`NoteItem.isReadOnlyMirror`).
    let isReadOnly: Bool
    let onOpenInNotes: () -> Void
    /// Nil hides the trash: a draft or an unsaved new note has nothing to delete.
    let onDelete: (() -> Void)?
    /// A note made in Notes: deleting it sends it to Recently Deleted there too, so the trash asks
    /// first, as the list row's does.
    let deletesInAppleNotes: Bool
    /// A Wispr Flow meeting's summary: read-only, and the open action goes to Wispr Flow instead of
    /// Notes. It has no colour of its own, so the colour picker is hidden.
    let opensInWisprFlow: Bool
    /// The note's tags, and the row that edits them (`NoteTagsRow`); no row when `onTagsEdited` is nil.
    let tags: [String]
    @Binding var tagDraft: String
    let onTagsEdited: (([String]) -> Void)?
    /// Return in the title, or the title losing focus: its new `#word`s become tags.
    let onCommitTitle: () -> Void
    @FocusState private var isTitleFocused: Bool
    @State private var confirmDelete = false
    /// Holds the notch open while the delete confirmation shows.
    @State private var autoCloseToken = UUID()

    init(title: Binding<String>, content: Binding<String>, imageData: Binding<Data?>, colorIndex: Binding<Int>, onSave: @escaping () -> Void, onCancel: @escaping () -> Void, isNew: Bool, isReadOnly: Bool = false, onOpenInNotes: @escaping () -> Void = {}, onDelete: (() -> Void)? = nil, deletesInAppleNotes: Bool = false, opensInWisprFlow: Bool = false, tags: [String] = [], tagDraft: Binding<String> = .constant(""), onTagsEdited: (([String]) -> Void)? = nil, onCommitTitle: @escaping () -> Void = {}) {
        self._title = title
        self._content = content
        self._imageData = imageData
        self._colorIndex = colorIndex
        self.onSave = onSave
        self.cancelAction = onCancel
        self.isNew = isNew
        self.isReadOnly = isReadOnly
        self.onOpenInNotes = onOpenInNotes
        self.onDelete = onDelete
        self.deletesInAppleNotes = deletesInAppleNotes
        self.opensInWisprFlow = opensInWisprFlow
        self.tags = tags
        self._tagDraft = tagDraft
        self.onTagsEdited = onTagsEdited
        self.onCommitTitle = onCommitTitle
    }

    @FocusState private var isContentFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Button(action: cancelAction) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .medium))
                        Text("Notes")
                    }
                    .font(SettingsTheme.font(size: 15, weight: .medium))
                    .foregroundStyle(editorForeground)
                }
                .buttonStyle(PlainButtonStyle())
                
                Spacer()

                if isReadOnly {
                    Button(action: onOpenInNotes) {
                        Label {
                            Text(opensInWisprFlow ? String(localized: "Open in Wispr Flow") : String(localized: "Open in Notes"))
                        } icon: {
                            Image(systemName: "arrow.up.forward.app")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .font(SettingsTheme.font(size: 12, weight: .medium))
                            .foregroundStyle(editorForeground.opacity(0.8))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hoverTooltip(opensInWisprFlow ? String(localized: "Edit this summary in Wispr Flow")
                                                   : String(localized: "Edit this note in Notes"), edge: .below)
                    .padding(.trailing, 8)
                }

                if let onDelete {
                    Button(action: {
                        if deletesInAppleNotes { confirmDelete = true } else { onDelete() }
                    }) {
                        // Neutral at rest; red belongs to the alert that confirms a delete
                        // (docs/NOTCH-DESIGN.md, rule 2).
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(editorForeground.opacity(0.55))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hoverTooltip(String(localized: "Delete Note"), edge: .below)
                    .accessibilityLabel(String(localized: "Delete Note"))
                    .padding(.trailing, 12)
                }

                Button(action: onSave) {
                    Text("Done")
                        .font(SettingsTheme.font(size: 15, weight: .bold))
                        .foregroundStyle(NoteItem.color(at: colorIndex))
                }
                .buttonStyle(PlainButtonStyle())
            }
            // 12 pt above and below, not 16: back some of the tag row's line for the text.
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            // Title & Color Picker Row
            HStack(alignment: .center, spacing: 12) {
                if isReadOnly {
                    Text(title)
                        .font(SettingsTheme.font(size: 17, weight: .bold))
                        .lineLimit(1)
                        .textSelection(.enabled)
                } else {
                    TextField("Title", text: $title)
                        .font(SettingsTheme.font(size: 17, weight: .bold))
                        .textFieldStyle(.plain)
                        .focused($isTitleFocused)
                        .onSubmit(onCommitTitle)
                        .onChange(of: isTitleFocused) { _, focused in
                            if !focused { onCommitTitle() }
                        }
                }
                
                Spacer()
                
                // The note's colour: one dot, and the six choices in its menu, as the list's filter
                // has them (`NoteFilterMenu`). Six dots resting in the editor were six targets for a
                // choice made once a note (docs/NOTCH-DESIGN.md, the admission test). None for a
                // Wispr Flow meeting, which has no colour of its own.
                if !opensInWisprFlow {
                    let color = NoteItem.color(at: colorIndex)
                    Menu {
                        Picker(String(localized: "Color"), selection: $colorIndex) {
                            ForEach(NoteItem.colors.indices, id: \.self) { index in
                                Text(verbatim: NoteItem.colorNames[index]).tag(index)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: "circle.fill")
                            .imageScale(.large)
                            .foregroundStyle(color)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    // A borderless menu may draw its label in the control's own colour; the tint carries ours.
                    .tint(color)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .accessibilityLabel(String(localized: "Color"))
                    .accessibilityValue(NoteItem.colorNames.indices.contains(colorIndex) ? NoteItem.colorNames[colorIndex] : "")
                    // `.above`: the toolbar is an earlier VStack sibling and draws underneath; the
                    // editor below would draw over a `.below` bubble.
                    .hoverTooltip(String(localized: "Color"), edge: .above)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.bottom, onTagsEdited == nil ? 8 : 4)

            // The note's tags, one line: Kannu's alone, so a read-only note takes them too.
            if let onTagsEdited {
                NoteTagsRow(tags: tags, typed: $tagDraft, onEdit: onTagsEdited)
                    .padding(.bottom, 6)
            }

            Divider()
                .background(editorForeground.opacity(0.1))


            
            // Content Input
            ZStack(alignment: .topLeading) {
                if isReadOnly {
                    ScrollView {
                        Text(content)
                            .font(SettingsTheme.font(size: 13))
                            .foregroundStyle(editorForeground)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(13)
                            .padding(.bottom, 20)
                    }
                    .frame(maxHeight: .infinity)
                    .background(editorForeground.opacity(0.05))
                } else {
                    if content.isEmpty { // Placeholder
                        Text("Start typing...")
                            .font(SettingsTheme.font(size: 13)) // Reduced from 14
                            .foregroundStyle(.secondary.opacity(0.5))
                            .padding(.top, 10)
                            .padding(.leading, 12)
                            .allowsHitTesting(false)
                    }
                
                    TextEditor(text: $content)
                        .font(SettingsTheme.font(size: 13))
                        .foregroundStyle(editorForeground)
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .padding(.bottom, 20)
                        .padding(.trailing, imageData != nil ? 75 : 0) // Reduced from 100
                        .focused($isContentFocused)
                        .frame(maxHeight: .infinity)
                        .background(editorForeground.opacity(0.05))
                }
                
                // Image Overlay in Bottom Right
                if let data = imageData, let nsImage = NSImage(data: data) {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            ZStack(alignment: .topTrailing) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 55, height: 55) // Reduced from 80
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(editorForeground.opacity(0.2), lineWidth: 1))
                                    .shadow(color: .black.opacity(0.5), radius: 5, x: 0, y: 2)
                                
                                if !isReadOnly {
                                    Button(action: {
                                        withAnimation {
                                            imageData = nil
                                        }
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.white.opacity(0.9), .black.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4) // Move out slightly for better accessibility
                                    .hoverTooltip(String(localized: "Remove Image"), edge: .above)
                                    .accessibilityLabel(String(localized: "Remove Image"))
                                }
                            }
                            .padding(12)
                            .padding(.bottom, 20) // Moved higher as requested
                        }
                    }
                }
                
                // Nothing to count in an empty note (docs/NOTCH-DESIGN.md, rule 5).
                if Defaults[.enableNoteCharCount], !content.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("\(content.count) chars")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary.opacity(0.5))
                                .padding(4)
                                .background(Color.black.opacity(0.5))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(8)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity) // Ensure VStack takes full space
        .background(notchFill ?? .black) // Solid, so the list never shows through mid-slide
        // Under a skin the editor paints black, so it keeps the dark scheme there.
        .environment(\.colorScheme, notchFill == nil ? .dark : colorScheme)
        .environment(\.notchForeground, editorForeground)
        .onAppear {
            if isNew && !isReadOnly {
                isContentFocused = true
            }
        }
        // On the editor, not on its trash button, and the notch stays open while it asks.
        .alert("Delete This Note?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { onDelete?() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It was made in Apple Notes, and it also moves to Recently Deleted there.")
        }
        .onChange(of: confirmDelete) { _, isShowing in
            vm.setAutoCloseSuppression(isShowing, token: autoCloseToken)
        }
        .onDisappear { vm.setAutoCloseSuppression(false, token: autoCloseToken) }
    }
}
