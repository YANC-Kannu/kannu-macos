# Regressions and the invariants that keep breaking

Kannu's agent-status subsystem has a memory problem: the same handful of rules get
re-broken by well-intentioned changes, because the rule lives in someone's head (or in a
comment nobody re-reads) rather than in something that fails.

This file is the ledger. Every entry is a rule that has **actually broken more than once**,
with the commits to prove it. It is not a style guide and not a wish list — if an entry
here has never cost a real bug, delete it.

**Read this before touching anything under `Kannu/managers/AgentStatus/`.**

> **The commit hashes cited below predate the 2026-09-03 history reset.** `main` was rebuilt that
> day on a new root commit, so those hashes do not resolve in a fresh clone — they survive only in
> archived copies of the pre-reset history. Every rule, failure mode and guard described here is
> unaffected; treat the hashes as provenance for the story, not as something you can `git show`.

---

## How to use this

- **Before editing** a file listed in [Danger zones](#danger-zones), read the entries that
  reference it.
- **When a bug recurs**, add an entry — the second occurrence is the signal, not the tenth.
- **Prefer a guard to a paragraph.** Every invariant below that broke *after* being written
  down proves prose alone does not hold. Where a mechanical check is cheap, it is listed
  under **Guard** and it exists; where it is missing, the entry says so.

---

## 1. The hook script mirror must match the embedded copy

**Rule:** `AgentHookInstaller.swift` embeds the authoritative hook script.
`scripts/kannu-agent-status.sh` is a generated mirror. They must always carry the same
`KANNU_HOOK_SCRIPT_VERSION`.

**Broken 3 times.** Drifted at `80ce9e1` (2026-08-06, v24 vs v23) → resynced `709457e`
(2026-08-09) → drifted again (v26 vs v25) → resynced `fe12f7d` (2026-08-19) → **drifted a
third time on `development`** and was still drifted when this file was written (v24 vs v23).

**Why it keeps happening:** two copies of one artifact, and only one of them is exercised by
the app. The embedded copy is what the app installs and what every developer tests; the
mirror is what `scripts/install-cursor-hooks.sh` hands to users. Nothing links them, so the
mirror rots invisibly.

**What it cost:** between 2026-08-06 and 2026-08-19, a user who installed Cursor hooks via
the script got a version without the `flock` serialisation and without the atomic
temp-then-`os.replace` write — the exact races later measured at 11/200 lost urgent states
and 14/4825 torn reads.

**Guard — exists.** `.githooks/pre-commit` compares the two version markers and, since v34, the
bodies too (the embedded literal de-indented by 8 spaces, the marker interpolation substituted,
against the mirror byte for byte) — a body edit without a matching copy fails the commit.
`HookScriptTests.testEmbeddedScriptMatchesTheMirror` runs the same comparison in CI.

**v34 addendum — no backslash in the Python.** The embedded copy is a plain Swift string literal:
`"\n"` in the Python becomes a real newline in the installed script, `"\U000E0000"` does not
compile, and escaping them makes the two copies differ. Build code points and regex character
classes with `chr()` (the hidden-text scan does exactly that). The pre-commit hook and the same
test reject any backslash in the mirror's Python body. v35 keeps to it: the secret patterns use
lookarounds and character classes, not `\b`, and check the "no word character before" edge in code
(a leading lookbehind also made a 1 MB scan 40 times slower — a regex that starts with its literal
lets the engine skip ahead). v37: never read the agent's terminal from the hook's own session —
Claude Code starts every hook in a session of its own, so v35's lookup found nothing and re-ran on
every event; the terminal is the nearest ancestor that has one
(`HookScriptTests.testATerminalIsFoundAboveADetachedHook`). Before this guard existed, the rule was: diff
the two Python bodies (extract each heredoc, strip the embedded copy's 8-space indent) and expect
byte identity. Regenerate the mirror from the embedded literal
rather than hand-editing it; hand-editing is how `quota_exceeded` had to be typed into both copies
separately (`817f114`). Since v30, `KannuTests/HookScriptTests.swift` executes the mirror as a
subprocess and pins the merge and lock behaviour, so a behavioural drift in the mirror fails CI even
when the markers agree. The Claude statusline script (`writeUsageScript` ↔
`scripts/kannu-usage-status.sh`, `KANNU_USAGE_SCRIPT_VERSION`) has the same two-copy shape; since v4
the pre-commit hook checks its markers too and `KannuTests/UsageScriptTests.swift` executes its mirror.

**v39 addendum — turn keys ride every write, and never the clock.** `turn_started_ms`,
`turn_ended_ms`, `turn_tool_calls`, `turn_tool_ids`, `turn_transcript_offset` and
`transcript_path` are computed after the priority merge and written by all three write paths
(payload, the 2 s merge's preserved `ts`, the sticky-yellow rewrite of `existing`). They never
change `state` or `ts` (entry 12). A turn starts only on a prompt event, or on a wake event when the
file has no turn; work after a Stop without a new prompt reopens the same turn, and (v40) a prompt
that arrives while the request is still running joins it — keying a restart on "woken after a stop"
made every background-task wake restart the displayed run time, and keying one on "a prompt" did
the same, because Claude Code submits a background task's result as a `UserPromptSubmit`
(measured live: a `sleep` finishing restarted the turn). The
computation is wrapped in `try/except` with the carried turn as fallback: an uncaught error there
would cost the light and the allow line. One known hole: a
file Kannu deletes as stale takes its turn with it — never "fix" that by treating an empty file as
the end of a turn, which would split it. Guards: the `HookScriptTests` "v39" group, run twice
(Homebrew's Python and `/usr/bin/python3` 3.9).

**v41 addendum — the payload goes through a file, and the allow line is unconditional.** The v39
note used to list a second hole, "a payload over ~1 MiB never reaches Python, so that call is
uncounted". It was worse than uncounted: exported as `KANNU_INPUT`, a tool input past ARG_MAX made
`execve` fail with "Argument list too long" before the heredoc ran, and the wrapper fell through
to `exit 0` — no status write, no allow line, so Cursor lost its `permission:allow` for that call
and every provider's light froze on the previous state (reproduced 2026-09-16 with a 1.5 MB
`tool_input`; the no-python3 fallback was strictly better, it printed the line). The wrapper now
writes stdin to a `mktemp` file in the status directory and Python reads and unlinks it, capped at
16 MiB — past the cap the event still updates the light, uncounted. And the two `write_status`
calls were the only unwrapped step left on the write path: an `os.replace` failure (full disk, a
path replaced by a directory) raised past `emit()`. Both are wrapped; the allow line prints no
matter what the write did. Guards: `testAPayloadPastArgMaxStillWritesTheStatusAndPrintsTheAllowLine`
and `testAFailedStatusWriteStillPrintsTheAllowLine`.

**v42 addendum — the hook can say no, on two hosts, under the user's own policy.** Until v42 the
only stdout the script ever wrote was the allow line. `emit()` now has one deny branch, and three
things gate it, all of them pinned: a rule in `~/.kannu/agent-policy.json` matched (the hook is the
only matcher; Swift only validates the file, so the two cannot drift), the `.kannu-policy-enforce`
marker exists (`Defaults[.enforceAgentPolicy]`, off by default), and the host's documented contract
has a deny — Claude Code `PreToolUse` (`permissionDecision`) and Cursor's pre events (`permission`).
Every other provider gets the finding only, Codex included: it validates strictly and its deny is
unverified. Rules: a deny never also says allow; the policy file is untrusted input with caps and
no regex, and anything malformed means *no policy* — the hook never fails closed on its own
configuration; the matched rule is recorded, never the command line. Guards: the `HookScriptTests`
"Agent policy (v42)" group (`…RefusedOnClaudeCodeWhenBlockingIsOn`, `…RefusedOnCursorAndOnlyReportedElsewhere`,
`…MatchingIsByWordNotBySubstring`, `…MalformedPolicyMeansNoPolicyAndTheHookStillAnswers`),
`AgentPolicyTests` for the file's shape. Widen `POLICY_DENY_EVENTS` only after a live check on that host.

**v42 follow-up — "cannot drift" drifted, twice, on what counts as valid.** Matching lives only in
the hook, but *validity* is checked on both sides, and Settings kept calling files valid that the
hook ignored, so it showed "N rules" while nothing was reported or blocked. First a null reason
(fixed in the hook; `testANullReasonIsAnAbsentReasonInTheHookToo`). Then, found when "Open in Editor"
made hand edits the normal path, `JSONSerialization` and Swift strings were more lenient than the
hook's Python in eight ways: trailing commas, a UTF-8 BOM, UTF-16/32 input, duplicate keys (Swift
kept the first, Python keeps the last), `version` compared via `intValue` (1.5 passed), the length cap
counted in grapheme clusters instead of code points, whitespace as a space instead of Unicode
whitespace, and a symlinked file (the hook `lstat`s). All fixed on the Swift side: the hook is the
authority and a danger zone. Rule: **whatever `AgentPolicy.parse` accepts, `load_policy` must
use.** Where the hook is more lenient (NaN in an unused key, a duplicate key), Settings may only err
toward "not in effect". Guard: `HookScriptTests.testSettingsAndTheHookAgreeOnWhatIsAPolicy` feeds the
same bytes to both; it failed 12 times against the old parser. Add a case there for any new check.

**v43 addendum — a keychain lookup is not a password read.** Every `security find-*-password` used
to be recorded as `keychain` and shown as "The agent read the keychain" at High, even without `-w`
or `-g`, when the command returns no secret, only whether an item exists. v43 records that shape as
`keychain_item`, which Swift grades Medium with its own wording; `-w`/`-g`, `dump-keychain` and
`export` stay `keychain`, and any doubt (`-sgithub`, `-a -w`) stays `keychain`. The same change
closes a gap: `security`'s global `-p` takes a value, which was read as the subcommand, so
`security -p x find-generic-password -w` recorded nothing at all. Rules: a new category goes into
`SP_CATEGORIES` too, or `carried_paths` drops it on the session's next write; records written by
older hooks keep their category and wording, never re-graded after the fact. Guards:
`HookScriptTests.testAKeychainLookupIsNotAPasswordRead` (fails 4 times against v42),
`SensitivePathSightingTests`.

**v44 addendum — two new events, one new turn key.** `SubagentStart` and `SubagentStop` join the
Claude table. They arrive through the version migration, which reinstalls any provider whose script
is behind. `claudeCoreInstalledEvents` is unchanged, so an older install still reports installed
and upgrades itself.

The turn carries `turn_bg_agents` (entry 5, 2026-10-04 addendum). Two rules:
- A new turn key goes into `TURN_KEYS`, or the write path never clears it and a stale value
  outlives its turn.
- Nothing from `background_tasks` but a count is written.

**v45 addendum — other hosts read Kannu's Claude file.** Cursor runs `~/.claude/settings.json` as a
"third-party config" (seen in Cursor's own hook log on 2026-09-10), and VS Code does too with
`chat.useClaudeHooks` on. Cursor sent its chats through the Claude hook, which filed them as Claude
sessions. VS Code ignores matchers, so it ran the `gated` group for every tool and turned each one
yellow. Rules:
- A payload with `cursor_version` is only ever filed by Kannu's Cursor hook. Any other provider writes
  nothing, and still gives its usual answer, the policy deny included: Cursor maps a Claude
  `permissionDecision` to its own `permission` (cursor.com/docs/reference/third-party-hooks), so the
  skip goes after the policy check, never before it. The first v45 draft skipped first and allowed
  what an enforced rule had refused under v44. So a Cursor chat is tracked, and its secret,
  hidden-text and sensitive-file sightings recorded, only when Kannu's Cursor hook is installed.
- A matcher key in the script holds only for the tools its group names.
- A label is never written as a chat's name where a log title exists. The hook's name outranks
  `ai-title` on the card (entry 5), so "Quota exceeded" is Antigravity's only.
- One thing the user typed is one sighting. Claude fires `UserPromptSubmit` and then
  `UserPromptExpansion` for a slash command, both with the typed `prompt`; the second look
  (`SEC_RECHECK_EVENTS`) adds a sighting not yet on disk, never a count.

Cursor's permission hooks answer the documented `{"permission":"allow"}`, with no `continue`; the
deny shape is unchanged. The Cursor table gains `sessionEnd`, `subagentStart` and `subagentStop`.
The installed check now reads a fixed `cursorCoreInstalledEvents`, as Claude's always has (entry 6).
Both tables moved into `AgentHookLayout`, so the logic target pins them. Cursor fires its subagent
events in the parent's conversation, so they go to a file of the subagent's own (`subagent_id`, with
`parent_id`). A `subagentStop` without an id writes nothing: in the parent's file it would have
shown a running chat as finished. Cursor's documented `subagentStop` carries no id, so today a Cursor
subagent's file stays `thinking` until the stale cap. That leftover never outranks a chat that is
working or waiting, the fold ignores it once the chat's turn ends, and only Claude files outlive the
cap. Guards: the `HookScriptTests` v45
group, run again under `/usr/bin/python3` 3.9, and the v45 cases in `AgentHookLayoutTests`.

**v46 addendum — Antigravity's hooks, from its docs only.** Antigravity changed its hooks.json:
the top level maps a hook's name to its configuration, only `PreToolUse` and `PostToolUse` take
matcher groups, and `UserPromptSubmit` is not an event. Since 2.6.0 it rejects a configuration that
can never run instead of ignoring it. Kannu's v45 file was Claude-shaped, so Antigravity read it as a
hook named "hooks" with no runnable handler. Kannu now writes one `kannu-agent-status` entry to
`~/.gemini/config/hooks.json`, the one global file the docs list. `AgentHookLayout` gives Antigravity's
files the `.namedHooks` shape. The two files an older Kannu also wrote are `.stripOnly`: install and
uninstall remove Kannu's entries from them, old shape and new, and never write there (entry 6).
The script reads `toolCall.name`/`toolCall.args`, `transcriptPath` and `fullyIdle`. `PreToolUse` and
`Stop` answer `{"decision":"allow"}`, because the docs mark `decision` required on both. `allow`
defers to the next hook or the default policy. Every other event answers `{}`. Rules:
- The Antigravity deny (`{"decision":"deny","reason":…}`) widens `POLICY_DENY_EVENTS` on the docs
  alone. That breaks the v42 rule "only after a live check". The deny is the documented one, and the
  host now requires a decision on every call anyway. Run a live check before widening it further.
  A change to `POLICY_DENY_EVENTS` changes what the user opts into, so the **Block matching tool
  calls** row, the `enforceAgentPolicy` doc comment and `docs/ADR.md` section 9 must name the same
  hosts. The first v46 draft widened the table and left the row saying only Claude Code and Cursor
  refuse (caught in review). Guard: `ADRDocsTests.testEveryHostThatCanRefuseIsNamedWhereTheUserOptsIn`
  reads the mirror's table and the three texts from the source tree.
- Antigravity has no prompt event, so a turn starts at the first model call of a run
  (`PreInvocation` with `invocationNum` 0, never `false`). A `Stop` with `fullyIdle: false` and no
  error keeps the light green and the turn open.
- The installed check reads the fixed `antigravityCoreInstalledEvents`, as Claude's and Cursor's do.
  A v45 file fails it and upgrades through the version migration, which is gated on the script.
  `migrateAntigravityHookShapeIfNeeded` catches an old group left beside a current script.

Guards: the `HookScriptTests` v46 group, run again under `/usr/bin/python3` 3.9, and the v46 cases
in `AgentHookLayoutTests`. **Missing:** everything above is from antigravity.google/docs/hooks and the
changelog. None of it has run against a real Antigravity.

**v47 addendum — the v40 rule again, after the Stop.** v40 made a prompt that arrives while the
request runs join it, because Claude Code submits a background task's result as a
`UserPromptSubmit`. It still does after the Stop: when an agent that Stop left running finishes,
the result arrives as a prompt whose text starts with `<task-notification>` (checked against a real
captured payload, 2026-10-15), and v44–v46 read it as a new request. The card's run time, tool
calls and tokens restarted every time an agent finished (194 times in one chat). Such a prompt now
resumes the ended turn, keeping its start and transcript offset, but only for Claude, only while
the ended turn recorded `turn_bg_agents`, and only when the tag leads the prompt. A prompt the user
types after the Stop is still a new request, and so is a notification after a Stop that left no
agent running. Guards: the `HookScriptTests` v47 group, run again under `/usr/bin/python3` 3.9.

**v48 addendum (2026-10-29): the payload never touches the disk.** This replaces the file from the
v41 addendum. Python unlinked that file and a trailing `rm` covered a normal exit, but nothing
covered a kill. A hook killed between `mktemp` and the unlink (the 10-second host timeout, an
interrupt, the host quitting) kept the whole payload in `~/.kannu/agent-status/` for good. One Mac
had 33 such files over six weeks, prompts included. The wrapper now runs `exec 3<&0` and Python
reads fd 3. Rules:
- Never move the payload back into a file or the environment. A `trap` cannot catch SIGKILL.
- Keep the heredoc line exactly `python3 <<'PY'`. The pre-commit hook finds the Python body by that
  line for its backslash check, and a changed line makes that check pass on an empty body.
- Read past the cap to the end, and drain fd 3 after a Python run that exits non-zero (v46 read
  stdin before Python started). Otherwise the host blocks writing the rest, or gets a broken pipe.

`continueLaunch()` sweeps leftovers older than 10 minutes (`HookInputLeftovers`). Guards: the
`HookScriptTests` v48 group (normal run, the no-`python3` exit, two failing steps, three kinds of
kill; again under `/usr/bin/python3` 3.9) and `HookInputLeftoversTests`.

**v49 addendum (2026-11-13): Claude runs most of Kannu's hooks async, so state follows start times.**
A user asked why Kannu runs on every prompt. Every Claude group blocked: Claude waited for the hook
once per prompt and twice per tool call, a measured 160–200 ms a run, and 44 runs on one Mac hit the
10-second timeout. Since v49 the installer marks a group `"async": true` unless Kannu may have to
answer in it (`AgentHookLayout.claudeHookIsAsync`). Stop, StopFailure, SubagentStop and SessionEnd
always block, and so does every group that turns the light yellow (PermissionRequest, the gated
PreToolUse, Notification's needs-input group), so its write lands before the user can answer.
PreToolUse blocks while the enforce marker is present, and the hidden-text note events block while
the warn marker is present. Claude ignores an async hook's decision, so a set changed on one side only
leaves an answer Claude never reads. Async hooks keep no order between events, which every earlier
version could assume. Rules:
- `event_started_ms` rides every write path, as the v39 turn keys do. An event that started before
  the one behind the file's state changes nothing but its sightings, and its tool call count in the
  turn the call belongs to, never in a turn that started after it.
- A needs-you event is stale only against an ended turn: `stopped`, `quota_exceeded`, or a file that
  records `turn_ended_ms` under a held yellow (the 2 s carry keeps the light over the Stop that ended
  the turn, and the generic PreToolUse of a gated tool derives yellow too). A turn cannot end with its
  request open, so that request was answered. CodeRabbit's review of the first cut found an async
  PermissionRequest landing after the Stop, painting the chat yellow and reopening its turn.
  Against a working state, a parallel request may still be open; let it through, and the 2 s merge
  arbitrates it (entry 12). A quota stop is stale against a newer turn like any stop.
- Keep `signal.alarm(10)`: Claude enforces no timeout on an async hook.

Guards: the `HookScriptTests` out-of-order group, and `AgentHookLayoutTests`, which pins the blocking
sets to the script's `HT_NOTE_EVENTS` and `POLICY_DENY_EVENTS`.

**v51 addendum (2026-12-01): the agent's folder is off the hook's default import path.** For a
program read from stdin, which the heredoc is, Python puts the current directory first on `sys.path`,
as an empty entry. Claude Code runs hooks in its own current directory, the agent's folder. So up to
v50, a `json.py`, `tempfile.py` or `signal.py` there ran inside Kannu's hook, as the user, on every
event (SessionStart included) and before any tool was approved. Reproduced on 2026-12-01 in a scratch
folder with a harmless planted module, under Homebrew's 3.13 and `/usr/bin/python3` 3.9. `json.py`
ran under both.
Of 52 standard-library names sampled, 11 ran under 3.13 and 23 under 3.9. A harmless file with such
a name also cost every event its status write, silently, while the host still got its allow line.
Cursor's own hook log on that Mac shows its user hooks running in `~/.cursor` and `~/.claude`, never
in a project, so Cursor did not reach the hole that way. Rules:
- The Python body's first statement is `import sys`, and its second drops every relative `sys.path`
  entry. Python adds the folder's entry after its own startup imports, and `sys` is built in, so
  nothing has come from the folder yet. An import above them looks there before the guard runs.
- The heredoc line stays exactly `python3 <<'PY'` (the v48 rule). `python3 -I` would also ignore
  `PYTHONPATH` and the user site directory, but it changes that line, so the pre-commit hook's body
  check and the tests' body extraction would have to change with it. A `PYTHONPATH` that the user or
  the host sets still applies. Startup makes each of its entries absolute, so the guard keeps one that
  points into the folder, and a `sitecustomize.py` on it runs before the guard. The guarantee covers
  the entry Python adds for the folder the hook runs in, nothing more.
- The usage status line (`KANNU_USAGE_SCRIPT_VERSION` 5) runs two programs the same way, and both
  carry the same guard.

Guards: the `HookScriptTests` v51 group (12 planted modules, each lazy import reached once, under both
Pythons; the first two statements pinned) and the `UsageScriptTests` v5 group (both programs, in both
copies).

---

## 2. The active-state staleness window must exceed the longest tool call

**Rule:** `activeStaleMs` / `runningStaleSeconds` = 360s. Do not shorten it.

**Broken once, and the break was subtle.** 360s from `511e33b` → dropped to **15s** by
`709457e` (2026-08-09, titled "green traffic light lingering during idle time") → restored
by `817f114` (2026-08-18) after review caught it.

**Why it keeps happening:** it looks like a tuning knob for a false-*green* complaint. It is
actually the thing preventing a false-*red* for every hook-only provider. Codex, VS Code and
Antigravity write **no status file at all during a tool call** — the file is silent for the
tool's entire duration. A 15s window marks any tool call longer than 15 seconds as stopped.

**The deeper lesson:** the real cause of that false-green was elsewhere (transcript tail
parsing, `80ce9e1`; the demotion arm, `24b2ef2`). Shortening a timeout to fix a state bug
trades one wrong colour for another. Fix the state machine, not the clock. (Entry 12 is the
same lesson on the yellow light: its clock became the only exit, and a true yellow died on it.)

**Guard — exists.** `RegressionGuardTests.testHookOnlyProviderMidToolCallStaysActiveAt*`.
Verified to fail when the default is set back to `15_000`.

**2026-11-18 addendum — Claude's `busy` is evidence of work.** A Claude Desktop Code-tab chat can
think or run one tool for many minutes with no hook event. Past 360 s its green rested on the passive
tail alone, whose `.working` lasts 600 s from the last record, so a long stretch went dim while Claude's
own record, `~/.claude/sessions/<pid>.json`, said `busy` the whole time — read, but used only for
background agents. Now `busy` (`claudeBusy`), with a live process, keeps an `executing` or `thinking`
hook session green (`holdsActiveRun`: `resolveHookState`'s `holdActiveRun`, and the reconciler's busy
arm ahead of the demote arm). `waiting`, `shell` and `idle` do not count. The 360 s window is
unchanged and still rules everything else: this adds evidence, it does not lengthen a clock. Guards:
`RegressionGuardTests.testClaudesBusyRecordHoldsAnAgedRunGreen`,
`ClaudeReconcilerTests.testClaudesBusyRecordKeepsAnAgedRunGreen`.

---

## 3. `.unknown` on a live process means working, never idle

**Rule:** when the transcript tail cannot be parsed but the process is alive, map to a
working state.

**Flipped 3 times, fixed twice independently.** `80ce9e1` → idle. `f46a323` (2026-08-18,
antigravity branch) → thinking. `24b2ef2` (2026-08-21, development) → idle again, in a
newly-written function. `397743d` → thinking.

**Why it keeps happening:** "unknown" reads like "nothing is happening", so idle feels like
the safe default. It is the opposite. `.unknown` is only reachable for a process that is
demonstrably *running*, and once the reconciler's demote arm began consuming passive
verdicts, a single unreadable read could dim a correctly-green session.

Round 3 was not a fresh mistake — it was the same wrong default re-derived on a branch that
never received the first fix. See [Merge hygiene](#merge-hygiene).

**Guard — exists.** `PassiveClaudeStateTests.testUnknownWithQuietFileStaysThinking`.
**This test must survive the `feat/antigravity-integration` merge.**

**2026-09-12 addendum — "live" has to be decided correctly first.** This whole entry rests on
knowing that the process is alive. `isClaudeProcessAlive` confirmed identity by requiring the
kernel's start time to be within five seconds of the session record's `startedAt` — but the CLI
writes that record *after* it starts, 13 s later for a chat that resumed a 130 MB transcript. The
live chat was then "dead": the reconciler demoted its green card to stopped, `hostPID` never
reached it (no click-through), smart caffeinate released, and the card went invisible ten seconds
later — "this session is not being detected", with the hook file fresh on disk the whole time. The
check exists for pid reuse, and a reused pid always belongs to a process that started *after* the
record was written. Rule: `AgentTrafficLightMapper.processMatchesSessionRecord` — the record's own
`procStart` decides when it has one (±5 s), otherwise the process may start up to ten minutes
before the record and at most five seconds after it. Never tighten that window to "the record is
written the instant the process starts"; it is not. Guards:
`PassiveClaudeStateTests.testALiveSessionWhoseRecordWasWrittenLateIsStillAlive` and
`...testTheRecordsOwnProcessStartDecidesWhenItHasOne`.

---

## 4. A truncated tail must widen the window, never report `.unknown`

**Rule:** when a read window yields no verdict, escalate to the next window. A failed read
says nothing about the wider ones — their byte offsets are different.

**Broken by the commit that stated it.** `24b2ef2` introduced both the doc comment ("a
truncated tail must widen rather than report `.unknown`") and an escalation loop that
`break`-ed on a nil read. Since `readTrailingLines` seeks to an arbitrary byte offset and
decoded strictly, any window boundary landing inside a multi-byte character (em dashes,
arrows, emoji — ubiquitous in transcripts) abandoned escalation entirely. Fixed `397743d`,
one day later.

**Why it keeps happening:** the comment and the code were written in the same commit and
still disagreed. Nothing checks a comment against its implementation.

**Guard — exists.** `AgentSessionLogParserTests.testEscalationSurvivesMultibyteWindowBoundary`
builds a fixture that deliberately straddles a character on the boundary; verified to fail
against the pre-fix reader.

---

## 5. A chat title must never be resolved against itself, and must never become "Untitled chat"

**Rule:** the display name comes from the log-derived title (`ai-title`, transcript title)
when one exists. Never a raw prompt, never a bare tool name, never a fallback when a real
name is available on another session record.

**Broken 5 times** — `04ec047` (2026-07-12), `ae6151f` (07-16), `e6d9abb` (07-20),
`8caf98d` (07-20), `f46a323` (2026-08-18). Four are explicitly framed as regressions.

Two distinct failure shapes recur:
- **Self-comparison.** `8caf98d`: both resolvers vetted a candidate title against
  `sources.logTitles[sessionID]` — which is where the candidate came from — so every real
  title was rejected as "unreliable". The warning comment from that fix is still in
  `CursorAgentStatusMonitor.swift` and is worth reading before touching the vetting logic.
- **Name not carried across the merge seam.** `f46a323`: a repaired hook session did not
  inherit the passive session's name, and `hasHookSessionBacking` deleted claude/codex hook
  files whenever the transcript listing missed — welding "no name yet" to "delete the
  session".

**Why it keeps happening:** name resolution spans four sources (hook payload, transcript
title, composer metadata, passive session) merged in a ~200-line private method. Every new
provider adds a path through it.

**Guard — partial.** `RegressionGuardTests.testToolNamesAreRejectedAsChatTitles` and
`testRealChatTitlesSurviveSanitation` pin `AgentApprovalGatedTools.looksLikeToolName`, the
primitive both resolvers share.

**Gap:** `resolveHookProviderChatName` and `resolveCursorChatName` are `private` on
`CursorAgentStatusMonitor`, which the logic-only test target does not compile — so the
self-comparison bug itself is still untestable. Closing it means lifting those resolvers
into a pure, testable type (as `looksLikeToolName` already was). **This is the
highest-value missing test in the repo** — five regressions, no coverage.

**2026-09-11 addendum — a sixth "Untitled chat", two new shapes.**
1. *One conversation split across ids.* Claude Code fires a subagent's hooks (Agent tool,
   Explore/Plan) with `agent_id` + `agent_type` beside the parent's `session_id`; since v23 the
   hook picked `agent_id` first (added for Cursor's agentId), so every subagent wrote its own
   `claude-<agent_id>.json` → a nameless card under the same project, and its trailing `thinking`
   could relight a finished chat green for ~6 min. Fix: hook v38 writes `parent_id` into the
   subagent's own file (state machine untouched) and `AgentTrafficLightMapper.foldSubagentHookSessions`
   folds it into the parent's card — the more urgent light while the parent's turn is open, nothing
   once it has ended, a stand-in named from the parent's transcript when the parent has no file.
   Guards: `SubagentFoldTests`, `HookScriptTests.testAClaudeSubagentEventNamesItsParent` and siblings.
   Never key a card on anything but the conversation the user sees.
2. *The title slides past the tail windows.* On a very long transcript a long turn can push the
   newest title record beyond the 1 MiB window; the name fell back to an older title or the prompt.
   The last title a tail window found now sticks (`AgentSessionLogParserTests.testTheTitleSticksWhenALongTurnPushesItPastTheTailWindows`,
   verified to fail when the sticky title is removed).

**2026-10-04 addendum — a finished turn is not a finished chat while its agents run.** The
09-11 fold rule above ("nothing once it has ended") hid real work. A turn that ends with background
agents or a workflow still running looks finished in Claude, yet Claude Code goes on working, and
the user's tokens go on being spent, while Kannu showed the chat red. Claude Code says so itself,
in two places:
- **The Stop hook's `background_tasks`** lists the work still in flight.
- **Its session record** (`~/.claude/sessions/<pid>.json`) says `busy` until the last agent or
  workflow finishes, then `idle`. In the 2.1.281 binary, `busy` is `isLoading || delegatedActive`,
  and the SDK schema calls `idle` the "authoritative turn-over signal".

Hook v44 counts the agents and workflows at the Stop into the ended turn (`turn_bg_agents`). It
writes the count only: a task's description and command are free text and never reach the file.
The chat is background work (`isClaudeBackgroundWork`) while that count is above zero **and** the
record says the work goes on. Then:
- the chat stays lit;
- its subagents' lights count again, so a background agent waiting on permission shows yellow;
- its clock ticks from the user's prompt;
- its file outlives the stale cap.

Neither signal alone is enough: the count is a snapshot, and `busy` also covers the moment before
Claude writes `idle`. A fresh `idle` counts for 3 s, so the chat does not flash finished between an
agent ending and Claude waking to read its result, and the monitor rescans when that grace ends.

v44 also hooks `SubagentStart`/`SubagentStop`. A finished agent's own file now says `stopped`
instead of `thinking` until the stale cap, which was the leftover this entry's rule was written
against.

**The rule now:** a leftover subagent file never relights a finished chat; Claude's own word that
agents are still running does.

Guards: `BackgroundWorkTests` (the reconciler arm, the fold, the clock, the stale cap and the
parse), and `HookScriptTests.testAStopCountsTheAgentsItLeavesRunningAndNothingElse` with its
siblings.

**2026-10-18 addendum: a source moved and nothing failed.** Cursor 3.x moved composer headers out
of the `ItemTable` key `composer.composerHeaders` and into a `composerHeaders` table. On Cursor
3.19.19 the key has 0 rows. `CursorComposerStore` read only the key, so the composer-metadata
source went empty with no error. Names fell back to glass and transcript titles, and every id went
to the workspace-database scan. The real name was on disk and never read. `CursorComposerStore`
now reads the table by primary key and keeps the key as a fallback; `CursorComposerStoreTests`
covers both layouts. When a provider updates, check the store's schema (read-only, schema and
key names only) before assuming a name source still exists.

The same change first re-broke the merge seam. A 3.19 header has no `status`, and its
`lastUpdatedAt` can move with no agent activity (1 of the 25 newest chats on this Mac: 178 s
ahead of its `composerData`). The merge kept whichever whole record was newer, so that header
replaced `composerData` and the chat lost its status. Caught in review, before merge. Rule: a
header is a name and a backing record, never a status or an activity time; `composerData` keeps
its own and the header fills only what it lacks (`CursorComposerStore.combine`). Guard:
`CursorComposerStoreTests.testANewerHeaderKeepsComposerDataStatusAndActivity`, checked to fail
with the old merge.

---

## 6. Migration coverage must equal install coverage must equal uninstall coverage

**Rule:** whatever set of paths `install` writes, `checkInstalled`, the version migration,
and `uninstall` must all cover the same set.

**Broken twice.** `80ce9e1` established it for Claude ("growing the hook table would make
existing installs report 'not installed' and skip their own upgrade"). `1cc631c` re-broke it
for Antigravity: the migration inspected only the IDE config, which install touches only
when it already exists, so a fresh install was never migrated. Uninstall had the mirror-image
bug — it stripped fewer locations than install wrote, leaving entries pointing at a deleted
script while `checkInstalled` still reported installed.

**Why it keeps happening:** the four path sets are written independently in four places, and
adding a provider means remembering all four.

**Guard — exists (2026-09-11).** The four sets are one now: `AgentHookLayout` lists each
provider's script and every settings file its entries can be in, with the file's shape and
whether install always writes it or only merges into it when present. `install` (the Antigravity
merge), `uninstall` (every listed file, whatever the write policy), `checkInstalled` (any listed
file with the required entries), `stripEntries` (routed by the listed shape), and the version,
legacy-script and event-argument migrations all read it. `AgentHookLayoutTests` pins the table
(a script per provider, an always-written file per provider, one owner per file) and fails if a
hook path literal reappears in `AgentHookInstaller.swift` code. A new provider is one more case in
the layout.

---

## 7. A hook session shadows the passive session — carry everything across

**Rule:** when a hook session and a passive session describe the same conversation, the hook
one wins the display slot. Anything the passive side knows and the hook payload does not must
be copied across in the reconciler, or it is lost for every hook-tracked session.

**Broken 3 times, in two different fields.**

| # | Field lost | Symptom | Commits |
|---|---|---|---|
| 1-2 | `chatName` / `projectName` | every hook-tracked Claude session rendered "Untitled chat" | `8caf98d` (2026-07-20), `f46a323` (2026-08-18) |
| 3 | `hostPID` / `cwd` | click-through silently inert — no hand cursor, no tooltip, dead click | shipped in `ff2caab`, fixed here |

**Why it keeps happening:** the hook payload is structurally thinner than the passive
session — no title, no pid — and the shadowing is invisible at the call site. A field added
to `AgentSessionStatus` is wired through ~14 construction sites and *still* silently dropped
here unless the reconciler's inheritance helper is updated too. The third occurrence happened
in the same helper that had just been written to fix the first two.

**How occurrence 3 evaded verification:** the feature was tested against a passive-only
session (no hook file), which carries its own `hostPID` and worked correctly. Sessions *with*
hook files — the normal case — were broken the whole time. Measured on the live machine:
3 of 4 displayed Claude sessions had `hostPID = nil` before the fix; the fourth was the one
without a hook file.

**Guard — exists (2026-08-26).** The reconciler was lifted verbatim into
`AgentTrafficLightMapper.reconcileClaudeSessions(...)` (pure, Foundation-only, in the logic
test target). `ClaudeReconcilerTests.testInheritedFieldsCarryAcrossOnDemote` and
`...OnUnchangedSession` pin all four inherited fields — verified by temporarily dropping the
`hostPID` inheritance and watching both tests fail. Entry 5's name-resolution half is NOT
covered by this: the resolvers still span filesystem/SQLite sources inside the monitor and
remain untestable until they grow a seam.

**Still true:** when you add a field to `AgentSessionStatus` that a passive session can
populate, add it to `inheritingPassiveData` (now in `AgentTrafficLightState.swift`) AND to
the field assertions in `ClaudeReconcilerTests` in the same commit. The field set as of
2026-09-10: `chatName`, `projectName`, `cwd`, `hostPID`, `desktopSessionID` (Claude Desktop's own
id for the chat, the click-through locator — carried by `carryingExtras` as `self ?? source`;
guards: `ClaudeReconcilerTests.testDesktopSessionIDCarriesAcrossBothReconcilerArms`,
`ClaudeDesktopSessionIndexTests.testDesktopSessionIDSurvivesReconstruction`, the retention test).

**2026-09-08 addendum — additive fields.** `toolErrorCount` and `isUnattended` are `var`s with
defaults, so the memberwise initialiser compiles happily without them and *silently drops them*
at every one of the ~14 reconstruction sites. The rule: any `AgentSessionStatus(...)` built from
another session ends in `.carryingExtras(from:)` (max of the two counts, OR of the flags);
`inheritingPassiveData` calls it too. Guard: `ClaudeReconcilerTests` asserts both survive the
demote path and `AgentSecurityFindingTests.testUnattendedFlagSurvivesReconstruction` covers the
three helper initialisers. When you add another additive field, extend `carryingExtras`, not the
call sites.

**2026-09-11 addendum — `hiddenText`.** Hook-only sightings of hidden Unicode (hook v34). They ride
`carryingExtras` as a set union keyed by (kind, location, first seen) — the newer copy of one sighting
wins, the newest three are kept, empty is the identity — never a replace, or a reconstruction from a
side that has not seen the sighting would erase it. Guards: `ClaudeReconcilerTests` (demote and
pass-through arms carry it) and `HiddenTextIncidentTests.testReconstructionHelpersKeepTheField`.
Since the sightings refactor the field is `sightings` (`HookSightings`, one list per hook-side check)
and the union is `HookSighting.union` per list; a new check adds a list to `HookSightings`, never a
new field on `AgentSessionStatus`. v35 adds `secrets` and `sensitivePaths` that way, plus one
locator, `terminal` (the hook-reported tty, session leader and its start time), carried like
`desktopSessionID` as `self ?? source`. Guard: `HookSightingsTests.testTerminalLocatorRidesTheSeamAsSelfOrSource`.

**2026-09-09 addendum — the run verdict is not additive.** `runError` (why the run ended, nil for
a clean finish) is a per-turn *verdict*, replaced by every stopped write. It rides the same
`carryingExtras` seam but merges as `RunError.preferred` — `self` unless it has none, then the more
specific reason — never as an OR or a max: under those nil is the identity, so one stale verdict
would pin "failed" onto every later clean turn. The only things that may set it are run-terminating
signals (hook `ended_on_error`, the transcript's `isApiErrorMessage`, Warp `Failed`, Desktop
`result.is_error`); `toolErrorCount` is a count of recovered failures and must never become one.
Guards: `ClaudeReconcilerTests.testRunVerdictSeamPrefersTheHookThenTheMoreSpecificReason`,
`RunErrorTests`, and the hook-script cases that pin a recovered or trailing tool failure as clean.

**2026-09-12 addendum — `turn`.** The hook's turn (v39: start, end, tool calls, Claude transcript
offset) is hook-only and rides `carryingExtras` as `self ?? source`. Two places must NOT take it
from the seam: the subagent fold (`self ?? source` would hand a parent with no turn its subagent's;
the fold sets `HookTurn.folding(sub, into: parent)` explicitly on both arms and a stand-in gets
none) and Cursor's `collapseSubagentSessions` (a rolled-up subagent candidate carries no turn, so
the parent conversation's own wins whichever arrives first). Guards:
`ClaudeReconcilerTests.testTheTurnCarriesAcrossEveryReconcilerArm`,
`AgentTurnMetricsTests.testTheTurnRidesCarryingExtrasAsSelfThenSource`, the three v39
`SubagentFoldTests`.

**2026-11-19 addendum — a row that outlives its process still needs its locator.** Carrying a
field across the seam only helps while there is a passive side to carry it from. `desktopSessionID`
is set from a `~/.claude/sessions/<pid>.json` record, and that record goes when the process does.
Since the held question (entry 12), a hook row stays yellow for up to 12 hours after its process
ends, so it had no passive session, no id, and — yellow not being `.inactive` — no resume either:
no hand cursor, a dead click, on the one row that is waiting for the user. Measured on the
installed build: Desktop's index held the chat's record, and Kannu never looked. The monitor now
calls `ClaudeDesktopSessionIndex.attachingDesktopRoutes(toProcesslessSessions:idMap:)` right after
the reconcile: a Claude row with no `hostPID` and no id takes what the index resolves, the same
dead-process rule the passive path has. A row with a live `hostPID` is never touched (entry 13).
The occurrence-3 lesson again: the click was only ever tried on rows whose process was alive.
Guards: `ClaudeDesktopSessionIndexTests.testARowWithoutAProcessTakesItsDesktopIDFromTheIndex`,
`...testTheAttachLeavesEveryOtherRowAlone`, `...testTheMonitorAttachesAfterTheReconcileAndBeforeTheMerge`,
and `AgentClickThroughPolicyTests.testAHeldQuestionWithoutAProcessOpensOnlyThroughItsDesktopRoute`.
**Still true:** a state that keeps a row on the list after its process ends must say where that
row's locators come from.

---

## 8. Never add a flag or env var to the usage spawn without proving a real fetch

**Rule:** the Claude usage fetch invocation is verified empirically, not reasoned about. Every
argument and environment variable must be confirmed against an actual `fetchedAtMs` advance before it
ships.

**Broken twice in one day**, both by additions that looked defensive and harmless:

- `--no-session-persistence` — valid only with `--print`. The interactive session `/usage` requires
  exited immediately ("can only be used with --print mode"), so the command was typed into a dead
  process. Symptom: spinner ran, nothing fetched, no error surfaced.
- `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` — added as "belt-and-braces" against bridge traffic.
  It suppresses nonessential network traffic, and the usage fetch **is** a network call to
  `/api/oauth/usage`. Symptom: identical — session started, `/usage` ran, cache never updated.

**Why it keeps happening:** the failure is silent and looks like success. The session starts, the
spinner spins, the process exits cleanly, and the only signal that anything went wrong is a
timestamp on disk that did not move. Nothing in the UI or logs says "the fetch was suppressed".

**Guard — exists.** `ClaudeUsageFetchCommand` holds the invocation as data, and
`KannuTests/ClaudeUsageFetchCommandTests.swift` pins: no print-only flag in any attempt, the
environment is plain inheritance (`nil`), the forbidden env key is recorded, and the **last attempt
stays bare** — that bare invocation is the one observed to actually fetch. Both regressions were
verified to turn the suite red before this was committed.

**2026-09-10 addendum.** The ADR Detection run (`uv run --project <checkout> python
<adapter> …`) is pinned the same way: `ADRDetectionCommand` holds the arguments and the
environment whitelist as data, `ADRDetectionCommandTests` pins both, and the embedded adapter is
tested identical to `scripts/adr-analyze-session.py`. Permission and tool flags never pass
through Kannu — the adapter alone decides how upstream runs its Claude session.

**2026-10-18 addendum — a third silent failure, and the print probe.** From 2026-10-02 Refresh ran
nothing at all: Claude Desktop moved its bundled CLI from `claude-code/<version>/claude.app` to
`claude-code/<version>/<build>/claude.app`, `resolveClaudeBinary` found no binary, and the button
quietly re-read disk. Same signature as the first two — no error, a spinner, an unmoved
`fetchedAtMs` — and nothing logged that it had happened. `ClaudeCodeBinary` now reads both layouts,
`~/.local/bin/claude` and a Homebrew cask's link, picks the highest version among binaries signed by
Anthropic (Developer ID, team Q6L2SF6YDW, identifier `com.anthropic.claude-code` — a child inherits
Kannu's privacy permissions, and these folders are writable by any process of the user's), and
every refresh step is logged at `notice` (category `ClaudeUsage`: step, Claude Code version,
outcome, seconds — never the output or a path), which `/usr/bin/log show` keeps.

The refresh now runs `claude --settings '{"disableAllHooks":true}' -p "/usage"`
(`ClaudeUsageFetchCommand.printProbeAttempts`), which needs no pty and no typed keystrokes; the bare
`-p "/usage"` runs only if that fails outright. Measured on this Mac from a launchd-like clean
environment (`env -i` with HOME, USER, PATH): both fetch (`fetchedAtMs` advanced, three plan rows),
the hooks-off one in 2.8 s with no hook status file, the bare one leaving a SessionStart file that
SessionEnd then deleted. Signed out, the probe exits 0 in 1 s with only the cost summary. The
interactive pty spawn is reached only on a press — for a probe that fails outright or a Claude Code
older than 2.1.263, the oldest read to carry the non-interactive `/usage` — because it types blind
into a terminal session; its guards are unchanged.

What the refresh does after the probe is `ClaudeUsageFetchCommand`'s steps, all pinned by tests: a
probe that still shows a claude.ai sign-in ("You are currently using your subscription…") but no
limits is never answered with a browser sign-in — that can move Claude Code to another
organization; only a probe with no claude.ai sign-in leads to `claude auth status`, and only a
press, never the automatic refresh, then starts `claude auth login --claudeai`. An API-key,
key-helper, cloud-provider or gateway setup is never switched.

**Inherited variables decide whose sign-in is used.** Run from inside a Claude Desktop agent
session, the probe inherits that session's `ANTHROPIC_BASE_URL` (the desktop host's proxy) and its
`CLAUDE_CODE_ACCOUNT_UUID` / `CLAUDE_CODE_ORGANIZATION_UUID`. Measured 2026-10-18 from such a
process: with them the probe fetched; with them removed the same process found no sign-in of its
own and fetched nothing. So the inherited proxy quietly substitutes the host session's credentials
for Claude Code's. `ClaudeUsageFetchCommand.environment(inheriting:)` therefore drops the `CLAUDE*`
and `ANTHROPIC*` namespaces **only when the inherited environment is an agent session's** (it
carries `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT` or `CLAUDE_CODE_SESSION_ID`); every other launch,
including a user's own `launchctl setenv` API key or gateway, is plain inheritance (nil), as before.
It only ever removes; adding is still regression 2.

Also measured, so nobody leans on them: `claude auth status` printed `loggedIn: false` in the same
clean environment where `claude -p "/usage"` fetched plan rows; and `oauthAccount` in
`~/.claude.json` flips between organizations — Claude Code's own run writes its token's, a
desktop-hosted session's run the desktop's — so Kannu records Claude Code's organization itself,
straight after its own fetch (`claudeCodeUsageOrganization`).

**2026-10-29 addendum — the organization split, read wrong three ways.** Claude Code was signed in
to a Team organization and Claude Desktop to Max (one person, two plans). The card follows
Desktop's organization and drops Claude Code's sources when they differ, so the card lived on
Desktop's `plan-usage-history.json` alone, whose newest sample (2026-10-27 22:26Z, Max, weekly
100 %) predates Max's weekly reset (Wednesday 2026-10-28 00:00Z, 05:30 IST). Three faults, one
after another:
- **One organization's reset remembered at a time.** Max's weekly anchor came from Claude Code's
  cache only while Claude Code was on Max. Kannu's 11:49 IST run moved it to Team, the anchor
  went with it, and the Desktop parse fell back to a rollover seen on Oct 21 after a 22-hour gap:
  the 100 % weekly bar showed from 11:49 to 23:01 IST, 17.5 hours past Max's real reset. Fix:
  `Defaults[.claudeOrganizationResets]`, each organization's weekly and five-hour reset by
  organization id, written after every run whose organization is known; the Desktop parse uses
  its own organization's, whatever Claude Code is on. The rollover guess is the last resort.
- **The organization read apart from the cache.** The run read `oauthAccount` in a separate read
  from the fetch stamp. A desktop-hosted session wrote its Max profile (`profileFetchedAt` 06:20:47Z,
  11:50:47 IST, 90 s after the run) back into `~/.claude.json` all day while the cache stayed
  Team's (`fetchedAtMs` 13:59:20 IST, weekly reset 2026-11-03 05:00Z), and the passive "Claude
  Code changed organization" check compared the recorded Team with that Max on nearly every visit
  of the Usage tab, each time licensing another `/usage` run. Fix: one read for both
  (`ClaudeUsageRefresh.runRead`); `oauthAccount` counts only when `profileFetchedAt` falls inside
  the run (`ClaudeCachedUsage.attributeRun`, 2 s slack); else the cache's own weekly reset names
  its organization when exactly one remembered anchor matches; else the last known organization,
  unless the cache contradicts its anchor. The passive check counts only a profile fetched after
  the run that last settled the organization (`claudeCodeUsageOrganizationCheckedAt`).
- **A dishonest card.** With no live Desktop reading, the card showed no bars and fell back to
  the local token totals under "these are Claude Desktop's (Max) readings". Now it shows Claude
  Code's own bars, labelled with its plan, and says so; with none either, it says there is no
  reading — never that readings are shown.

The same audit found two expiry holes: a cache window with `resets_at: null` (the five-hour one
was, at 0 %) never expired, and the card and the alerts checked only the reset, never the expiry
bound, so a lapsed desktop value stayed "near the limit". Null resets now expire after their
window's length from the fetch (`ClaudeCachedUsage.expiryWithoutReset`), and the bound travels
into `UsageLimit` and `UsageWindowReading`.

**Guard.** `ClaudeUsageOrganizationTests` replays the measured sequence (Max's reset known Oct 27,
the move to Team at 11:49, Desktop's 100 % sample) and was verified red against the old
"anchor only while Claude Code is on Desktop's organization" rule: the bar came back with
`notAfter` 17:31:34Z, exactly the 23:01 IST seen. It also pins the in-run profile window, the
weekly-reset check, the card's choice when the organizations differ, and the off-main read
against real files. `ClaudeUsageSnapshotTests.testAnOldProfileWrittenBackIsNotAMove` pins the
passive check. Not measured: whether `claude -p "/usage"` refetches the profile on every run. When
it does not, the weekly-reset check and the last known organization decide; nothing here runs
`claude` to find out.

**2026-10-30 addendum — both organizations, a card each.** The single card still had to pick, and
David read the pick as broken: "still showing team which is also valid, maybe if a user has both
show multiple ones". `cardSources` now gives Claude Code's sources a card of their own when the
organizations differ and both have a live reading (`secondCardSources`); an organization with no
live reading gets no card. The plan chip says whose bars each card shows, so the "these are Claude
Desktop's readings" lines are gone. Three things follow, and each would be easy to undo by accident:
- **The automatic refresh no longer stands down for another organization.** "What it would fetch is
  not on the card" stopped being true, and holding it would let the second card lapse until someone
  pressed Refresh. It is paced like any other (`shouldAutoFetch`, 15 minutes, only while the Usage
  tab is on screen). `otherOrganizationAllowsAutoFetch`, `claudeCodeUsageOrganizationCheckedAt` and
  `testAnOldProfileWrittenBackIsNotAMove` went with the hold: a profile written back all day can no
  longer license a run, because no profile decides whether one runs.
- **A reading's id follows its organization, not its card.** Bars of Claude Code's organization
  while it differs from Claude Desktop's are `claude@<organization>:<key>`, on the first card or the
  second (`ClaudeUsageSnapshot.readingScope`). Everything else stays `claude:<key>`, the series already
  on disk. Before this, Team's bars on the fallback card fed Max's forecast.
- **`apply` publishes in an order that never holds one organization's reading on both cards**, or
  the alerts would count it twice in the tick it moves from one card to the other.

**Guard.** `ClaudeUsageOrganizationTests.testEachOrganizationWithALiveReadingGetsACard` and
`testOneOrganizationOrAnUnverifiedOneHasOneCard`,
`UsageForecastTests.testAScopedSnapshotKeepsItsOwnSeriesAndNamesItsPlan`,
`ClaudeUsageReadRulesTests.testTheAutomaticRefreshDoesNotStandDownForAnotherOrganization`. Not
guarded: `UsageAlertPolicy.resumeDate` cannot tell which organization a rate-limited session is on,
so with both full it answers with the later reset.

**2026-11-01 addendum — a contradicted profile with no matching week.** `attributeRun` took an in-run
profile even when the cache contradicted that organization's anchor and no anchor matched, so a
desktop-hosted write could store Team's reset as Max's. It now yields to a different last known
organization the cache does not contradict. The same organization contradicted still stands: its
week moved, and only that run can learn the new one. Guard:
`testAContradictedProfileWithNoMatchingWeekYieldsToTheLastKnownOrganization`.

**2026-11-06 addendum — Brain's Refresh is a new press, not a new spawn.** Brain › Usage's Refresh calls
the paths the notch already uses, unchanged: `LLMUsageManager.refreshRequestedByUser()`, and
`refreshClaudeUsageFromCLI(manual: false)`, the automatic refresh's own run: the probe, then
`claude auth status` when the probe finds no claude.ai sign-in, and never the typed pty fallback or a
browser sign-in, which stay a press of the notch's Claude ↻, beside the status line and Cancel they need.
So a Claude Code older than 2.1.263 gets no fetch from Brain's press, as from the automatic refresh.
Called directly, the run skips the automatic refresh's pace (a press means now) and its private hold
flag, so the press reads the hold's public face itself: while the notch's Claude card shows a status
that holds the automatic refresh (`holdsAutomaticRefresh`: a sign-in to start or finish, an unchecked
or other sign-in), the press skips Claude's run, which would otherwise clear that line before the user
acted on it. A failed fetch's line, which holds nothing, a press clears, as the automatic refresh would.
No argument or variable of the spawn changed, and no file in this entry's danger zones did. Guard:
`UsagePageLiveDataRulesTests` pins both calls and the hold check to Refresh's action, and fails on a
fixed list of other reads (`refreshAll`, `refreshClaudeUsageIfStale`, the quota clients, `Process`, the
sign-in's cancel and Terminal route, among others) in the page and its settings file.

**2026-11-17 addendum — an early reset, and a run stuck on "contradicted".** On 2026-11-16 the weekly limit reset
early. Claude Code's cache held the fresh week within the hour, but the card kept Claude Desktop's sample from before
the reset, at its old percentage. Two faults, both measured read-only on the Mac where it happened:
- **The run never learned whose cache it fetched.** Claude Code had moved from Team to Max. Kannu still recorded
  Team, and had never remembered Max's anchor. The run fetches no profile (the file's was a day old), so
  `attributeRun` saw the cache contradict Team's week, matched no other anchor, and named nobody. Every run that
  day logged `Usage refresh organization: contradicted`, learned nothing, and left the next run in the same place.
  Between runs the cache's owner was `unknown`, so the fresh cache went on no card, and the card followed Claude
  Desktop's organization on its pre-reset sample alone. Fix: with the last known organization ruled out by the
  cache, the run takes the organization the file names, when that is another one whose week the cache does not
  contradict (`movedOrganization`), and remembers its resets. This reverses the 2026-10-29 rule's corner that a
  profile from outside the run never names the cache's organization: it still never overrides a last known
  organization the cache agrees with, nor names one the cache contradicts.
- **An older reading outlived a reset it never saw.** `merged` dropped a copy only once its own reset passed, and
  the desktop history infers its resets. Fix: `ClaudeUsageSnapshot.selections` decides each window: the newest live
  reading wins, ties to the earlier source; a reading taken before an exact reset any source has seen pass is out
  (`resetSince`), whatever its own reset says. An inferred reset clears nothing, and a reset from before a reading
  was taken leaves it alone (the statusline file's stamp can postdate its own reset). `merged` never borrows a
  reset from a dropped copy.

Each card's decision per window is logged at `notice` when it changes (category `ClaudeUsage`, `Usage source …`):
the winner, why, and each copy's observation time and percentage, never an id. Nothing new is read, spawned or
timed. Guard: `ClaudeUsageOrganizationTests.testAnEarlyResetReachesTheCardOnceTheRunLearnsClaudeCodesOrganization`
replays the day from made-up files in both sources' shapes; `testAContradictedLastKnownOrganizationYieldsToTheFilesOtherOrganization`
and `…WithNoOtherInTheFileIsNeitherKeptNorTaught` pin both sides of the new rule; the `ClaudeUsageSnapshotTests`
merge tests pin newest-wins, the early reset, ties and a missing source. Not guarded: a Claude Code organization
whose weekly anchor moves while a desktop-hosted session has written another organization's profile would now be
recorded as that other organization, until a run's own profile or a matching anchor corrects it.

---

## 9. Notch tooltips are custom; `.help()` is dead there

**Rule:** never use SwiftUI `.help(...)` under `Kannu/components/Notch/` or
`Kannu/components/AgentStatus/`. Use `.hoverTooltip(...)`.

**Broken across 8 call sites**, all shipped and none ever rendering: `KannuHeader`, `NotchNotesView`
(x2), `NotchTimerView`, `NotchAgentStatusView` (x4). Then broken three more times while fixing it —
a competing `.onHover` shadowing the tooltip, `fixedSize(horizontal:)` collapsing the bubble to the
parent's width, and a `ScrollView` clipping a bubble that opened upward from its first row.

**Why it keeps happening:** `.help()` is the obvious, correct-looking API and fails **silently** —
it compiles, reads fine in review, and simply never appears. AppKit only shows tooltips for the
active application, and this accessory app with a non-activating panel is never active. Nothing in
the type system or the build says so.

**Guard — exists.** `.githooks/pre-commit` rejects any `.help(` in those directories, requires
`HoverTooltip.swift` to keep a bare `.fixedSize()`, and rejects `fixedSize(horizontal:)` in that one
file — not directory-wide; `AgentTrafficLightLiveActivity` uses it legitimately. No CI job runs the
hook, so `TasksPopoverRulesTests.testNoNotchViewUsesHelp` runs the same `.help(` scan in CI.
The layout rules that cannot be grepped — `edge` versus container clipping, one hover source per
control — are written up in **docs/TOOLTIPS.md** with the reasoning and a checklist.

**Gap:** none of this is unit-testable; a new tooltip still has to be hovered in a real build.

**2026-10-09 addendum — both halves recurred, outside the scanned folders.** Asked to make every
icon-only notch control show a tooltip (it started with the lyrics button), the inventory found
the rule already broken twice more:

- `TimerControlOverlay.ControlButton` used `.help(help)`. It lives in `Kannu/components/Timer/`,
  which the hook's grep never scanned, so the `.help()` ban did not reach it. Its panel is fitted
  to the button row, so no bubble can show there either: it now carries `accessibilityLabel:` only.
- `TimerControlButton` (`NotchTimerView`) had the self-hovering `.hoverTooltip(_:edge:)` **and**
  its own `.onHover` for the highlight — rule 3's two hover sources, written after rule 3 was.
  It now drives the bubble from its one handler via `.hoverTooltip(_:edge:isHovering:)`.

Most icon buttons had no tooltip at all, so VoiceOver read SF Symbol names. They all have one now,
the text doubling as the accessibility label; shared buttons take `tooltip:`.

**Guard — widened.** The hook's `.help(` grep covers eight folders (`Notch`, `AgentStatus`,
`Music`, `Timer`, `Clipboard`, `Tabs`, `Shelf`, `Stats`). `KannuTests/NotchTooltipCoverageRulesTests`
runs over the same eight with comments and strings stripped, and fails on a `.help(`, on a shared
icon button called without `tooltip:`, and on an icon-only `Button` without `.hoverTooltip(` in its
modifier chain (allowlist with reasons; planted offenders prove the scanner). Placement — `edge`,
`alignment:`, clipping — is still only checkable by hovering a real build (docs/TOOLTIPS.md).

---

## 10. Never derive observer semantics from the *last* `@Published` bump

**Rule:** a `@Published` counter can be bumped several times in one main-actor turn, and SwiftUI
delivers them as a single `onChange`. Any side flag the observer reads must describe the whole
window since it last looked, never the most recent publish.

**Broken once, on the commit that introduced the flag** — `32c260b` (2026-08-26) added
`lastPulseWasHeartbeat` with a doc comment asserting it was "read synchronously by the pulse
observer (same main-actor turn as the publish)". It was not: `rescan()` bumps `activityPulse` for
the session list, again for the traffic light, and last for the heartbeat, so the observer saw
one change and a flag that said "heartbeat". Strict collapse then swallowed every idle → executing
and every permission prompt — the reveal the 7s hold (`d3d056a`) was raised to serve. Listed
despite a single occurrence because the false premise was written down as fact in the code and
survived two review passes.

**Why it keeps happening:** the publish and the observation feel synchronous when you read the
code top to bottom; nothing at the call site says "coalesced".

**Guard — exists.** `AgentActivityPulseLatch` (in `AgentTrafficLightState.swift`, logic target)
is the only source of the verdict and is pinned by `AgentActivityPulseLatchTests`. Keep the
heartbeat emit last in `rescan()` — it reads the state `applyDisplay` just wrote — and keep
exactly one consumer of the latch.

**2026-09-12 addendum — turn metrics publish without a pulse.** Since v39 a subagent's tool call
changes its chat's `turn.toolCalls`, so the session list changes on every subagent write (four
workflow agents write every few seconds). The list still publishes, but `rescan()` bumps
`activityPulse` only when `pulseRelevantChange` sees a difference with the turns cleared — or the
island would never collapse while a workflow runs. The chat's own hook writes still pulse (each
moves `updatedAt`), exactly as before. Guard: `RegressionGuardTests.testATurnOnlyChangeIsNoRevealPulse`.

---

**Addendum (2026-09-17):** the *other* half of this cost surfaced on a Release build under a busy
agent: `sessions` publishes on every hook write (up to ~20 Hz through the 50 ms quick-rescan
path), and `ContentView` observed the whole monitor while reading none of it — 38 % average CPU,
all SwiftUI re-render churn, notch closed. `ContentView` now observes
`AgentTrafficLightProjection` (state, visibility, pulse counter), a **mirror written only by the
monitor's own `didSet`s** — it must never bump or consume the latch, and the latch keeps exactly
one consumer (`ContentView.noteAgentActivityPulse`, through the un-observed monitor reference).
Views that render the session list observe the monitor directly, as leaves. Guard:
`ClosedNotchObservationTests` pins the observer allowlist, the projection's single writer, and
the single consume site.

---

**Addendum (2026-10-15) — the combined light is debounced, and activity alone no longer re-arms
the reveal.** Two behaviours were tightened together, and both are deliberate:

- `publishTrafficLight` now routes through `TrafficLightPersistenceGate`: a *calming* change
  (leaving executing/thinking/awaitingInput, or `shouldShow` true → false) must persist 1 s
  before it is published; everything that lights up still publishes at once (entry 12: yellow
  follows evidence). A Stop immediately followed by a wake, or a short-lived helper session
  whose red briefly outranks a working chat's green, therefore never reaches the projection. The
  hold path re-evaluates by **rescanning at the deadline** — it must never publish a pair
  captured when the hold was armed, because the state may have changed while it slept. `stop()`
  cancels the hold and resets the gate.
- `ContentView.noteAgentActivityPulse` re-arms the reveal windows only when the *published*
  light pair changed. Re-arming on every non-heartbeat pulse meant every hook write of a green
  chat (each moves `updatedAt`) held the island out for the whole run — the island never crawled
  back during fullscreen video while a chat worked. The reveal is a glance at a change, not a
  mirror of activity; the latch's heartbeat fast-path stays first and stays the single consumer.

Guard: `TrafficLightPersistenceGateTests` (the pure rule), `TrafficLightGateRulesTests` (the
wiring: gate consulted, hold rescans instead of publishing, stop resets, reveal re-arms only on
a published change).

---

**Addendum (2026-11-06) — Brain's Security page no longer observes the findings store whole.** The
findings store republishes on every hook write while a session runs with permission checks off (each
write restamps that session's finding), and Brain › Security observed it whole
(`AgentSecuritySettings`, older than the redesign; Agents' Security cell stopped on 2026-11-05). So
Brain left on Security redrew at hook rate, open or closed. The page now copies what it shows into
one value, `SecurityPageData`, through `objectWillChange` throttled to 500 ms, assigned only on a
change and only while Brain is on screen (entry 22's 2026-11-06 addendum). Guard:
`SecurityPageLiveDataRulesTests`, each clause against planted offenders. **Not measured:** the CPU
before and after; it needs a real window and a session with permission checks off.

## 11. A passive source never does its I/O on the main actor

**What happened (2026-09-09).** `WarpAgentStore.sessions` opened `warp.sqlite` synchronously
inside `rescan()`. The database lives in Warp's *group container*, and the first `open()` of another
app's container raises the macOS "access data from other apps" prompt — `open()` blocks until the
user answers. Every launch that morning froze the whole app (timers, hovers, the notch) for as long
as the dialog stayed up, and killing the app to rebuild dismissed the dialog unanswered, so the next
launch prompted again. `sample` showed 100 % of main-thread samples in `guarded_open_np`.

**The rule.** Reads of anything under `~/Library/Group Containers`, `~/Library/Containers`, Desktop,
Documents, Downloads, or any other TCC-protected path run on a worker queue, one at a time, with the
result handed to the main actor (`refreshWarpExchangesIfNeeded` is the shape: a cached result the
rescan maps, a refresh that schedules the next rescan only when the result changed). Same rule for
any new passive source. AGENTS.md's "first touches of protected resources" trap is this rule stated
for `AppDelegate.init`; it applies to every later touch too.

**Guard.** `WarpAgentStoreTests.testSessionsFromExchangesNeedNoDatabase` pins the pure mapping, so
the split cannot quietly grow a file read again.

**2026-09-10 addendum.** The same shape now reads Claude Desktop's session index
(`ClaudeDesktopSessionIndex.Loader` on a utility worker, `refreshDesktopSessionIndexIfNeeded`):
not for TCC — `~/Library/Application Support/Claude` is not protected — but because the records
are 100+ KB each and rewritten on every Desktop turn. Only the reduced id map crosses back, and
it is compared as a map so a timestamp bump alone never schedules a rescan.

**2026-09-11 addendum — the main actor, not only TCC.** Every FSEvents batch dropped both lists of
recent transcripts, so an append to a running chat or a hook's status write made the next rescan
walk `~/.claude/projects` and `~/.cursor/projects` (hundreds to thousands of files) on the main
actor, and every rescan re-read and parsed the first 32 KB of up to 24 transcripts per provider.
Under bursty hook traffic Kannu averaged 18 % CPU with 80 % peaks. Rule: drop the lists only when
`TranscriptListingInvalidation.shouldInvalidate` says a transcript may have appeared, gone or moved
(or events were lost); appends ride the lists' two-second lifetime. Head-derived facts (snippets,
Cursor titles) are remembered against (mtime, size), like the title and tail caches. Guards:
`TranscriptListingInvalidationTests` (flag values pinned to CoreServices),
`AgentSessionLogParserTests.testAssistantSnippetsFollowTheFileWhenItChanges` (verified to fail
when the cache ignores a changed file).

**2026-09-12 addendum — turn tokens.** A Claude request's tokens are read from its transcripts
(the chat's own from the size hook v39 recorded at the turn's start, plus every subagent
transcript), which run to 175 MB. `ClaudeTurnTokenReader` does all of it on one serial utility
queue (`ClaudeTurnTokenFollower`); the monitor's rescan only builds the requests. The totals live in
the follower's own `@Published` map, never on the sessions, so they re-render only the metrics
view, not the notch, and never bump the reveal pulse (entry 10). Reads stay inside the real path
of `~/.claude/projects` (symlinks resolved, `O_NOFOLLOW`), so no status file can point Kannu at a
protected folder. Guards: `ClaudeTurnTokensTests` (symlinks and outside paths refused, catch-up
never publishes a partial total, copied history outside the time window never counts).

**2026-09-13 addendum — a subprocess is I/O too, and this rule has to reach outside AgentStatus.**
`BluetoothAudioManager.updateBatteryStatuses(force:)` collects on the *calling* thread, and two of
its four collectors spawn `system_profiler SPBluetoothDataType` and `pmset -g accps` and wait. Its
one thread hop is at the publish (`DispatchQueue.main.sync`), which protects the dictionaries, not
the caller. Three of its four callers are the main thread — a connect, a disconnect, and the
lock-screen weather refresh — and the 20 s cache does not help because they all pass `force: true`.
Measured on the main thread with **zero** devices connected, the cheapest possible state: **228 ms**;
with devices actually connected it is the 2-8 s `HangReport.hangThreshold` was deliberately set
above, so it could trip the app's own hang watchdog.

This is the third pass over the same rule in one file. `7b3e290` moved the initial scan off main and
carried a forced rescan *onto* main in the same change ("partly undoing its own goal"); `ed10284`
fixed that one; `342bafd` added `includeBattery:`. The two remaining refreshes were then listed in
CHANGELOG under "reviewed and deliberately left as designed" — reversed on 2026-09-13, because the
lock-screen path was never covered by that decision and the hang watchdog now reads the stall as a
freeze. Rule: the forced collection runs on `pmsetFetchQueue`, the apply hops back, and it is
strictly fire-and-forget — the publish is `main.sync`, so waiting on it from main deadlocks.

**Why it broke twice after the rule was written:** this file says to read it before touching
`Kannu/managers/AgentStatus/`, and `BluetoothAudioManager.swift` is not in there. The instruction was
narrower than the rule. It is in [Danger zones](#danger-zones) now, and AGENTS.md points at that
table rather than at one directory.

**And moving it off main is not free — the second half of the rule.** A collector that publishes by
*replacing* shared state is safe only while collection is synchronous, because then nothing can
interleave. Off the main thread the collect-to-apply window becomes however long the subprocess takes,
and anything that writes the same state inside that window is silently reverted to a snapshot taken
before it. That is exactly what the 2026-09-13 fix did on its first pass: a live Bluetooth LE battery
read landing during a `system_profiler` run was overwritten by the older scan, with no path back,
because the live reader only re-reads a device whose level is `nil`. Caught in review, before merge.

Rule: when you move a collector off the main actor, decide explicitly what happens to writes that
land during the window — and do not reach for "higher wins", which fixes the revert by making the
value unable to fall. Order the writes instead: the live reader stamps each accepted write with a
counter, the scan captures that counter on main *before* dispatching, and at apply time only keys
written after that point survive the snapshot.

**Missing:** no guard for the main-actor spawn. A static "subprocess spawned on the main actor" check
would be noisy and unreliable. Manual check: after a Bluetooth connect or disconnect, `sample` the app
and confirm no `system_profiler` or `pmset` frame appears on the main thread. The revert half *is*
guarded: `BluetoothLiveBatteryWritesTests` pins both directions, including that a scan can still lower
a value as the battery drains — the half a careless fix breaks.

**2026-09-16 addendum — the fourth pass, and the rule at full width.** The 2026-09-13 fix moved the
*forced* refresh onto `pmsetFetchQueue` and measured the connect path at 0 ms — with zero devices
connected. With a device actually connecting, `checkForNewlyConnectedDevices` (main thread: the 3 s
poll and the connect notification) first built the device through `createBluetoothAudioDevice`'s
default `includeBattery: true`, whose `getBatteryLevel` ran an *unforced* `updateBatteryStatuses()`;
on a cache older than 20 s that is both collectors inline, on main, immediately before the connect
HUD — the original stall, one call earlier than the one that was fixed. Found by a review of the
merged PR, not by a user, because this Mac has nothing to connect. The rule as the addendum above
stated it ("the forced collection runs on `pmsetFetchQueue`") was narrower than the rule:
**no collector runs on the main thread, forced or not.** `getBatteryLevel` and the `includeBattery`
parameter are gone, so there is no longer a synchronous way to ask for a level;
`updateBatteryStatuses` is called only from `pmsetFetchQueue` and the launch scan's utility queue.

The launch scan also needed the second half of the rule. It collects off main too, and called the
forced scan with no `liveWriteBaseline`, so a live BLE write landing during its `system_profiler` run
was reverted exactly as in the forced-refresh case above; the parameter doc's "nothing can
interleave" was true only for a caller that collects on main. It reads the counter on main first
now, and the doc says `nil` is for main-thread callers only. Guards unchanged: the revert half by
`BluetoothLiveBatteryWritesTests`, the spawn half by the manual `sample` check — still missing.

**2026-10-04 addendum — the rescan itself is the I/O.** With three parallel agents, the user's
Mac measured 4–13 full rescans a second on the main actor. Each one reads every hook file, session
record and live transcript tail, and walks Claude Desktop's audit logs. Nothing in a rescan was on
the main actor by mistake. There were simply too many rescans, and three causes produced them:
- **Folder depth.** FSEvents on `~/.claude/projects` is recursive, so every subagent message,
  tool-output spill and workflow script inside a session's folder cost a full rescan. Kannu reads
  none of them.
- **Double watching.** The hook status folder was watched twice: kqueue for a quick rescan, and
  FSEvents for a full one, for the same write.
- **The debounce.** It re-armed on every event, so a steady storm postponed the light rather than
  bounding the work.

The fix:
- `AgentWatchEvents.worthARescan` drops files three or more levels under the Claude root, and
  per-file writes in the status folder. Lost-event flags always count.
- `AgentRescanPacing` keeps rescans at least 0.3 s (hook-only) or 0.5 s (full) apart, and a request
  never postpones the pending one.
- The Desktop audit-log listing is cached for 2 s and dropped when a log is added, removed or
  renamed.

Trap found on the way: a cached `URL` keeps the resource values it has read. Handing the same
instances back made a grown log report its old size, and the parse cache never saw it change
(`ClaudeDesktopAgentSessionStoreTests.testParsedLogsAreCachedButInvalidateWhenTheFileGrows`
caught it). Return fresh `URL`s from any listing cache.

Guards: `RescanStormTests`, including a simulated 20 ms write storm that must keep rescanning,
boundedly. The memory half of the same report was the usage aggregator, fixed on its own branch.

**2026-10-29 addendum — the Claude usage readers.** Every rescan ends in `refreshClaudeUsage`,
which re-read `~/.claude.json` (85 KB, rewritten whole by every Claude Code process) and Claude
Desktop's history on the main actor whenever the merged snapshot was nil — and "nothing to show"
counted as "never read". With Claude Code and Claude Desktop on different organizations and no
live Desktop reading (entry 8, 2026-10-29), that was every rescan. Now the rescan only decides:
`ClaudeUsageSources.read` runs on the monitor's serial `claudeUsageReadQueue` and the result is
applied on the main actor, in order, one read in flight at a time; a read that found nothing is
retried once a minute (`ClaudeUsageSnapshot.emptyRetryInterval`). The one file call left on the
main actor is the statusline file's modification date. Guard: `ClaudeUsageReadRulesTests` (source
scan, the `TrafficLightGateRulesTests` idiom: no usage reader in the monitor, the one read inside
the worker block before the hop back), verified red with a `ClaudeUsageSnapshot.load` put back
into `refreshClaudeUsage`.

**2026-12-18 addendum — the listing grew with the history, on the main actor.** Users reported
high CPU. A 30 s `sample` of a running Debug build put 1,226 ms of the main thread in `rescan()`:
631 ms in `AgentSessionLogParser.listRecentSessionPaths` (reached from the chat-name pass), 292 ms
in Cursor's listing (from its tail analysis and subagent map) and 119 ms in Claude Desktop's
audit-log listing, most of the samples in the kernel's `getattrlistbulk` and `open`, so Release
builds pay it too. Each listing walked a whole history folder to keep its newest 24 files: 5,038
files in `~/.claude/projects` on that Mac. A later count found 4,769 of its 5,043 files inside
session folders, whose files the listing never returns. The two-second path caches and the 2026-09-11 rule only limited how often
a walk ran. With a full rescan allowed every 0.5 s and the chat-name pass running twice per
rescan, the walks still ran every couple of seconds while agents worked. The 2026-10-04 addendum's
"nothing in a rescan was on the main actor by mistake" was true of the rescan's decisions, not of
its reads.

Rule: the rescan's history-folder listings and transcript-head reads run on
`AgentTranscriptLister`'s serial queue. `rescan()` awaits one `AgentTranscriptListing` before it
reads any state, and only maps it. A listing's cost follows what changed, never the size of the
history: `RecentFileIndex` walks a tree on its first listing, after lost events and every five
minutes (a tree no stream watches every two seconds, the old cost). It never enters a folder whose
files the listing cannot return. Otherwise it looks only at the paths FSEvents reported. A folder's
modification date cannot stand in for those events, because appending to a file leaves its
folder's date unchanged.

Measured after the fix on the same Mac, with both builds signed Debug and sampled for 30 s under
the same load: a scratch file in `~/.claude/sessions` rewritten every 250 ms, which runs a full
rescan at the 0.5 s floor. On `origin/development` the main thread spent about 12.1 s in
`rescan()` (40 % of its samples), 10.0 s of it in the three listings. With the fix it spent about
2.5 s (8 %), none of it in a listing, and the listing worker spent about 0.8 s.

Still on the main actor, by choice: the hook status folder and its files (the state machine's own
input, one file per live session), live transcripts' tails (`claudeTailState`, one per live Claude
session), and Cursor's composer and Glass SQLite reads. `isCursorRunning()` also stays: it walks
`NSWorkspace.runningApplications` on every rescan, about 1 s of the 2.5 s above. Both are
follow-ups.

The second half of the rule, from the 2026-09-13 addendum, applies too. The one `await` is the
rescan's only suspension point, and it comes before any read of the monitor's state. Two rescans
can both be waiting there, but their bodies never interleave, and a second `guard isRunning`
catches a `stop()` during the wait. The parser caches that the worker and the main actor share are
locked around the dictionary access only, never around a file read.

Guards: `RescanListingRulesTests`, a source scan: no folder walk or head reader in the monitor, one
`await` ahead of every state read, the listing built on the lister's queue, every FSEvents batch
fed to it. It was verified red with a `FileManager.default.enumerator(at:` planted in
`buildClaudeSessions`. `RecentFileIndexTests` uses a made-up tree: deep session folders cost the
walk nothing, a listing between walks looks only at the reported paths, and lost events, a change
to the root and the five-minute net each force a walk. `AgentTranscriptListerTests` runs whole
listings against a made-up tree of every provider's folders (since 2026-12-23 the lister and
`CursorTranscriptParser` compile into the logic target). Superseded: `TranscriptListingInvalidation.shouldInvalidate`
and its cases, the two-second path caches, Desktop's listing cache. Still **missing**: a guard for
the helpers in other files that the monitor calls on the main actor, because the scan reads only the
monitor's own file. Manual check: with agents working, `sample` the app for 30 s and confirm no
`getattrlistbulk` under `rescan` on the main thread.

---

## 12. Yellow follows evidence, not the clock

**Rule:** an `awaiting_input` hook state expires on the 300 s clock (`awaitingInputStaleMs`) only
when nothing can say whether the prompt is still open. Where liveness evidence exists — a live
Claude process whose transcript tail still shows the `tool_use` with no result, a Cursor transcript
with a pending approval — the yellow and, for Claude, its hook file live as long as the evidence
does. Yellow still *originates* from hooks only; evidence corroborates, never claims.

**What happened (2026-09-10).** A Claude Code prompt left unanswered went dark at 5 minutes and,
at 30, handed the card to the passive twin as a dim "inactive" chat (or green, when the pending
`tool_use` read as a running tool). Every earlier yellow fix had made the clock stricter: the
2026-08-06 sticky-latch fix stopped refreshing `ts` "so the 5-minute escape can still fire", and
the parallel-group merge preserved `ts` again — after which the clock was yellow's only exit.
Nobody asked whether a *true* yellow could outlive it.

**How it works now.** `buildClaudeSessions` runs before `parseHookSessions` and hands over
`liveTailByConversationID`; the parser computes `holdsAwaitingInput` per file, passes
`holdAwaitingInput:` to `resolveHookState`, and exempts a corroborated Claude prompt from the stale
deletion (`awaitingInputOutlivesStaleCap`). Hook-only providers (vscode/codex/antigravity, and since v36 copilot/gemini/qwen/opencode — a new
hook-only provider must join this list or its yellow dies at 5 minutes) hold on
display and keep the stale cap — it is the end of their yellow. Claude's `idle_prompt`, a dead
process and Cursor's sticky yellow without an approval stay on the clock. Caffeinate keeps its own
5-minute bound (`awaitingInputCaffeinateSeconds` + the `awaiting window` recheck), so a held
yellow cannot keep the Mac awake all night.

**Guards.** `RegressionGuardTests.testHeldAwaitingInputStaysYellowAtOneHour`,
`…testUnheldAwaitingInputExpiresAfterFiveMinutes`, `…testAwaitingInputHoldFollowsEvidencePerProvider`,
`…testOnlyACorroboratedClaudePromptOutlivesTheStaleCap`;
`ClaudeReconcilerTests.testHeldYellowSurvivesPassiveToolInFlight`, `…testHeldYellowDemotesWhenTheProcessDies`,
`…testAgedYellowIsNotPromotedByPassiveActivity`; `CaffeinateDecisionTests` window and recheck cases.
**Missing:** the monitor-side ordering and the deletion exemption are not reachable from the logic
target — manual check: the waiting session's file survives past 30 min in `~/.kannu/agent-status`.

**Never** fix a false yellow by shortening `awaitingInputStaleMs` or by refreshing `ts` in the
script. Add or remove evidence.

**2026-11-18 addendum — a turn that ended with a question is not done.** Claude Desktop's Code tab ends
a turn with its own next-step question (`mcp__ccd_turn__wrap_up` with a non-empty `ask`). Neither
`Notification` nor `PermissionRequest` fires there, so the turn's `Stop` wrote `stopped`: a chat waiting
on its user showed red (measured: 320 such turns in two days, a live chat red for 4+ minutes while its
question waited). Minutes later the desktop app ended the CLI, `SessionEnd` deleted the file, and the
card vanished while still waiting. Hook v50: a blocking question group marks the turn `question_open`;
a `Stop` on that turn writes `awaiting_input`; the next prompt clears it; `SessionEnd` keeps the file,
marked `process_ended`. The hold still follows evidence, not a longer clock: the transcript tail's
`.questionOpen` verdict (the newest question newer than the newest real prompt) holds a question yellow
with or without a live process, for at most 12 h from the Stop (`holdsOpenQuestion`,
`questionHoldMs`), and exempts its file from the stale cap the same way. The reconciler no longer
demotes a held question for its finished passive twin or a dead process. Claude's record `waiting`,
with a live process, corroborates any hook yellow too. Yellow still originates from hooks only: the
verdict reads as a finished turn on the passive side, and `waiting` never makes a chat yellow.
Guards: `HookScriptTests` "v50" group, `AgentSessionLogParserTests` question cases,
`RegressionGuardTests.testAQuestionYellowIsHeldWithoutAProcessForTwelveHours`,
`…testAQuestionIsHeldOnlyWhileTheTranscriptSaysItIsOpen`,
`…testClaudesWaitingRecordCorroboratesAHookYellowAndNeverMakesOne`,
`ClaudeReconcilerTests.testAHeldQuestionSurvivesItsFinishedTwinAndItsProcessEnding`,
`AgentHookLayoutTests.testTheQuestionToolIsOneNameInTheLayoutAndTheScript`. Still **missing**: the
monitor reads a dead question's transcript from the hook's `transcript_path`, which the logic target
cannot reach — manual check: a Code-tab chat ending on a question stays yellow after its CLI exits.
Every colour change is now logged (`com.kannu.app` / `AgentState`, `docs/AGENT-HOOKS.md`), so the next
report can be read from the log instead of reconstructed.

---

## 13. A live Claude session is never resumed

**Rule:** `claude://resume?session=<id>` imports a transcript into Claude Desktop and starts a new
`claude --resume` host for it. On a session whose process is still alive that is a second consumer
of the same transcript. Only a chat whose process is gone may be resumed, and only once its card is
dim. A live chat goes to its terminal, its tmux pane, or nowhere.

**Broken once**, fixed in `b759a4e` (2026-09-11). The opener's own header already said "never resume a
live session", but the Claude arm resumed any `.inactive` card that had no reachable host. A live but
idle session in tmux (whose server's parent is launchd), `screen` or ssh has a `hostPID` and no GUI
app up its parent chain, and its dim card read as "not running" — so a click spawned a duplicate.

**Guard.** The decision moved into `AgentClickThroughPolicy` (logic target);
`AgentClickThroughPolicyTests.testInactiveLiveSessionNeverResumes` and
`…testLiveSessionWithoutAHostNeverResumes` pin it. A live process is "live" by `hostPID` today;
anything that later proves liveness (a hook-reported terminal) must feed the same flag.

---

## 14. Nothing stops the main thread except one helper

**Rule:** `runModal()` and `beginSheetModal` appear only in `Kannu/helpers/ModalPresenter.swift`.
A file panel is never modal — `NSSavePanel.begin(completionHandler:)` exists. An alert is a sheet
when a titled window is on screen, and otherwise activated and raised above Kannu's own windows
before it runs. No sheet is ever anchored to a window that cannot be focused.

**Broken twice**, fixed in `ed7b0ca` (2026-09-12, the five Settings pickers) and `f6c6bfc`
(2026-09-12, the ban, after the RPC picker and the alerts were found still modal). A user clicked the
ADR policy picker and Kannu stopped. A sample of
the live process named it: `choosePolicyFile()` → `-[NSSavePanel runModal]` →
`-[NSApplication runModalForWindow:]`, parked in `__CFRunLoopRun` for 1,596 of 1,599 samples at 0 %
CPU with the panel out of reach — which the user reported as a crash, because force-quitting is what
you do to a frozen app. The same modal loop is what produced the 2026-08-29 SIGABRT in
`NSHostingView` (CHANGELOG, that date): `ADRConnection`, `SecurityFindingsStore` and the session
monitor keep publishing on the main queue while the loop is stopped, so SwiftUI re-enters layout
underneath it. Five Settings pickers were converted; an audit then found four more sites of the same
shape and eleven alerts that render *underneath* the notch at `.mainMenu + 3`, where the app looks
stopped and there is no dialog to dismiss.

**Why one helper.** Kannu is an accessory app: nearly every window it owns is a borderless
`.nonactivatingPanel`, so `NSApp.keyWindow` is the wrong sheet anchor and "the app is frontmost" is
never a safe assumption. Centralising it also made the hang watchdog possible — because `runModal()`
exists in exactly one place, that one place can tell `HangWatchdog` a stopped main thread is
deliberate, and a modal loop entered anywhere else is still reported as the bug it is.

**Guards.** `.githooks/pre-commit` rejects either API outside the helper;
`ModalPresentationRulesTests` runs the same scan in CI with two meta-tests on its own detector, so a
regex that stops matching fails loudly instead of passing vacuously.

**Never** answer "the panel did not appear" by activating harder. If a panel or alert is not on
screen, the question is which window it was anchored to.

---

## 15. A request's clock spans the request, not the last state change

**Rule:** the run time on a card measures one request. `HookTurn.startedAt` is the source wherever a
turn exists; where none does, `AgentExecutionClock` is, and it restarts only when the request genuinely
ended. A card being dimmed by the staleness ladder is not a request ending.

**What happened.** Issue #14, "execution time resets when thinking mode happens", was reported against
the hook path and fixed there across three commits: `c5ee85b` recorded a turn's start on disk,
`f47a796` made a prompt arriving mid-request *join* it instead of starting a new one, and `069a8ff`
made the card prefer `turn.startedAt`. Thinking has not moved the clock since.

The same rule was still broken in the fallback that serves everything with no turn — passive sources
and pre-v39 hook files. `applyExecutionRunState` read "the previous cycle was not an active run" as
"this is a new request" and stamped `now`, so **any** non-active dip restarted the clock, including the
`activeStaleMs` demotion that fires during a long quiet phase where the raw state never stopped being
`executing`. A twenty-minute turn showed a few seconds — the reported symptom, reached by a different
route than the one that was fixed.

**Why it hid.** The rule lived inside a `private` method on a `@MainActor` monitor with **no test
anywhere**, so nothing could state it, let alone check it. Fixing it in place would have been
unverifiable, which is why the change is an extraction first: the rule is now
`AgentExecutionClock.resolve`, in the logic target, and the monitor keeps only the plumbing.

**The distinction to preserve:** `displayState` is what the staleness ladder concluded; `rawState` is
what the source reported. Dipped display with active raw state is a demotion — keep the clock. Raw
state no longer active is an end — clear it, so a genuinely new request after a real stop still
restarts. Conflating the two is the bug, in either direction.

**Guard.** `AgentExecutionClockTests` pins both halves, including that a demoted-then-resumed run keeps
its original start *and* that a stop-then-new-request does not.

**Not fixed by this, and deliberately so:** a passive source whose parser reports a genuine `stopped`
mid-session — Claude Desktop flips raw state per record, including on any `result` record — still
restarts, because by the time the clock sees it the source has said the request ended. Telling "ended"
from "emitted a result record" is the parser's job, not the clock's; moving that decision here would
mean guessing, and a timer that merges two genuinely separate runs is a worse bug than one that splits
a single run.

**Never** fix a reset by widening a staleness window. Entry 2 and entry 12 are the same lesson: the
clock is not the state machine.

---

## 16. A rule stated in more than one file must be pinned to the thing that enforces it

**Rule:** `.githooks/pre-commit` is the only authority on the CHANGELOG entry shape. Every file that
documents that shape carries the hook's literal keys, and a test pins them to the hook's own greps.
Never describe the shape in a new file without adding it to that test.

**Broken 2 times.** `.agents/skills/kannu-senior-contributor/SKILL.md` documented the entry as
`### Developer label: <x>` with `- Changes:`, and said the Agent label could be omitted — so every agent
following the skill wrote a commit the hook rejected. Fixed `995bdb9` (2026-09-13). The identical defect
was live the whole time in `.cursor/rules/feature-changelog.mdc`, which listed the three keys without
their literal formatting and is `alwaysApply: true`, so Cursor injected it into every request. It
survived the first fix because nothing knew it existed.

**Why it keeps happening:** this is entry 1's disease in the instruction files. Four prose copies of one
rule, and only the parser is ever exercised — nothing links them, so a copy rots invisibly and the
agent reading it is the one who finds out. The tempting cure is to delete the copies and leave a
pointer, and this repo's own history says that fails too: "CI runs on `main` only" was a pointer-shaped
claim that went stale, and entry 11's "read this before touching `Kannu/managers/AgentStatus/`" was a
pointer *narrower than the rule it pointed at*, which is how it got re-broken twice in a file it did not
name. A copy checked against the parser is worth more than a pointer checked against nothing.

**Guard — exists.** `KannuTests/ChangelogRuleDocsTests.swift` scrapes the required keys from the hook's
`grep` patterns rather than from the hook's own error message (which is itself a copy, and can drift
from the greps forty lines below it), then requires each key to start a line *inside a fenced template*
in every documenting file — `CONTRIBUTING.md`, `AGENTS.md`, the `.agents/` skill and the `.cursor/` rule.
A separate test walks every `*.md`/`*.mdc` in the repo and fails if a file mentions the rule without
carrying the shape, so copy #5 cannot be born quietly. Both were landed **red** against the live
`.cursor/` drift and then made green, and the scanner has five self-tests so a regex that stops matching
fails loudly instead of passing vacuously. `.githooks/pre-commit` runs a weaker substring version for
millisecond local feedback; the test is the gate, because **no CI job runs the hook**.

**Same commit added the split it protects.** `AGENTS.md` is now the canonical vendor-neutral instruction
file and `CLAUDE.md` imports it with `@AGENTS.md`. The test also pins that the import is the **last**
line of `CLAUDE.md` — ordering is load-bearing, because the ART contract has to stay first — and that no
bare `@token` appears outside backticks in either file, since Claude Code parses one as a file import
and `AGENTS.md` legitimately mentions `@MainActor` twice.

---

## 17. SwiftUI never sizes a panel Kannu sizes

**Rule:** a borderless panel never takes an `NSHostingView` as its `contentView`. Install it with
`NSWindow.setHostedContent(_:)` (`Kannu/helpers/HostedContent.swift`), which nests the hosting
view in a plain `HostingContainerView`. Titled windows (Settings, onboarding) keep the direct
assignment — there, content-driven sizing is the point.

**Broken 2 times.** `Kannu-2026-08-29-234024.ips`: an uncaught `NSGenericException` from
`-[NSWindow _postWindowNeedsUpdateConstraints]`, reached through
`NSHostingView.invalidateSafeAreaCornerInsets`. The fix then — recorded in the 2026-08-29
CHANGELOG entry, pre-reset history — set `sizingOptions = []` on every panel's hosting view.
`Kannu-2026-09-17-123317.ips`: the same exception on the notch `KannuWindow` (690×175 on an
external display) with `sizingOptions = []` in place, after 103 near-limit warnings in 13 h.

**Why it keeps happening:** `sizingOptions` is not the switch. When a hosting view *is* the
window's content view, `NSHostingView.updateRequiredBridges` attaches a `WindowSizeBridge`, and
`windowDidLayout` asks it to clamp the window to the SwiftUI content's minimum and maximum size,
resizing the window if it is outside them (`updateAnimatedWindowSize`). Kannu sizes these panels
itself, so the two fight: Kannu sets a frame, the bridge sets another, the frame change
invalidates the safe-area corner insets, layout runs again — 45 update-constraints passes in one
cycle against AppKit's limit of 43, then the throw. Verified on the running notch window with a
reflection probe: bridge present as the content view, absent as a subview. A simple repro without
Kannu's content never builds the bridge, which is why the August fix looked sufficient.

**Guard — exists.** `KannuTests/HostedContentRulesTests.swift` scans every Swift file under
`Kannu/` for a hosting view assigned straight to `contentView`; the titled-window exceptions are
pinned by file and count, the notch window is required to use the helper, and the scanner has
self-tests for every shape it must catch and every cure it must leave alone. **Manual check** when
touching window creation: `/usr/bin/log show --predicate 'category == "DisplayCycle" && eventMessage CONTAINS "Marking window"'`
should stay empty for Kannu under agent load.

**Addendum, 2026-09-26 — a window is not enough; the view model must know which screen it is on.**
This entry owns "the window exists but fights its own size". The neighbouring failure is *the window
exists, is correctly sized, and still shows nothing*, and it shipped in 1.3.0. `vm.screen` was
assigned in exactly one place, inside `adjustWindowPosition`, **below** both
`guard !windowsHiddenForLock, !LockScreenManager.shared.isLocked` and a no-screens early return. A
launch while the screen was locked, in clamshell, or with every display asleep therefore left it nil
for the whole session — and the fullscreen detector's sink was gated on `$screen.compactMap { $0 }`,
so it produced no signal at all and `hideOnClosed` kept its `true` initialiser forever. Two
consequences, not one: the closed notch refused to paint, **and** `effectiveClosedNotchHeight`
collapsed to 0, because a nil screen read as "notchless" on a notched MacBook — which removed the
hover target, so it could not be summoned back.

**Rule this adds:** only *positioning and ordering* may sit behind the lock guard. Screen identity,
window creation, and anything a publisher keys on must be established before any early return — a
guard that skips bookkeeping leaves state that never recovers, because nothing re-enters the method.
A dropped `com.apple.screenIsUnlocked` is the same shape: `LockScreenManager`'s poll cleared
`isLocked` without telling `AppDelegate`, so the self-heal at the top of `adjustWindowPosition` was
never reached; it now posts `lockStateDidClear`. Related: a missing Accessibility grant made
`isInNativeFullscreen` answer `true` ("assume fullscreen"), which hid the notch for any *maximized*
window on a fresh install, since a new code identity drops every TCC grant.

**Guard for the addendum — exists.** `KannuTests/ClosedNotchVisibilityTests.swift` covers the two
extracted rules in `ClosedNotchVisibility` (Foundation-only, in the logic target, with the app
delegating to it so there is one copy and not two), including the exact composition that produced the
bug. `KannuTests/ClosedNotchVisibilityRulesTests.swift` pins what is ordering and defaults rather
than arithmetic: `hideOnClosed` declared `false`, no `compactMap` gating the detector chain, launch
seeding the screen before it hands off, the Accessibility fallback not answering `true`, and the
`lockStateDidClear` round trip. First occurrence, so this is an addendum rather than a numbered
entry — one commit, and an entry without hashes is an opinion.

**2026-09-30 addendum — the notch alive, opaque, and on the wrong spaces.** The third way this danger
zone has hidden the notch. After a night of sleep / DarkWake / display-off → lock → unlock cycles,
the notch window was ordered in, alpha 1 and correctly placed, yet absent from the fullscreen app the
user was in. `CGSCopySpacesForWindows` put it in two of eleven spaces: the desktop and Safari's
fullscreen space. **Every** app's all-spaces window was in the same two (Slack, Claude, Control
Center) — macOS itself had reset them — so this is not a Kannu ordering bug, and nothing Kannu did
would have undone it: an experiment showed `orderFrontRegardless`, re-assigning
`collectionBehavior`, and ordering out and back in all leave the membership stuck, while re-adding
the window to the managed spaces (or building a fresh window) restores it.

**Rule this adds:** the notch must not rely on `.canJoinAllSpaces` holding for the life of the
process. `rejoinNotchSpacesIfNeeded` checks `isOnActiveSpace` on every space change, wake and unlock
(`ClosedNotchVisibility.shouldRejoinSpaces` is the decision) and re-adds a stranded window with
`CGSSpace.rejoinAllManagedSpaces`; it costs nothing while the notch is where it belongs. A notch
hidden for the lock screen is off every space on purpose and is never touched.

**Guard — exists.** `ClosedNotchVisibilityTests.testOnlyAStrandedNotchIsPutBack` (the decision) and
`ClosedNotchVisibilityRulesTests.testAStrandedNotchIsCheckedOnSpaceChangeWakeAndUnlock` (the three
triggers, and that the repair re-adds rather than re-orders). End to end with the DEBUG launch switch
`--kannu-strand-notch`: the app strands its own notch and delivers the space-change notification; the
log must read "Put 1 notch window(s) back on N spaces after space change" and the window must be back
on every space.

**2026-10-22 — superseded for the notch by entry 20.** The notch no longer belongs on every space:
it lives only in Kannu's notch space, and the repair decides from WindowServer's membership, not
`isOnActiveSpace`. The rule above, its guard (`testOnlyAStrandedNotchIsPutBack`) and its manual check
now describe the clipboard panel only. For the notch, read entry 20; its `--kannu-strand-notch`
check replaces the one above.

**2026-11-01 addendum: Brain's root frame stays unbounded.** Brain is a titled window, so its hosting
view stays the content view and the size bridge above clamps the window to the root's minimum and
maximum. The window is full-screen capable now, so a fixed width at the root would fight full screen's
frame, and this entry's throw or a 700-wide window in a full-screen Space are the likely results. The
exact outcome was never run. So `.fullScreenPrimary` and the removal of `.frame(width: 700)` landed in one
commit, and `WindowFullscreenRulesTests.testBrainsRootHasNoFixedWidth` holds the frame.

**2026-11-12 addendum: the floating panels' theme changed their views, not their windows.** The clipboard panel and the
LocalSend picker take Brain's theme (docs/SETTINGS.md, "The floating panels"). `LocalSendDevicePickerWindowManager.swift`
is a panel manager and `ClipboardPanel.swift` holds a panel, so this is where they are read. Nothing above the views
changed in either: window creation, `setHostedContent`, the corner masks, the sizes (320×400, 480×400), the levels and
spaces, the picker's click-outside dismissal and the clipboard's placement are the base's. Each view now hands what it
observes to a content view that draws it, so a board can draw fixtures; the picker's discovery still starts as it
appears. `FloatingPanelRulesTests` holds the boards and the theme; `HostedContentRulesTests` and
`ClipboardPanelPlacementTests` are unchanged.

**2026-11-18 addendum: the screen is an identity, not a name.** Issue #24, deferred from PR #11's review. The
addendum above made sure the view model *has* a screen; this one is about *which* screen it has. `vm.screen` held
`NSScreen.localizedName`, and nineteen lookups found a screen by it. Two identical monitors share that name, so every
lookup on the second found the first: its closed size, its notch-or-not check, its Dynamic Island check and its
fullscreen verdict all read the wrong display, and "A display I choose" could only ever pick the first of the pair.

**Rule this adds:** a screen is found by `CGDirectDisplayID` (`NSScreen.withDisplayID`), and a stored choice is the
display's UUID (`preferredScreenUUID`), because an id is not promised across a reconnect or a reboot.
`localizedName` is for text people read. The view model holds `screenID`; launch and `adjustWindowPosition` seed it
ahead of every guard, as before. `screenConfigurationDidChange` compares ids, copied as values, so a display that
comes back under a new id rebuilds its window.

**Guard — exists.** `DisplayIdentityRulesTests` fails on any line in `Kannu/` that compares a screen's name or keys a
dictionary by one, against the seven shapes the old code used; on the tree before this change it flags 19 sites.
It also pins `screenID`'s type and the UUID key. `DisplayIdentityTests` covers two same-named displays, the
migration and a reconnect with fixtures. The launch-seed pins in `ClosedNotchVisibilityRulesTests` and
`NotchToggleRulesTests` now read `viewModel.screenID = screen.displayID`. **Missing:** two real identical monitors
were not available. The two-monitor behaviour is proven by fixtures only; check it by eye on such a desk.

What follows the notch must follow its id too (PR #80 review). The screen-change check compares id-to-frame pairs
(`DisplayPlacementResolver.layoutChanged`), because two equal-sized displays that swap places change neither the id
set nor the frame set. The timer and music control windows skip a refresh only when their display is unchanged as
well as their metrics (`canSkipRefresh`). A battery HUD that is up while the notch moves re-resolves its target
(`hudTargetDisplay`) when `selectedScreenID` changes. Guards: three fixture tests in `DisplayIdentityTests` and three
source pins in `DisplayIdentityRulesTests`.

The per-display overrides are keyed by UUID as well (PR #80 review, the linked-issue check). Brain › General listed
one group per *name*, so two identical monitors shared one style and one "Always show". They now live in
`displayStyleOverridesByUUID` and `alwaysShowOverridesByUUID`, one group per display. The name-keyed dictionaries are
read only by `DisplayPlacementRuntime.carryOverNameKeyedOverrides`, which runs at launch and on every display change
and gives each connected display its name's value once (`displayOverridesCarriedUUIDs`), so a Reset afterwards
sticks and a monitor plugged in later still takes its override. Nothing writes the name-keyed dictionaries any more,
so a downgrade finds the overrides set before this version. Guards: three fixture tests and a source rule that
rejects any other read or write of the name-keyed keys. The music control window also refreshes on `vm.screenID`: its
refresh is driven from `ContentView`, and a move to an equal-sized display changed nothing it watched. The same
handler re-syncs the hidden-edge poll before its music check: with "Always show" on for one of two identical monitors
and off for the other, a move between them hid the island with no poll running to reveal it. A source pin holds both,
and holds the sync outside the music guard.

---

## 18. Another app's click never opens the notch

**Rule:** On a notched MacBook, only a click that hits Kannu's own window may open the notch, and
hover opens it only after the pointer has rested on the hardware notch itself for
`minimumHoverDuration`. Never watch clicks with a *global* `leftMouseDown` monitor in the notch view:
a global monitor cannot consume the event, so a click meant for a menu item or a tab beside the notch
lands in that app *and* opens the panel over it.

**Broken twice.** The monitor came from upstream (`startHoverClickMonitor`, "catches clicks outside
the app window"). First break: a stale `isHovering` across a screen lock made it open the notch on
every click after unlock (CHANGELOG 2026-09-04, patched by dropping hover state on lock). Second: any
click beside the notch while hovering the +8 pt growth, a music or agent wing, or the agent band
opened the panel over the thing clicked (2026-09-21). The global monitor was removed; the local one,
which sees only clicks on Kannu's window, stays.

**Why it keeps happening:** a global monitor looks like a harmless way to "catch clicks the view
misses", but on a menu-bar overlay every missed click belongs to someone else.

**Related, same change:** on notched screens hover-open goes through `physicalNotchDwellTask`
(`HoverDwell` against `NotchInteractionGeometry.physicalNotchRect`), so wings and the band do not
open on hover, and while open a global `leftMouseUp` monitor closes the panel on a click in another
app. That one is mouse-*up* so a Finder drag into the shelf, whose mouse-up lands on Kannu's window,
does not close it.

**Guards:** `NotchInteractionTests` (the rect, and a source scan that fails on a global
`leftMouseDown` monitor in `ContentView.swift`).

---

## 19. Whoever stops using a resource says so — a default no-op is not saying so

**Rule:** A controller, observer or view model that owns something outside itself — a child process,
a repeating timer, a socket, a pipe handler, a workspace observer — has an explicit teardown, and the
owner calls it when it stops using it. `deinit` is not that path: a running task that holds `self`
keeps the object alive, so `deinit` is unreachable exactly when it matters. And a protocol never
*defaults* its teardown, because a defaulted requirement makes a missing teardown invisible.

**Broken twice, and the second time in four places at once.** `e7dfc83` found nine
`mediaremote-adapter.pl` helpers alive at once, eight reparented to `launchd`, the oldest fourteen
hours old, and fixed it by giving `NowPlayingController` a real `stop()` — writing the rule into
`MediaControllerProtocol`'s doc comment, and *also* giving that protocol a default no-op "because most
controllers own nothing of the sort". Two of the five did.
`AmazonMusicController` owns the same kind of helper and `YouTubeMusicController` owns a 2 s timer and
a WebSocket, and both silently inherited "release nothing" — so `MusicManager.releaseActiveController()`,
which had been calling `stop()` and `terminateChildProcessesForAppExit()` correctly all along, released
nothing, and every Music Source change left one more helper or one more socket behind. The YouTube one
was worse than a leak: its disconnect handler calls `startPeriodicUpdates()` *and* `scheduleReconnect()`,
whose only gate was "is the YouTube Music app running" — not "am I still the controller in use" — so a
dropped controller rebuilt its own timer and socket indefinitely (2026-09-26).

**Two more shapes of the same mistake, found in the same sweep:**

- **A second owner that never releases.** `HUDPreviewViewModel.init` called `start()` on the three
  shared system controllers so its little preview would animate, and never stopped them. With the HUD
  feature *off*, merely opening its settings pane started `SystemBrightnessController`'s 6.7 Hz IOKit
  poll for the rest of the process: turning the feature off again cannot stop it, because
  `stopObserving()` only runs on a transition and the feature was already off. This is the reported
  "toggled a lot of settings, then disabling the features didn't help". A preview consumes
  notifications; it does not start the thing it previews.
- **A handler left on an EOF pipe.** Once the child exits, the read end is permanently signalled
  readable: `availableData` returns empty, the closure returns, GCD re-arms the source, and it fires
  again immediately. Three sites installed a `readabilityHandler` and never cleared it, while three
  others in the same codebase already did — clear it, and close the descriptor, where the process is
  torn down.
- **Discarded observer tokens.** `setupAudioTapMusicObservers` threw away both `addObserver` return
  values and ran again on every `enableRealTimeWaveform` -> true: two permanent `NSWorkspace`
  observers per on/off cycle, unbounded.

**Why it keeps happening:** the leak is invisible from inside the app. Nothing crashes, nothing logs,
and the orphan is reparented to `launchd`, so it survives even the quit-and-relaunch that makes the
symptom disappear. The cost shows up on someone else's battery, days later, as "Kannu uses 5,000
Energy Impact" — and because none of it belongs to any one feature, switching features off does not
help, which reads as a false report.

**The duplication is the mechanism, and SonarCloud measured it:** `AmazonMusicController` and
`NowPlayingController` share **162 duplicated lines** across five blocks. Two near-copies is why one
got the fix and the other did not, for months. The order-sensitive teardown now lives once in
`MediaRemoteAdapterChild`, documented step by step, and both call it; their setup and streaming paths
stay separate because those genuinely differ. If a third controller ever runs a helper, it calls that
too — do not copy a `stop()`.

**Guards:** `ResourceTeardownRulesTests` — the protocol may not default either method (verified to
fail when the default is restored), every conformer must declare both, and every file that installs a
`readabilityHandler` must also clear one. There is **no guard** for the second-owner shape: "a view
model must not `start()` a shared singleton" is not mechanically separable from legitimate starts. The
check is manual, and it is `pgrep -fl "mediaremote-adapter.pl"` and
`powermetrics --samplers tasks -n 1 | grep -A2 Kannu` after switching a source or a mode a few times —
an idle-wakeup count out of all proportion to CPU is the signature.

---

## 19. A panel on screen is not content on screen

**Rule:** a view installed with `setHostedContent` fills its panel after every resize, whatever
order the panel was built in — and a "the panel is not visible" report is checked against the
*content's* geometry, not only the window's state.

**Broken once, then misdiagnosed three times.** `cc4f50d` (2026-09-17, the entry 17 crash fix)
moved `ClipboardPanel` from `contentView = hostingView` to `setHostedContent(hostingView)`. The
clipboard was the one panel created at `contentRect: .zero` and sized *after* installing content,
so `HostingContainerView` was born 0×0 and, when the window grew to 320×400, autoresizing added the
whole delta to its child: a **640×800 hosting view in a 320×400 panel** — header above the visible
area, content offset, the corner mask outside the window. Measured with a real `NSPanel` and
`NSHostingView` replaying the exact sequence (CURRENT → `MISMATCH`, both fixes → exact fit).

The report was "running, but not visible in full screens", and three fixes chased the window
instead: `4b848ce` (placement and screen choice), `b90919c` (level, spaces repair, activation),
`9b6547b` (`hidesOnDeactivate`, `configureAsOverlay`). Each was verified — by a window-server probe
that honestly showed the panel on screen at layer 1000, on the active space, visible after
deactivation — and each changed nothing the user could see.

**Why it keeps happening:** the failure is silent at every level anyone checks. The window
exists, is ordered in, is opaque, has the right level and the right spaces; `CGWindowList` lists
it. Only the hosting view's frame is wrong, and nothing reads it. A fix verified against window
state answers a different question than the one the user is asking. And the helper's own
contract ("holds a hosting view full-size") was implemented with an autoresizing mask, which only
holds when the container starts at its final size — an assumption no caller was told about.

**Guard — exists.** `HostingContainerView.resizeSubviews(withOldSize:)` now sets every subview to
`bounds` on every resize, so the contract holds for all 21 callers regardless of call order;
`ClipboardPanel` is created at its real size like the others. `HostingContainerViewTests` pins it
with the real helper — a child added to a 0×0 container, repeated resizes, and the exact
zero-frame-panel sequence — and was run **red** against the old container before the fix. The
clipboard now logs every show (category `ClipboardPanel`: trigger, frame, content, hosting frame,
screen, level, space) and an `.error` `GEOMETRY MISMATCH` whenever hosting ≠ content, so the next
report is answered by `/usr/bin/log show`, not by another theory. `HostedContent.swift` is in the
logic test target now — the first AppKit/SwiftUI source there, allowed because it depends on system
frameworks only.

---

## 20. The notch lives only in Kannu's space

(Numbered 20 although the ledger already holds two entries numbered 19.)

**Rule:** every notch window is a member of Kannu's notch space (`NotchSpaceManager`, absolute
level Int32.max) and of **no other space**. Membership is read back from WindowServer
(`CGSSpace.spaceIDs(of:)`, mask 0xF) and repaired by `ClosedNotchVisibility.notchSpaceRepair`,
never inferred from `NSWindow.isOnActiveSpace`, which is false by design for a window that lives
only in the notch space. A window is never taken off a space before the notch space is confirmed to
hold it, and one the notch space is not showing goes back on every managed space: seen beats still.

**Broken twice.**
- `9539db5` (the squashed import, 2026-09-03) already gated the notch-space membership on "Never
  hide", so on the default options the notch was on `.canJoinAllSpaces` alone and slid with every
  Space switch: "detaches from the notch and re attaches in the next window". Fixed by `827396c`
  (2026-10-22), which put every notch window in the notch space.
- `1b3ad40` (2026-09-30) added the stranded-notch repair, deciding on `isOnActiveSpace`. For a
  window in the notch space that is always false, so at the first space switch after every launch
  the repair put the notch back on every desktop and fullscreen space (logged 20:29:53 and 20:40:33
  on 2026-10-22, and for "Never hide" users since 2026-09-30). While it was a member of those
  spaces, David saw the music wings close and come back in the next space and an empty notch inside
  Mission Control's space previews; no media, now-playing or fullscreen state changed at those
  switches (log correlation, 2026-10-22). macOS also added it to a newly created fullscreen space
  on its own.

**Why it keeps happening:** space membership is invisible from inside the app. The window is
ordered in, opaque and correctly placed whichever spaces it is in, and AppKit's one signal,
`isOnActiveSpace`, reads the healthy state as broken. Each fix was verified against window state
that the next problem did not change. The only reliable reading is WindowServer's own
(`CGSCopySpacesForWindows`); an external probe built on it (window number, layer, sharing state,
spaces with masks 7 and 0xF) answered every question this entry raised.

**Guard — partial.** `ClosedNotchVisibilityTests` pins the decision with the measured memberships
(nine managed spaces plus 745, a tile sub-space, the healthy state, a window outside the notch
space, an unseen notch, the state right after a fallback, the lock). `ClosedNotchVisibilityRulesTests`
pins that the repair asks it, joins before it strips, checks the window is still on screen after
each strip, keeps the managed-space fallback for an unseen notch and a refused join, and no longer uses `isOnActiveSpace` or empties the
notch space. `NotchSpaceMembershipTests` pins the pin at creation and after a reposition. Checked by eye on the
installed build by David on 2026-10-22: swiping between spaces keeps the notch and its music wings
still, and Mission Control's previews show no notch. A probe at the same time read the notch window
on screen in the notch space alone. On 2026-10-23 he also checked that right-click menus, a popover
and an alert opened over the open notch all draw above it; the risk was that a space shown above
every window level would cover them, which `ModalPresenter`'s level raise (entry 14) could not beat.
Missing: what Mission Control and the swipe transition draw is checked by eye on the installed
build, since nothing automated can see it, and so is the menu and alert order; and because the window keeps
`.canJoinAllSpaces`, a space macOS creates gets a copy of the notch until the first repair after
switching into it (dropping the flag is a separate, reviewed change). `--kannu-strand-notch` (DEBUG; launch with `open -n Kannu.app --args --kannu-strand-notch`)
takes the notch out of the notch space and onto the current space; the NotchSpaces log must show
one `Pinned notch window … joinNotchSpace` line and the probe must read the notch space alone.

---

## 21. A scroll inside a tab's content belongs to the content, not the close gesture

**Rule:** a view of the open notch whose content scrolls vertically (a list, a note's text) is
marked `.ownsVerticalScroll()` (`VerticalScrollOwnership`), and the notch's scroll monitor
(`PanGesture.swift`) hands every event over one of those views back untouched, counting nothing.
Ownership is read off the owner's live `NSView` frame when the event arrives. The `.onHover`
suppression tokens (`vm.setScrollGestureSuppression`) stay as a second guard, never the only one.

**Broken twice, both times by trusting hover to arrive before the scroll.**
- `741ccf3` (2026-10-11): the timer tab's page swipe beat the ruler's sideways scroll, because it
  only stood aside once a hover state had reached it through `@State` and a re-render. Fixed by
  geometry (`ScrollWheelMonitor.sidewaysScrollOwners`), the idiom this entry reuses.
- The Notes tab (fixed 2026-10-23): scrolling down through notes or a long note is the same trackpad
  gesture as swipe-up-to-close, and it closed the notch. The editor never set a token at all; the
  list's token never came on for a list that appeared under a pointer that had not moved (after
  "< Notes" or Done), and `PanGesture` kept counting while the token was on, so a token that went
  off mid-gesture closed the notch in one event. Every unguarded scroll also blurred and dimmed the
  whole tab (`gestureProgress`), and the blur stuck when the guard came on mid-gesture, because the
  close gesture handled `.ended` after its guard. An end that landed outside the notch's bounds
  left the count set for the next gesture.

**Why it keeps happening:** the close gesture is a global behaviour, and each scrollable view
opted out on its own, through hover. Hover is late by construction, and nothing told the author
of a new scrollable view that it had to opt out. `073a921` (2026-10-11) shows the same tokens
failing a third way: a window rebuild left them set, and the notch could neither close nor scroll.

**Guard — exists.** `NotchScrollOwnershipRulesTests` reads the sources: every file of open-notch
tab content that holds a vertical `ScrollView`, `TextEditor` or `List` applies
`.ownsVerticalScroll()` (a popover is a window of its own and is exempt); `handleScroll` ends a
gesture under way before its bounds check, restarts on `.began`, and asks the owners before it
counts a delta; `handleCloseScrollGesture` clears its blur before its guard; an owner's view
registers and unregisters and takes no hits. Each scanner is checked against planted offenders.
Missing: that a scroll over the notes really never closes the notch is checked by eye on the
installed build, since nothing automated drives a trackpad.

**2026-11-12 addendum: Geist in the notch changes only fonts here.** Stage 6 moves the notch's text to Geist
(docs/SETTINGS.md, "The notch"), and in `NotchNotesView` that is the `.font` of its text, the editor's included: no
view gains or loses a `ScrollView`, `TextEditor` or `List`, and every `.ownsVerticalScroll()` stays where it was.
`NotchScrollOwnershipRulesTests` still reads the file.

---

## 22. A repeating animation in Brain must end by itself

**Rule:** nothing under `Kannu/components/Settings/` uses `.repeatForever`. Closing Brain only orders
its window out (`SettingsWindowController.close`), so its SwiftUI stays alive, and measured on
2026-10-30, an animation in an ordered-out window goes on ticking at the display's rate (127 frames
a second) with nothing on screen. Nothing else will stop it: no `onDisappear` runs either.

**Broken once, for at least a week, and misread as a crash.** Kannu sat at 40-60 % CPU with only the
notch on screen, after a relaunch at 0.3 %. macOS logged it on 2026-10-22 and 2026-10-29
(`Kannu_*.cpu_resource.diag`), the main thread in `NSHostingView.layout` every frame with no Kannu
frame near. A relaunch cleared it until the next Settings highlight (a search result, a deep link).

The cause is the shape of `SettingsHighlightModifier`. Its pulse keyed on `animatePulse` while the
stroke's colour also read `isActive`. At the 2 s clear `isActive` moves first, so the colour changes
with no animation; then `onChange` moves `animatePulse` under `.default`, but the colour is already
0 and does not change again. Nothing replaces its repeating animator, which adds its delta forever.
The shadow's radius does change, so its animator ends: exactly one is left.

**How it was found, since the stack names no view.** `heap <pid>` showed one
`AnimatorState<KeyedAnimatableArray<_ShapeStyle_Pack.Key…>>` and one
`InternalAnimationBox<…BezierAnimation, RepeatAnimation>`, and `leaks <pid> --traceTree=<box>` named
its owner, `ShapeStyleResolver<Color>`. A one-file `swiftc` harness with the modifier copied in
reproduced the same two objects at 12.4 % CPU, against 0.0 % for a control that never highlighted
and 0.0 % for `.repeatCount(3)`. A frame counter in the harness first said "0 frames" and cleared
the modifier wrongly: it counted its own animated value, not the stroke's. Measure CPU and read
the heap. Both tools run with no prompt and no window; a debugger attach raises a dialog.

**Guard.** `SettingsAnimationRulesTests`, checked against planted offenders. Not guarded: a
repeating animation in a view that lives elsewhere but is shown under Settings
(`SpinningCircleDownloadView` in the download style picker) or a `TimelineView(.animation)` there
(`NotchShimmerView` in the idle animation previews), which would run on while Brain stays closed on
that page. Not measured on the installed build through a real highlight.

**2026-11-01 addendum: closing now takes the content out of the window, and that covers any page.**
Both views named above were real exposures, and so was a third nobody had listed, the looping
`AVPlayer` in `SettingsLoopingVideoIcon`. Measured in a `swiftc` harness that compiles the real
`SettingsWindowController.swift`, `SpinningCircleDownloadView.swift`, `NotchShimmerView.swift` and
`SettingsLoopingVideoIcon` with stubs around them, closed through `performClose`, off screen, 10 s of
idle `getrusage`, every run with the same floor of 0.16 % for a static page:

| Page holds | Closed, before | Closed, after | Reopened, after |
|---|---|---|---|
| `SpinningCircleDownloadView` | 7.0 % | 0.17 % | 8.6 % |
| `NotchShimmerView` | 5.8 % | 0.18 % | 7.2 % |
| the pulse as it was before this entry | 8.1 % | 0.17 % | 10.4 % |
| `SettingsLoopingVideoIcon` | 5.0 % | 0.16 % | 4.7 % |
| all four | 13.9 % | 0.16 % | 15.5 % |

`SettingsWindowController.removeContentFromClosedWindow` swaps the hosting view for an empty `NSView`
a turn after `windowWillClose`; `showWindow` puts it back before ordering in. `hostingView.isHidden`
does not stop the ticks. A reopened page keeps its animator: the spinner's `AnimatorState` stays in the
heap, parked, and it spins again without a new `withAnimation`.

**What this does to everything else, so nobody has to rediscover it:**

- **`onDisappear` and `.task` cancellation now run on close, and `onAppear` and `.task` again on
  every reopening.** The first paragraph of this entry is no longer true of them. Every hook under
  Settings was read against this. The one that lost work was `SpotifyAuthSettingsSection`, which
  read the stored cookie over one typed and not yet validated, so it now reads once per visit. An
  `onAppear` that loads an edit field must do the same.
- **Published changes wait.** A change published while closed re-evaluates `body`, but its `onChange`
  runs on reopening. Do not rely on a Settings view to react to anything while Brain is closed. It
  could never have been relied on: it only held for the page left open.
- **`TaskDetailPage` still saves on `NSWindow.willCloseNotification`.** The removal is a turn later
  so that this comes first, and `onDisappear` finds the save already done.
- **A player does not stop by itself.** `AVPlayer` costs the same out of the window, and said so only
  once the harness played a real file. Stop it from `viewDidMoveToWindow` or `onDisappear`.
- **Lottie's Core Animation engine ends the loop for good** when its view leaves the window, at
  `progress` 1.0, not playing, including after reopening. `LottiePreviewThumbnail` gives the preview a
  new identity on `onDisappear`. The main-thread engine pauses and resumes by itself (2.3 % to 0.01 %).
- **Focus moves, and it scrolls.** With the window as first responder after the swap, the page's first
  text field takes focus when the window is ordered in, with its text selected, so the next key typed
  replaces it. On a write-through field, such as a Pushover key, that overwrites what is stored. The
  field also scrolls itself into view, 1500 down to 345 in the harness. `makeFirstResponder(nil)`
  before the swap, `makeFirstResponder(hostingView)` after it and `.defaultFocus` on the search field
  did not stop it. So `LeftState` records what had focus, a field's caret and the clip views' origins,
  taking the field from its field editor, which does not survive the swap. `restoreLeftState` puts them
  back right after the second `makeKeyAndOrderFront`, the first moment the jump has landed: focus
  first, since focusing a field also scrolls. Against the unfixed controller the probe reads the same
  field and caret, and a key lands in the same place. If what had focus has left the window, nothing
  gets it, not the first field. A deep link scrolls later and still wins. This first went up as a known
  limit, and CodeRabbit's review of #12 was right to refuse it.

**Two false readings on the way, both from a player or animation that was not running.** The `.mov`
files were still Git LFS pointers of 131 bytes then, in the worktree and in the installed app, until
#13 made them real: `AVQueuePlayer` reports rate 1 with no item, and the harness read 0.00 %
in every state until it played a real clip, with its `rate` and `currentTime` printed. Likewise a
Core Animation Lottie costs nothing on the main thread open or closed, so CPU says nothing about it:
print `isAnimationPlaying`. Trust a zero only with evidence that the thing was moving.

**Guard.** `SettingsAnimationRulesTests` pins the close, the reopening and its ordering, checked by
breaking the real controller fourteen ways; a player under Settings must pause from one of the two hooks;
a page Lottie must take a new identity; the two saves and the cookie read. `.repeatForever` stays
banned, since a stuck animator now only waits for the next reopening. Not guarded, and not measured:
a minimized or fully covered Brain, and the real app itself. The harness compiles the real controller
and views, not `SettingsView`, so no number here comes from Kannu running with a real page.

**2026-11-01 addendum: Brain's theme and shared styles add no `onAppear`, no `.task` and no repeating
animator.** Their animations are bounded eases, and `SettingsAnimationRulesTests` now reads `DesignSystem/`.

**2026-11-01 addendum: Brain's shell adds no `onAppear`, no `.task` and no repeating animator.** Its new
`@State`s survive a close because the hosting view does (`SettingsWindowController.settingsContent`).

**2026-11-01 addendum: a close in full screen waits for the exit.** Brain can go full screen now, and
closing there would order the window out, and turn the app `.accessory`, inside a full-screen Space.
So `windowShouldClose` and `close()` both call `deferCloseUntilWindowed`, which starts the exit and
remembers the close; `windowDidExitFullScreen` closes a turn later, and `windowWillClose` then does all
the usual work above, content take-out included. The toggle runs only when no transition is running, and
never inside AppKit's callback: a close during the entry waits for `windowDidEnterFullScreen`, then
exits a turn later. A toggle AppKit ignored would lose the close, and a later exit would close Brain by
surprise. `showWindow` clears the pending close, so opening Brain during the exit keeps it open, and the
flag stays set until the turn the close runs in, so an opening queued in that gap still cancels it. A failed
transition closes anyway, in full screen if the exit is what failed; nothing here can provoke one.

A sheet that arrives during a transition calls the close off, and Brain stays open under it. `NSWindow.close()`
does not look at `attachedSheet`, and this is Brain's first programmatic close. `ModalPresenter` counts a sheet
until its completion runs, so a sheet closed away with Brain could leave `isPresenting` true, and
`KannuViewModel.open()` refusing every notch open with no dialog on screen: entry 14's freeze. That AppKit runs
the completion only at `endSheet` is from memory and has not been run.

A full-screen Brain parked in another Space keeps `isVisible` true, so its content is never taken out,
and a page's animation goes on ticking there. **Not measured**, like the covered Brain above: it needs a
real full-screen window, which no harness here may open. Taking content out on occlusion is the likely
fix if it costs what an open page costs. The window's change adds no `onAppear`, no `.task` and no
repeating animator, so the rest of this entry holds.

**Guard.** `SettingsAnimationRulesTests.closingViolations` pins the wiring above, its order included, and
`testTheCloseDetectorCatchesEachWayToBreakIt` now breaks the real controller 49 ways. The first version of
this rule claimed the same with 34 and missed real breaks: deleting the guard in `finishPendingClose`, moving
`relinquishFocus` ahead of the wait, or moving `showWindow`'s reset past its early return all passed.
`WindowFullscreenRulesTests.testTheWindowKeepsItsStatedRules` holds what the window's comments state:
`isRestorable`, `isMovableByWindowBackground`, placing it before it is ordered in, and the clamp. These prove the
wiring. They cannot prove AppKit's timing, and nothing has entered full screen under them.

**2026-11-04 addendum: a popover under Settings closes on disappear.** Closing Brain runs `onDisappear` while a
popover's `@State` flag survives the close, so `SettingsSelect`, the idle animations' Add menu and the colour
swatch's popover clear theirs there; `testAPopoverClosesWhenBrainDoes` holds every `.popover(isPresented:)` under
Settings to it. The select's list adds an `onAppear` (focus and the first highlight) that runs when it opens, never on
a reopening, since it closed with Brain. Its key monitor lives only while the list does, acts only on the list's own
window and is removed in `dismantleNSView`. The select's one animation is a bounded ease, nil under Reduce Motion, so
the rest of this entry holds.

**2026-11-04 addendum: Brain's slider and stepper add no animation, no `onAppear` and no `.task`.** The knob follows the
value, and a drag on the slider cannot move the window, which moves by its title row only. The animation editor's four
springs, on its zoom and its resets, are now a bounded ease, nil under Reduce Motion, so the rest of this entry holds.

**2026-11-05 addendum: Brain's sheets re-apply the root and add no `onAppear`, no `.task` and no animator.** A sheet is a
window of its own, so `SettingsSheet`, the animation editor and Spotify's sign-in apply `settingsDesignSystem()`
themselves; the sheets keep the hooks they had (Add Tags' and New Task's first focus, the Schedule sheet's permission
check, the Connect sheets' cancel), so the rest of this entry holds. The date field's popover closes on disappear, like the
select's.

**2026-11-05 addendum: the Tags sheet's colour swatch is gone.** A tag's colour shows once, as its pill's wash (design
review finding 23), and is picked from Colour in the pill's right-click menu, a native submenu with no `@State` of its own.
The sheet loses the swatch's popover and adds no `onAppear`, no `.task` and no animator, so the rest of this entry holds.

**2026-11-05 addendum: a page builds every row as it appears.** Stage 4 replaced the grouped `Form` with `SettingsPage`,
a plain `VStack` in one scroll view: a search or a deep link scrolls to a row's id, and a lazy stack cannot scroll to a
row it has not built. The `Form` built a row as it scrolled in and dropped it as it scrolled out. So a row's `onAppear`
and `.task` now run as the page opens, and its `onDisappear` as the page goes or Brain closes, never on a scroll. Every
hook under Settings was read against this, and none needed a change: each loads or checks once per visit (Agents' stored
secrets, Security's ADR check and policy, a task source's stale sync, Appearance's notch width) or saves on leaving
(a task's title and estimate, which also save at the close itself). A row that animates now animates while its page is
open, in view or not: Appearance's idle-animation previews, Devices' looping icon, Downloads' spinner and a task page's
minute clock. Closing still takes the content out, so a closed Brain costs nothing, as before. **Not measured:** the
cost of Appearance open with its previews scrolled out of view, and a full-screen Brain parked in another Space, which
now runs all of its page's animations rather than those in view. `SettingsPage` and `SettingsSection` add no
`onAppear`, no `.task` and no animator, which `SettingsDesignSystemRulesTests` holds, so the rest of this entry holds.

**2026-11-05 addendum: the first open is put back like a reopening, and three long lists are lazy again.** The first
open after launch had no `leftState`, since nothing had closed, so `restoreLeftState` returned at once, and ordering in
gave the page's first text field focus, its text selected, as above. With every row built, that field could be one deep
in Agents that writes straight through (the ntfy topic, a Pushover key, the webhook URL), and the next key typed would
replace what is stored. `seedLeftStateForFirstOpen` now records the page just before the first order-in, nothing
focused and every scroller where it starts, and the restore puts it back as on a reopening. It runs once, since every
later opening has a close's state, and lays the page out first: in a `swiftc` harness with no window ordered in, a
never-shown hosting view has no scroll view until `layoutSubtreeIfNeeded()`, and a fresh window is its own first
responder. `closingViolations` pins it, with five more ways to break the real controller (55 in all). **Not measured:**
the first open in the app; it needs a real window. The task rows, the Archive and Security's findings now sit in a
`LazyVStack` inside their page: in the harness, 13 of 300 rows were built against 300. So their rows build as they scroll
in, as in the `Form`. No search or deep link lands on one of them, and their only hook is "Copy for agent" clearing its
"Copied" on disappear, which now also runs on a scroll, as it did in the `Form`.

**2026-11-05 addendum: Agents' live data runs only while Brain is on screen.** Agents is now a product page with live
sessions, and it is the page Brain opens on, so whatever it observed would run for the app's life: a closed Brain still
re-runs `body` on a publish (above). Before this, its style preview observed the whole agent monitor, closed or not. Now
nothing under Settings observes the monitor. The sessions come through one subscription throttled to 500 ms and the
preview's light through one that drops repeats, each in a `.task(id:)` on `BrainVisibility.isOnScreen`, which
`SettingsWindowController` sets from the window's occlusion state, and itself on opening and closing, since that
change can come late. That reaches the case this entry left open: a
full-screen Brain parked in another Space keeps `isVisible` true, but it is not visible, so its subscriptions end there
too. The metrics' 1 Hz clock, the token follower and the usage store are observed only while Brain is on screen, and
the findings store, which republishes on every hook write while a session runs with permission checks off, is followed
at most twice a second then; off screen a static copy stands in. Closing still takes the content out, so a closed Brain does nothing either
way. New hooks: the overview's `onAppear` (one read of the sessions and a visit's file checks for the tools) and its
`.task`, the header's `onAppear` (the tools), the live status row's `onAppear` and `.task` (Security's summary), and
the preview's `onAppear` and `.task`; none loads a field. **Not
measured:** CPU with Agents open, closed after being opened on it, and parked full screen in another Space during a
busy agent, and that AppKit reports each of those as an occlusion change; nothing here may open a real window.
`AgentsPageLiveDataRulesTests` holds each clause against planted offenders, so the rest of this entry holds.

**2026-11-05 addendum: Agents' header checks no tools, and the hero's figures are the same live leaf.** The install
offer left the header (the design review's finding 3), and the header's `onAppear` and its tool check went with it, so
Brain checks the tools once a visit, from the overview's `onAppear`. The hero's metrics are now figures through
`AgentTurnMetricsView`'s new `figures` option, nil in the notch and in Brain's rows: still the one live leaf, drawn
only under `if live`, with the same 1 Hz `TimelineView` and token follower; its static copy lays out the frozen numbers
through the same `figureRow`, with no clock. "Open chat ›" is a label inside the hero's button, not a second button. The
flush quiet button and the 12-pt insets add no `onAppear`, no `.task` and no animator. `AgentsPageLiveDataRulesTests`
passes with its clauses and plants unchanged, so the rest of this entry holds.

**2026-11-05 addendum: one look for each shared piece adds no `onAppear`, no `.task` and no animator.** The design
review's consistency fixes (findings 4 and 10 to 21) give the badge, a choice card's selected look, a callout and a colour
swatch one look each, and none of them has a hook. Four changes touch what this entry is about. Appearance no longer
builds the Lock Screen glass preview, so its `NSGlassEffectView` and its two log hooks (`onAppear`, `onDisappear`)
leave that page. The search suggestions measure each row with `onGeometryChange`, which runs when a row's frame
changes, never on a clock. A board makes no player for Devices' 3D icon and draws the movie's first frame instead
(`snapshotDrawsStill`, DEBUG only); in the app the player still pauses from `viewDidMoveToWindow`. General's
Permissions draw `LaunchPermissionRow` as rows (`asRow`), a layout only: what each button does and when macOS asks are
unchanged, and `FirstLaunchRulesTests` holds its gates. A page's scroll view now starts 12 pt under the title, a
padding. So the rest of this entry holds.

**2026-11-06 addendum: the review of that pass adds no `onAppear`, no `.task` and no animator.** The choice cards are
plain buttons now, so the keyboard reaches them; the idle animation card's hover covers its delete glyph, which sits
over the card's button. The search suggestions clear their row measures in an `onChange` of the matches, which runs
only while Brain is open, and read how far their rows reach from `onGeometryChange`, never on a clock; an unmeasured
list scrolls in at most 344 pt rather than grow. `LockScreenGlassVariantPreviewCell`, unused since the last addendum,
is deleted with its log hooks and its image. So the rest of this entry holds.

**2026-11-06 addendum: Usage's live data runs only while Brain is on screen, and the page reads nothing of its own.**
Brain › Usage is a product page too (`UsageOverview`). Its readings, outlooks and models come through one subscription
throttled to 500 ms, and its header's refresh state through one that drops repeats, each in a `.task(id:)` on
`BrainVisibility.isOnScreen`, as Agents'. It keeps no clock and no animation, so off screen its copy simply stays, and
nothing on it observes a usage store whole. New hooks: the overview's `onAppear` (one read of the two stores) and its
`.task`, and the header's `.task`; none loads a field. `UsagePageLiveDataRulesTests` holds each clause against planted
offenders, and pins Refresh's press as the page's one way to a read (entry 8), so the rest of this entry holds.

**2026-11-06 addendum: Security's live data runs only while Brain is on screen, and its product starts no work.**
Brain › Security is a product page now (`SecurityOverview` above its settings). It observed the whole findings store,
closed or not (entry 10's 2026-11-06 addendum). Now the page holds one copy, `SecurityPageData`, read as the page
appears and again as Brain comes back on screen, then followed through `objectWillChange` at most twice a second, in a
`.task(id:)` on `BrainVisibility.isOnScreen` that returns at once while it is false. Back on screen it reads first
because `objectWillChange` does not send again what changed while Brain was away. The header follows `$isScanning` the
same way, dropping repeats. Off screen the copy stays as it was, and nothing on the page keeps a clock. New hooks: the
page's `onAppear` reads the copy beside the stored secrets it read before, and the page and its header each have a
`.task`; none loads a field. The ADR and Detection checks' `onAppear` moved from the findings' section, which went up
into the product, to ADR scans', so they still run once a visit, as the page opens; the policy's is unchanged. The
product starts no scan, ADR check, policy read or analysis: Scan now and Connect ADR act on a press.
**Not measured:** CPU with Security open, closed after being opened on it, and parked full screen in another Space,
during a session with permission checks off. `SecurityPageLiveDataRulesTests` holds each clause against planted

**2026-11-11 addendum: Timer's live data runs only while Brain is on screen, and its time keeps no clock of its own.**
Brain › Timer is a product page too (`TimerOverview`), and it shows the one value on Brain that changes every second: a
running timer publishes three changes a tick. What the page shows comes through one subscription to the manager's
`objectWillChange`, throttled to 500 ms and copied into `TimerPageData`, and its header's "a timer runs" through one to
`$isTimerActive` that drops repeats, each in a `.task(id:)` on `BrainVisibility.isOnScreen`, as Agents'. Its time moves
only with the manager's own tick: no `TimelineView`, no `Timer` and no counting `Text`, so nothing on the page moves
while a timer is paused or idle, or while Brain is off screen, and a closed Brain still costs nothing. New hooks: the
overview's `onAppear` (one read of the manager), its `.task`, and its `onChange` of the presets (one read, so a paused
timer's colour follows an edit of its preset; it runs only while Brain is open), the header's `.task`, and the preset
sheet's `onAppear`, which focuses a new preset's name, as New Task's does; none loads a field that writes through. A
press reads the manager again at once, outside the throttle, so a second click never acts against a card half a
second old. The inline
preset editor left the settings with its `withAnimation`s, and nothing on the page animates. **Not measured:** the CPU of
Timer open while a timer runs; it needs a real window. `TimerPageLiveDataRulesTests` holds each clause against planted
offenders, so the rest of this entry holds.

**2026-11-11 addendum: Clipboard's live data runs only while Brain is on screen, and its boards never touch the
clipboard manager.** Brain › Clipboard is a product page now (`ClipboardOverview` above its settings). It observed the
clipboard manager whole, closed or not, so every copy the manager recorded redrew it. Now the page holds one copy,
`ClipboardPageData`, read as the page appears and again as Brain comes back on screen, then followed through
`objectWillChange` at most twice a second, in a `.task(id:)` on `BrainVisibility.isOnScreen` that returns at once while
it is false; the header follows whether there is anything to clear the same way, dropping repeats. Off screen the copy
stays as it was, and nothing on the page keeps a clock: a row says when it was copied by its date. New hooks: the
page's `onAppear` reads the copy after the start of the manager it already made; the overview's `onAppear` folds
History, so History opened once is folded again on every reopening (a board's fixture may open it after); and the page
and its header each have a `.task`. None loads a field. History's disclosure animates as every disclosure under
Settings does, a bounded ease, nil under Reduce Motion. With a board's fixture set, the page never touches the manager:
`ClipboardManager.shared`'s first touch loads the saved history and deletes the image files it does not name in
Application Support's `Kannu/ClipboardData`, a folder the installed app shares with a debug build, and its start reads
the real pasteboard twice a second. **Not measured:** CPU with Clipboard open while copies arrive, and parked full
screen in another Space. `ClipboardPageLiveDataRulesTests` holds each clause against planted offenders, so the rest of
this entry holds.

**2026-11-11 addendum: Notes' live data runs only while Brain is on screen, and the page starts no sync.** Brain › Notes
is a product page now (`NotesOverview` above its settings, and a note's own page, `NotePage`, as an in-tab swap). The
page before observed the sync manager, the notch's coordinator and its view model whole, and used neither of the last
two, so a sync, a sneak peek or a change in the notch redrew it, Brain open or closed. Now the page holds one copy,
`NotesPageData`, read as the page appears and again as Brain comes back on screen, then followed through
`Defaults.publisher(keys:options: [])` for the notes and the sync's switch, scope and date, merged with the sync
manager's `objectWillChange`, at most twice a second, in a `.task(id:)` on `BrainVisibility.isOnScreen` that returns at
once while it is false. Off screen the copy stays as it was, and nothing on the page keeps a clock: a note's edit and the
last sync are told by the time of day or the date, and the settings' Last synced row lost its relative date and its
spinner. The notes are a fourth lazy list, and their rows have no hook. New hooks: the page's `onAppear`, which opens
each visit on the list (a note left open would come back whole on a reopened Brain) and reads the copy; the list's
`onAppear`, which scrolls back to the note just left; the page's `.task`; and a note's page's `.task(id:)`, which reads
its image from its file once, off the main thread, as the notch's rows read their thumbnails; and New note's sheet's
`onAppear`, which focuses its title, as New Task's does. None loads a field, and the sheet saves only on Add, through
`NotesManager.save`. **It starts no sync**, unlike the notch's Notes tab, which syncs as it appears and so runs Notes'
AppleScript: here a sync and Open in Notes are each a press. With a board's fixture set, the page reads no note, no sync state and no image file.
**Not measured:** CPU with Notes open while a note is typed in the notch, and parked full screen in another Space.
`NotesPageLiveDataRulesTests` holds each clause against planted offenders, so the rest of this entry holds.

**2026-11-11 addendum: Tasks' first page runs its live data only while Brain is on screen, and a task's two minute
clocks stop there too.** Brain › Tasks is a product page now (`TasksOverview` above its settings). Its overview, list
and Sources observed `TasksManager` whole, closed or not: the manager publishes only on an edit, a timer's start or
stop, or a sync, but each publish redrew a closed Brain left on Tasks. Now the first page holds one copy,
`TasksPageData`, read as the page appears and again as Brain comes back on screen, then followed through
`objectWillChange` at most twice a second, in a `.task(id:)` on `BrainVisibility.isOnScreen` and the Tasks switch that
returns at once while either is false; the header follows `$loadState` the same way, dropping repeats. A press reads
the manager again at once. Time to log's cards, the notch popover's own `WorklogDraftCard`, are built only while an
entry waits, and the pages below the first follow the manager as before. The timed row's `TimelineView(.everyMinute)`
and a task page's minute loop now run only while Brain is on screen; both used to run on in a full-screen Brain parked
in another Space. New hooks: the page's `onAppear` (the reminder permission check and the archive, which All tasks ran
as it opened, then one read of the copy) and its `.task`; the header's `onAppear` (one read) and `.task`; and an
`onReceive` of New task's request, which opens a sheet only on a press. D1's list-detail adds one `onGeometryChange`
that sets a flag when the panel crosses 1,224 pt, and no animation: the switch is a redraw, and the first page keeps
its place in the tree across it. The back row lost its card. A sheet's close reads the copy again (`onDismiss`), and
going back still scrolls by an `onAppear` inside the page's `.id(path)`, where it runs for each page. None loads a
field. **Not measured:** CPU with Tasks open while a task is timed, and parked full screen in another
Space. `TasksPageLiveDataRulesTests` holds each clause against planted offenders, so the rest of this entry holds.

**2026-11-11 addendum: the copy pass adds no `onAppear`, no `.task` and no animator.** Stage 4's child 4-3c rewrote
Settings' strings (sentence case, captions of about eight words, the catalog) and capped two widths, a footer at
`proseMaxWidth` and a row's caption at `descriptionMaxWidth`. No hook, subscription or animation was added or moved, so
`SettingsAnimationRulesTests` and the design-system rules hold as they were.

**2026-11-12 addendum: Notes' list-detail adds one measurement, and no animation.** Brain › Notes shows a note's page
beside the list from 1,224 pt of panel (layout-proposal D1), through the layout Brain › Tasks now shares with it
(`SettingsListDetail`, `settingsListDetailFits(_:)`): one `onGeometryChange` on the tab that sets a flag when the panel
crosses, and no animation, since the switch is a redraw. The list is the layout's first child at both widths and
carries no id, so opening a note beside it keeps it built and scrolled where it was; each note's page carries its own
id, so it opens at its top, and its one hook, the image read, runs once per note, as before. The live data is
unchanged: one copy, followed only while Brain is on screen. Each visit still opens on the list, at both widths.
**Not measured:** a window dragged across 1,224 pt with a note open; it needs a real window. `NotesPageLiveDataRulesTests`
and `SettingsListDetailRulesTests` hold each clause against planted offenders.

**2026-11-12 addendum: the menu bar opens Brain only after the terms, and adds no hook and no animator.** Go, View and
File join Brain… (docs/SETTINGS.md, "The menu bar"). Go and New Task open Brain through one function that checks the
terms first, then send the request a search pick sends, for no row, so nothing pulses. While a sheet is open over Brain
that function only beeps: menu keys reach the menu bar under a sheet, and a page switched under it closes it. View's items read
`BrainVisibility`, which builds nothing, and are off while Brain is not on screen; its full-screen item takes its title
from a new `isFullScreen` there, set as full screen begins and ends, and pages follow only `isOnScreen`. Hide Sidebar
removes the sidebar column without an animation. Tasks takes New Task's request in an `onChange` and loads nothing. A
registered `NSFullScreenMenuItemEverywhere` of false, before launching ends, keeps AppKit from adding a second Enter
Full Screen beside View's. `MenuBarRulesTests` holds these against planted offenders. **Not measured:** the menus with
Brain open, which take a real window: one Enter Full Screen, its title as Brain enters and leaves full screen, and
⌘1–⌘7, ⌃⌘S and ⌘N with a page's field focused.

**2026-11-12 addendum: the sidebar's badges run only while Brain is on screen, and the root observes nothing for them.**
The sidebar is on screen beside every page, so its badges (`SidebarBadges.swift`, docs/SETTINGS.md "The shell and
navigation") are live leaves of their own: each copies one value through a subscription throttled to 500 ms, in a
`.task(id:)` on `BrainVisibility.isOnScreen` that returns at once while it is false, and reads its source once as it
appears. Agents' badge follows the monitor's projection, never the monitor (entry 10), and `SettingsView` names none
of the four stores, so the root, which would redraw all of Brain, observes nothing new. Nothing ticks: the timer's
glyph follows whether a timer runs, not its time. New hooks: each badge's `onAppear` reads once and its `.task`
follows; none animates. With a board's fixture set, no badge touches a store. **Not measured:** the CPU of Brain open
while an agent works. `SidebarBadgeLiveDataRulesTests` holds each clause against planted offenders.

**2026-11-12 addendum: onboarding takes Brain's look, and General's Permissions rank Allow; no hook and no animator
added.** Onboarding's window applies the root and paints the panel (docs/SETTINGS.md, "Onboarding"). Its cards are
plain buttons with the ring. The hover scale, the springs and the selection fades went with the old look, so the steps
add no animator, and the steps' cross-fade and the welcome's sparkles are unchanged. `LaunchPermissionRow`, shared with
General's Permissions, ranks Allow as the row's primary and Not now as quiet (the design review's finding 4) in our own
styles, so General's `.tint(.accentColor)` around the rows had nothing left to do and went with its pin. What each
button does and when macOS asks are unchanged: `FirstLaunchRulesTests` and `LaunchGateRulesTests` pass with their
clauses and plants unchanged. The onboarding boards set `LaunchPermissionManager.snapshotStatuses` (DEBUG only), after
every board that shows General's rows, and clear it after them, so `refresh` reads none of this Mac's answers and
probes no folder while they draw. So the rest of this entry holds. **Not measured:** the window itself, which a board
cannot draw (no title bar, no emitter): the cross-fade, the sparkles, the keyboard and VoiceOver through the cards, and
a real Allow.

**2026-11-13 addendum: View's full-screen item waits for a transition, and a note's page reads its image once per
file.** The final audit (F3) found ⌃⌘F toggling with no guard: pressed twice fast, or during a close's exit, it asked
AppKit to toggle in the middle of a transition, which the close's own toggle never does (the 2026-11-01 addendum above).
The item now calls `SettingsWindowController.toggleFullScreenWhenIdle()`, which does nothing while a transition runs
(`isChangingFullScreen`) or a close waits for the exit (`closeAfterFullScreen`), so a press in the turn between the exit
and the queued close no longer takes a closing Brain back into full screen. `MenuBarRulesTests` holds the call and both
conditions against planted offenders. A note's page read its image again on every save of the note's text, each 1.5 s
while the notch edited the note Brain showed (F6), so the 2026-11-11 Notes addendum's "once" did not hold. Its
`.task(id:)` still restarts on a save, but it now stats the file off the main thread and reads it only when the file's
own modification date has changed: a save of the text keeps the file, and a new image is a new file under the same name.
No hook and no animator were added, and neither the search suggestions' fade, now kept as one Bool (F8), nor the
permission callout's VoiceOver name (F9) adds one, so the rest of this entry holds. **Not measured:** each needs a real
window: ⌃⌘F pressed twice fast, and a note with an image typed in the notch while Brain shows it.

---

## 23. The open notch closes on where the pointer is, never on a latched hover

**Rule:** every auto-close of the open notch goes through `ContentView.closeWhenPointerLeaves`.
It checks `NSEvent.mouseLocation` against the open body's frame
(`NotchInteractionGeometry.openNotchRect`, with `openNotchMargin`) every 100 ms. It waits while
`shouldPreventAutoClose()` holds or a menu tracks, and closes only when the pointer is off the
notch. Never close because `isHovering` is false. A view never holds the notch open for its own
menu, or for its own field's focus, with one exception: the task form (addendum below).

**Broken five times, each patched in the one view that showed it.** The hashes are libinmv/kannu's,
from before the move to YANC-Kannu/kannu-macos.
- `59be960` (2026-10-04): the Tasks popover asked for a recheck when it closed, and the recheck
  closed the notch under a pointer that was still inside it.
- `e0f5d0e` (2026-10-04): the session-name field held the notch with a suppression token.
- `5e650c1` (2026-10-18): the same for the timer column's search field, its Time to log fields,
  and any menu it opened.
- `4ea3942` (2026-10-18): the same for the task form's fields and estimate menu.
- `7a1621b` / `4201d83` (2026-10-24): the same for the notes delete alerts.
- David, 2026-10-28: "it randomly closes even when the mouse is in the notch area".

**Why it keeps happening:** hover is late by construction, as entry 21 found for scrolls.
- SwiftUI's `.onHover` goes false when another window takes the pointer: a popover, an `NSMenu`
  or an alert. When that window goes away, `.onHover` comes back only once the pointer moves.
- The recheck and popover paths then closed the notch on `!isHovering` 0.1 s later.
- Each new view that met this added a token for itself. A hold that ended with the pointer
  already outside never closed the notch at all.

**Guard — exists.**
- `NotchInteractionTests` checks the open rect and its margin.
- Its source scan fails on a `vm.close()` that reads `!isHovering` in the lines before it, on a
  `closeWhenPointerLeaves` that does not check the pointer or the menus, and on an outside-click
  close without the pointer check. Each of these is checked against planted offenders.
- `TimerSideColumnRulesTests.testTheTimerTabsFieldsAndMenusHoldNothingOpen` keeps focus and
  menu holds out of the timer tab, the task form's focus excepted.

The dialog holds stay (the alerts in `NotchNotesView`, the share button): they keep an alert or
a share picker alive, and are not about hover.

**Missing:** that the notch really stays open over a popover, a menu or an alert is checked by eye
on the installed build, with `/usr/bin/log stream --level info --predicate 'subsystem == "com.kannu.app" && category == "NotchClose"'`.
The `--level info` matters: the close reason logs at info, and without it the stream stays empty,
which reads as "nothing closed".

**2026-10-29 addendum: "on the notch" includes the windows hanging off it.** David: "the hover on
calendar out of notch area of kannu closes notch". The task form's reminder is a `.field` date
picker, and its calendar opens in AppKit's `_NSDatePickerOverlayPanel`. That is a **child window**
of the notch panel, placed below the body's edge; a probe with the same picker in a borderless panel
showed `parent === panel` and the panel's `childWindows` listing it. Hover left the body for it, and
`closeWhenPointerLeaves` found the pointer off `openNotchRect` and logged `Closed: pointerLeft`.

The pointer check now also counts every visible child window of this screen's `KannuWindow` that
takes the mouse (`attachedWindowFrames`, at any depth). This covers any picker or popover AppKit
attaches the same way, so no view needs a hold-open token for it.

Guards: `NotchInteractionTests.testAWindowHangingOffTheNotchCountsAsTheNotch` checks the geometry,
and `testThePointerCheckReadsTheWindowsHangingOffTheNotch` checks that the pointer check reads those
windows. **Missing:** the AppKit side, that the calendar really is a child window, is only the probe
above; check by eye on the installed build.

**2026-11-01 addendum: a task being edited holds the notch.** David: "open notch close soon in task
tab in edit task". This rule went too far when it took away the form's focus hold: with the cursor
in a field, the pointer leaving the body closed the notch within 100 ms, mid-edit. Typing needs the
keyboard, not the pointer, so where the pointer rests says nothing about whether the edit is done.

`TimerTaskForm` holds the notch while one of its fields has focus. That does not bring back what
this entry fixed, because the hold is only something `closeWhenPointerLeaves` waits on: when the
focus goes (a click into another app, the form closing, Save, Esc) it closes the notch if the pointer
is gone. Menus still hold nothing here. The other timer-tab fields, the session name among them,
stay without a hold.

Because the form focuses a field when it opens, the notch stays open after a click on the pencil
until a click elsewhere, ×, Esc or Save.

Guard: `TimerSideColumnRulesTests.testTheTaskFormHoldsTheNotchOnlyWhileAFieldHasFocus`. **Missing:**
the behaviour itself is checked by eye on the installed build.

**2026-11-18 addendum: the pointer check measures its own display.** Issue #24. `isPointerOnOpenNotch` found its
screen by name, so on the second of two identical monitors `openNotchRect` was built from the first one's frame: the
pointer resting on the open body was off the notch, and `closeWhenPointerLeaves` closed it under the pointer. That is
this entry's symptom with a new cause. `attachedWindowFrames` filtered the notch windows by name the same way. Both
now use this view's display, found by id (`currentScreen`, `currentScreenID`); `openNotchRect`'s maths is unchanged.
Guards: `DisplayIdentityTests.testThePointerCheckUsesEachDisplaysOwnFrame`, with the name lookup planted to show it
reproduces the bug, and `DisplayIdentityRulesTests.testThePointerCheckReadsItsOwnDisplay`. **Missing:** checked with
fixtures only; no two identical monitors were available.

---

## 24. The Claude card shows the freshest reading of its organization

**Rule:** each Claude card shows, per window, the newest reading of that card's organization,
whatever its source. When Claude Code's cache is that organization's reading, it goes on that card:
on its own week's evidence, on Kannu's recorded organization, or because `~/.claude.json` names that
organization while nothing contradicts it. A reading never joins another organization's card on the
evidence Kannu has; before its first run records Claude Code's organization, that evidence is the file's
profile and the cache's own week checked against Desktop's sample, so the exception under "Kept" remains.

**Broken twice in three days**, each time by an older Claude Desktop sample left as the card's only
reading while Claude Code's cache of the same organization was fresh:
- **2026-11-16, `contradicted`.** Claude Code had moved organization; the recorded one was stale and the
  new one's week was never remembered. Every run ended "contradicted" and the cache went on no card.
  Fixed in #69 (entry 8, 2026-11-17 addendum): runs learn `movedOrganization`. The read side
  stayed blind until a run.
- **2026-11-18, first run.** On a wiped install nothing was recorded, so `cardSources` kept Claude
  Code's sources off the card until Kannu's first fetch, unless the cache's own week named Desktop's
  organization, which needs a remembered anchor a first run cannot have. The file and Desktop's newest
  sample named the same organization, and the card logged `desktop won (only live reading)` for a
  sample 13 hours old while the cache was half an hour old.

**Fix (2026-11-18).** The file names the cache's organization only when its profile was fetched no
later than the cache (`ClaudeCachedUsage.organizationNamingCache`, 2 s slack): on 2026-10-28 a
desktop-hosted session wrote its Max profile 90 s after Claude Code's own Team cache, and trusting the
file then put Team's zeros on the Max card (`testAnUnrecordedClaudeCodeOrganizationKeepsItsSourcesOff`
still pins that). On 2026-11-17 the profile predated the cache by an hour. With that,
`ClaudeCachedUsage.cacheOwner` takes the organization the file names: a cache
that rules out the recorded organization goes to it when nothing contradicts its week, on every read,
not only after a run. `cardSources` puts an unrecorded cache on Desktop's card when the file names
Desktop's organization, the cache's owner is not unknown, and the cache's own week agrees with
Desktop's newest sample (`ClaudeUsageSnapshot.weekAgrees`: the sample inside the cache's week and
before it, the cache's percentage at least the sample's). The profile ordering alone was not enough
(CodeRabbit on #76): on 2026-10-28 the next run's Team cache was fetched 19 s *after* that Max profile,
and on a fresh install it would have joined Max's card. Its 0 % against Max's 100 % that week fails
the check; on 2026-11-17 the cache's 75 % against Desktop's 57 % passed. Claude Code's statusline stays off until
the organization is recorded, because its organization is still the guess. Then `selections` takes
the newest reading per window. Desktop samples get no age limit of their own: Claude Desktop writes
them only while its usage panel is in use, so gaps of days are normal, and a limit would blank the
only reading a desktop-only user has. The card labels a sample's age, the week's end bounds it, and a
fresher reading of the same organization beats it. Each change of placement is logged at `notice`
(category `ClaudeUsage`, `Usage source cache placement: …`): where the cache went and how the
organizations compare, never an id.

**Kept:** the first card follows Claude Desktop's organization (2026-10-18), and two organizations get
two cards (2026-10-30). The residual risk is entry 8's: every Claude Code process writes the file's
organization, a desktop-hosted session's included. On a fresh install, a profile written back
*before* a cache of another organization whose week happens to run at or above Desktop's sample would
still be read as naming it, until Kannu's first run records the real organization. That run starts
at once when the Usage tab opens. David kept this on 2026-11-18 (CodeRabbit's follow-up on #76 asked
for a remembered weekly anchor instead, which a fresh install never has, so F1 would return on every
one). `testTheCardShowsTheFreshestReadingOfItsOrganization` pins the limit (Team's 60 % on Max's card
before the first fetch).

**Guard.** `ClaudeUsageOrganizationTests.testTheCardShowsTheFreshestReadingOfItsOrganization`
replays both shapes from made-up files (first run, stale recorded organization) and pins that two
organizations stay on two cards; `testAnUnrecordedCacheTheFileTiesToDesktopsOrganizationJoinsItsCard`
and `testACacheThatRulesOutTheRecordedOrganizationGoesToTheOneTheFileNames` pin the two rules and
their refusals.

---

## 25. A pipe in the pre-commit hook is read to its end

**Rule:** in `.githooks/pre-commit`, nothing that can stop reading early (`awk` with `exit`, `head`,
`grep -q`, `grep -m`) reads from a pipe whose writer is another process. Read the file into a variable
once and give the reader a here-string.

**Broken twice**, both times by `set -euo pipefail` (line 2) meeting a reader that stops early:
- **Before the 2026-10-07 import (`de46b5cc` carries the fix).** The CHANGELOG parser's awk exited at the
  next `## [` heading while `printf` was still writing the ~78 KB changelog; printf took SIGPIPE and the hook
  aborted with exit 141. The fix and its comment ("awk must NOT exit early here") covered that one site.
- **2026-11-18, CI.** The body-parity check piped `committed` (`git show ":$1" || cat "$1"`) into an awk
  that exits at the embedded script's closing `"""`, about 135 KB into the 175 KB installer. When awk won the
  race, `git show` took SIGPIPE, the `|| cat` fallback wrote into the same closed pipe, and the hook exited 1
  with only `cat: Kannu/managers/AgentStatus/AgentHookInstaller.swift: Broken pipe`. CI's "OpenSpec and hook"
  job failed that way on `development` at 07:59Z and on #78 at 08:20Z (run 44266195882); both reruns passed,
  and #78 merged red. On a Mac, 300 clean runs failed 1 time with SIGPIPE ignored (as on CI's runner) and 2
  with it at its default (exit 141, silently).

**Why it keeps happening.** The early exit is the natural way to write each reader, and the failure needs
a file larger than the pipe buffer plus a scheduler that lets the reader finish first. Files grow past
64 KB long after the line is written, and the failure then shows up as a rare red CI run that a rerun
clears. The first fix was local to its line, so the next writer of a similar line had nothing to trip on.
`|| true`, which five marker reads (`grep -o | head -1`) used, only hides it, along with any real failure.

**Fix (2026-11-19).** The hook reads the installer, both mirrors and each documenting file from the index
once, into variables (`installer_text`, `mirror_text`, `usage_mirror_text`, `doc_text`), and every awk,
sed and grep runs on a here-string, which has no writer to cut off. `first_match` (bash `=~`) replaces
`grep -o | head -1 || true`. What is read, the index and the working copy only for a file not in it, is
unchanged. After the fix: 0 of 300 clean runs failed either way.

**Guard.** `KannuTests/PreCommitHookPipeTests.testTheHookNeverCutsOffAWriter` runs the hook on a throwaway
repository holding the real installer, mirrors and documents, with SIGPIPE ignored and a `git` shim on
`PATH` that makes `git show` write in 4 KB chunks with a 2 ms pause, so every early reader loses the race
every time. The unfixed hook failed 20 of 20 such runs. `testTheShimMakesAnEarlyReaderFail` keeps the shim
honest. It covers `git show`, the only large writer in the hook; a new large writer needs the same shim.

---

## 26. Hover is tracked outside anything the hover itself transforms

**Rule:** a view that tilts, scales or moves itself from the pointer's position tracks that pointer on an
untransformed layer: the hover handler and its `contentShape` are written *after* every transform in the
modifier chain (a later modifier wraps the earlier ones), and a change too small to see starts no new
animation. `ParallaxMotionModifier` (`Kannu/components/Music/View+Parallax3D.swift`) is the one such view.

**Broken once, in every build since the parallax came from upstream.** A macOS CPU diagnostic of a Debug
Kannu 2.0.0 (15) on 2026-12-01 at 16:59 IST, on battery and not frontmost, showed the main thread at
100 % for 90 s: 17 of 29 samples in `EventBindingManager.enqueueHoverUpdateIfNeeded` and
`NSHostingView.didRequestHoverUpdate`, down into `MultiViewResponder.containsGlobalPoints` hit-testing,
one in the hover closure's `withAnimation`, and the rest in view-graph updates of
`ParallaxMotionModifier.body`. The art in the open notch's Home and in the lock screen's music panel both
use it, and the intensity defaults to 6, so released builds carry the same chain.

**Why it happens.** `.onContinuousHover` sat before the two `rotation3DEffect`s and the hover
`scaleEffect`, so they wrapped it: hover was hit-tested and its location measured on the tilted art.
Each hover event aimed a spring at a new tilt. As the art moved, the point under a still cursor moved
with it, SwiftUI asked for a new hover update, and that update carried a new location, a new tilt and a
new spring. Nothing in the loop needed the mouse to move. With no floor on the change, values a rounding
error apart kept it going even where the tilt would have settled.

**Fix (2026-12-02).** The transforms come first; the size reader, `contentShape(Rectangle())` and
`.onContinuousHover` come after them, so hover reads the untransformed frame, whose layout size the tilt
never changes. The maths and the hover's decision moved to `ParallaxOffset`
(`Kannu/extensions/ParallaxOffset.swift`, in KannuTests): `target` returns no offset for a change under
0.01 on both axes, a tenth of a degree at the slider's top intensity of 12. The look is unchanged: same
tilt, same scale, same springs. The modifier moved from `Kannu/extensions/` to `Kannu/components/Music/`,
beside the other SwiftUI view code, which SonarCloud leaves out of coverage because KannuTests cannot run it.

**Not reproduced live.** Launching a second Debug build would clash with the one running (same bundle id
`com.kannu.app.dev`), and an off-screen `swiftc` harness with the old and new chains could not get SwiftUI
to accept a synthetic hover at all (direct `mouseMoved`, `postEvent`, an entered event, a pinned
`mouseLocationOutsideOfEventStream` and a swizzled `NSEvent.mouseLocation` all gave zero callbacks), and
an on-screen one would need the real pointer. So there is no before-and-after CPU figure here; the
diagnostic's stack and the chain's order are the evidence.

**Guard.** `ParallaxHoverRulesTests` fails when a transform is written after the hover handler, when the
hover's content shape is not between the last transform and the hover, or when the hover's own closure
does not bind `ParallaxOffset.target` in a `guard let` before its first `withAnimation` (a call elsewhere
in the file, a result thrown away, or a check after the spring all fail, each planted). It is checked against the old chain, planted. `ParallaxOffsetTests` pins the
maths and the floor. **Missing:** the rule covers this one file. A new self-transforming hover elsewhere
is caught only by reading this entry. Check a change here on the installed build by resting the pointer
on the open notch's album art and reading `ps -o %cpu -p <pid>`.

---

## Danger zones

Commit counts across all branches (`--follow`, so pre-rename history counts):

| File | Commits | What edits here have historically broken |
|---|---|---|
| `SettingsWindowController.swift`, `SettingsView.swift`, anything else under `Kannu/components/Settings/` | — | Closing Brain takes its content out of the window, because an ordered-out window keeps animating. So `onAppear` runs again on every reopening, a player must stop itself, and a Lottie must restart (entry 22 and its 2026-11-01 addendum). A page builds every row as it appears, so a row's `onAppear` runs as the page opens, never on a scroll, except in four long lists that are lazy, where the one hook, "Copy for agent" clearing its "Copied", also runs on a scroll (its 2026-11-05 addenda). Opening restores focus and scroll, the first open after launch included, because ordering in focuses the page's first text field (the same addenda). A close in full screen waits for the exit, through `deferCloseUntilWindowed`, so the window is never ordered out inside a full-screen Space (the same entry). The root's frame stays unbounded, because the size bridge clamps a full-screen window to it (entry 17's 2026-11-01 addendum). Live data on a page runs only while Brain is on screen: throttled subscriptions in `.task`s that end with it (`BrainVisibility`, which follows the window's occlusion state and is set on opening and closing), and nothing observes the agent monitor or the findings store whole: Agents' Security cell and the Security page follow that store through a throttle (entry 22's last 2026-11-05 addendum and its 2026-11-06 Security addendum, docs/SETTINGS.md "Live data"). |
| `CursorAgentStatusMonitor.swift` | 18 | The merge/reconcile seam. **Every** edit is chat-name resolution, hook-vs-transcript precedence, or session deletion/ageing. Entries 5, 6 and 15 live here. |
| `AgentTrafficLightState.swift` | 18 | The state ladder — staleness thresholds and verdict→colour mapping. Mostly *tuning numbers*, which is exactly how entry 2 happened, how the yellow clock became its only exit (entry 12), and how a demotion came to read as a request ending (entry 15). |
| `AgentHookInstaller.swift` | 17 | Embedded script + event table + install/uninstall/migration. Grows monotonically; every growth episode has broken `checkInstalled` or a migration (entries 1 and 6). |
| `ClaudeUsageRefresh.swift`, `ClaudeUsageFetchCommand.swift` (usage spawn) | — | The `/usage` fetch, the sign-in it can start, and the binary they run. Two silent breakages in one day from added flags/env, then a month of a Refresh that ran nothing because Desktop moved its binary (entry 8 and its 2026-10-18 addendum). |
| `ClaudeCachedUsage.swift`, `ClaudeDesktopUsageHistory.swift`, `ClaudeUsageSnapshot.swift` (whose limits) | — | Which organization's numbers the Claude card shows and when they expire. `oauthAccount` flips between organizations, each has its own weekly reset, and a value with no reset still lapses — the card has shown one organization's week past its reset and claimed readings it did not have, and a sample from before an early reset while every run named nobody (entry 8, 2026-10-29, 2026-10-30 and 2026-11-17 addenda; entry 24). |
| `HostedContent.swift` | 3 | `setHostedContent` / `HostingContainerView` holds the content of 21 panels. Entry 17's crash fix introduced it; its sizing contract silently failed for a panel built at 0×0 and doubled the clipboard's content (entry 19). |
| `CGSSpace.swift`, `KannuApp.swift` (`rejoinNotchSpacesIfNeeded`, `pinNotchWindows`) | — | Which spaces the notch window is in. Two different failures: the slide, then a repair that misread the healthy state and put the notch back on every space, which drew stale copies of it into switches and Mission Control. Read entry 20 and the 2026-09-30 addendum first, and check membership with a probe, not with `isOnActiveSpace`. |
| `ModalPresenter.swift` | 2 | The only place allowed to stop the main run loop. Every site in the app funnels through it, and the hang watchdog trusts it to declare a deliberate stall (entry 14). |
| `KannuApp.swift` (`createKannuWindow`, `adjustWindowPosition`) and every panel manager | — | Window creation **and the screen assignment that feeds the view model**. A hosting view installed as a panel's content view gets SwiftUI's window-size bridge and fights Kannu's sizing until AppKit aborts; and an early return that skips `vm.screenID` leaves a correctly-sized window that paints nothing and has zero height, permanently (entry 17 and its 2026-09-26 addendum). The screen is a `CGDirectDisplayID`, never a name: two identical monitors share one (entry 17's 2026-11-18 addendum). Use `setHostedContent`, and keep identity ahead of every guard. |
| `BluetoothAudioManager.swift` | 19 | Battery collection. Spawns `system_profiler` and `pmset` and waits, on whatever thread calls it — moved off main four separate times: twice re-landing there in the same change that was meant to fix it, once leaving the connect path itself on main (entry 11, 2026-09-13 and 2026-09-16 addenda). |
| `.githooks/pre-commit` | — | Runs under `set -euo pipefail`, locally and in CI's "OpenSpec and hook" job. A reader that stops early on a pipe from `git show` aborts it at random with a bare "Broken pipe" (entry 25). Read the file into a variable, use a here-string, and never answer it with `\|\| true`. |
| `AGENTS.md` / `CLAUDE.md` | — | The instruction files every agent reads. One rule stated in both drifts silently; the split and the import are pinned by `ChangelogRuleDocsTests` (entry 16). |
| `Kannu/MediaControllers/` | — | Every controller owns something outside itself — a `mediaremote-adapter.pl` child, a timer, a WebSocket — and the protocol no longer defaults the teardown. Read entry 19 before adding a controller or changing how one is released; a missing `stop()` leaks one helper or socket per Music Source change and is invisible from inside the app. |
| `ContentView.swift` (`handleHover`, `closeWhenPointerLeaves`, the popover and recheck closes) | — | When the open notch closes. Five views patched one stale-hover close each with their own hold-open token, and the notch still shut under a still pointer once a popover or menu had taken the hover (entry 23). Close through `closeWhenPointerLeaves`; never on `!isHovering`. |
| `PanGesture.swift`, `VerticalScrollOwnership.swift`, `NotchNotesView.swift` | — | The open notch's swipe-to-close against every scrollable view under it. Each scroller opted out through hover, which a scroll beats, so a list or a note's text closed and blurred the notch (entry 21). Mark a new scroller `.ownsVerticalScroll()`. |
| `LaunchPermissionManager.swift`, `LaunchPermissions.swift`, `Kannu/components/Onboarding/` | — | Who may raise a macOS dialog, and when. A feature that asks on its own must check `mayTouch` and get a `LaunchPermission` row (AGENTS.md, "No permission dialog before onboarding's Permissions step"); Apple Notes sync ran AppleScript ungated until 2026-10-23. `FirstLaunchRulesTests` pins every gate and the onboarding order (`permissions`, `finished` last). |
| `View+Parallax3D.swift` | — | The album art's tilt from the pointer. Hover written inside the tilt measured a point that moved with the art, and a resting pointer held the main thread at 100 % (entry 26). Keep the hover handler and its `contentShape` after every transform, and the closure on `ParallaxOffset.target`. |
| `AgentSessionLogParser.swift` | 8 | `readTrailingLines` and the tail verdict. 4 of 8 commits touch the reader; **2 of those 4 fix the same failure mode** — the reader returning nil and silently sending callers down a wrong path (entry 4). |

If you are changing a *constant* in `AgentTrafficLightState.swift`, assume it is load-bearing
for a provider you are not testing.

---

## Merge hygiene

`development` and `feat/antigravity-integration` diverged at `dc39f4f` and ran 3 vs 23
commits apart, with disjoint CHANGELOG sets. That divergence directly caused:

- **The same fix paid for twice** — `.unknown` → working (entry 3) and the lossy UTF-8
  decode were each derived independently on both branches.
- **A commit spent purely on merge shape** — `6fea023` exists only to rewrite a helper back
  into an inline expression so it was *textually* identical to the other branch, because a
  divergent-but-equivalent fix had turned a no-op merge into a conflicted file. Its message
  states the risk plainly: that file carries two fixes, so a mis-resolved conflict silently
  reintroduces a bug.
- **Known bugs deliberately left unfixed** — `817f114` declined to fix two real bugs to
  avoid creating a conflict.

**Practices that follow from this:**

1. When fixing something that also exists on the other branch, **match the other branch's
   text exactly**, even if you would write it differently. Equivalent-but-different is worse
   than either version.
2. Before merging, run the conflict forecast and look at *which* files conflict:
   ```
   git merge-tree --write-tree --name-only --messages development origin/feat/antigravity-integration
   ```
   A conflict in `AgentStatus/` is a hazard, not a chore — resolve it by hand, never with
   `-X ours` / `-X theirs`.
3. Check whether a fix needs to land on both branches *at the time you write it*, not at
   merge time.

---

## Adding an entry

Add one when a bug recurs. Keep the shape: **Rule** (imperative, one line) → **Broken N
times** (with hashes) → **Why it keeps happening** (the structural cause, not the symptom) →
**Guard** (the check that catches it, or an honest "missing").

An entry without commit hashes is an opinion. An entry whose guard says "missing" is a to-do
list item, and that is fine — naming the gap is more useful than pretending it is covered.
