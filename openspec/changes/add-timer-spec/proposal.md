# Change: The timer gets an as-built spec

## Why
The timer has no spec. The `tasks` spec names it in its Purpose, but has no requirement for it. Yet much of the timer
is already pinned by rule tests that read its source, because `TimerManager`, the Clock-app bridge and the notch's
Timer tab are not in the logic test target. This change writes down what that code does today, on `development`
(e3e9b1e3), and names the test that pins each requirement. It is task 2.4 of `add-contributor-agent-setup`. It is
the first of the as-built specs, so it also settles their format.

## What Changes
- **A new capability, `timer`, with one ADDED delta** of 15 requirements:
  - the session: one at a time, the countdown into overtime, session events, Pause, Resume and Stop, and Clock-app
    timers mirrored read-only;
  - names, and a task's session (its name, key and colour, and a length that follows the estimate);
  - starting from the Timer tab's bar, presets, and Brain › Timer;
  - the closed notch, and the Timer tab's composer, side column and focus.
- **The format, for the as-built specs that follow:**
  - Each requirement ends with **Pinned by:**, naming each test by its file and its test method.
  - When the requirement states something no test pins, a **Not pinned:** line names it, so a reader can tell what a
    test holds from what was only read in the code. Each such line is a candidate for a test.
  - No code changes. Where the code and a document disagree, the spec follows the code, and the disagreement is listed
    below.
- **Out of scope:**
  - **Time to log, and a task's tracked time** (work segments, sleep): the `tasks` spec.
  - **The Timer tab's rows and controls** (time captions, the scrim, task cards, one filled control): the pending
    `update-timer-tab-hierarchy` change's `notch` delta.
  - **The Timer tab's expanded task card** (`TimerTaskDetailRulesTests`) and the typed search's keys
    (`TaskSuggestionTests`): these are tasks shown in the notch, so they belong to `tasks` or the notch surfaces
    (task 2.7).
  - **The lock-screen timer widget, the control overlay window and the popover's layout:** the notch surfaces (task
    2.7).
  - **The appearance settings:** the icon colour, the progress style, the countdown and label switches, the Tab or
    Popover display mode and the custom sound. No timer test pins them.
  - **That the Clock-app bridge starts only after the Terms of Use are accepted** (`LaunchGateRulesTests`):
    `launch-gate` (task 2.5).

## Where the code and a document disagree
The spec follows the code in each case. Nothing here changes code or documents.
- **What a stop closes.** The comments on `TimerManager.stopTimer` and `scheduleSmoothClose` describe a live
  activity that closes smoothly 3 seconds after a stop. But `stopTimer` calls `resetTimer()` first, which sets
  `isTimerActive` to false at once. The close armed after it then belongs to the idle session the reset began, and
  finds nothing left to close. The 3-second close matters only for a finished Clock-app timer. So the spec says that
  Stop ends a session at once, and gives the 3 seconds to the Clock-app timer.
- **A session's default name.** The doc comments on `TimerManager.sessionDefaultName` and `TimerSessionName` give
  the default as "the preset's name, or "Custom Timer"". The code has two more:
  - a task's session falls back to the task's title, or to "Task" when the title is empty (`TasksManager.start(_:)`,
    `startBlock`);
  - a Clock-app timer with no title is named "Clock Timer" (`TimerManager.adoptExternalTimer`, `SystemTimerBridge`).
- **Which stop buttons say `stopped`.** The doc comment on `TimerSessionEvent.EndReason.stopped` lists the notch,
  the popover, the control overlay and the lock-screen widget. Brain › Timer's Stop also calls `stopTimer()`, which
  sends `ended(stopped)` (`TimerRunningCard.stop()`, `Kannu/components/Settings/TimerOverview.swift`).
- **Overlap, not disagreement.** The Purpose of `openspec/specs/tasks/spec.md` still says that spec covers "the
  timer". The next change that touches `tasks` can drop those words, as task 2.8 of `add-contributor-agent-setup`
  does for `brain-shell` and `product-pages`. A Purpose is not a requirement, so a delta cannot change it here.

## Impact
- Affected specs: `timer` (new, ADDED).
- Affected code: none. Only `openspec/` and `CHANGELOG.md` change.
- When this change is archived, `openspec/specs/timer/spec.md` gets a Purpose. Write it then, from this proposal's
  scope.
