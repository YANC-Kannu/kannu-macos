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

import CoreGraphics

/// The open notch's shared sizes (docs/NOTCH-DESIGN.md, "Tokens"). Each tab used to pick its own:
/// the Agents tab drew its rows at 10 pt with 12 pt cards, Notes drew titles at 16 and 14, and the
/// Clipboard list at 18. These are the values the Timer and Usage tabs already agreed on
/// (`TimerComposerMetrics`, `UsageCardMetrics`), whose tests measure them, so those two did not
/// move; the other tabs came to them.
///
/// Text sizes are passed to `SettingsTheme.font(size:weight:)`, the notch's one font token. A tab's
/// own height budget keeps its own metrics type; this is only what the tabs share.
enum NotchMetrics {
    // Text.
    /// A card's title: the primary chat, a list's heading.
    static let titleSize: CGFloat = 13
    /// A row's title.
    static let rowTitleSize: CGFloat = 12
    /// The line under a title: a state, a preview, a key.
    static let captionSize: CGFloat = 11
    /// Chips, section labels, times.
    static let labelSize: CGFloat = 10

    // Shape.
    /// Cards and rows.
    static let cardRadius: CGFloat = 10
    /// Text fields, and strips that sit inside a tab rather than list in it.
    static let fieldRadius: CGFloat = 8

    // Room.
    /// A tab's content, in from the notch's left and right edges.
    static let tabInset: CGFloat = 16
    /// Inside a card.
    static let cardPadding: CGFloat = 10
    /// Between cards.
    static let cardGap: CGFloat = 8
    /// Between compact rows.
    static let rowGap: CGFloat = 4
}
