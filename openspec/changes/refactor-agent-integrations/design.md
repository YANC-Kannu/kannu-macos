## Context

Measured on `origin/development` at 64da0f83, 2026-12-18. The counts are greps, so treat them as a size, not a census:
a string compare is `==`/`!=` against a provider literal, a string case is `case "cursor":`, an enum case is
`case .cursor` (or another agent's name).

- `Kannu/managers/AgentStatus/` holds 58 Swift files and 22,268 lines.
- **Providers.** `AgentHookProvider` (`AgentHookLayout.swift`) lists eight: cursor, vscode, codex, claude, antigravity,
  gemini, qwen, opencode. A session's `provider` is a `String`, which can also be `copilot` (written through the VS Code
  hook), `warp` (passive only) or `unknown`. Other per-agent install paths: opencode loads a JavaScript plugin
  (`OpencodePluginSource.swift`) that calls the shared script, and Claude has the cloud relay (`ClaudeCloudRelaySetup`).
- **Passive sources.** Claude transcripts and `~/.claude/sessions/<pid>.json` records (`buildClaudeSessions`, in the
  monitor), Claude Desktop sessions (`ClaudeDesktopAgentSessionStore`) and its session index (`ClaudeDesktopSessionIndex`),
  Cursor transcripts (`CursorTranscriptParser`) with composer metadata (`CursorComposerStore`), Codex transcripts
  (`AgentSessionLogParser`'s `.codex` arms), and Warp (`WarpAgentStore`). **Cursor Glass is a title source, not a session
  source:** `CursorGlassAgentStore.loadAgentTitles` feeds Cursor's chat names.
- **Per-agent branching:**

  | File | Lines | String compares | String cases | Enum cases | Functions named after one agent |
  |---|---:|---:|---:|---:|---:|
  | `AgentHookInstaller.swift` | 3,168 | 26 | 0 | 18 | 20 |
  | `CursorAgentStatusMonitor.swift` | 2,543 | 10 | 4 | 0 | 20, of which 11 are Claude usage |
  | `AgentTrafficLightState.swift` | 1,174 | 4 | 13 | 0 | 3, plus `hostProviders` and `embeddedEngineProviders` |
  | `AgentSessionLogParser.swift` | 861 | 0 | 2 | 12 | 3 |
  | `AgentHookLayout.swift` | 611 | 0 | 0 | 20 | 4 |
  | `AgentSessionOpener.swift` | 401 | 0 | 0 | 3 | 0 |
  | `components/AgentStatus/AgentProviderIconView.swift` | | 0 | 10 | 47 | |
  | One each: `SecurityFindingsStore`, `CursorGlassAgentStore`, `ClaudeTurnTokens`, `ClaudeDesktopSessionIndex`, `AgentSubagentFold`, `MCPServerWatch`, `NotchAgentStatusView` | | | | | |

- **The hook script** (`KANNU_HOOK_SCRIPT_VERSION=51`, 2,152 lines in `scripts/kannu-agent-status.sh` and embedded in
  `AgentHookInstaller.swift`) has 27 provider comparisons and 26 `if`/`elif` on the provider. Some per-agent data is
  already in tables: `HT_NOTE_EVENTS` keyed by provider, `EMPTY_OBJECT_PROVIDERS`, `CURSOR_PERMISSION_EVENTS`,
  `ANTIGRAVITY_DECISION_EVENTS`, `POLICY_DENY_EVENTS`.
- **The monitor.** `CursorAgentStatusMonitor` is `@MainActor`. `rescan()` (lines 373–519) runs, in order: Claude passive
  facts (`buildClaudeSessions`), hook files (`parseHookSessions`), the Claude reconciler, Desktop route attachment,
  Cursor transcripts and the extra passive sources (Claude Desktop, Warp), enrichment, merge, execution clock, subagent
  collapse, name enrichment, retention, publish, Claude usage, heartbeat. The order carries rules: Claude facts before
  the hook parse (entry 12), enrichment before the merge (the comment at line 463), Desktop routes after the reconcile
  and before the merge (entry 7, 2026-11-19), heartbeat last (entry 10).
- **The test target.** 46 of the 58 `AgentStatus` files already compile in `KannuTests`. The 12 that do not include the
  monitor, the installer, the opener, `CursorTranscriptParser` and `CursorGlassAgentStore`. The glue in the monitor is
  `private`, so entries 5, 12 and 15 each name a rule the logic target cannot reach.
- **Language mode.** The project builds in Swift 5 mode (`SWIFT_VERSION = 5.0`) with no strict-concurrency setting.
  Under that setting the compiler still checks a type that declares `Sendable` itself.
- **Concurrent work.** Session `rescan-off-main` is moving the rescan's listing and its head-derived maps (titles,
  snippets, transcript analysis, subagent map, project names, Desktop audit logs) onto a worker queue, with the main
  actor applying the snapshot, the shape of `refreshWarpExchangesIfNeeded` (its notes, 2026-12-18). This design takes
  that shape for per-agent sources. Phase 7 re-reads the merged code before it starts.

## Goals / Non-Goals

- Goals:
  - Each agent's differences live in one type, in one folder, and nowhere else.
  - The shared behaviour lives once, and the rules the ledger shows breaking stay shared.
  - Passive reads run off the main actor, per agent, in the worker shape `rescan-off-main` introduces.
  - Every phase is a PR that changes no behaviour, and is proven by a corpus run, not argued.
  - The glue becomes reachable from the logic target, which closes entry 5's gap ("the highest-value missing test in the
    repo").
- Non-Goals:
  - No behaviour change: no colour rule, timing, name, icon, click or install changes; no new agent.
  - Claude usage (entries 8 and 24), `Kannu/managers/LLMUsage/`, and the hook script's security checks.
  - Per-agent user settings. The stale, collapse and inactive settings stay global.
  - No runtime plugin loading and no third-party dependency. The registry is a list compiled into the app.

## Decisions

### Decision 1: a protocol with defaults and one struct per agent, not a class base

```swift
protocol AgentIntegration: Sendable {
    var id: AgentProviderID { get }                 // "claude": the hook file's provider string
    var aliases: Set<AgentProviderID> { get }       // VS Code: ["copilot"]
    var displayName: String { get }
    var icon: AgentIconSpec { get }
    var role: AgentHostRole { get }                 // .host, .engine or .standalone
    var timing: AgentTiming { get }
    var hookLayout: AgentHookLayout? { get }        // nil for an agent with no hook (Warp)
    var passiveSources: [any AgentPassiveSource] { get }
    func holdsAwaitingInput(_ evidence: AwaitingInputEvidence) -> Bool
    func chatName(_ candidates: ChatNameCandidates) -> String?
    func projectName(_ candidates: ProjectNameCandidates) -> String?
    func clickRoute(for session: AgentSessionStatus, _ context: ClickContext) -> AgentClickRoute
    func foldingSubagents(_ sessions: [AgentSessionStatus], _ context: FoldContext) -> [AgentSessionStatus]
}

extension AgentIntegration {                        // defaults of requirements, and nothing else
    var aliases: Set<AgentProviderID> { [] }
    var role: AgentHostRole { .standalone }
    var timing: AgentTiming { .shared }
    var passiveSources: [any AgentPassiveSource] { [] }
    func holdsAwaitingInput(_ evidence: AwaitingInputEvidence) -> Bool {
        AgentIntegrationDefaults.holdsAwaitingInput(evidence)   // hook-only: hold until a newer event or the stale cap
    }
    func chatName(_ candidates: ChatNameCandidates) -> String? {
        AgentIntegrationDefaults.chatName(candidates)
    }
    // … one default per requirement
}

struct CodexIntegration: AgentIntegration {
    let id: AgentProviderID = "codex"
    let displayName = "Codex CLI"
    let icon = AgentIconSpec.asset("codex")
    var role: AgentHostRole { .engine }
    var hookLayout: AgentHookLayout? { .codex }
    var passiveSources: [any AgentPassiveSource] { [CodexTranscriptSource()] }
    // everything else: the shared default
}
```

The names are a sketch. Phase 2 fixes each signature from the code it replaces.

- **Overriding and extending.** An agent overrides a requirement by implementing it. It extends the shared behaviour, the
  way `super` would, by calling the named default inside its own: Cursor's `chatName` tries its composer and Glass
  titles, then returns `AgentIntegrationDefaults.chatName(candidates)`. The defaults are `static` functions on the
  `AgentIntegrationDefaults` namespace, so nothing can shadow them.
- **The trap, designed out.** A function defined only in a protocol extension is statically dispatched:

  ```swift
  protocol P {}
  extension P { func label() -> String { "shared" } }
  struct Claude: P { func label() -> String { "claude" } }
  let agent: any P = Claude()
  agent.label()   // "shared": Claude's version is silently ignored
  ```

  So every behaviour an agent may override is a protocol requirement, the protocol extension holds only defaults of
  requirements, and a helper nobody overrides is a `static` on `AgentIntegrationDefaults`. Three guards:
  - `AgentIntegrationDispatchTests`: a test-only `ProbeIntegration` overrides every requirement with a sentinel. The
    test reads each one through `any AgentIntegration`, the registry's element type, and through a generic
    `<T: AgentIntegration>` function, and expects the sentinel. A requirement demoted to an extension-only member returns
    the default and fails. The test also counts the protocol's requirements in the source and fails when one has no
    probe check.
  - `AgentIntegrationRulesTests.testTheExtensionDeclaresOnlyRequirements`: parses `AgentIntegration.swift` and fails on
    any member of `extension AgentIntegration` that the protocol body does not declare. A meta-test plants an
    extension-only `func` and expects the scanner to flag it, so the rule cannot pass vacuously
    (`ModalPresentationRulesTests` idiom).
  - A misspelled override (a different argument label, say) also falls back to the default silently. Each agent's own
    test asserts what its overrides do, and the corpus exercises every agent, so the fallback shows as an output diff.
- **The class base, weighed.** `class AgentIntegrationBase` with `open` methods and `override` dispatches dynamically,
  allows `super`, and makes the compiler reject a misspelled override. That last point is the one real advantage. But:
  - Passive reads run on a worker, and the same integration value is read there and on the main actor. A non-final class
    cannot be checked `Sendable`. It would need `@unchecked Sendable`, which switches the check off for every subclass,
    so a subclass that grows a `var` cache, as the monitor grew `claudeJSONLURLBySessionId` and
    `cachedTranscriptAnalysisBySession`, becomes an unchecked data race.
  - Making the base `@MainActor` instead forbids calling it from the worker and puts passive reads back on the main
    actor, which is entry 11 and the CPU reports that started this work.
  - A class invites per-agent stored state, which is how one class reached 2,543 lines.

  **Recommendation: the protocol.** Structs with no stored mutable state conform to `Sendable` with the compiler's
  check, today in Swift 5 mode and more strictly in Swift 6 mode. The tests above and the corpus cover the misspelling
  case the class would catch.

### Decision 2: what an integration configures, and what it never does

| Configurable per agent | Replaces today |
|---|---|
| Identity: `id`, `aliases`, `displayName`, `icon`, `role` | `AgentHookProvider.displayName`, `providerLabel(for:)` in `AgentTrafficLightState.swift` (its 10 string cases, lines 171–182), `AgentProviderIconView`'s 57 cases, `hostProviders` and `embeddedEngineProviders` |
| Hook layout and install: script entries, settings files and their shapes, core installed events, which groups block (Claude's async rule), shape migrations, plugin files, MCP config locations | `AgentHookLayout`'s 20 cases, `AgentHookInstaller`'s 26 compares and 18 cases, `OpencodePluginSource`, `MCPServerWatch`'s case |
| Passive sources | `buildClaudeSessions`, `buildExtraPassiveSessions`, Cursor's transcript build, the parser's `.claude`/`.codex` arms, Warp, the Desktop store and index |
| Hook state → light: the yellow hold and its evidence, background work, the corroborating record states | `holdsAwaitingInput`'s provider switch, `awaitingInputOutlivesStaleCap`, `hookFileOutlivesStaleCap` and `holdsActiveRun` (their Claude guards), the monitor's `providerKeyIsClaude` |
| Chat and project naming | `resolveCursorChatName`, `resolveHookProviderChatName`, the title-source switch (monitor lines 1967–1986), the Cursor and VS Code arms of `enrichChatNames` and `enrichProjectNamesFromTranscripts` |
| Click-through | `AgentSessionOpener`'s three cases, the route data `AgentClickThroughPolicy` decides on |
| Subagent folding | Claude's `foldSubagentHookSessions` guard, Cursor's `collapseSubagentSessions` |
| Timing | Decision 4 |

Never per agent, because the ledger shows each one breaking while it was written in more than one place:

- the hook/passive seam: `inheritingPassiveData` and `carryingExtras` (entry 7: three breaks, ~14 construction sites);
- the reconciler's arms, which take per-agent evidence but stay one function (entry 7);
- the execution clock, `AgentExecutionClock` (entry 15);
- retention (`retainEndedSessions`), the activity-pulse latch with its one consumer (entry 10), and the persistence gate;
- the status-file format, its lock (`withStatusLock`), and reaping a file only when it is unchanged since it was read;
- the pipeline's stage order (Decision 3).

An integration supplies evidence and values to these. It never brings its own copy.

### Decision 3: the coordinator, the pipeline and the passive sources

- **`AgentRescanPipeline`** (new, Foundation-only, in the logic target) takes the snapshots, the hook files, the previous
  sessions and retention, and an `AgentDetectionEnvironment`, and returns the sessions, the light pair, the pulse
  verdict and the files to reap. Its stages run in today's order, and each stage asks the integration for the session's
  provider. Integrations plug into stages; they never reorder them.
- **The monitor** keeps what needs AppKit, `Defaults` or the main actor: watchers and their roots, pacing
  (`AgentRescanPacing`, `AgentWatchEvents`), the worker hop, applying snapshots, publishing (`sessions`, the projection,
  the latch, the gate), and Claude usage, which is out of scope. Watch roots and depth rules come from the integrations'
  sources (Claude's "three or more levels under the root" rule from entry 11's 2026-10-04 addendum stays Claude's).
- **A passive source** is a `Sendable` struct:

  ```swift
  protocol AgentPassiveSource: Sendable {
      associatedtype Cache = Void
      associatedtype Snapshot: Equatable & Sendable
      var watchRoots: [AgentWatchRoot] { get }
      func read(_ cache: inout Cache, _ context: PassiveReadContext) -> Snapshot             // on the worker only
      func sessions(from snapshot: Snapshot, _ context: LadderContext) -> [AgentSessionStatus] // pure
  }
  ```

  All reads run on one serial reader, the worker `rescan-off-main` introduces, one source at a time (entry 11). The
  reader keeps each source's cache, so the source itself holds no state. The main actor keeps the last snapshot per
  source. A new snapshot that compares equal schedules no rescan (entry 11, 2026-09-10 addendum); a changed one does.
  Sources reading a TCC-protected path keep their `LaunchPermissionManager.mayTouch` gate (Warp).
- **Order across sources is kept, not rediscovered.** Claude's live tails and record states must exist before the hook
  parse, so the pipeline reads Claude's snapshot first, as `rescan()` does today (entry 12).

### Decision 4: timing

`AgentTiming` holds the numbers that are per agent today, each with its current value as the shared default:

| Value | Today | Who differs |
|---|---|---|
| `activeStale` | 360 s (`runningStaleSeconds`) | nobody |
| `awaitingInputStale` | 300 s (`awaitingInputStaleMs`) | nobody; the hold, not the clock, differs |
| `abortedIdle` | 90 s | nobody |
| `passiveWorkingStale` | 600 s | Claude's passive tail |
| `questionHold` | 12 h | Claude |
| `unbackedHookGrace` | 10 min | Cursor |

The user's settings (stale minutes, stopped collapse, inactive display) stay global and reach the pipeline through the
environment. Two guards pin the ledger's timing rules for every registered integration:
`AgentTimingTests.testNoIntegrationShortensTheActiveWindow` (never below 360 s, entry 2) and
`…testNoIntegrationShortensTheAwaitingInputClock` (never below 300 s, entry 12). Phases 4–10 change no value.

One default deserves a note: the shared `holdsAwaitingInput` is the hook-only hold, so a future hook-only agent keeps
its yellow without joining a list (entry 12's warning). Claude and Cursor override it, and `UnknownIntegration` keeps
today's `false`. No existing agent's answer changes.

### Decision 5: identity and the registry

- `AgentProviderID` is a string-backed value type, `ExpressibleByStringLiteral`, lowercased on creation, as every
  provider compare is today.
- `AgentIntegrationRegistry.all` is a static array in a fixed order, with lookup by id or alias. An unknown provider gets
  `UnknownIntegration`, which reproduces today's `default:` arms.
- `AgentHookProvider` keeps its name, cases and raw values, which Settings, the MCP tools and stored values use. Its
  `switch`es move out: `displayName` and the layout forward to `integration`. No `switch` on it remains outside
  `Integrations/`.

### Decision 6: the file layout

```
Kannu/managers/AgentStatus/
  CursorAgentStatusMonitor.swift      coordinator (renamed in phase 10 if David agrees: open question 2)
  AgentRescanPipeline.swift           pure pipeline, logic target
  AgentDetectionEnvironment.swift     home, clock, process probe, settings values
  AgentTrafficLightState.swift        ladder, mapper, seam: shared, minus per-agent branches
  AgentHookInstaller.swift            one install engine; keeps the embedded script as its first `let script = """`
  AgentSessionLogParser.swift         the shared reader and tail verdicts; agent arms move out
  …                                   other shared files unchanged
  Integrations/
    AgentIntegration.swift            protocol, defaults, AgentIntegrationDefaults
    AgentIntegrationRegistry.swift    the list, lookup, UnknownIntegration
    AgentPassiveSource.swift, AgentTiming.swift, AgentProviderID.swift
    Claude/       ClaudeIntegration, ClaudeTranscriptSource, ClaudeSessionRecords,
                  ClaudeDesktopAgentSessionStore, ClaudeDesktopSessionIndex, ClaudeTurnTokens
    Cursor/       CursorIntegration, CursorTranscriptParser, CursorComposerStore, CursorGlassAgentStore
    Codex/        CodexIntegration, CodexTranscriptSource
    VSCode/       VSCodeIntegration (alias copilot)
    Antigravity/  Gemini/  Qwen/      one integration file each
    OpenCode/     OpenCodeIntegration, OpencodePluginSource
    Warp/         WarpIntegration, WarpAgentStore (no hook layout)
```

- Claude Desktop folds into Claude, and Cursor Glass into Cursor. Claude's usage files stay where they are.
- Integration files are Foundation-only, so they compile in `KannuTests`. The app target picks up new files through its
  synchronized group; the test target needs each one in its explicit Sources phase.
  `AgentIntegrationRulesTests.testEveryIntegrationFileIsInTheLogicTarget` reads `project.pbxproj`, and
  `…testIntegrationsImportOnlyFoundation` rejects AppKit and SwiftUI. The icon view renders `AgentIconSpec`; the opener
  performs `AgentClickRoute`. The views keep the AppKit and SwiftUI side.
- Moving a file changes its path in `docs/REGRESSIONS.md`, `AGENTS.md` and the pinned rules tests that read sources by
  path. Each phase updates them in the same PR (entry 16).

### Decision 7: the golden corpus

- **What it holds.** One made-up manifest per agent under `KannuTests/AgentCorpus/`, read through `#filePath` as the rules
  tests read sources. Only made-up data: `acme_corporation/applications/orders-api`, `example.com`, "Dana Example". A
  builder expands each manifest into a temporary home:
  - hook payload sequences, replayed through the mirror script as `HookScriptTests` does, giving status files in every
    state (thinking, executing, held and unheld `awaiting_input`, a question, `stopped`, `quota_exceeded`,
    `process_ended`, a subagent with `parent_id`, turn keys, sightings);
  - Claude transcripts covering every tail verdict, a multibyte window boundary (entry 4), titles and a pending
    `tool_use`; `sessions/<pid>.json` records in `busy`, `idle` and `waiting`; Claude Desktop records and audit logs;
  - Cursor transcripts and a composer database built from SQL text at run time (no binary in the repo), and Glass titles;
  - Codex transcripts; Warp exchanges given as values, because `warp.sqlite` sits behind TCC; hook files for VS Code,
    Copilot, Antigravity, Gemini, Qwen and opencode.
- **How it runs.** A fixed clock, a scripted process probe (pids alive or dead, start times, running bundle ids) and fixed
  settings, over six ticks of simulated time (0, +2 s, +6 min, +31 min, +13 h, and a hook-only tick), because the ladder,
  retention and the gate depend on earlier passes. Each tick writes canonical JSON: sessions sorted by id with every
  field, additive extras included; the published light pair; the pulse verdict; the files reaped. Keys are sorted, times
  are offsets from the fixed clock, and the home is written `~`. A second corpus installs, checks and uninstalls every
  agent's hooks in a temporary home and writes the settings files canonically.
- **Two runners.** From phase 1, a DEBUG-only launch argument, `--kannu-agent-corpus <dir>`, runs the real monitor shell
  on the corpus (the `--kannu-snapshots` idiom; local, like snapshot boards). From phase 3, `AgentCorpusTests` runs the
  same corpus through `AgentRescanPipeline` in CI. Both compare with the same files under `expected/`.
- **The rule.** In phases 2–10, no file under `expected/` changes. A phase that needs one to change is not a refactor and
  goes back to David. `KANNU_RECORD_CORPUS=1` records; CI never does.
- **Coverage.** In the test runner every integration is wrapped in one that forwards and records each requirement.
  `AgentCorpusCoverageTests` fails when an agent's overridden requirement is never reached by the corpus, so a silent
  fallback to the default cannot hide in an untested corner.
- **Phase 1 is the one phase the corpus cannot prove,** because it builds the harness. Its production change is the
  seam alone: `AgentDetectionEnvironment.live` is today's expression, verbatim, at each site (`FileManager`'s home,
  `Date()`, `NSWorkspace.runningApplications`, the pid checks, the `Defaults` reads). The PR lists every site.
  `AgentDetectionEnvironmentTests` pins `.live` where a test can (home path, clock), and the full KannuTests run. The
  expected files are recorded at the end of phase 1 and gate every later phase.

### Decision 8: the rules test for provider branching

`AgentProviderBranchingRulesTests` scans every `.swift` file under `Kannu/managers/AgentStatus/` and
`Kannu/components/AgentStatus/`, except `Integrations/**`, with comments stripped first. Offenders:

- a provider literal (every registry id and alias, plus a fixed list of past ids) in `==`, `!=`, `~=`, a `case` label,
  a `Set` or array literal, `.contains("…")` or `hasPrefix("…")`;
- a `switch` whose subject is a provider expression, or whose cases name `AgentHookProvider` cases;
- a `case` named after an agent in any other enum (the parser's `.claude` and `.codex` arms).

Until the last phase, a ledger in the test file lists each file's count. It may only shrink: the test fails when a count
rises, when a file outside the ledger has an offender, and when a count falls without its row being lowered. Phase 2
writes it from the measured counts, each phase lowers its rows, and phase 10 deletes it, leaving the absolute rule.
Meta-tests plant each offender shape and expect a finding, and plant the same text in a comment and under
`Integrations/` and expect none. Each phase's PR also records one manual run with a real offender planted in a scanned
file, failing, then removed.

### Decision 9: the hook script (open question 1, for David)

Entry 1's rules hold whatever David picks: `KANNU_HOOK_SCRIPT_VERSION` goes to 52, the mirror is regenerated from the
embedded literal, the Python has no backslash, the heredoc line stays exactly `python3 <<'PY'`, `import sys` and the
`sys.path` guard stay the first two statements, the payload stays on fd 3, and `HookScriptTests` runs under both
Pythons. A version bump reinstalls every user's hooks through the migration, so even a neutral script change reaches
every Mac. The proof is the corpus replay: every payload sequence gives byte-identical status files and stdout under
v51 and v52.

- **A. One script, table-driven (recommended).** A `PROVIDERS` table at the top holds each agent's event names, the
  state each event writes, its answer shapes (allow, deny, empty object), its id, subagent and title keys, and its
  payload field paths (`toolCall.name` or `tool_name`). Real quirks are small named functions in the agent's row
  (Claude's `<task-notification>` resume, Antigravity's `fullyIdle`, Cursor's subagent files). The body reads the table
  and has no `if provider ==`. One installed file, one version, one mirror and one pre-commit comparison: entry 1 is
  unchanged, and adding an agent is one row.

  The table repeats facts the Swift integrations also hold: event names, which groups block, answer shapes. Two copies
  of one fact are entry 16's hazard, so A comes with a test that pins them. `AgentHookLayoutTests` already pins the
  blocking sets to the script's `HT_NOTE_EVENTS` and `POLICY_DENY_EVENTS`. `HookProviderTableTests` widens that to the
  whole table: it reads `PROVIDERS` from the mirror and fails when a row has no integration, when an integration with a
  hook layout has no row, or when a row's installed events, blocking events or answer shapes differ from what that
  agent's integration declares. A meta-test plants a row with an extra event and expects the test to flag it.
- **B. Split per agent.** A shared core plus a file per agent. Each file needs its own install, mirror, version marker,
  pre-commit comparison and migration coverage (entry 6). The pre-commit hook's single-heredoc body check and the tests'
  body extraction stop working, and importing sibling modules needs an absolute `sys.path` entry, the surface v51 just
  closed.
- **C. One script generated from per-agent fragments.** `Integrations/<Agent>/hook.py` fragments concatenated into the
  embedded literal and the mirror. The source matches the Swift layout, but the generator's output is a third copy, and
  entry 1 is the story of two copies drifting.

## Risks / Trade-offs

- **The corpus has blind spots** → the coverage wrapper, the existing suites (`ClaudeReconcilerTests`,
  `RegressionGuardTests`, `HookScriptTests` …) unchanged and green, and the live `AgentState` colour log compared
  before and after on David's Mac for phases 3, 7 and 10.
- **Phase 1's seam is not corpus-proven** → it is mechanical, listed site by site, with nothing else in that PR.
- **Merge conflicts in danger-zone files** (Merge hygiene) → no code phase before `rescan-off-main` merges, one phase in
  flight at a time, each rebased on `development`, and an independent reviewer for each (the lean rules: danger-zone
  files).
- **Phase 3 is large** → it may ship as a super with two children (hook side, then passive side and naming), each
  corpus-identical.
- **Existential dispatch cost** → one `any AgentIntegration` call per session per stage, against file I/O; the registry
  is a static array with no allocation per rescan. Phase 3 measures a rescan's time before and after on the corpus.
- **`project.pbxproj` churn** for the test target → one membership rule test; the app side needs no edit.
- **The script lookup** → the pre-commit hook and `HookScriptTests` take the first `let script = """` in
  `AgentHookInstaller.swift`. The embedded script stays there, first, in every phase.
- **Review limits** → the corpus is a manifest per agent, not hundreds of files, so a phase stays under CodeRabbit's
  ~150-file limit.

## Migration Plan

Every phase is one PR into `development` (or a super with children), with no behaviour change, the full KannuTests, the
Debug build, the corpus identical, and an independent reviewer. Nothing is committed, pushed or opened without David's
yes in the turn. Code starts only after David approves this design and `rescan-off-main` has merged.

| # | Phase | Main files | Size (rough) | REGRESSIONS entries read and kept |
|---|---|---|---|---|
| 0 | This design | `openspec/changes/refactor-agent-integrations/` | docs | all of the below |
| 1 | Seams, corpus and the DEBUG runner | monitor (seam only), `AgentDetectionEnvironment`, the harness, `KannuTests/AgentCorpus/` | +1,200 / −60, mostly fixtures | 3, 7, 11, 12, 15 |
| 2 | Protocol, registry, `AgentProviderID`, dispatch and branching rules tests with the ledger; integrations carry only `id` and `aliases`; nothing in production calls them | `Integrations/` (new) | +700 | 16 |
| 3 | The pipeline: the rescan glue lifted verbatim into `AgentRescanPipeline` in the logic target; the monitor becomes the shell; `AgentCorpusTests` joins CI | monitor, pipeline | moves ~1,500, +300 net | 5, 7, 10, 11, 12, 15 |
| 4 | Identity: display names, icons, host and engine roles, aliases | `AgentTrafficLightState`, `AgentProviderIconView`, `AgentHookLayout` | −150 net | 7 (`hostIdentitySession` on the merge seam) |
| 5 | Timing and yellow holds, with the timing floor tests | `AgentTrafficLightState`, integrations | ±300 | 2, 12, 15 |
| 6 | Hook layout and install, plugin files, MCP config locations; the installer stays one engine; install corpus identical | `AgentHookLayout`, `AgentHookInstaller`, `OpencodePluginSource`, `MCPServerWatch` | moves ~900 | 1, 6, 25 (the hook's script lookup is not touched) |
| 7 | Passive sources per agent on the worker: Claude transcripts and records, Claude Desktop store and index, Cursor transcripts, composer and Glass titles, Codex, Warp | monitor, parser, stores, integrations | moves ~1,200 | 3, 4, 11 (every addendum), 12, 13 |
| 8 | Naming: the resolvers become pure and tested in the logic target, closing entry 5's gap | monitor, `ProjectNameRules`, integrations | moves ~600, + tests | 5, 7 |
| 9 | Click-through route data per agent | `AgentSessionOpener`, `AgentClickThroughPolicy` | ±200 | 7 (2026-11-19), 13 |
| 10 | Hook-state evidence, subagent folding, the reconciler's evidence; the last branches leave the shared files; the ledger empties and the rule becomes absolute; the Danger zones table and `AGENTS.md` updated | `AgentTrafficLightState`, `AgentSubagentFold`, monitor | ±500 | 5, 7, 10, 12, 15, 16 |
| 11 | The hook script, as David decides; v52 | `AgentHookInstaller`, `scripts/kannu-agent-status.sh` | depends on the choice | 1, 6, 12, 25 |

Order: phases 1–3 make the proof possible before any behaviour moves. Phases 4–6 are leaves with little coupling and
show the pattern on low-risk code. Phase 7 needs `rescan-off-main`'s worker; phase 8 needs phase 7's title snapshots;
phase 9 is independent and could follow phase 4. Phase 10 removes what is left and turns the rule absolute. Phase 11 is
last and separate, because a script version reinstalls every user's hooks.

Rollback: each phase is one merge commit on `development`, and reverting it restores the previous phase, whose corpus
output is identical by construction.

## Open Questions

1. **The hook script:** A (one script, table-driven; recommended), B (split per agent) or C (generated from per-agent
   fragments)? Or leave the script alone and stop after phase 10?
2. **The monitor's name:** rename `CursorAgentStatusMonitor` to `AgentStatusMonitor` in phase 10, with the Danger zones
   table and every pinned path in the same PR? Recommended, because the class watches every agent, not Cursor.
3. **Phase 3's size:** one PR, or a super with two children (hook side, then passive side and naming)? Recommended: the
   super, given the lean rules' review limits.
