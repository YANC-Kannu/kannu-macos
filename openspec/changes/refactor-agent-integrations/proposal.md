# Change: Give every AI agent its own integration over a shared base

## Why
Agent detection is the most fragile part of Kannu, and most of `docs/REGRESSIONS.md` is about it. Today what each agent
does differently is decided by string checks and `switch` statements spread across shared files, plus one `@MainActor`
class of 2,543 lines (`CursorAgentStatusMonitor`) that runs every agent's passive detection, chat and project naming and
the Claude Desktop index. Measured on `origin/development` (64da0f83) on 2026-12-18:

| File | Lines | `provider == "…"` | `case "…"` | `case .agent` | Functions named after one agent |
|---|---:|---:|---:|---:|---:|
| `AgentHookInstaller.swift` | 3,168 | 26 | | 18 | 20 |
| `CursorAgentStatusMonitor.swift` | 2,543 | 10 | 4 | | 20 (11 of them Claude usage) |
| `AgentTrafficLightState.swift` | 1,174 | 4 | 13 | | 3, plus two provider sets |
| `AgentSessionLogParser.swift` | 861 | | 2 | 12 | 3 |
| `AgentHookLayout.swift` | 611 | | | 20 | 4 |
| `AgentSessionOpener.swift` | 401 | | | 3 | |
| `Kannu/components/AgentStatus/AgentProviderIconView.swift` | | | 10 | 47 | |

Six more files carry one check each. The hook script (v51, 2,152 lines) branches per agent too: 27 provider
comparisons and 26 `if`/`elif` on the provider.

So adding or changing one agent means editing many shared files, and every edit to them can move another agent's light.
The ledger records the cost: chat names and locators lost across the hook/passive seam (entries 5 and 7), install,
migration and uninstall path sets that drifted apart (entry 6), and a list every new hook-only provider has to join or
its yellow dies at five minutes (entry 12). David asked for the shape directly: a base with shared behaviour, and each agent
configurable on its own, overriding or extending only what differs. `AGENTS.md` principle 3 already asks for a
protocol-based integration model.

## What Changes
- **A base.** An `AgentIntegration` protocol whose extension holds the shared default for every requirement, and one
  type per agent that overrides only what differs. Each agent owns its hook layout and install, its passive sources
  (read off the main actor), its hook state → traffic-light holds, its chat and project naming, its click-through, its
  icon and name, and its timing. Every overridable behaviour is a protocol requirement, because a function defined only
  in a protocol extension is statically dispatched and an agent's own version would be silently ignored; a test pins it.
- **A registry and a coordinator.** A compiled-in registry lists the integrations. The monitor becomes a coordinator:
  watchers, pacing, the worker hop and publishing stay there; one pure pipeline merges the integrations' results and
  runs the shared ladder, reconciler, clock and retention.
- **What stays shared and is never per agent:** carrying fields across the hook/passive seam, the execution clock,
  retention, the activity-pulse latch, the persistence gate and the status-file format. These are the rules the ledger
  shows breaking whenever they were written more than once.
- **A per-agent layout:** `Kannu/managers/AgentStatus/Integrations/<Agent>/`. Passive-only sources fold into their
  agent: Claude Desktop under Claude, Cursor Glass under Cursor. Warp has a folder of its own: it is an agent with no hook.
- **Proof that nothing changes.** A golden corpus of made-up hook payloads, status files, transcripts and session
  records for every agent, run through the full mapping, must give byte-identical output before and after every phase.
  A rules test, with a ledger that only shrinks, then holds `AgentStatus` to no provider string check or provider
  `switch` outside the integration folders.
- **Delivery:** ten code phases after this design, each one PR into `development` that changes no behaviour, plus the
  hook script as a separate last phase, one table-driven script (David, 2026-12-23; `design.md`, Decisions).
- No user-facing change: no new setting, no new permission, no new string, no new agent.

## Impact
- Affected specs: `agent-status` (ADDED requirements on how detection is structured and proven).
- Affected code, across the phases: everything under `Kannu/managers/AgentStatus/` that branches per agent,
  `Kannu/components/AgentStatus/AgentProviderIconView.swift`, `MCPServerWatch.swift`, and the hook script with its
  mirror only if David picks a script change. New: `Integrations/`, `AgentRescanPipeline.swift`,
  `AgentDetectionEnvironment.swift`, the corpus and its tests.
- Not affected: Claude usage (`ClaudeUsage*`, `ClaudeCachedUsage`, `ClaudeDesktopUsageHistory`, the usage status line;
  entries 8 and 24), `Kannu/managers/LLMUsage/`, the hook script's security checks.
- Coordination: session `rescan-off-main` is moving the rescan's folder listing off the main thread in
  `CursorAgentStatusMonitor.swift` and `AgentSessionLogParser.swift`. No code phase starts before David approves this
  design and that PR has merged; the per-agent passive sources take its worker-and-snapshot shape.
- Docs: REGRESSIONS file paths and the Danger zones table follow each move, in the same PR; `AGENTS.md`'s repository
  map gains `Integrations/` in the phase that creates it.
