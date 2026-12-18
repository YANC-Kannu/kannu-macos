## ADDED Requirements

### Requirement: Each agent is one integration over a shared base
Everything that differs for one AI agent SHALL be provided by that agent's integration type under
`Kannu/managers/AgentStatus/Integrations/<Agent>/`: its identity and icon, its hook layout and install, its passive
sources, its hook-state holds and evidence, its chat and project naming, its click-through route, its subagent folding
and its timing. Shared behaviour SHALL be the protocol's default, written once. A passive-only source SHALL belong to the
agent it reports: Claude Desktop to Claude, Cursor Glass to Cursor. No file in `Kannu/managers/AgentStatus/` or
`Kannu/components/AgentStatus/` outside `Integrations/` SHALL compare a provider string or `switch` on a provider.

#### Scenario: A new hook-only agent
- **WHEN** a contributor adds a hook-only agent
- **THEN** the change is one integration type, its folder and one registry entry, and the agent's yellow is held like
  every other hook-only agent's without joining any list

#### Scenario: A provider check in a shared file
- **WHEN** a shared file under `AgentStatus` gains `provider == "cursor"`, a `case "claude":` label or a `switch` over
  `AgentHookProvider`
- **THEN** `AgentProviderBranchingRulesTests` fails and names the file

### Requirement: Every overridable behaviour is a protocol requirement
Every behaviour an integration can override SHALL be declared in the `AgentIntegration` protocol, so it is dispatched
dynamically. The protocol extension SHALL hold only defaults of requirements, and a shared helper that is not
overridable SHALL be a static function outside the protocol extension.

#### Scenario: An agent's override is used through the registry
- **WHEN** an integration overrides a requirement and the pipeline calls it through `any AgentIntegration`
- **THEN** the integration's own version runs, not the default

#### Scenario: A member defined only in the extension
- **WHEN** `extension AgentIntegration` declares a member the protocol does not
- **THEN** `AgentIntegrationRulesTests` fails

### Requirement: Integrations read their passive sources off the main actor
An integration's passive sources SHALL do their file, database and process reads on one serial worker, one source at a
time, and hand the main actor an equatable snapshot. A source SHALL keep no mutable state of its own. A snapshot equal to
the last one SHALL schedule no rescan.

#### Scenario: A source that reads a protected path
- **WHEN** an integration's source reads a database in another app's group container
- **THEN** the read runs on the worker, gated by its launch permission, and the main actor never blocks on it

#### Scenario: A timestamp-only change
- **WHEN** a source's new snapshot equals the previous one
- **THEN** no rescan is scheduled

### Requirement: The seam, the clock and the publish stay shared
Each of these SHALL be implemented once, for every agent: carrying fields from a passive session to a hook session, the
reconciler, the execution clock, retention of ended chats, the activity-pulse latch, the persistence gate, the
status-file format and the pipeline's stage order. An integration SHALL supply evidence and values to them and SHALL NOT
replace them.

#### Scenario: A field added to the session
- **WHEN** a field that a passive session can populate is added to `AgentSessionStatus`
- **THEN** it is carried across the hook/passive seam for every agent by the one shared helper

### Requirement: No integration shortens the shared clocks
No registered integration SHALL set its active-state window below 360 seconds or its awaiting-input clock below 300
seconds.

#### Scenario: A shorter window
- **WHEN** an integration's timing sets the active window to 15 seconds
- **THEN** `AgentTimingTests` fails

### Requirement: The restructure is proven to change no behaviour
A golden corpus of made-up hook payloads, status files, transcripts and session records for every agent SHALL run
through the full detection mapping, and its output SHALL be byte-identical before and after every refactor phase. The
corpus SHALL reach every requirement each integration overrides.

#### Scenario: A phase that changes output
- **WHEN** a refactor phase changes any expected corpus output
- **THEN** the phase is not merged as a refactor and goes back to the maintainer

#### Scenario: An override the corpus never reaches
- **WHEN** an integration overrides a requirement that no corpus fixture exercises
- **THEN** `AgentCorpusCoverageTests` fails and names the integration and the requirement
