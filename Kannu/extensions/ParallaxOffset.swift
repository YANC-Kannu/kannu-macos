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

/// The pointer maths behind `ParallaxMotionModifier`, free of SwiftUI so `ParallaxOffsetTests` can pin it.
///
/// An offset runs from -1 to 1 on each axis: -1 at the left or top edge, 0 at the centre, 1 at the right or
/// bottom edge. The location must be measured in the view's untransformed frame (docs/REGRESSIONS.md,
/// entry 26): measured inside the tilt, a resting pointer moves every time the tilt does.
enum ParallaxOffset {

    /// The smallest change on either axis worth a new spring: 0.01 is a tenth of a degree at the
    /// largest intensity the slider allows (12), far under what anyone can see.
    static let minimumChange: CGFloat = 0.01

    /// The offset for a pointer at `location` in a view of `size`, or nil before the view has a size.
    static func offset(for location: CGPoint, in size: CGSize) -> CGSize? {
        guard size.width > 0, size.height > 0 else { return nil }
        return CGSize(
            width: (location.x / size.width) * 2 - 1,
            height: (location.y / size.height) * 2 - 1
        )
    }

    /// The offset a hover at `location` should spring to, or nil when it should start no spring: the
    /// view has no size yet, or the art is already tilted and the change is under `minimumChange`.
    /// The first hover always gets one, so the art lifts as the pointer arrives.
    static func target(for location: CGPoint, in size: CGSize, from current: CGSize, isHovering: Bool) -> CGSize? {
        guard let next = offset(for: location, in: size) else { return nil }
        guard !isHovering || isWorthUpdating(from: current, to: next) else { return nil }
        return next
    }

    /// Whether moving from `current` to `next` changes the tilt by enough to animate.
    static func isWorthUpdating(from current: CGSize, to next: CGSize) -> Bool {
        abs(next.width - current.width) >= minimumChange
            || abs(next.height - current.height) >= minimumChange
    }
}
