import SwiftUI

/// One line of a chat's card in the notch's Agents tab: the agent and its project, or the chat's
/// name. It takes the width the card gives it and truncates there. It used to cut at a fixed
/// number of characters, so a name read "Product desi…" in a card that was mostly empty.
///
/// While hovered, a line that does not fit scrolls (`MarqueeText`) in the width it was laid out at.
/// The label itself stays in the tree under the marquee, so the row's layout never changes on hover.
struct AgentChatNameLabel: View {
    let text: String
    var secondarySuffix: String? = nil
    var separator: String = " · "
    var font: Font = SettingsTheme.font(size: NotchMetrics.captionSize)
    var nsFont: NSFont.TextStyle = .caption1
    var textColor: Color = .secondary
    var secondaryTextColor: Color = .secondary

    @State private var isHovering = false
    /// The width the line was given, and the width it would take whole.
    @State private var laidOutWidth: CGFloat = 0
    @State private var idealWidth: CGFloat = 0

    private var normalizedSecondarySuffix: String? {
        let trimmed = secondarySuffix?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private var combinedText: String {
        guard let normalizedSecondarySuffix else { return text }
        return text + separator + normalizedSecondarySuffix
    }

    /// The line is clipped: it scrolls while hovered.
    private var isClipped: Bool {
        laidOutWidth > 0 && idealWidth > laidOutWidth + 1
    }

    private var line: Text {
        guard let normalizedSecondarySuffix else { return Text(text).foregroundStyle(textColor) }
        return Text(text).foregroundStyle(textColor)
            + Text(separator + normalizedSecondarySuffix).foregroundStyle(secondaryTextColor)
    }

    var body: some View {
        let showsMarquee = isHovering && isClipped
        ZStack(alignment: .leading) {
            line
                .font(font)
                .lineLimit(1)
                .truncationMode(.tail)
                .opacity(showsMarquee ? 0 : 1)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { laidOutWidth = $0 }
                // The whole line's width, measured without taking part in the layout.
                .background {
                    line
                        .font(font)
                        .lineLimit(1)
                        .fixedSize()
                        .hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { idealWidth = $0 }
                }
            if showsMarquee {
                MarqueeText(
                    .constant(combinedText),
                    font: font,
                    nsFont: nsFont,
                    textColor: textColor,
                    minDuration: 0.35,
                    frameWidth: laidOutWidth
                )
                .frame(width: laidOutWidth, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
