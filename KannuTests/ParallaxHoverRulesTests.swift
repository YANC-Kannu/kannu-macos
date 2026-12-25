//
//  ParallaxHoverRulesTests.swift
//  KannuTests
//
//  Copyright (C) 2026 Kannu contributors
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import XCTest

/// The album art's parallax tilts the view under the pointer from the pointer's own position. If the
/// hover is tracked inside the tilt, a resting pointer moves each time the tilt does, and SwiftUI asks
/// for a new hover update after every frame: the art re-aims itself forever and the main thread sits
/// at 100 % CPU (docs/REGRESSIONS.md, entry 26). In a modifier chain the later modifier wraps the
/// earlier ones, so the rule is textual: no transform is written after the hover handler, and the
/// hover's content shape is written after the last transform. SwiftUI cannot be run in this
/// logic-only target, so the rule is pinned in the source, against a planted copy of the old chain.
final class ParallaxHoverRulesTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// A chained modifier starts its own line, so `ParallaxOffset.offset(for:)` inside the hover's
    /// closure is not read as `.offset(`.
    private static let transform = #"(?m)^\s*\.(rotation3DEffect|rotationEffect|scaleEffect|offset|projectionEffect|transformEffect)\s*\("#
    private static let hover = #"(?m)^\s*\.(onContinuousHover|onHover)\b"#
    private static let contentShape = #"(?m)^\s*\.contentShape\s*\("#
    private static let targetGuard = #"\bguard\s+let\s+\w+\s*=\s*ParallaxOffset\.target\s*\("#
    /// A spring, called with its arguments, `withAnimation(…) { … }`, or with a trailing closure alone,
    /// `withAnimation { … }`.
    private static let spring = #"\bwithAnimation\s*[({]"#

    /// The source with every comment and string literal blanked to spaces, line breaks kept, so each
    /// character keeps its offset. A comment may then name a modifier, and a string or a comment may
    /// hold a brace or the guard's own text, without any of it being read as code.
    static func code(_ source: String) -> String {
        let units = Array(source.utf16)
        var masked = units
        var index = 0
        while index < units.count {
            guard let end = SwiftText.endOfCommentOrString(units, at: index) else {
                index += 1
                continue
            }
            for blank in index..<end where units[blank] != SwiftText.newline && units[blank] != SwiftText.carriageReturn {
                masked[blank] = SwiftText.space
            }
            index = end
        }
        return String(decoding: masked, as: UTF16.self)
    }

    private static func offsets(of pattern: String, in code: String) -> [Int] {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).map(\.range.location)
    }

    /// Every way the chain lets a transform reach the hover's hit test. Empty means the rule holds.
    static func problems(in source: String) -> [String] {
        let code = code(source)
        let hovers = offsets(of: hover, in: code)
        let transforms = offsets(of: transform, in: code)
        let shapes = offsets(of: contentShape, in: code)
        guard let firstHover = hovers.min() else { return ["no hover handler: the rule would pass vacuously"] }
        guard let lastTransform = transforms.max() else { return ["no transform: the rule would pass vacuously"] }

        var problems: [String] = []
        if lastTransform > firstHover {
            problems.append("a transform is written after the hover handler, so it wraps the hover's hit test")
        }
        if !shapes.contains(where: { $0 > lastTransform && $0 < firstHover }) {
            problems.append("no content shape between the last transform and the hover, so hover is hit-tested on the transformed art")
        }
        if !closureGuardsItsSpring(code, from: firstHover) {
            problems.append("hover starts a spring on every event, however small the change")
        }
        return problems
    }

    /// The hover handler's closure: from the first `{` after the handler to the brace that closes it.
    /// Nil when the braces never balance. `code` is the output of `code(_:)`, so a brace in a string or
    /// a comment is already blank.
    static func hoverClosure(_ code: String, from hoverOffset: Int) -> String? {
        let characters = Array(code.utf16)
        guard let open = characters[hoverOffset...].firstIndex(of: UInt16(UInt8(ascii: "{"))) else { return nil }
        var depth = 0
        for index in open..<characters.count {
            switch characters[index] {
            case UInt16(UInt8(ascii: "{")): depth += 1
            case UInt16(UInt8(ascii: "}")):
                depth -= 1
                if depth == 0 { return String(utf16CodeUnits: Array(characters[open...index]), count: index - open + 1) }
            default: break
            }
        }
        return nil
    }

    /// Whether the hover's own closure binds `ParallaxOffset.target` in a `guard let` before it starts any
    /// spring, so an event whose change is under the floor returns before `withAnimation`. A call
    /// anywhere else in the file, a result thrown away, a check after the spring, or a guard inside a
    /// nested function or closure, which need not run when the hover's closure does, does not count.
    static func closureGuardsItsSpring(_ code: String, from hoverOffset: Int) -> Bool {
        guard let closure = hoverClosure(code, from: hoverOffset) else { return false }
        let units = Array(closure.utf16)
        let guards = offsets(of: targetGuard, in: closure).filter { runsAsClosureBody(units, at: $0) }
        guard let check = guards.min() else { return false }
        let firstSpring = offsets(of: spring, in: closure).min() ?? Int.max
        return check < firstSpring
    }

    /// The words whose braces open a block of the enclosing closure's own code. Any other brace opens a
    /// closure or a declaration's body (a nested `func`, a computed property, a type), which may run
    /// later or never.
    private static let controlFlowKeywords: Set<String> = ["if", "else", "guard", "switch", "for", "while", "repeat", "do", "catch"]

    /// Whether the code at `offset` in `closure` (a masked closure, starting with its own `{`) belongs to
    /// the closure's own body: every brace around it, inside the closure's own, opens a control-flow
    /// block. A guard in a `switch` case counts; one in a nested `func` or closure does not. Which case
    /// or branch an event takes is not read, so the `.ended` reset may spring in a case of its own.
    static func runsAsClosureBody(_ closure: [UInt16], at offset: Int) -> Bool {
        var enclosing: [Bool] = []
        for index in 0..<offset {
            switch closure[index] {
            case SwiftText.openBrace: enclosing.append(index > 0 && opensControlFlowBlock(closure, at: index))
            case SwiftText.closeBrace: _ = enclosing.popLast()
            default: break
            }
        }
        return enclosing.dropFirst().allSatisfy { $0 }
    }

    /// Whether the statement that the brace at `open` belongs to starts with a control-flow keyword. The
    /// statement starts after the previous brace, semicolon or line break outside parentheses and
    /// brackets, so `} else {` reads `else` and a condition's own closure argument is skipped.
    static func opensControlFlowBlock(_ units: [UInt16], at open: Int) -> Bool {
        var nesting = 0
        var start = open
        while start > 0 {
            let unit = units[start - 1]
            if unit == SwiftText.closeParen || unit == SwiftText.closeBracket {
                nesting += 1
            } else if unit == SwiftText.openParen || unit == SwiftText.openBracket {
                if nesting == 0 { break }
                nesting -= 1
            } else if nesting == 0, [SwiftText.openBrace, SwiftText.closeBrace, SwiftText.semicolon, SwiftText.newline].contains(unit) {
                break
            }
            start -= 1
        }
        let head = String(decoding: units[start..<open], as: UTF16.self).trimmingCharacters(in: .whitespaces)
        return controlFlowKeywords.contains(String(head.prefix { $0.isLetter }))
    }

    func testTheParallaxTracksHoverOutsideItsOwnTilt() throws {
        let file = Self.repoRoot.appendingPathComponent("Kannu/components/Music/View+Parallax3D.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(Self.problems(in: source), [])
    }

    /// The chain as it was until 2026-12-02, which held the main thread at 100 % for 90 s.
    func testThePlantedOldChainFails() {
        let planted = """
        content
            .contentShape(Rectangle())
            .overlay(GeometryReader { proxy in Color.clear })
            .onContinuousHover { phase in
                withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) {
                    offset = CGSize(width: x, height: y)
                }
            }
            .rotation3DEffect(.degrees(offset.height * parallaxEffectIntensity), axis: (x: 1, y: 0, z: 0))
            .rotation3DEffect(.degrees(offset.width * -parallaxEffectIntensity), axis: (x: 0, y: 1, z: 0))
            .scaleEffect(isHovering ? 1.02 : 1.0)
        """
        XCTAssertEqual(Self.problems(in: planted).count, 3)
    }

    /// The hover moved out but its content shape left inside the tilt: hover is still hit-tested on the
    /// transformed art, so its edges move under a resting pointer.
    func testAShapeLeftInsideTheTiltFails() {
        let planted = """
        content
            .contentShape(Rectangle())
            .rotation3DEffect(.degrees(1), axis: (x: 1, y: 0, z: 0))
            .scaleEffect(1.02)
            .onContinuousHover { _ in guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return } }
        """
        XCTAssertEqual(Self.problems(in: planted),
                       ["no content shape between the last transform and the hover, so hover is hit-tested on the transformed art"])
    }

    func testACommentMayNameAModifier() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { _ in guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return } }
            // never put .scaleEffect( or .rotation3DEffect( here
        """
        XCTAssertEqual(Self.problems(in: planted), [])
    }

    /// A call that only shares a modifier's name is not a modifier.
    func testAMethodNamedLikeAModifierIsNotOne() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { _ in
                guard let point = ParallaxOffset.offset(for: location, in: viewSize) else { return }
                guard let next = ParallaxOffset.target(for: p, in: s, from: point, isHovering: h) else { return }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [])
    }

    private static let floorProblem = "hover starts a spring on every event, however small the change"

    /// CodeRabbit's case on #101: the file calls `ParallaxOffset.target`, but not in the hover's closure,
    /// which springs on every event.
    func testATargetCallOutsideTheClosureFails() {
        let planted = """
        private func unused() { _ = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) }
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) {
                    offset = CGSize(width: x, height: y)
                }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem])
    }

    func testATargetWhoseResultIsThrownAwayFails() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                _ = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h)
                withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) { offset = next }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem])
    }

    func testATargetCheckedOnlyAfterTheSpringFails() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) { offset = next }
                guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem])
    }

    func testTheClosureEndsAtItsOwnBrace() {
        let code = "x.onContinuousHover { a { b } c } trailing { d }"
        let start = code.range(of: ".onContinuousHover")!.lowerBound.utf16Offset(in: code)
        XCTAssertEqual(Self.hoverClosure(code, from: start), "{ a { b } c }")
    }

    // CodeRabbit's review of #111: four ways the floor check could be fooled.

    /// The trailing-closure form, as `BatteryStatusViewModel` writes it, is a spring too.
    func testATrailingClosureSpringBeforeTheTargetFails() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                withAnimation { isHovering = true }
                guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem])
    }

    /// A brace in a string or a comment before the guard does not end the closure early.
    func testABraceInAStringOrACommentDoesNotEndTheClosure() {
        let planted = #"""
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                print("}")
                print("an escaped \" quote, then }")
                print("https://example.com/}")
                /* } a closing brace in a comment */
                guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return }
                withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) { offset = next }
            }
        """#
        XCTAssertEqual(Self.problems(in: planted), [])
    }

    /// The guard's text in a string or a block comment is not a guard.
    func testTheGuardWrittenInAStringOrACommentFails() {
        for text in [#"print("guard let next = ParallaxOffset.target(")"#, "/* guard let next = ParallaxOffset.target( */"] {
            let planted = """
            content
                .scaleEffect(1.02)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    \(text)
                    withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) { offset = next }
                }
            """
            XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem], text)
        }
    }

    /// A guard in a nested function or closure need not run when the hover's closure does, so it guards
    /// nothing the closure springs.
    func testATargetGuardInANestedFunctionOrClosureFails() {
        let nested = [
            "func unused() {\n    guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return }\n}",
            "DispatchQueue.main.async {\n    guard let next = ParallaxOffset.target(for: p, in: s, from: o, isHovering: h) else { return }\n}",
        ]
        for declaration in nested {
            let planted = """
            content
                .scaleEffect(1.02)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
            \(declaration)
                    withAnimation(.interactiveSpring()) { isHovering = true }
                }
            """
            XCTAssertEqual(Self.problems(in: planted), [Self.floorProblem], declaration)
        }
    }

    /// A guard in a `switch` case is the closure's own code, and a reset that springs in another case is
    /// allowed, as `.ended` does.
    func testATargetGuardInASwitchCasePasses() {
        let planted = """
        content
            .scaleEffect(1.02)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    guard NSEvent.pressedMouseButtons == 0 else { return }
                    guard let next = ParallaxOffset.target(for: location, in: s, from: o, isHovering: h) else { return }
                    withAnimation(.interactiveSpring(response: 0.1, dampingFraction: 0.5)) { offset = next }
                case .ended:
                    withAnimation { offset = .zero }
                }
            }
        """
        XCTAssertEqual(Self.problems(in: planted), [])
    }

    func testABraceOpensTheClosuresOwnBlockOnlyAfterAControlFlowKeyword() {
        let lines = [
            ("switch phase {", true),
            ("} else {", true),
            ("if let x = items.first(where: { $0 > 1 }) {", true),
            ("func unused() {", false),
            ("withAnimation {", false),
            ("DispatchQueue.main.async {", false),
            ("let reset = {", false),
        ]
        for (line, expected) in lines {
            let units = Array(line.utf16)
            XCTAssertEqual(Self.opensControlFlowBlock(units, at: units.count - 1), expected, line)
        }
    }

    /// Strings (escaped quotes, interpolations holding quotes, raw and multi-line) and comments (nested
    /// block comments included) are blanked, and every character keeps its offset.
    func testTheMaskBlanksStringsAndCommentsAndKeepsOffsets() {
        let source = ##"""
        a("🔋}\(f("{"))\"}") // }
        b(#"}"#) /* { /* } */ } */ c
        d("""
          } "quoted" {
          """)
        """##
        let masked = Self.code(source)
        XCTAssertEqual(masked.utf16.count, source.utf16.count)
        XCTAssertEqual(masked.components(separatedBy: "\n").count, source.components(separatedBy: "\n").count)
        XCTAssertEqual(masked.split(whereSeparator: \.isWhitespace), ["a(", ")", "b(", ")", "c", "d(", ")"])
    }
}

/// Just enough Swift lexing to find where a comment or a string literal ends.
private enum SwiftText {
    static let slash = UInt16(UInt8(ascii: "/"))
    static let star = UInt16(UInt8(ascii: "*"))
    static let quote = UInt16(UInt8(ascii: "\""))
    static let hash = UInt16(UInt8(ascii: "#"))
    static let backslash = UInt16(UInt8(ascii: "\\"))
    static let openParen = UInt16(UInt8(ascii: "("))
    static let closeParen = UInt16(UInt8(ascii: ")"))
    static let openBracket = UInt16(UInt8(ascii: "["))
    static let closeBracket = UInt16(UInt8(ascii: "]"))
    static let openBrace = UInt16(UInt8(ascii: "{"))
    static let closeBrace = UInt16(UInt8(ascii: "}"))
    static let semicolon = UInt16(UInt8(ascii: ";"))
    static let newline = UInt16(UInt8(ascii: "\n"))
    static let carriageReturn = UInt16(UInt8(ascii: "\r"))
    static let space = UInt16(UInt8(ascii: " "))

    /// One past the end of the comment or string literal that starts at `index`, or nil when none does.
    static func endOfCommentOrString(_ units: [UInt16], at index: Int) -> Int? {
        if starts(units, at: index, with: slash, slash) {
            return units[index...].firstIndex(of: newline) ?? units.count
        }
        if starts(units, at: index, with: slash, star) {
            return endOfBlockComment(units, from: index)
        }
        var hashes = 0
        while index + hashes < units.count, units[index + hashes] == hash { hashes += 1 }
        guard index + hashes < units.count, units[index + hashes] == quote else { return nil }
        return endOfString(units, from: index + hashes, hashes: hashes)
    }

    /// Swift block comments nest.
    private static func endOfBlockComment(_ units: [UInt16], from index: Int) -> Int {
        var depth = 0
        var cursor = index
        while cursor < units.count {
            if starts(units, at: cursor, with: slash, star) {
                depth += 1
                cursor += 2
            } else if starts(units, at: cursor, with: star, slash) {
                depth -= 1
                cursor += 2
                if depth == 0 { return cursor }
            } else {
                cursor += 1
            }
        }
        return units.count
    }

    /// `open` is the literal's first quote; `hashes` is how many `#` a raw string's delimiters carry.
    /// A single-line literal left open ends at its line break.
    private static func endOfString(_ units: [UInt16], from open: Int, hashes: Int) -> Int {
        let multiline = starts(units, at: open, with: quote, quote, quote)
        var cursor = open + (multiline ? 3 : 1)
        while cursor < units.count {
            if units[cursor] == backslash, isRun(of: hash, count: hashes, in: units, at: cursor + 1) {
                let escaped = cursor + 1 + hashes
                cursor = escaped < units.count && units[escaped] == openParen
                    ? endOfInterpolation(units, from: escaped)
                    : escaped + 1
                continue
            }
            if multiline {
                if starts(units, at: cursor, with: quote, quote, quote), isRun(of: hash, count: hashes, in: units, at: cursor + 3) {
                    return cursor + 3 + hashes
                }
            } else {
                if units[cursor] == quote, isRun(of: hash, count: hashes, in: units, at: cursor + 1) {
                    return cursor + 1 + hashes
                }
                if units[cursor] == newline { return cursor }
            }
            cursor += 1
        }
        return units.count
    }

    /// An interpolation is code, so it may hold strings, comments and parentheses of its own.
    private static func endOfInterpolation(_ units: [UInt16], from open: Int) -> Int {
        var depth = 0
        var cursor = open
        while cursor < units.count {
            if let end = endOfCommentOrString(units, at: cursor) {
                cursor = end
                continue
            }
            if units[cursor] == openParen {
                depth += 1
            } else if units[cursor] == closeParen {
                depth -= 1
                if depth == 0 { return cursor + 1 }
            }
            cursor += 1
        }
        return units.count
    }

    private static func starts(_ units: [UInt16], at index: Int, with expected: UInt16...) -> Bool {
        index + expected.count <= units.count && Array(units[index..<(index + expected.count)]) == expected
    }

    private static func isRun(of unit: UInt16, count: Int, in units: [UInt16], at index: Int) -> Bool {
        index + count <= units.count && units[index..<(index + count)].allSatisfy { $0 == unit }
    }
}
