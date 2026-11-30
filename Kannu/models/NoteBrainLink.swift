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

/// A link from the notch to one note's page in Brain. It rides Brain's existing deep links, whose ids
/// are "<tab>-<title>" (`SettingsTab.highlightID(for:)`): a note's title part is "note:" and its id,
/// which no settings row is called.
enum NoteBrainLink {
    static let marker = "note:"

    /// The title part of the link to `id`.
    static func title(for id: UUID) -> String {
        marker + id.uuidString
    }

    /// The note a deep link names, when it is a note's link under `tabPrefix` ("notes-"); nil for a
    /// link to a settings row, or to another tab.
    static func noteID(in highlightID: String, tabPrefix: String) -> UUID? {
        let prefix = tabPrefix + marker
        guard highlightID.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(highlightID.dropFirst(prefix.count)))
    }
}
