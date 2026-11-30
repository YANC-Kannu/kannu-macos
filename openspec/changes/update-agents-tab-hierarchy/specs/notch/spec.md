## ADDED Requirements

### Requirement: The Agents tab's rows and controls
The notch's Agents tab SHALL follow the notch's rules (`Kannu/components/AgentStatus/NotchAgentStatusView.swift`).

**State colour once.** A chat's state word SHALL be drawn in plain ink, secondary for an inactive chat. The three-dot
light beside it SHALL be the only place the row shows the state's colour.

**Caffeinate.** While smart caffeinate is off, the tab SHALL show a switch in plain ink, read by VoiceOver as a toggle
with an On or Off value, and a cup beside it that fills only while the Mac is kept awake. While smart caffeinate is
on, it SHALL show no switch: the cup, a sparkle and the word "Auto". The row's tooltips SHALL draw over the cards
below it.

**Sizes.** The tab SHALL draw its text only at the notch's token sizes (`Kannu/sizing/NotchMetrics.swift`). A chat's
lines SHALL truncate at the width their card gives them, never at a number of characters, and a line that does not
fit SHALL scroll while hovered.

**The pinned security card.** Details SHALL be its one filled button; Acknowledge and Copy for agent SHALL be plain
text.

**The empty state.** A detected tool SHALL be drawn at full strength and an undetected one dimmed, with no coloured
dot.

#### Scenario: A chat that needs an answer
- **WHEN** a chat is waiting for input
- **THEN** its row reads "Needs input" in plain ink, and only the yellow dot of its light is lit

#### Scenario: Keeping the Mac awake by hand
- **WHEN** smart caffeinate is off and the user turns the switch on
- **THEN** the switch's track brightens, Kannu keeps the Mac awake and the cup fills

#### Scenario: Smart caffeinate
- **WHEN** smart caffeinate is on
- **THEN** the row shows the cup, a sparkle and "Auto", and no switch

#### Scenario: A long chat name
- **WHEN** a chat's name is longer than its card has room for
- **THEN** it fills the card's width and ends in an ellipsis there
