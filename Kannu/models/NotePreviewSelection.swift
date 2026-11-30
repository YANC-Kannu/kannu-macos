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

import Foundation

/// Which note the notch's Notes list has open beside it, if any. The list is the full view; a click
/// on a row opens that note's preview in a split, and the preview closes back to the full list.
enum NotePreviewSelection {
    /// A click on a row: opens it, switches to it, or closes it when it is the one already open.
    static func afterClick<ID: Equatable>(on id: ID, open: ID?) -> ID? {
        open == id ? nil : id
    }

    /// The open note while it is still listed. Nil once it is deleted, filtered out or searched
    /// away, so the split never shows a note the list no longer has.
    static func listed<ID: Equatable>(_ open: ID?, in ids: [ID]) -> ID? {
        guard let open, ids.contains(open) else { return nil }
        return open
    }
}
