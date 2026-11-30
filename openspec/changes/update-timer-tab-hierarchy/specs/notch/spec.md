## ADDED Requirements

### Requirement: The Timer tab's rows and controls
**Time captions.** A task's time in a list caption SHALL come from `TaskTimeMath.caption(tracked:estimate:)`, which is
nil when the task has no estimate and under a minute tracked. The Timer tab's rows, the Tasks popover's rows and its
Now card, the typed search's rows and Brain's task summary SHALL all use it, so none of them draws "No estimate" or
"0m tracked".

**Scrim.** The Timer tab's task rows and its task card SHALL draw a scrim behind their glass: the notch's fill over a
plain fill, and over a skin a dark scrim under light text or a light one under dark text.


**One filled control.** While no timer runs, Start SHALL be the Timer tab's one filled control. Reset SHALL be a plain
icon-only button whose tooltip and accessibility label are its name. The rail's icons and the New Task button SHALL
have no fill at rest; a rail icon SHALL fill while what it opens is open.

#### Scenario: A task nobody has timed
- **WHEN** a task has no estimate and no tracked time
- **THEN** its row shows its key and its tags, and no time

#### Scenario: A task timed for a few seconds
- **WHEN** a task with no estimate has 30 seconds tracked
- **THEN** no list shows "0m tracked" for it

#### Scenario: The idle tab over a skin
- **WHEN** the Timer tab is idle and a skin is on
- **THEN** Start is the only filled control, and each task row's text sits on a scrim
