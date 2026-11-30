# Change: The Agents tab shows a chat's state colour once

## Why
David, 2026-11-29: "can we apply the same principles in the chats as well as the notes tab". Against the notch's rules
(`docs/NOTCH-DESIGN.md`) the Agents tab drew each chat's state colour twice, in the state word and in the light beside
it; its brightest control was an orange switch that has nothing to do with the lights; the pinned security card had
three equal filled buttons; and the empty state used green for "this tool is installed".

## What Changes
- **The state word in plain ink.** "Working", "Needs input" and "Stopped" are drawn in the primary ink, and an inactive
  chat's in secondary. The light beside the word carries the colour, once per row.
- **A quiet caffeinate switch.** In manual mode the switch is drawn in plain ink instead of orange, with the cup
  beside it filling only while the Mac is really kept awake. Smart mode has no switch: the cup, a sparkle and the
  word "Auto". A cup-only version was tried first and hid both the state and the mode (David, 2026-11-29).
- **The row's tooltips draw over the cards.** The caffeinate row sits above the cards that follow, which used to
  paint over its bubbles.
- **The tab on the notch's tokens** (`NotchMetrics`): a 16 pt inset, 10 pt cards 8 pt apart, text at 13, 12, 11 and
  10 pt. A row's title goes from 10 to 12 pt.
- **Names take the card's width.** A chat's lines truncate where the card ends, never at a number of characters, and
  scroll on hover in the width they were given.
- **One filled button on the pinned security card.** Details keeps the bordered style; Acknowledge and Copy for agent
  are plain text.
- **No green "detected" dot** in the empty state: a detected tool is drawn at full strength and the others dimmed.
- One string is added, "Auto", in all 17 languages.

## Impact
- Affected specs: `notch` (ADDED).
- Affected code: `Kannu/components/AgentStatus/NotchAgentStatusView.swift`, `AgentChatNameLabel.swift`;
  `Kannu/sizing/NotchMetrics.swift` (new); `Kannu/Localizable.xcstrings`; `docs/NOTCH-DESIGN.md` (the tab recorded
  as reviewed, and a Tokens section); `KannuTests/NotchMetricsRulesTests.swift` (new).
