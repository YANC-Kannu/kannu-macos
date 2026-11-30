## ADDED Requirements

### Requirement: The Timer tab's rows and controls
**Time captions.** A task's time in a list caption SHALL come from `TaskTimeMath.caption(tracked:estimate:)`, which is
nil when the task has no estimate and under a minute tracked. The Timer tab's rows, the Tasks popover's rows and its
Now card, the typed search's rows and Brain's task summary SHALL all use it, so none of them draws "No estimate" or
"0m tracked".

**Scrim.** The Timer tab's task rows and its task card SHALL draw a scrim behind their own fill: the notch's fill over
a plain fill, and over a skin a dark scrim under light text or a light one under dark text.

**Task cards.** A task's row on the Timer tab's Tasks page SHALL be a card drawn as a preset's card is: a disc in the
task's colour, the title in that colour over the caption and tags, and Start timing on a small neutral circle. The
card's own fill SHALL be neutral, with no outline, so the colour shows on the disc and the title only. A task with no
colour SHALL get a neutral disc and a title in the text's own colour. On a task that can be marked done, the disc
SHALL be the done tick: a check shows on it under the pointer, a click ticks it, and a click within the undo time
takes the tick back. Its tooltip and accessibility label SHALL be the done tick's own. A card SHALL be 42 pt tall, so
two whole cards fit under the search field.

**One filled control.** While no timer runs, Start SHALL be the Timer tab's one filled control. Reset SHALL be a plain
icon-only button whose tooltip and accessibility label are its name. The rail's icons and the New Task button SHALL
have no fill at rest; a rail icon SHALL fill while what it opens is open.

#### Scenario: A task nobody has timed
- **WHEN** a task has no estimate and no tracked time
- **THEN** its row shows its key and its tags, and no time

#### Scenario: A task timed for a few seconds
- **WHEN** a task with no estimate has 30 seconds tracked
- **THEN** no list shows "0m tracked" for it

#### Scenario: A coloured task from another system
- **WHEN** a task synced from an issue tracker has a colour
- **THEN** its card leads with a disc in that colour, its title is in that colour, the card's fill is neutral, and
  the disc does nothing when clicked

#### Scenario: A local task is marked done from its disc
- **WHEN** the pointer is over a local task's disc
- **THEN** a check shows on the disc, and a click ticks the task done as the done tick does elsewhere

#### Scenario: Searching
- **WHEN** the search field is open at the smallest notch height
- **THEN** two whole task cards show under it

#### Scenario: The idle tab over a skin
- **WHEN** the Timer tab is idle and a skin is on
- **THEN** Start is the only filled control, and each task row's text sits on a scrim
