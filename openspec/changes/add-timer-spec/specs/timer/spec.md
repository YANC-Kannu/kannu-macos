## ADDED Requirements

### Requirement: One timer session at a time
The timer SHALL run one session at a time (`TimerManager`, `Kannu/managers/TimerManager.swift`). Every start SHALL give
the session a new id. A start while a session started in Kannu runs SHALL replace it: the old session ends, its
ringing alarm stops, and a close still pending for it is cancelled, so nothing armed for the old session reaches the
new one.

**Pinned by:**
- `KannuTests/TimerLifecycleRulesTests.swift`: `testTheTimerManagerClosesAndTicksOnlyTheSessionItWasToldTo`;
- `KannuTests/TimerSessionEventRulesTests.swift`: `testEveryManualMutatorEmitsInOrder`.

#### Scenario: A preset starts while another runs
- **WHEN** Focus is running, or ringing at zero, and the user starts Break
- **THEN** Focus's session ends, its alarm stops, and Break runs as a new session

### Requirement: A session counts down, rings once at zero, then runs into overtime
A session SHALL count down. Each tick SHALL act only for the session that scheduled it, and SHALL check that session
inside the work it queues on the main actor, so a tick queued before a stop or a new start does nothing. When the time
left reaches zero on a session that is not already finished, the session SHALL become finished and in overtime, and
SHALL play the timer sound unless it was started with its sound off. It then counts on past zero, shown with a
leading minus.

**Pinned by:**
- `KannuTests/TimerLifecycleRulesTests.swift`: `testTheTimerManagerClosesAndTicksOnlyTheSessionItWasToldTo`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testTheSessionKnowsItsTaskAndANewLengthNeverRings` (the tick rings
  only on `remainingTime == 0` for a session not yet finished).

**Not pinned:** the one-second tick, the count past zero and its minus sign, and the sound looping until the session
stops or is replaced.

#### Scenario: A stop lands between a tick and its work
- **WHEN** the user stops a session in the instant after a tick fired but before its queued work ran
- **THEN** that work does nothing, and no alarm rings with no timer showing

#### Scenario: A session reaches zero
- **WHEN** a five-minute session's time left reaches zero
- **THEN** it is finished and in overtime, the timer sound plays, and the time counts on as -0:01, -0:02 and so on

### Requirement: A session says what happened to it
A session started in Kannu SHALL send `started`, `paused`, `resumed` and `ended` on `TimerManager.sessionEvents`
(`Kannu/managers/TimerSessionEvent.swift`), each with the session's id and the date it happened. `ended` SHALL say
why: `stopped` or `replaced`. It SHALL carry the ending session's id: a stop sends it before the reset mints the next
id, and a replace sends it before the new session's id is minted, with `started` after. A timer mirrored from the
Clock app SHALL send no events. Nothing under `Kannu/managers/Tasks/` SHALL work out a start or a stop from
`$isTimerActive` or `$isPaused`, which coalesce within one main-actor turn (docs/REGRESSIONS.md, entry 10).

**Pinned by:** `KannuTests/TimerSessionEventRulesTests.swift`: `testEveryManualMutatorEmitsInOrder`,
`testTasksNeverDeriveEventsFromPublishedFlags`.

#### Scenario: A replace is two events
- **WHEN** a session runs and the user starts another
- **THEN** listeners get `ended(replaced)` with the first session's id, then `started` with the new id

#### Scenario: A Clock-app timer
- **WHEN** Kannu mirrors a timer running in the Clock app
- **THEN** no session event is sent for it

### Requirement: Pause, Resume and Stop
Every timer surface SHALL offer Pause or Resume unless the session is running in overtime, and SHALL offer Resume
to a session paused in overtime. The timer surfaces are the notch's Timer tab, the control overlay, the lock-screen
widget, the timer popover and Brain › Timer. Stop SHALL end a session started in Kannu at once: its alarm stops and
the timer goes idle.

**Pinned by:**
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testPausedInOvertimeEverySurfaceOffersResume`;
- `KannuTests/TimerSessionEventRulesTests.swift`: `testEveryManualMutatorEmitsInOrder` (pause, resume and stop each
  send their event).

**Not pinned:** that Pause and Resume do nothing to a Clock-app timer (`TimerManager.allowsManualInteraction`).

#### Scenario: Paused, then pushed into overtime
- **WHEN** a task's session is paused and the task's estimate is lowered below what has already run
- **THEN** the session is in overtime, and every timer surface still offers Resume

#### Scenario: Running in overtime
- **WHEN** a session runs past zero
- **THEN** no timer surface offers Pause

### Requirement: Clock-app timers are mirrored, read-only
While **Mirror macOS Clock timers** is on (Brain › Timer's settings) and no session started in Kannu runs, Kannu SHALL
show a timer running in the Clock app as the session (`Kannu/managers/SystemTimerBridge.swift`,
`TimerManager.adoptExternalTimer`). Kannu SHALL NOT pause, resume or rename it, and it
SHALL send no session events. A finished Clock-app timer SHALL stay shown for 3 seconds, then close and end its
session, so Start works again. That close SHALL belong to the session it was armed for: a session started, or a Clock
timer restarted, inside those 3 seconds SHALL NOT be closed by it, and a finished Clock timer reported again every
second while it rings SHALL NOT push the close back. The bridge's own delayed clean-up SHALL end only the timer that
finished, bound to its session. The bridge's log-stream pipe SHALL have its handler cleared when it is torn down.

**Pinned by:**
- `KannuTests/TimerLifecycleRulesTests.swift`: `testTheTimerManagerClosesAndTicksOnlyTheSessionItWasToldTo`,
  `testTheBridgeDelayedCleanupEndsOnlyTheFinishedTimer`;
- `KannuTests/TimerSessionEventRulesTests.swift`: `testEveryManualMutatorEmitsInOrder` (no Clock-app path emits);
- `KannuTests/ResourceTeardownRulesTests.swift`: `testEveryFileThatInstallsAReadabilityHandlerAlsoClearsIt`.

**Not pinned:** the setting's default (on); the 3-second delay itself; that a Clock timer never takes the place of a
session started in Kannu (the guard in `adoptExternalTimer`); that a start in Kannu ends a mirrored Clock timer; that a
Clock timer with no title is named "Clock Timer"; and that Kannu cannot pause, resume or rename it
(`TimerManager.allowsManualInteraction`, `renameSession`).

#### Scenario: A Clock timer finishes
- **WHEN** a mirrored Clock-app timer reaches zero
- **THEN** Kannu shows it finished for 3 seconds, then closes it, and Start works again

#### Scenario: A Clock timer restarted inside the close
- **WHEN** the user restarts a Clock-app timer within 3 seconds of the last one finishing
- **THEN** the new timer stays shown and is not closed

### Requirement: A session's name
A session SHALL take the name typed for it as one line (`TimerSessionName`, `Kannu/managers/TimerSessionName.swift`):
runs of spaces, tabs and line breaks become one space, and the name is at most 40 characters as the user sees them,
so an emoji counts once, never cut inside a character and never ending in a space. Nothing typed SHALL be no name,
and the session's default SHALL stand in: the preset's name, "Custom Timer", or a task's title. Every session the
notch's Timer tab or the timer popover starts SHALL take the typed name, and each SHALL let the running session be
renamed. A rename SHALL be saved when the view goes away and when the notch's window goes to the background, and only
into the session it began in. A cleared rename SHALL go back to the default, and an unchanged one SHALL change
nothing.

**Pinned by:**
- `KannuTests/TimerSessionNameTests.swift`: `testATypedNameIsOneCleanLine`, `testNothingTypedIsNoName`,
  `testANameIsCappedByCharactersAsTheUserSeesThem`, `testTheDefaultStandsInForNoName`,
  `testARenameAppliesOnlyToTheSessionItBeganIn`, `testAClearedRenameGoesBackToTheDefaultAndAnUnchangedOneIsNoChange`;
- `KannuTests/TimerNamingRulesTests.swift`: `testEverySessionAViewStartsTakesTheTypedName`,
  `testEveryRunningSessionCanBeRenamed`, `testARenameIsSavedWhenTheViewGoesAwayAndOnlyIntoItsOwnSession`,
  `testTheNotchSavesARenameWhenItsWindowGoesToTheBackground`.

#### Scenario: A rename saved after the next session started
- **WHEN** the user renames Focus to "Review", and the rename is saved only after Break has started
- **THEN** Break keeps its name

#### Scenario: Clearing a rename
- **WHEN** the user clears the name of a running Focus session
- **THEN** the session is named "Focus" again

### Requirement: A task's session is named, keyed and coloured by its task
A session started for a task SHALL be named by the task's title, never by its raw key, and SHALL carry the task's short
key (for example "orders-api #4264" or "PROJ-123") as a chip beside the name in the open timer and the timer popover.
The session SHALL know its task (`TimerManager.sessionTaskID`); the task, its short key and its colour SHALL be set with
the session and cleared with it. The session's accent SHALL be the task's colour, else the preset's
(`TimerManager.sessionAccent`), and every accent site SHALL read it. Renaming the task SHALL rename its running
session, only in the session the task was started in.

**Pinned by:**
- `KannuTests/TimerTaskLabelRulesTests.swift`: `testATaskSessionIsNamedByItsTitleAndCarriesItsShortKey`,
  `testTheSessionKeyLivesAndDiesWithItsSession`, `testTheOpenTimerShowsTheKeyAsAChip`,
  `testThePopoverShowsTheShortKeyNeverTheRawOne`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testTheSessionKnowsItsTaskAndANewLengthNeverRings`,
  `testOnlyASessionSizedFromTheEstimateFollowsIt` (a renamed task renames its session);
- `KannuTests/TaskColorRulesTests.swift`: `testEveryAccentSiteReadsTheSessionAccent`,
  `testNoAccentSiteOutsideTimerManagerReadsThePresetColour`, `testTimerManagerClearsTheSessionTint`.

**Not pinned:** that recolouring a task recolours only the session it was started in
(`TimerManager.updateSessionTint`).

#### Scenario: A GitLab task in a nested group
- **WHEN** the user times a GitLab issue from `acme_corporation/applications/orders-api`
- **THEN** the session is named by the issue's title, with "orders-api #4264" as a chip beside it

### Requirement: A task's session runs for what is left of its estimate, and follows it
Started from a task's ▶ (`TasksManager.start(_:)`), a session SHALL run for what is left of the task's estimate, or
for the default session length (25 minutes unless changed) when the task has no estimate or none is left. Only such a
session SHALL follow later edits of the estimate. A block, a preset or a typed length started for a task, SHALL keep
its length and ring like a preset. Following an edit SHALL keep what has run: raised, the session counts down the
rest; lowered to or below what has run, it is finished and in overtime at once, silently; raised out of overtime, it
counts down again. A new length SHALL never play the sound or send a session event, and a session an edit has already
finished SHALL NOT ring on its next tick. Only an edit of the estimate SHALL change a running session's length.

**Pinned by:**
- `KannuTests/TaskTimeMathTests.swift`: `testASessionRunsForWhatIsLeftOfTheEstimateOrTheDefault`,
  `testOnlyAnEstimateLeftAtTheSessionsStartIsFollowed`, `testARetargetKeepsWhatHasRun`,
  `testLoweringBelowWhatHasRunIsOvertime`, `testLandingExactlyOnZeroIsOver`, `testRaisingOutOfOvertimeCountsDownAgain`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testOnlyASessionSizedFromTheEstimateFollowsIt`,
  `testTheSessionKnowsItsTaskAndANewLengthNeverRings`.

**Not pinned:** that a session started from a task's ▶ plays the sound at zero only while **Sound when the estimate is
reached** (Brain › Tasks, off by default) is on.

#### Scenario: Raising the estimate of a running task
- **WHEN** a never-timed task with a 25-minute estimate has run 10 minutes, and the user raises the estimate to 40
  minutes
- **THEN** the session's length becomes 40 minutes, with 30 left and the 10 already run kept

#### Scenario: A preset started for a task
- **WHEN** the user times a task with the Break preset and then edits the task's estimate
- **THEN** the session keeps Break's length

### Requirement: Starting from the Timer tab's bar
What the Timer tab's bar starts SHALL follow `TimerTypedStart.route` (`Kannu/managers/TimerSessionName.swift`). With
Tasks or the timer off, every start SHALL be a plain session. Nothing typed, or only `#tag` and `@time` words, SHALL
start a plain session. A task picked from the typed search SHALL be timed as it is. A typed name SHALL be timed as a
task, reusing the first active local task with that title unless the user picked the New row. Done, archived and
remote tasks SHALL never be reused. Matching titles SHALL ignore case, accents, spacing and the Mac's language. A typed
start made before the task file is read SHALL wait for it, and SHALL be answered once the file is read or fails to
read. Show local SHALL turn on only when a typed start adds a task. The Timer tab SHALL build its task list, show the
typed search, draw a pick and route a start only while Tasks and the timer are both on, and every start SHALL clear
the typed name and the pick.

**Pinned by:**
- `KannuTests/TypedSessionTaskTests.swift`: `testWithTasksOffEveryStartIsPlain`, `testNothingTypedStartsPlain`,
  `testAPickedTaskIsTimedAsItIs`, `testATypedNameReusesExceptAfterTheNewRow`,
  `testTheFirstActiveLocalTaskWithTheTitleIsReused`, `testDoneArchivedAndRemoteTasksAreNeverReused`,
  `testTheNameKeyIgnoresCaseAccentsAndSpacing`, `testTheNameKeyIgnoresTheLocale`;
- `KannuTests/TaskQuickAddTests.swift`: `testTheBarRoutesByTheNameAlone`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testATypedStartWaitsForTheFileAndShowsLocalOnlyWhenItAdds`,
  `testTheTimerTabGatesTheTaskListAndClearsWhatItStarted`, `testTitleFoldingIgnoresTheLocale`.

#### Scenario: Typing the name of an existing task
- **WHEN** Tasks is on, an active local task is titled "Write docs", and the user types "write docs" and starts
- **THEN** that task is timed, and no second task is made

#### Scenario: Tasks is off
- **WHEN** Tasks is off and the user types "Write docs" and starts
- **THEN** a plain session named "Write docs" runs, and no task is made

### Requirement: Presets
In Brain › Timer, a preset's tile SHALL start the preset on a press, replacing a timer that runs, and a 0:00 preset
SHALL NOT start. Presets SHALL be edited in their sheet (`TimerPresetSheet`), never inline in Timer's settings. In the
notch, a preset pressed while the Timer tab's task form is open SHALL time what the form shows as a block, after
adding the new task or saving the edited one, and never through `TasksManager.start(_:)`.

**Pinned by:**
- `KannuTests/TimerPageLiveDataRulesTests.swift`: `testTheTimerStartsPausesAndStopsOnlyOnAPress`,
  `testTimerIsAProductPageWithItsActionsAndItsPresetsSheet`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testAPresetWithAFormOpenStartsWhatTheFormShows`;
- `KannuTests/TypedSessionTaskTests.swift`: `testANewTasksFormStartsHoldsOrFallsThrough`,
  `testAnEditsFormTimesItsTaskUnlessTheTaskIsGone`.

**Not pinned:** the three default presets, Focus (25:00), Break (5:00) and Deep Work (45:00)
(`TimerPreset.defaultPresets`).

#### Scenario: A preset over a new task's form
- **WHEN** the notch's task form holds a new task titled "Write docs" and the user presses the Focus preset
- **THEN** the task is added, and Focus's length is timed for it

### Requirement: Brain › Timer acts only on a press and keeps no clock of its own
Brain › Timer (`Kannu/components/Settings/TimerOverview.swift`) SHALL lead with its overview, and its header SHALL
carry the gear and Start timer. Start timer SHALL start the custom timer at its stored length, and SHALL be off while a
timer runs, while the timer is off, and at 0:00. The page SHALL start, pause and stop a timer only on a press, through
the popover's own calls; Pause or Resume SHALL act on the timer as it is at the press, and each press SHALL read the
timer again at once. What the page shows SHALL come through throttled, scoped subscriptions that stop while Brain is
off screen, and its time SHALL move only with the manager's own tick, with no `TimelineView`, `Timer` or counting
`Text` of its own.

**Pinned by:** `KannuTests/TimerPageLiveDataRulesTests.swift`: `testTheTimerComesThroughThrottledScopedSubscriptions`,
`testTheSubscriptionsStopWhileBrainIsOffScreen`, `testThePageKeepsNoClockOfItsOwn`,
`testTheTimerStartsPausesAndStopsOnlyOnAPress`, `testTimerIsAProductPageWithItsActionsAndItsPresetsSheet`.

#### Scenario: A paused timer
- **WHEN** a timer is paused and Brain › Timer is open
- **THEN** nothing on the page moves

#### Scenario: Start timer while a timer runs
- **WHEN** a timer is running
- **THEN** Start timer is off

### Requirement: A running timer keeps the closed notch
The closed notch SHALL show a running timer ahead of the standalone agent light and Caps Lock's indicator, while
the timer's live activity is on (**Enable timer live activity**) and the notch is not set to hide when closed
(`timerOwnsClosedNotch`, `Kannu/ContentView.swift`). The timer SHALL draw the agent light, held steady, in its
centre. An island that hides until hover SHALL stay out while a timer runs, and the hidden-edge hover poll SHALL be
synced again when the timer starts or stops. Caps Lock SHALL flash rather than hold the notch while a timer runs, and a
timer that starts while Caps Lock's indicator is held SHALL end it. The closed notch's finished label SHALL drop when
the session leaves its finish or its overtime, and never act after a stop.

**Pinned by:**
- `KannuTests/ClosedNotchTimerRulesTests.swift`: `testTheClosedNotchGivesARunningTimerItsPlace`,
  `testTheTimerDrawsTheLightInItsCentre`, `testTheHoverPollFollowsTheTimer`, `testCapsLockFlashesWhileATimerRuns`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testTheClosedNotchDropsItsFinishedLabelLeavingOvertime`.

#### Scenario: An agent changes state while a timer runs
- **WHEN** a timer runs in the closed notch with no music playing, and an agent changes state
- **THEN** the timer stays, with the agent's light in its centre

#### Scenario: Caps Lock with a timer running
- **WHEN** the user turns Caps Lock on while a timer runs
- **THEN** Caps Lock's indicator flashes, and the timer keeps the closed notch

### Requirement: The Timer tab fits the notch as it is
The Timer tab's composer SHALL be sized by `TimerComposerMetrics` to the tab's smallest height budget, so the notch
never grows for the Timer tab, and its buttons SHALL stay comfortably clickable. The Hours, Minutes and Seconds boxes
SHALL show two digits at rest; while typing they SHALL take digits only, shift like a clock for a digit too many, and
never pass their range. Each box SHALL be a `DurationDigitField` whose font is set when it is made, at the box's own
size with its digits centred and fitting the box, under no clip mask, and a covered box SHALL be disabled.

**Pinned by:**
- `KannuTests/TimerComposerMetricsTests.swift`: `testEveryStyleFitsTheSmallestBudget`,
  `testTheButtonsStayComfortablyClickable`;
- `KannuTests/TimerComposerMetricsRulesTests.swift`: `testTheComposerIsSizedByTheMetrics`,
  `testTheNotchDoesNotGrowForTheTimerTab`;
- `KannuTests/TimerDurationDigitsTests.swift`: `testTheBoxShowsTwoDigitsAtRest`, `testTheValueIsTheDigitsKeptInRange`,
  `testTypingKeepsTheUsersTextWhenItIsAlreadyFine`, `testTypingShiftsLikeAClockAndNeverPassesTheRange`;
- `KannuTests/TimerDurationFieldRulesTests.swift`: `testTheDurationBoxIsTheWrapperUnderNoClip`,
  `testTheWrapperFixesItsFontAndSize`, `testTheDigitsFitTheirBox`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testACoveredDurationBoxIsDisabled`.

#### Scenario: Opening the Timer tab
- **WHEN** the user opens the Timer tab at the smallest notch height
- **THEN** the notch keeps its height, and the composer fits inside it

### Requirement: The Timer tab's side column holds Tasks and Presets
The Timer tab's side column SHALL open on Tasks when Tasks is on and Jira or GitLab is connected, meaning a host is
set, whatever its Sync switch says; else on Presets when presets are shown in the notch; else on Tasks
(`TimerSidePage.initial`, `Kannu/managers/TimerSidePage.swift`). A two-finger swipe anywhere over the tab SHALL change
the page: fingers moving left bring in Presets, and fingers moving right bring back Tasks. Only a gesture at least
40 pt sideways, and more than 1.5 times as far sideways as vertically, SHALL count, and one gesture SHALL change the
page at most once. The swipe SHALL stand aside over the ruler, whose own sideways scroll sets the minutes, judged by
the ruler's frame first. The column SHALL host no `List`. Only the Tasks page SHALL read `TasksManager.shared`, so the
manager is never built while Tasks is off, and a task's ▶ SHALL do nothing more when its start fails.

**Pinned by:**
- `KannuTests/TimerSidePageTests.swift`: `testTheInitialPageTruthTable`,
  `testAConnectedSourceOpensTasksEvenWithPresetsOn`, `testAConnectionWithoutTheTasksPageNeverOpensTasks`,
  `testFingersMovingLeftBringInPresets`, `testFingersMovingRightBringBackTasks`,
  `testTheThresholdIsInclusiveAndShortSwipesDoNothing`, `testAVerticalDominantGestureIsIgnored`,
  `testAGestureFlipsAtMostOnce`, `testScrollingDownAndBackUpNeverFlips`;
- `KannuTests/TimerSideColumnRulesTests.swift`: `testNotchTimerViewNeverTouchesTasksManager`,
  `testOnlyTheTasksPageReadsTheManager`, `testATaskStartsOnlyWhenTheManagerSaysItDid`,
  `testConnectedMeansAHostIsSetNotThatSyncIsOn`, `testTheSwipeCoversTheWholeTab`, `testTheRulerKeepsItsSidewaysScroll`,
  `testTheSwipeYieldsToTheRulerByGeometry`, `testTheColumnHostsNoList`.

#### Scenario: No source connected
- **WHEN** Tasks is on, presets are shown in the notch, and neither Jira nor GitLab is connected
- **THEN** the side column opens on Presets

#### Scenario: Scrolling the task list
- **WHEN** the user scrolls the task list down and back up in one gesture, drifting sideways
- **THEN** the page does not change

### Requirement: The Timer tab holds the notch open only for the task form
The Timer tab's fields and menus SHALL hold nothing open, except the task form while one of its fields has focus. The
name field SHALL lose its focus on a click into another app and when a timer starts or stops, and a timer starting or
stopping SHALL close the task form. The running task's form SHALL close on its session's own signals: when the timed
task changes and when the session finishes.

**Pinned by:**
- `KannuTests/TimerSideColumnRulesTests.swift`: `testTheTimerTabsFieldsAndMenusHoldNothingOpen`,
  `testTheTaskFormHoldsTheNotchOnlyWhileAFieldHasFocus`;
- `KannuTests/TimerLifecycleRulesTests.swift`: `testTheNotchDropsTheNameFieldFocusWhenTheFieldCannotBeUsed`;
- `KannuTests/TimerTaskSessionRulesTests.swift`: `testTheTimerTabGatesTheTaskListAndClearsWhatItStarted`.

#### Scenario: A click into another app
- **WHEN** the session name field has focus and the user clicks into another app
- **THEN** the field loses its focus, and the notch can close
