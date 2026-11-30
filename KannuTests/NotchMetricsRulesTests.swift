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

/// The notch's tabs share one set of sizes (`Kannu/sizing/NotchMetrics.swift`; docs/NOTCH-DESIGN.md,
/// "Tokens"). Each tab used to pick its own: the Agents tab drew rows at 10 pt, Notes drew titles at
/// 16 and 14, the Clipboard list at 18. They are views, not in the logic target, so the rules are
/// read from the source (the `HeaderOrderRulesTests` idiom):
///
/// - the tokens keep the values the Timer and Usage tabs measure, so a tab that joins them matches
///   those two;
/// - the Agents tab draws text through the token sizes only, with no size written in place;
/// - the Notes view's lists do too: the only sizes written in place are the editor's, counted here,
///   so a new one in a list fails;
/// - a chat's name takes the width it is given: it is never cut at a number of characters.
///
/// Each scanner has a planted-offender test.
final class NotchMetricsRulesTests: XCTestCase {
    private typealias Lexer = NotchTooltipCoverageRulesTests

    static let tokensPath = "Kannu/sizing/NotchMetrics.swift"
    static let agentsPath = "Kannu/components/AgentStatus/NotchAgentStatusView.swift"
    static let labelPath = "Kannu/components/AgentStatus/AgentChatNameLabel.swift"
    static let notesPath = "Kannu/components/Notch/NotchNotesView.swift"

    /// The editor's own sizes in the Notes view: its toolbar, its title and its text.
    static let notesEditorLiteralSizes = 8
    static let notesEditorMarker = "struct NoteEditorView"

    private static func read(_ path: String) throws -> String {
        try String(contentsOf: Lexer.repoRoot.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - The rules, on the real source

    func testTheTokensKeepTheTimerAndUsageTabsValues() throws {
        let tokens = try Self.read(Self.tokensPath)
        XCTAssertEqual(Self.value(of: "titleSize", in: tokens), UsageCardMetrics.titleFontSize)
        XCTAssertEqual(Self.value(of: "rowTitleSize", in: tokens), UsageCardMetrics.valueFontSize)
        XCTAssertEqual(Self.value(of: "captionSize", in: tokens), UsageCardMetrics.textFontSize)
        XCTAssertEqual(Self.value(of: "labelSize", in: tokens), UsageCardMetrics.glyphFontSize)
        XCTAssertEqual(Self.value(of: "cardRadius", in: tokens), UsageCardMetrics.cardCornerRadius)
        XCTAssertEqual(Self.value(of: "fieldRadius", in: tokens), 8)
        XCTAssertEqual(Self.value(of: "tabInset", in: tokens), TimerComposerMetrics.tabHorizontalPadding)
        XCTAssertEqual(Self.value(of: "cardPadding", in: tokens), 10)
        XCTAssertEqual(Self.value(of: "cardGap", in: tokens), 8)
        XCTAssertEqual(Self.value(of: "rowGap", in: tokens), TimerComposerMetrics.sideRowSpacing)
    }

    func testTheAgentsTabDrawsTextAtTokenSizesOnly() throws {
        XCTAssertEqual(Self.literalSizes(in: try Self.read(Self.agentsPath)), [],
                       "The Agents tab writes a text size in place. Use a NotchMetrics size (docs/NOTCH-DESIGN.md, \"Tokens\").")
    }

    func testTheNotesListsDrawTextAtTokenSizesOnly() throws {
        let notes = try Self.read(Self.notesPath)
        let marker = try XCTUnwrap(notes.range(of: Self.notesEditorMarker), "The Notes editor was not found — update this test.")
        XCTAssertEqual(Self.literalSizes(in: String(notes[..<marker.lowerBound])), [],
                       "A Notes or Clipboard list writes a text size in place. Use a NotchMetrics size.")
        XCTAssertEqual(Self.literalSizes(in: String(notes[marker.lowerBound...])).count, Self.notesEditorLiteralSizes,
                       "The Notes editor's own sizes changed. If that was meant, change the count here.")
    }

    func testAChatNameIsNeverCutAtANumberOfCharacters() throws {
        XCTAssertEqual(Self.characterCutProblems(in: try Self.read(Self.labelPath)), [])
        let agents = try Self.read(Self.agentsPath)
        XCTAssertFalse(agents.contains("maxStaticLength"), "The Agents tab passes a character limit for a name again.")
        XCTAssertFalse(agents.contains("marqueeWidth"), "The Agents tab passes a fixed width for a name again.")
    }

    // MARK: - The scanners (planted offenders)

    func testTheSizeScannerFindsASizeWrittenInPlace() {
        let planted = """
        Text("a").font(SettingsTheme.font(size: 14, weight: .semibold))
        Text("b").font(SettingsTheme.font(size: NotchMetrics.captionSize))
        Text("c").font(SettingsTheme.font(size: isCompact ? 10 : 12))
        // Text("d").font(SettingsTheme.font(size: 9)) in a comment
        Image(systemName: "pin").font(.system(size: 9))
        """
        XCTAssertEqual(Self.literalSizes(in: planted), ["line 1", "line 3"])
    }

    func testTheTokenReaderReadsAValue() {
        let planted = "    static let titleSize: CGFloat = 13\n    static let tabInset: CGFloat = 16\n"
        XCTAssertEqual(Self.value(of: "titleSize", in: planted), 13)
        XCTAssertEqual(Self.value(of: "tabInset", in: planted), 16)
        XCTAssertNil(Self.value(of: "cardGap", in: planted))
    }

    func testTheCharacterCutScannerFindsACut() {
        XCTAssertEqual(Self.characterCutProblems(in: "Text(name).lineLimit(1).truncationMode(.tail)"), [])
        XCTAssertEqual(Self.characterCutProblems(in: "String(name.prefix(12)) + \"…\"").count, 1)
        XCTAssertEqual(Self.characterCutProblems(in: "var maxStaticLength: Int = 12\nText(name).lineLimit(1)").count, 1)
        XCTAssertEqual(Self.characterCutProblems(in: "Text(name)").count, 1, "no line limit: it would wrap, not truncate")
    }
}

// MARK: - Scanners

extension NotchMetricsRulesTests {

    /// The lines where `SettingsTheme.font(size:` is given a number, or an expression that starts
    /// with something other than a `NotchMetrics` size, outside comments and strings.
    static func literalSizes(in source: String) -> [String] {
        let code = String(decoding: Lexer.code(source), as: UTF8.self)
        let call = "SettingsTheme.font(size:"
        var lines: [String] = []
        for (index, line) in code.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var rest = Substring(line)
            while let found = rest.range(of: call) {
                let argument = rest[found.upperBound...].drop { $0 == " " }
                if !argument.hasPrefix("NotchMetrics.") && !argument.hasPrefix("M.") && !argument.hasPrefix("size") {
                    lines.append("line \(index + 1)")
                }
                rest = rest[found.upperBound...]
            }
        }
        return lines
    }

    /// `static let <name>: CGFloat = <number>` in the tokens file.
    static func value(of name: String, in tokens: String) -> CGFloat? {
        guard let found = tokens.range(of: "static let \(name): CGFloat = ") else { return nil }
        let number = tokens[found.upperBound...].prefix { $0.isNumber || $0 == "." }
        return Double(number).map { CGFloat($0) }
    }

    /// What would cut a name by its characters instead of by the width it has.
    static func characterCutProblems(in label: String) -> [String] {
        var problems: [String] = []
        if label.contains(".prefix(") || label.contains("maxStaticLength") {
            problems.append("the label cuts its text at a number of characters")
        }
        if !label.contains(".lineLimit(1)") {
            problems.append("the label has no one-line limit, so it cannot truncate at its width")
        }
        return problems.isEmpty ? [] : [problems.joined(separator: "; ")]
    }
}
