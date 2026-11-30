/*
 * Kannu (കണ്ണ്)
 * Copyright (C) 2024-2026 Kannu Contributors
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <https://www.gnu.org/licenses/>.
 */

import XCTest

/// The notch's Open in Brain names one note in a Brain deep link (`NoteBrainLink`), whose ids are
/// "<tab>-<title>".
final class NoteBrainLinkTests: XCTestCase {
    private let id = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000ABCD")!

    func testALinkCarriesTheNotesID() {
        let link = "notes-" + NoteBrainLink.title(for: id)
        XCTAssertEqual(link, "notes-note:0A1B2C3D-0000-4000-8000-00000000ABCD")
        XCTAssertEqual(NoteBrainLink.noteID(in: link, tabPrefix: "notes-"), id)
    }

    func testOtherLinksNameNoNote() {
        XCTAssertNil(NoteBrainLink.noteID(in: "notes-Enable notes", tabPrefix: "notes-"), "a settings row")
        XCTAssertNil(NoteBrainLink.noteID(in: "tasks-" + NoteBrainLink.title(for: id), tabPrefix: "notes-"), "another tab")
        XCTAssertNil(NoteBrainLink.noteID(in: "notes-note:not-an-id", tabPrefix: "notes-"))
        XCTAssertNil(NoteBrainLink.noteID(in: "notes-note:", tabPrefix: "notes-"))
    }
}
