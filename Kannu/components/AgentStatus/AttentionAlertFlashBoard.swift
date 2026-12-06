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

#if DEBUG
import SwiftUI

/// The attention alert's flash, from fixtures, the way a notched MacBook shows it: the camera housing is
/// drawn in, black with a dashed outline, because it has no pixels and nothing lights there. Each row is
/// the closed notch with a waiting agent (`ContentView.notchBodyFill` under the sideways pill) and the real
/// lock-screen pill, which shows the agent's dot and icon for the flash. Two mirrored bands run out of the
/// housing's edges across the wings. No alert (the look before), the bands at two points of a sweep, and
/// Reduce Motion's still glow; then a display without a notch and the Dynamic Island, which keep one band.
///
/// A view of its own beside the overlay it draws, with the other SwiftUI code KannuTests cannot run;
/// `DebugSnapshots` only names it.
struct AttentionAlertFlashBoard: View {
    var body: some View {
        let closedHeight: CGFloat = 32
        // A 185-pt housing; the closed notch is 4 pt wider than it (`getClosedNotchSize`).
        let hardware: CGFloat = 185
        let housing = hardware + 4
        let bodyPadding = cornerRadiusInsets.closed.bottom
        let layout = ClosedAgentPillLayout(closedHeight: closedHeight, housingWidth: housing, showsShield: false)
        let notchShape = NotchShape(topCornerRadius: cornerRadiusInsets.closed.top,
                                    bottomCornerRadius: cornerRadiusInsets.closed.bottom)
        let pill = LockScreenLiveActivityOverlayModel()
        pill.scale = 1
        pill.opacity = 1
        let frames: [(title: String, preview: AttentionAlertPreview?)] = [
            ("No alert", nil),
            ("Shimmer, a third of the way out", AttentionAlertPreview(visual: .shimmer, phase: 0.35)),
            ("Shimmer, two thirds of the way out", AttentionAlertPreview(visual: .shimmer, phase: 0.65)),
            ("Reduce Motion: a still glow", AttentionAlertPreview(visual: .glow, phase: 0)),
        ]

        func caption(_ text: String) -> some View {
            Text(verbatim: text).font(.caption)
        }
        // The housing: no pixels, so it covers whatever the body draws under it.
        let cutout = UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
        func housingCutout() -> some View {
            cutout.fill(Color.black)
                .overlay(cutout.strokeBorder(Color.gray.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .frame(width: hardware, height: closedHeight)
        }
        func centred(_ shape: AnyShape) -> some View {
            ZStack {
                Color.black
                AttentionAlertOverlay(preview: AttentionAlertPreview(visual: .shimmer, phase: 0.5))
            }
            .frame(width: housing + 2 * bodyPadding, height: closedHeight)
            .clipShape(shape)
        }

        return VStack(alignment: .leading, spacing: 18) {
            caption("Notched MacBook: the closed notch with a waiting agent, and the lock-screen pill. Dashed: the camera housing.")
            ForEach(frames.indices, id: \.self) { index in
                let preview = frames[index].preview
                VStack(alignment: .leading, spacing: 6) {
                    caption(frames[index].title)
                    HStack(alignment: .top, spacing: 20) {
                        AgentSidewaysPillRow(layout: layout, iconSource: .claude, symbolsOnly: true, accessibilityLabel: "") {
                            AgentTrafficLightDots(state: .awaitingInput)
                        }
                        .padding(.horizontal, bodyPadding)
                        .background {
                            ZStack {
                                Color.black
                                AttentionAlertOverlay(cutoutWidth: housing, preview: preview)
                                housingCutout()
                            }
                        }
                        .clipShape(notchShape)
                        LockScreenLiveActivityOverlay(model: pill, animator: LockIconAnimator(initiallyLocked: true),
                                                      notchSize: CGSize(width: housing, height: closedHeight),
                                                      centreIsHardware: true, attentionPreview: preview,
                                                      agentPreview: preview == nil ? nil
                                                          : AgentLockPillPreview(state: .awaitingInput, iconSource: .claude))
                            .overlay { housingCutout() }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                caption("No notch, and the Dynamic Island: one band across, halfway")
                HStack(spacing: 20) {
                    centred(AnyShape(notchShape))
                    centred(AnyShape(DynamicIslandPillShape(cornerRadius: max(closedHeight / 2,
                                                                              dynamicIslandPillCornerRadiusInsets.closed))))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
