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

    /// The source with `//` comments removed, so a comment may name a modifier.
    private static func code(_ source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).components(separatedBy: "//")[0] }
            .joined(separator: "\n")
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
    /// Nil when the braces never balance.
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
    /// anywhere else in the file, a result thrown away, or a check after the spring does not count.
    static func closureGuardsItsSpring(_ code: String, from hoverOffset: Int) -> Bool {
        guard let closure = hoverClosure(code, from: hoverOffset) else { return false }
        guard let check = offsets(of: #"guard\s+let\s+\w+\s*=\s*ParallaxOffset\.target\s*\("#, in: closure).min() else { return false }
        let firstSpring = offsets(of: #"withAnimation\s*\("#, in: closure).min() ?? Int.max
        return check < firstSpring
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
}
