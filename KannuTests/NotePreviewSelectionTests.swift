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

/// The notch's Notes list is the full view; a click on a row opens that note's preview beside it,
/// and the preview closes back to the full list (`NotePreviewSelection`).
final class NotePreviewSelectionTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()

    func testAClickOpensSwitchesAndCloses() {
        XCTAssertEqual(NotePreviewSelection.afterClick(on: a, open: nil), a, "the full list: the click opens the note")
        XCTAssertEqual(NotePreviewSelection.afterClick(on: b, open: a), b, "another row: the preview switches")
        XCTAssertNil(NotePreviewSelection.afterClick(on: a, open: a), "the open row: back to the full list")
    }

    func testTheOpenNoteMustStillBeListed() {
        XCTAssertEqual(NotePreviewSelection.listed(a, in: [a, b]), a)
        XCTAssertNil(NotePreviewSelection.listed(c, in: [a, b]), "deleted, filtered out or searched away: no split")
        XCTAssertNil(NotePreviewSelection.listed(nil, in: [a, b]))
        XCTAssertNil(NotePreviewSelection.listed(a, in: []))
    }
}
