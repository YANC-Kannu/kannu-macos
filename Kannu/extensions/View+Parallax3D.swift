/*
 * Kannu (കണ്ണ്)
 * Copyright (C) 2024-2026 Kannu Contributors
 * Copyright (C) 2024-2026 Atoll Contributors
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

import SwiftUI
import AppKit

import Defaults

struct ParallaxMotionModifier: ViewModifier {
    var enableOverride: Bool?
    var isSuspended: Bool
    
    @Default(.parallaxEffectIntensity) var parallaxEffectIntensity
    @State private var offset: CGSize = .zero
    @State private var isHovering = false
    @State private var viewSize: CGSize = .zero
    
    func body(content: Content) -> some View {
        if isSuspended || !(enableOverride ?? (parallaxEffectIntensity > 0.0)) {
            content
        } else {
            content
                .rotation3DEffect(
                    .degrees(offset.height * parallaxEffectIntensity), // Y movement rotates around X axis
                    axis: (x: 1, y: 0, z: 0)
                )
                .rotation3DEffect(
                    .degrees(offset.width * -parallaxEffectIntensity), // X movement rotates around Y axis (inverted to look naturally)
                    axis: (x: 0, y: 1, z: 0)
                )
                .scaleEffect(isHovering ? 1.02 : 1.0) // Subtle scale up on hover
                // Everything below sits outside the tilt and the scale, so hover is hit-tested and
                // measured in the untransformed frame. Inside them, a resting pointer moved every
                // time the tilt did, and each new location tilted the art again: a loop that held
                // the main thread at 100 % CPU (docs/REGRESSIONS.md, entry 26).
                .overlay(
                    GeometryReader { proxy in
                        Color.clear
                            .allowsHitTesting(false)
                            .onAppear {
                                viewSize = proxy.size
                            }
                            .onChange(of: proxy.size) { _, newSize in
                                viewSize = newSize
                            }
                    }
                )
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        guard NSEvent.pressedMouseButtons == 0 else { return } // Skip hover math while clicking to avoid lag
                        guard let next = ParallaxOffset.offset(for: location, in: viewSize) else { return }
                        guard !isHovering || ParallaxOffset.isWorthUpdating(from: offset, to: next) else { return }

                        withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) {
                            offset = next
                            isHovering = true
                        }
                    case .ended:
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                            offset = .zero
                            isHovering = false
                        }
                    }
                }
        }
    }
}

extension View {
    func parallax3D(
        enableOverride: Bool? = nil,
        suspended: Bool = false
    ) -> some View {
        modifier(ParallaxMotionModifier(enableOverride: enableOverride, isSuspended: suspended))
    }
}
