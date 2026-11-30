## ADDED Requirements

### Requirement: The notch's design rules
The notch's design rules SHALL be the seven in `docs/NOTCH-DESIGN.md`, "The rules":
1. A tab SHALL have one filled control at rest. Its other controls SHALL be plain glyphs or plain text.
2. Kannu's own notch controls SHALL NOT be red, yellow or green, which in the notch mean an agent's state. Data MAY
   carry its own colour: a tag, a note or a preset the user coloured.
3. A card or a row SHALL carry one identity colour.
4. Over a skin, a scrim SHALL sit under a card's or a row's text.
5. Text that says nothing SHALL NOT be drawn.
6. A new notch control SHALL pass that doc's admission test before it takes a resting slot.
7. A list SHALL be rows on one smooth surface: no stroke around a row, no drop shadow and no gradient at rest, and a
   top fade only once rows have scrolled under it.

The doc SHALL name the surfaces reviewed against rules 1 to 5. A reviewed surface SHALL follow them, except where the
doc's "Standing exceptions" table lists the case with its rule, where it is, and whether it is open or standing.

#### Scenario: A surface that follows the rules
- **WHEN** the notch's Notes list is open
- **THEN** "+" is its one filled control, its other header controls are plain glyphs, and none of them is red or yellow

#### Scenario: A known debt
- **WHEN** a reviewed surface breaks a rule as built, as the Timer tab's task form does with its two filled buttons
- **THEN** the doc's "Standing exceptions" table lists it as open or standing

#### Scenario: A new control
- **WHEN** a change adds a control to a notch view
- **THEN** it rests in the notch only if the system cannot do its job, it is not for managing, it does not belong to one
  state only, and it is not a secondary action on an object

### Requirement: The control ledger and its guard
`docs/NOTCH-DESIGN.md` SHALL hold a ledger with one row per notch view file that builds a control, giving the number of
control sites in that file. `KannuTests/NotchControlBudgetRulesTests.swift` SHALL count the control sites in the
notch's view folders and SHALL fail when:
- a file's count differs from its row;
- a file with a control site has neither a row nor a line under "Not counted" with a reason;
- a row or a "Not counted" line names a file that holds no control site.

What sits inside a menu, a context menu, an alert, a confirmation dialog, an accessibility representation or a preview
SHALL NOT be counted. AGENTS.md SHALL name the doc and the test.

#### Scenario: A control is added
- **WHEN** a commit adds a `Button` to a notch view and leaves the ledger as it was
- **THEN** the test fails and names the file, the count it found and the count its row gives

#### Scenario: A control moves into a menu
- **WHEN** a button is moved from a tab's resting state into a `Menu` in the same file
- **THEN** that file's count falls by one, and the test fails until its row is lowered

#### Scenario: A new view file
- **WHEN** a new Swift file with a control is added under a notch view folder
- **THEN** the test fails until the file has a ledger row, or a line under "Not counted" with a reason
