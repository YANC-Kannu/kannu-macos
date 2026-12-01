# Change: Design rules for the whole notch, and a count that notices a new control

## Why
David, 2026-11-29, on a screenshot of the notch's idle Timer tab over a red skin: "how do we manage clutter, what could
we bring in to tackle that".

The review found the tab well built and over-full. Idle, it rested 28 interactive targets, and its source held 59
control sites against 28 for Notes and 10 for the Agents tab. The same clean-up had been needed three times before,
each time for one surface: Brain's task rows, the closed notch's usage gauge and the notch's Notes. Each fix became a
rule for that surface only, so nothing stopped the next one filling up.

## What Changes
- **`docs/NOTCH-DESIGN.md`** (new) states the rules once for the whole notch:
  - three rungs: glance (the closed notch), act (the open notch and its popovers) and manage (Brain);
  - seven rules: one filled control per tab; red, yellow and green for an agent's state; one identity colour per
    card; a scrim under text over a skin; no text that says nothing; a control earns its resting slot; surfaces
    are flat;
  - the admission test a new notch control has to pass;
  - the standing exceptions as built, each open or standing, and the surfaces reviewed so far.
- **A count that notices.** The doc holds a ledger with one row per notch view file that builds a control.
  `NotchControlBudgetRulesTests` counts the control sites in each file and compares them with that table, which is the
  only copy of the numbers. A commit that adds a control fails until it changes the file's row.
- **AGENTS.md**, "UI": one paragraph that points at the doc and names the test.
- No app behaviour changes. The rules' known debts stay listed as open in the doc.
- `update-notch-notes-hierarchy` is the first surface that conforms. This change leaves it alone.

## Impact
- Affected specs: `notch` (new capability).
- Affected code: `docs/NOTCH-DESIGN.md` (new), `KannuTests/NotchControlBudgetRulesTests.swift` (new), `AGENTS.md`.
- Once this merges, an open branch that adds a control to a notch view fails the new test until it edits its file's
  ledger row.
