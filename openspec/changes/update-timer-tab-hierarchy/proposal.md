# Change: The Timer tab drops what says nothing and keeps one filled control

## Why
The review behind `add-notch-design-rules` found the idle Timer tab breaking four of the notch's rules: its rows printed
"No estimate" and "0m tracked", they sat straight on a skin, and Start shared the tab with a second filled button and
five filled icon squares. Brain's task rows and the notch's Notes had each already been cleared of the same things.

## What Changes
- **One rule for a task's time.** `TaskTimeMath.caption(tracked:estimate:)` is nil with no estimate and under a minute
  tracked. The Timer tab's rows, the Tasks popover's rows and its Now card, the typed search and Brain's summary all
  ask it. They used to decide three different ways, so "0m tracked" could show in some and not in others.
- **A scrim under the rows.** The Timer tab's task rows and its task card get a scrim behind their glass, as the Notes
  cards have. Over a skin it is dark under light text and light under dark text.
- **Start is the one filled control.** Reset becomes a plain icon-only button with its name as its tooltip. The rail's
  icons and the New Task button lose their resting fill; a rail icon still fills while what it opens is open.
- No control is removed and no string is added.

## Impact
- Affected specs: `notch` (ADDED).
- Affected code: `Kannu/managers/Tasks/TaskTimeMath.swift`, `TaskDetailSummary.swift`;
  `Kannu/components/Notch/TimerSideColumn.swift`, `TasksPopover.swift`, `TimerTaskSuggestions.swift`,
  `NotchTimerView.swift`, `TimerRailIcon.swift`; `docs/NOTCH-DESIGN.md` (three exceptions closed).
