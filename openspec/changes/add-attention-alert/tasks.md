# Tasks: add-attention-alert

Tags: **[Mac]** needs a Mac to build, test or render; **[David]** his decision or his yes.
Nothing is committed, pushed or opened as a PR without David's yes in the current chat turn.

## 1. Logic
- [x] 1.1 `AttentionAlertTracker` (pure, in the test target): per-session yellow episodes, the 3-second coalesce, the
  quiet start, and the Reduce Motion style.
- [x] 1.2 `AttentionAlertManager`: fed by `AgentStatusNotificationBridge`'s session subscription, gated on the switch
  and on onboarding, plays the sound and publishes one bounded flash.

## 2. Drawing
- [x] 2.1 `AttentionAlertOverlay`: a two-sweep shimmer, or a static glow under Reduce Motion, in the awaiting-input
  colour.
- [x] 2.2 Draw it in the notch's body fill (`ContentView.notchBodyFill`) and on the lock-screen pill
  (`LockScreenLiveActivityOverlay`).

## 3. Setting
- [x] 3.1 `Defaults` keys `attentionAlertEnabled` (false in 2.0.0; true since 2.0.1, task 6.1) and `attentionAlertSound`.
- [x] 3.2 The Brain › Agents row with the sound picker and the preview button, its `settingsSearchIndex` entry, and
  every new string in all 17 languages.

## 4. David's answers on #70 (2026-11-17)
- [x] 4.1 Sounds: None (shimmer only) and Kannu alarm (`timer.mp3`, once) ahead of the macOS sounds; Play sound off
  for None; stored values unchanged.
- [x] 4.2 The pill shows for the alert while locked with the lock-screen live activity off: one sleep, cancelled on
  unlock.
- [x] 4.3 Spec scenarios, tests, strings in all 17 languages, the CHANGELOG entry and the boards.
- [x] 4.4 Kannu alarm fades out and stops as the flash ends, about 2.4 s ("Fade at ~2.4 s").

## 5. Gates
- [x] 5.1 Rule tests: off by default; one alert per episode, several sessions at once included; Reduce Motion's static
  glow; nothing before the Terms or onboarding. [Mac]
- [x] 5.2 Full KannuTests and the Debug build, with compile tasks confirmed. [Mac]
- [x] 5.3 A snapshot board of the shimmer, the glow and the setting row, from a fixture, before and after. [Mac]
- [x] 5.4 `bash .githooks/pre-commit` with the CHANGELOG entry staged. [Mac]
- [x] 5.5 David's yes to commit, push and open the PR into `development`. [David]
- [ ] 5.6 A live check on the installed build: a real yellow, unlocked and locked. [Mac] [David]

## 6. On by default (2.0.1)
- [x] 6.1 `attentionAlertEnabled` defaults to true, for everyone who never chose (David, 2026-11-29). The requirement
  and its scenarios say so; `AttentionAlertRulesTests` pins the new default. No string changes.
- [ ] 6.2 A live check on the installed build: a yellow after updating from 2.0.0 with the switch never touched. [David]

## 7. Noticeable on a notched Mac (2026-12-05)
David, of his Debug build when an agent turns yellow: "Nothing at all". The macOS log showed the alert firing: the
yellow at 13:11:58.157 IST, a Glass-format audio stream started on the built-in speakers at 13:11:58.163. The cause
was perception: most of the sweep ran behind the camera housing.
- [x] 7.1 The `AttentionAlert` decision log: fresh yellows, every gate, the outcome and the sound; counts only.
- [x] 7.2 Two mirrored bands out of the housing's edges on a notched built-in display (`AttentionAlertSweep`); one
  band elsewhere; the same two sweeps, flash and sound.
- [x] 7.3 Each flash arms the lock-screen pill's 7-s agent reveal with the live activity on; the pill's middle is
  the housing too.
- [x] 7.4 Unit tests (bands, coverage, the pill's arming, the decision), rules tests with planted offenders, the board
  with the housing drawn in, `docs/SETTINGS.md`, the CHANGELOG entry and the release-notes line. [Mac]
- [ ] 7.5 On David's Mac: Glass and a sweep on both sides of the notch within about 1 s of a chat asking; locked, the
  pill shows the dot and icon with the sweep. [Mac] [David]
