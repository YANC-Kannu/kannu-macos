# Notch design rules

**The open notch has a budget. A new control has to earn its place, and its file's row in the ledger below
changes in the same commit.**

## Why this exists

The notch filled up one reasonable control at a time. Nearly every control in it answers a real request, and
most carry that request in a comment beside them. What was missing was anything that made a new control
compete with the ones already there.

The same clean-up has been needed four times, one surface at a time:

- Brain's task rows led with a full project path and ran to eight parts. They now drop what says nothing
  (`TaskRowCaptionTests`).
- The closed notch's usage gauge was a bare 9 pt dial with no number. It was removed.
- The Notes tab had five equal filled circles and seven uses of the accent. It now has one filled control and
  one colour per card (`openspec/changes/update-notch-notes-hierarchy`).
- The Timer tab, reviewed on 2026-11-29, held 59 control sites in its source, against 28 for Notes and 10 for
  the Agents tab. Idle, in the setup reviewed, it rested 28 interactive targets.

Each fix became a rule for that one surface, so the next surface grew the same problems back. These are those
rules, stated once for the whole notch, with a test that notices when a control is added.

## The ladder

Kannu has three rungs, and attention is the budget on each.

| Rung | Surface | What belongs there | What does not |
|---|---|---|---|
| Glance | The closed notch | Status: an agent's light, a running timer, a call | Controls |
| Act | The open notch and its popovers | One job per tab, done in a few seconds: start, stop, answer, pick | Managing, configuring, browsing history |
| Manage | Brain | Everything else: lists, edits, sources, settings | |

The notch is a glance-and-act surface. It opens on hover and closes when the pointer leaves, so what rests in
it is read in a second or two. Complexity does not disappear when it leaves the notch. It moves to the rung
built to hold it, which is Brain.

## The rules

At rest means: the pointer is elsewhere, nothing has focus, and no state is asking for attention.

1. **One filled control per tab.** A filled control is a button whose own shape is filled at rest. It is the
   tab's one main action. Every other control is a plain glyph or plain text. Cards, rows and text fields are
   surfaces, not filled controls.
2. **Red, yellow and green mean an agent's state.** Kannu's own controls stay off those three hues. Data may
   carry its own colour: a tag, a note or a preset the user coloured.
3. **One identity colour per card or row.** A card says which task, note or preset it is with one colour, in
   one place.
4. **A scrim under text over a skin.** A skin's texture never runs directly under a card's or a row's text. A
   scrim sits between them, chosen to contrast with the text.
5. **Text that says nothing is not drawn.** A zero, or "none" standing in for a value, takes room and tells the
   reader nothing.
6. **A control earns its resting slot.** It passes the admission test below, or it does not rest in the notch.
7. **Surfaces are flat.** A list is rows on one smooth surface, with a hairline between them, not a grid of
   boxes. No stroke around a row, no drop shadow, no gradient at rest. A row shows a surface of its own only
   under the pointer or while it is the one open. A list's top fade shows only once rows have scrolled under
   it: drawn at rest it darkens the first row and reads as a stray shadow.

Rules 1 to 4 came from the Notes review and rule 5 from Brain's task rows. Rule 6 is the one that keeps the
other five from being needed again. Rule 7 came from the second Notes review, on 2026-11-29.

## The admission test

Ask these in order before adding a control to a notch view. The first yes says where the control goes.

1. **Can the system do it without a control?** Sync when the tab appears instead of offering a Sync button.
   Remember the last value instead of offering a Reset.
2. **Is it for managing rather than acting?** Then it belongs in Brain, reached by a deep link
   (`TasksBrainDestination` is the pattern).
3. **Does it matter only in one state?** Then it shows only in that state. The Timer tab's Time to log clock
   shows only while an entry asks, and the header's Tasks button only where the Timer tab's list cannot.
4. **Is it a secondary action on an object?** Then it lives on hover, in a menu or on a right-click. Note
   cards show pin, copy and delete on hover. `TaskSourceMenu` folds its choices into one glyph.

A control that gets a no to all four may rest in the notch, and then something already resting gives up its
slot: one in, one out. Typed tokens such as `#tag` are the best case of all, because they add a capability and
cost no resting pixels.

## Tokens

The tabs share one set of sizes, in `Kannu/sizing/NotchMetrics.swift`. They are the values the Timer and Usage
tabs already used, which their tests measure, so a tab that joins them looks like those two.

| Token | Value | For |
|---|---|---|
| `titleSize` | 13 pt | A card's title, a list's heading |
| `rowTitleSize` | 12 pt | A row's title |
| `captionSize` | 11 pt | The line under a title |
| `labelSize` | 10 pt | Chips, section labels, times |
| `cardRadius` | 10 pt | Cards and rows |
| `fieldRadius` | 8 pt | Text fields and strips |
| `tabInset` | 16 pt | A tab's content, in from the left and right edges |
| `cardPadding` | 10 pt | Inside a card |
| `cardGap`, `rowGap` | 8 pt, 4 pt | Between cards, between compact rows |

Text still goes through `SettingsTheme.font(size:weight:)`; the token names the size. A tab's own height budget
keeps its own metrics type (`TimerComposerMetrics`, `UsageCardMetrics`). The Agents tab and the Notes and
Clipboard lists draw their text only at these sizes, which `KannuTests/NotchMetricsRulesTests.swift` pins. The
Notes editor keeps its own sizes: it is a writing surface, not a list. Display sizes, such as the timer's
digits, are not tokens.

A line of text takes the width its card has and truncates there. It is never cut at a number of characters.

## The ledger

A **control site** is a place in the source that builds a control: a SwiftUI control's constructor, a call to
one of the notch's shared controls, or a gesture modifier. `KannuTests/NotchControlBudgetRulesTests.swift`
counts them per file and compares each count with this table, which is the only copy of the numbers.

- What sits inside a `Menu`, a `.contextMenu`, an `.alert`, a `.confirmationDialog`, an
  `.accessibilityRepresentation` or a `#Preview` is not counted. A `Menu` itself counts once. So moving a
  control into a menu lowers its file's count.
- A row built in a `ForEach` counts once, and a helper called twice counts once where it is defined. The
  number is a floor on what is drawn, not a count of it.
- A count is read from the text of one file. A control inside a helper property is counted even when that
  property is only ever placed in a menu.

When the test fails, a control was added or removed. If it was added, answer the admission test in the pull
request, then change the file's row in the same commit. If it was removed, lower the row. A new view file
needs a row of its own, or a line under "Not counted" with the reason.

<!-- ledger:start -->
| File | Surface | Control sites |
|---|---|---|
| `Kannu/components/Notch/KannuHeader.swift` | Header | 5 |
| `Kannu/components/Notch/TasksHeaderButton.swift` | Header | 1 |
| `Kannu/components/Tabs/TabSelectionView.swift` | Header | 1 |
| `Kannu/components/Tabs/TabButton.swift` | Header | 1 |
| `Kannu/components/Notch/NotchHomeView.swift` | Home | 19 |
| `Kannu/components/Calls/CallPageView.swift` | Home | 1 |
| `Kannu/components/Shelf/Views/FileShareView.swift` | Shelf | 3 |
| `Kannu/components/Notch/NotchTimerView.swift` | Timer | 14 |
| `Kannu/components/Notch/TimerSideColumn.swift` | Timer | 27 |
| `Kannu/components/Notch/TimerTaskForm.swift` | Timer | 12 |
| `Kannu/components/Notch/TimerTaskSuggestions.swift` | Timer | 1 |
| `Kannu/components/Notch/TaskSourceMenu.swift` | Timer | 2 |
| `Kannu/components/Notch/LogTimeCards.swift` | Timer | 1 |
| `Kannu/components/Timer/RulerTimerPicker.swift` | Timer | 2 |
| `Kannu/components/Notch/NotchStatsView.swift` | Stats | 1 |
| `Kannu/components/Notch/NotchLLMUsageView.swift` | Usage | 2 |
| `Kannu/components/AgentStatus/NotchAgentStatusView.swift` | Agents | 10 |
| `Kannu/components/Notch/NotchNotesView.swift` | Notes | 23 |
| `Kannu/components/Notch/NoteFilterMenu.swift` | Notes | 2 |
| `Kannu/components/Notch/NoteTagsRow.swift` | Notes | 3 |
| `Kannu/components/Notch/TasksPopover.swift` | Popover | 11 |
| `Kannu/components/Timer/TimerPopover.swift` | Popover | 9 |
| `Kannu/components/Clipboard/ClipboardPopover.swift` | Popover | 7 |
| `Kannu/components/Clipboard/ClipboardShared.swift` | Popover | 1 |
| `Kannu/components/Stats/RankedProcessPopover.swift` | Popover | 1 |
<!-- ledger:end -->

`TaskSourceMenu.swift` and `LogTimeCards.swift` are also drawn in the Tasks popover, and `ClipboardShared.swift`
in the floating clipboard panel. Each is listed once.

## Standing exceptions

The rules describe where the notch is going. This table says where it is, so that no rule claims more than is
built. "Open" means a known debt, with the change that closes it where one is planned. "Standing" means the
exception is meant.

| Rule | Where | Why | Status |
|---|---|---|---|
| 1 | Timer tab, running: Pause and Cancel are both filled circles (`NotchTimerView.swift`) | Two actions of equal weight on the one running session; Pause carries the accent | Standing |
| 1 | Timer tab, task form: Add and Add & Start are both filled (`TimerTaskForm.swift`) | Predates the rule | Open |
| 1 | Header: each button is a black disc with a white glyph (`KannuHeader.swift`, `TasksHeaderButton.swift`) | Predates the rule. Over a skin the disc is what the glyph sits on | Open |
| 2 | Start is green, in the composer and in the task form (`NotchTimerView.swift`, `TimerTaskForm.swift`) | Predates the rule | Open: a maintainer's decision |
| 2 | The task card's key chip colours an issue's phase yellow, green and red (`TimerSideColumn.swift`) | Predates the rule | Open: a maintainer's decision |
| 2 | Time to log's dot is yellow (`TimerSideColumn.swift`, `TasksHeaderButton.swift`) | It is the light's own meaning: something needs your input | Standing |
| 2 | Red for a limit crossed or a failure: a timer in overtime, a quota at its limit, a task list that could not be read (`NotchTimerView.swift`, `NotchLLMUsageView.swift`, `TasksPopover.swift`) | An alert is a state, and red is its convention | Standing |
| 2 | Another system's status, in the colours that system or macOS gives it: a merge request's state, a call in progress (`TimerSideColumn.swift`, `CallPageView.swift`) | It is data from elsewhere, not Kannu's chrome | Standing |
| 2 | Delete in red in a note card's hover tray, and a green tick after a copy (`NotchNotesView.swift`) | The Delete shows only on hover, and the tick only for a moment after the copy: each is a state, not a resting control | Standing |
| 2 | The Stats graphs' series colours (`NotchStatsView.swift`) | A chart tells its series apart by colour | Standing |
| 4 | The Notes and Clipboard lists sit on one surface in the notch's fill, and the Timer tab's rows and task card have a scrim. The Agents tab's cards sit on a material over a skin, which does the same job. The Usage, Stats and Shelf cards have not been checked | Predates the rule | Open for the three not checked |
| 7 | The Agents tab's cards are separate boxes with a fill, and over a skin a stroke (`NotchAgentStatusView.swift`). The Timer tab's task cards are separate boxes too, drawn as its preset cards are: a neutral fill and, since 2026-11-29, no stroke. Its task detail card keeps a tinted fill and a stroke (`TimerSideColumn.swift`, `TaskColorViews.swift`) | Predates the rule | Open |
| 5 | A tag pill that reads only "+N" | The `tags` spec asks for "+N" for the rest, always | Standing until that spec changes |

Reviewed against rules 1 to 5 so far: the Notes list (2026-11-16, and again on 2026-11-29, when it became a flat
list with a preview), and the Timer tab, the Agents tab, the Notes editor, the Clipboard list and the header
(2026-11-29). Only the Notes and Clipboard lists have been brought to rule 7. The Home, Shelf, Stats and Usage tabs and the popovers
have not been, so they may break a rule that this table does not list. Rule 6 applies to all of them from now
on: their counts are in the ledger.

## Not counted

These files are in the scanned folders and hold control sites, but they are not open-notch surfaces.

<!-- exempt:start -->
| File | Why it is not counted |
|---|---|
| `Kannu/components/AgentStatus/AgentTrafficLightLiveActivity.swift` | The closed notch's traffic light. It is the Glance rung, and its one tap target opens the notch. |
| `Kannu/components/Clipboard/ClipboardPanel.swift` | A floating window of its own, opened by a shortcut or the header, outside the notch. |
| `Kannu/components/Clipboard/ClipboardWindow.swift` | Dead code: nothing references `ClipboardWindowManager`, so this window never opens. |
| `Kannu/components/Music/MusicControlOverlay.swift` | A floating panel beside the closed notch, sized to its own row of buttons. |
| `Kannu/components/Notch/ClipboardHistoryPopover.swift` | Dead code: only its own preview references `ClipboardHistoryPopover`. |
| `Kannu/components/Timer/TimerControlOverlay.swift` | A floating panel beside the closed notch, sized to its own row of buttons. |
<!-- exempt:end -->

## Reviewing a notch change

Before and after a change to a notch view:

1. Render the boards for the surfaces it touches (`openspec/project.md`, "Snapshot boards").
2. Squint at them. What stands out should be the tab's subject and its one filled control.
3. Repeat the golden-triangle check from the Notes review: the four power points sit a few percent in from
   each corner of the panel. Note what lands on them.
4. Count the targets that rest. If the count went up, the pull request says why the new control passed the
   admission test.
