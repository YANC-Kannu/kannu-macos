# Tasks: refactor-agent-integrations

Every phase is one PR into `development` that changes no behaviour. Each runs the full KannuTests and the Debug build,
confirms its changed files compiled, leaves every file under `KannuTests/AgentCorpus/expected/` unchanged (from phase 2
on), lowers its rows in the branching ledger, updates REGRESSIONS paths in the same PR, and gets one independent
reviewer. Nothing is committed, pushed or opened without David's yes in the turn. No code phase starts before David
approves this design and `rescan-off-main` has merged.

## 0. Design
- [x] 0.1 Re-measure per-agent branching on `origin/development` (64da0f83).
- [x] 0.2 Read the REGRESSIONS entries for files under `Kannu/managers/AgentStatus/` and the Danger zones table.
- [x] 0.3 Write the proposal, `design.md`, these tasks and the `agent-status` delta; validate strictly.
- [ ] 0.4 David's review: approve or change the design; answer open questions 1–3. [Maintainer]
  - 2026-12-23: questions 1–3 answered (design.md, Decisions): table-driven script, the rename, phase 3 as a
    super with two children. The approval and the merge wait on his word.

## 1. Seams, corpus and the DEBUG runner
- [ ] 1.1 `AgentDetectionEnvironment` (home, clock, process probe, running apps, settings values) with `.live` equal to
  today's expression at every site; the PR lists every site.
- [ ] 1.2 Corpus manifests per agent under `KannuTests/AgentCorpus/`, made-up data only, and the builder that expands them
  into a temporary home (payloads replayed through the mirror script; the composer database built from SQL text).
- [ ] 1.3 The DEBUG-only `--kannu-agent-corpus <dir>` runner: six ticks, canonical JSON per tick; the install corpus.
- [ ] 1.4 Record `expected/`; `AgentDetectionEnvironmentTests`.
- [ ] 1.5 Gates: KannuTests, the Debug build, the runner twice with identical output. [Mac]

## 2. Protocol, registry and rules
- [ ] 2.1 `AgentIntegration` with defaults, `AgentIntegrationDefaults`, `AgentProviderID`, `AgentTiming`,
  `AgentPassiveSource`, the registry and `UnknownIntegration`; one integration per agent carrying `id` and `aliases` only.
- [ ] 2.2 `AgentIntegrationDispatchTests` (the probe through `any` and through a generic; one probe check per requirement).
- [ ] 2.3 `AgentIntegrationRulesTests`: the extension declares only requirements (with a planted meta-test), every
  integration file in the logic target, Foundation-only imports.
- [ ] 2.4 `AgentProviderBranchingRulesTests` with the ledger at the measured counts, its meta-tests, and one recorded
  manual run with a real offender planted and removed.
- [ ] 2.5 `AGENTS.md` repository map gains `Integrations/`.

## 3. The pipeline
- [ ] 3.1 Lift the rescan glue verbatim into `AgentRescanPipeline` (logic target), stage order unchanged; the monitor keeps
  watchers, pacing, the worker hop, applying snapshots and publishing.
- [ ] 3.2 `AgentCorpusTests` runs the corpus through the pipeline in CI; both runners agree with `expected/`.
- [ ] 3.3 Point the monitor-ordering rules tests (`…testTheMonitorAttachesAfterTheReconcileAndBeforeTheMerge` and its
  kind) at the pipeline; measure a corpus rescan's time before and after.
- [ ] 3.4 David's live check: the `AgentState` colour log on his Mac matches before and after. [Mac] [Maintainer]

## 4. Identity
- [ ] 4.1 Display names, icons (`AgentIconSpec`), roles and aliases move to the integrations; `AgentHookProvider`
  forwards; `AgentProviderIconView`, `providerLabel(for:)`, `hostProviders` and `embeddedEngineProviders` branch no more.

## 5. Timing and yellow holds
- [ ] 5.1 `AgentTiming` values and the per-agent holds (`holdsAwaitingInput`, `awaitingInputOutlivesStaleCap`,
  `hookFileOutlivesStaleCap`, `holdsActiveRun`) move to the integrations; no value changes.
- [ ] 5.2 `AgentTimingTests`: no integration below 360 s active or 300 s awaiting input.

## 6. Hook layout and install
- [ ] 6.1 Each agent's layout, core events, blocking groups, shape migrations, plugin file and MCP config locations move
  to its integration; `AgentHookInstaller` stays one engine with the embedded script as its first literal.
- [ ] 6.2 The install corpus is identical; `AgentHookLayoutTests` and `HookScriptTests` unchanged and green.

## 7. Passive sources
- [ ] 7.1 Re-read `rescan-off-main`'s merged worker; each agent's sources read on it, one at a time, with per-source caches
  kept by the reader and snapshots compared before a rescan is scheduled.
- [ ] 7.2 Claude (transcripts, records, Desktop store and index), Cursor (transcripts, composer, Glass titles), Codex and
  Warp move to their folders; Claude's snapshot stays first in the pipeline.
- [ ] 7.3 David's live check, as 3.4. [Mac] [Maintainer]

## 8. Naming
- [ ] 8.1 The chat and project resolvers become pure and move to the integrations; tests for entry 5's self-comparison
  and the seam carry.

## 9. Click-through
- [ ] 9.1 Route data per agent; `AgentSessionOpener` performs routes and branches on no agent.

## 10. Folding, evidence and the absolute rule
- [ ] 10.1 Subagent folding and the reconciler's evidence move to the integrations; the reconciler stays one function.
- [ ] 10.2 The branching ledger reaches zero and is deleted; the rule is absolute.
- [ ] 10.3 If David agrees, rename the monitor; update the Danger zones table, `AGENTS.md` and every pinned path.
- [ ] 10.4 David's live check, as 3.4. [Mac] [Maintainer]

## 11. The hook script (one table-driven script, David 2026-12-23)
- [ ] 11.1 The chosen shape, v52, the mirror regenerated from the embedded literal; entry 1's rules kept.
- [ ] 11.2 Every corpus payload sequence gives identical status files and stdout under v51 and v52; `HookScriptTests`
  under both Pythons.
- [ ] 11.3 With option A: `HookProviderTableTests` pins every row of the script's `PROVIDERS` table to its agent's
  integration (installed events, blocking events, answer shapes; no row without an integration, no hooked integration
  without a row), with a planted-row meta-test.
