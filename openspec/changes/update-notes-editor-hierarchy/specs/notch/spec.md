## ADDED Requirements

### Requirement: The Notes editor and the Clipboard list
The notch's Notes editor and Clipboard list SHALL follow the notch's rules (`Kannu/components/Notch/NotchNotesView.swift`).

**Destructive controls at rest.** Delete Note and Clear History SHALL be plain neutral glyphs with no filled shape. The
alert each opens SHALL keep its destructive button.

**The character count.** The editor SHALL show the count only while the note has text.

**The note's colour.** The editor SHALL show one dot in the note's colour. Its menu SHALL list the six colours by name
and tick the note's own. A Wispr Flow meeting SHALL have no dot.

**Sizes.** The Notes list and the Clipboard list SHALL draw their text only at the notch's token sizes
(`Kannu/sizing/NotchMetrics.swift`). The editor MAY keep its own.

**The list.** The Notes list SHALL draw each note as one flat row: its colour as a dot, its title, its preview, its
first tag and its time, with no box, stroke or shadow. While the pointer is on a row, pin, copy and delete SHALL show
as plain glyphs in place of the time. The header SHALL hold the filter menu, search and "+"; Create from Clipboard and
Clear Notes SHALL be items in the filter menu. Search SHALL be one control: a glyph that becomes the field in the
header's own line, never a glyph and a bar at once.

**The preview.** A click on a row SHALL open that note beside the list and SHALL narrow the list to dots and titles.
The preview SHALL keep its title, date, first tag and controls on one line, with pin, copy and delete in a menu, and
SHALL give the rest of its height to the note's text. Close or a click on the open row SHALL return to the full list.
A double click on a row SHALL open the editor. A note that leaves the list SHALL close its preview.

**Into Brain.** Open in Brain, on the preview and in a row's context menu, SHALL open Brain › Notes on that note's own
page and close the notch. Any other visit to Brain › Notes SHALL still open on the list. A Wispr Flow summary, which
is never saved and has no page in Brain, SHALL NOT offer it. With no notes, the header SHALL show no magnifier.

**The surface.** The Notes and Clipboard lists SHALL each sit on one surface in the notch's fill, and SHALL show their
top fade only once rows have scrolled under it.

#### Scenario: Opening and closing a note
- **WHEN** the user clicks a note's row, then clicks Close
- **THEN** the note shows beside a narrowed list, and then the full list returns

#### Scenario: Reading a note in Brain
- **WHEN** the user presses Open in Brain on a note's preview
- **THEN** Brain opens on Notes with that note's page showing, and the notch closes

#### Scenario: Searching
- **WHEN** the user clicks the magnifier
- **THEN** it becomes the search field in the header line, and no second search control shows

#### Scenario: The open note is deleted
- **WHEN** the note shown in the preview is deleted
- **THEN** the preview closes and the full list shows

#### Scenario: An empty new note
- **WHEN** a new note is open with no text
- **THEN** the editor shows no "0 chars"

#### Scenario: Changing a note's colour
- **WHEN** the user opens the dot's menu and picks Green
- **THEN** the dot and the note's Done turn green
