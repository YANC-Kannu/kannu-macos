# Change: The notch's Notes become a flat list with a preview, and rest neutral

## Why
David, 2026-11-29: "can we apply the same principles in the chats as well as the notes tab". The Notes list was
reviewed on 2026-11-16 (`update-notch-notes-hierarchy`). The editor behind it and the Clipboard list beside it were
not: each rested a red trash, the Clipboard one in a filled circle; the editor showed "0 chars" on an empty note; and
six colour dots rested in the editor for a choice made once a note.

## What Changes
- **A flat list.** David, 2026-11-29, on the installed Notes tab: "i dont like how this looks", and of three
  wireframes he took the list with a preview, opened by a click. A note is one line: its colour as a dot, its title,
  its preview in the room left, its first tag and its time. Hairlines between rows, no boxes, no strokes. On hover
  the time gives way to pin, copy and delete as plain glyphs. The two-column grid of cards is gone.
- **A preview that opens and closes.** A click on a row opens the note beside the list, and the list narrows to dots
  and titles. The preview has one line of chrome: the title, its date and its first tag, then a "…" menu (pin, copy,
  delete), Edit, Open in Brain and Close. Everything under that line is the note's text. A first version gave the
  title, the date and the actions a line each and left the text two lines (David, 2026-11-29). Close or a click on
  the open row returns to the full list; a double click on a row goes to the editor. `NotePreviewSelection` decides
  which note is open and drops one that is no longer listed.
- **Into Brain.** Open in Brain, on the preview and in a row's right-click menu, opens Brain on that note's own page
  and closes the notch. The link is a Brain deep link that names the note (`NoteBrainLink`,
  `SettingsDeepLink.note`); Brain › Notes opens the page when it arrives, and still opens every other visit on the
  list.
- **One search.** The magnifier turns into the search field in the header line itself, and comes back when the field
  is closed or left empty. The glyph and a separate bar used to show together.
- **One smooth surface.** The list sits on one panel in the notch's fill, so a skin shows only around it. The top
  fade shows only once rows have scrolled under it; drawn at rest it darkened the first row like a stray shadow.
- **Three header controls, one line.** Filter, search and "+". Create from Clipboard and Clear Notes are items in
  the filter menu. "Filtered · Show all" sits beside the title, and keeps a line of its own only beside the Clipboard
  list.
- One string is added, "Open in Brain", in all 17 languages.
- **Delete and Clear rest neutral.** The editor's Delete Note and the Clipboard list's Clear History are plain neutral
  glyphs, as the Notes header's are. The alerts they open keep their red Delete. A note card's hover tray is unchanged.
- **No count for an empty note.** The character count shows once the note has text.
- **The note's colour is one dot with a menu.** The dot shows the note's colour; its menu lists the six by name.
- **The lists on the notch's tokens** (`NotchMetrics`): "Notes" and "Clipboard" at 13 pt (from 16 and 18), note
  cards at a 10 pt radius with a 12 pt title and an 11 pt preview, Clipboard rows at 12 pt, a 16 pt inset. The
  editor's own sizes are unchanged.
- No string is added: the menu reuses "Color" and the six colour names.

## Impact
- Affected specs: `notch` (ADDED).
- Affected code: `Kannu/components/Notch/NotchNotesView.swift`, `NoteFilterMenu.swift`, `TimerSideColumn.swift` (its
  edge fades shared); `Kannu/models/NotePreviewSelection.swift` and `NoteBrainLink.swift` (new, in the test target);
  `Kannu/components/Settings/NotesSettings.swift` and `SettingsView.swift` (the link); `Kannu/Localizable.xcstrings`;
  `docs/NOTCH-DESIGN.md` (rule 7, the ledger row, the reviews).
- Modifies the unarchived `update-notch-notes-hierarchy`: its card colour line now describes a row.
