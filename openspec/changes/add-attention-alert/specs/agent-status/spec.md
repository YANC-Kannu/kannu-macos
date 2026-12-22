## ADDED Requirements

### Requirement: The attention alert is on by default
Kannu SHALL ship the attention alert switched on (`Defaults[.attentionAlertEnabled]`, default `true`), for a new install
and for an install that never chose. An install that switched it off SHALL stay off. Brain › Agents
SHALL offer a switch for it, a sound picker (`Defaults[.attentionAlertSound]`) and a button that previews the chosen
sound. The picker SHALL list None, then Kannu alarm (the timer's bundled `timer.mp3`), then the 14 macOS system sounds by
name, with Glass as the default. A saved system sound's stored value SHALL keep loading. The preview button SHALL be
disabled while None is chosen. Settings search SHALL land on the switch's row.

#### Scenario: A fresh install alerts
- **WHEN** a new user finishes onboarding and an agent turns yellow
- **THEN** Kannu plays Glass and runs the shimmer

#### Scenario: An install that switched it off
- **WHEN** a user who turned the alert off updates Kannu and an agent turns yellow
- **THEN** Kannu plays no sound and runs no shimmer

#### Scenario: Previewing a sound
- **WHEN** the user picks a sound and presses the preview button
- **THEN** Kannu plays that sound once, whether or not the alert is on

#### Scenario: None gives the shimmer only
- **WHEN** the sound is None and an agent turns yellow
- **THEN** Kannu plays nothing and runs the shimmer

#### Scenario: Kannu alarm plays once
- **WHEN** the sound is Kannu alarm and an agent turns yellow
- **THEN** Kannu plays `timer.mp3` once, never looped

#### Scenario: Kannu alarm fades out when the flash ends
- **WHEN** the sound is Kannu alarm and an alert plays it
- **THEN** it plays at full volume, fades out over its last 0.4 seconds, and is silent when the flash ends at about
  2.4 seconds; a new alert or Play sound restarts it at full volume

### Requirement: One alert per session per yellow episode
With the alert on, Kannu SHALL alert when a visible, non-simulated agent session enters `awaitingInput`. A session
that stays yellow SHALL NOT alert again. A session that leaves yellow (or stops being visible) and turns yellow again
SHALL start a new episode. Sessions that turn yellow within 3 seconds of an alert SHALL be covered by that alert.

#### Scenario: A session stays yellow
- **WHEN** a session turns yellow, alerts, and the monitor republishes it yellow many times
- **THEN** Kannu alerts once

#### Scenario: Several sessions turn yellow together
- **WHEN** two sessions turn yellow in the same rescan, or a second one within 3 seconds of the first
- **THEN** Kannu alerts once

#### Scenario: A session asks again
- **WHEN** a session that alerted goes green after the user answers, and later turns yellow again
- **THEN** Kannu alerts again

### Requirement: The alert shows on the notch and on the lock screen
An alert SHALL play the chosen sound and draw one shimmer across the notch's body. While the Mac is locked, the same
shimmer SHALL draw on the lock-screen pill (`LockScreenLiveActivityOverlay`), the only Kannu window shown there. When
the lock-screen live activity is off, the pill SHALL show for the alert alone
(`LockScreenLiveActivityWindowManager.flashForAttentionAlert`) and go when the flash ends, through one sleep that
unlocking cancels.
The shimmer SHALL end by itself: a bounded animation with no repeating timer, no `repeatForever` and no
`TimelineView`.

#### Scenario: Locked Mac
- **WHEN** the Mac is locked, the lock-screen pill is shown, and an agent turns yellow
- **THEN** the sound plays and the shimmer runs across the pill

#### Scenario: Locked Mac with the lock-screen live activity off
- **WHEN** the Mac is locked, the lock-screen live activity is off, and an agent turns yellow
- **THEN** the pill appears, the shimmer runs across it, and the pill goes when the flash ends

#### Scenario: Unlocking during the flash
- **WHEN** the pill is showing for an alert and the user unlocks the Mac
- **THEN** the pill's pending hide is cancelled and the pill goes with the unlock

### Requirement: On a notched screen the shimmer runs out from the camera housing
On a notched MacBook's built-in display, outside Dynamic Island mode, the shimmer on the closed notch SHALL be two
mirrored bands that start on the edges of the camera housing, which has no pixels, and run outward, one across each
side of the notch, until they are past its ends, on the same clock: two sweeps of 1.0 second inside the 2.4-second
flash, starting on the frame the sound starts. A display without a notch, Dynamic Island mode and the open notch SHALL keep one band
across the whole notch. The lock-screen pill SHALL follow the same rule for its own middle.

#### Scenario: Notched MacBook, closed notch
- **WHEN** an agent turns yellow on a notched MacBook's built-in display with the notch closed
- **THEN** a band starts on each edge of the camera housing and sweeps outward across that side, twice, and no
  band runs behind the housing

#### Scenario: A display without a notch
- **WHEN** an agent turns yellow and the notch is on a display without a notch, or in Dynamic Island mode
- **THEN** one band crosses the notch from side to side, twice

### Requirement: The lock-screen pill shows the agent during a flash
While the Mac is locked, each attention flash SHALL show the waiting agent's dot and app icon on the lock-screen pill,
so the shimmer crosses them, never a bare lock icon. With the lock-screen live activity on, each flash SHALL arm the
pill's 7-second agent reveal, through a subscription to the flash, without observing the manager. With it off, the
pill SHALL show for the flash alone with the agent in it (`flashForAttentionAlert`). Neither SHALL change the pill
window's size, open the notch or start a repeating timer.

#### Scenario: Locked, lock-screen live activity on
- **WHEN** the Mac is locked with the lock-screen live activity on and an agent turns yellow
- **THEN** the pill swaps its lock icon for the agent's dot and app icon for 7 seconds, the shimmer crosses them, and
  the lock icon returns

#### Scenario: Locked, lock-screen live activity off
- **WHEN** the Mac is locked with the lock-screen live activity off and an agent turns yellow
- **THEN** the pill appears with the agent's dot and app icon, the shimmer crosses them, and the pill goes when the
  flash ends

#### Scenario: Locked, another agent has finished
- **WHEN** the Mac is locked, one agent has finished (red) and another agent turns yellow
- **THEN** the pill shows the waiting agent's yellow dot and app icon for the flash, not the finished agent's red
  dot and icon

### Requirement: Each alert decision is logged without names
Kannu SHALL log every alert decision, an update that finds a session freshly yellow, in the `AttentionAlert` category:
how many sessions are freshly yellow, every gate's value, whether it fired, was gated or was coalesced, and the
sound's stored name. It SHALL log each sound it plays and whether it started. The log SHALL hold counts and switches
only, never a chat name, project, path or title, and SHALL log nothing for a rescan that decides nothing.

#### Scenario: A yellow that fires
- **WHEN** an agent turns yellow with every gate open
- **THEN** the log reads `decision fresh=1 mayAlert=true … outcome=fired sound=Glass`, then the play and the flash

#### Scenario: A yellow inside the quiet start
- **WHEN** an agent turns yellow in the first 10 seconds after the alert starts
- **THEN** the log reads `outcome=gated` with `quiet=true`, and Kannu plays nothing

### Requirement: Reduce Motion gives a static glow
When the system's Reduce Motion setting is on at the moment of the alert, Kannu SHALL draw a static glow in the
awaiting-input colour instead of the moving shimmer.

#### Scenario: Reduce Motion on
- **WHEN** Reduce Motion is on and an agent turns yellow
- **THEN** the notch shows a still glow for the alert's duration, with no sweep

### Requirement: Nothing alerts before the Terms and onboarding
The alert's source SHALL start only inside `continueLaunch()`, after the Terms of Use are accepted. It SHALL NOT alert
until onboarding is complete. Yellows already showing when it starts, or when the switch turns on, SHALL be recorded
and SHALL NOT alert.

#### Scenario: Onboarding not finished
- **WHEN** the Terms are accepted, onboarding is still open, the switch is on and an agent turns yellow
- **THEN** Kannu does not alert

#### Scenario: Relaunch with a waiting agent
- **WHEN** Kannu relaunches while an agent is already yellow
- **THEN** Kannu does not alert for that agent's current wait
