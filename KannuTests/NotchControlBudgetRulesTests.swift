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

/// The open notch's controls are counted, file by file, against the ledger in `docs/NOTCH-DESIGN.md`.
///
/// The notch filled up one reasonable control at a time. Brain's task rows, the Notes tab and the
/// Timer tab were each cleared once somebody noticed, and each time the rule that came out of it
/// covered that one surface, so the next surface grew the same clutter back. The rules now live in
/// one doc for the whole notch, and this test is their tripwire: a commit that adds a control to a
/// notch view fails here until the same commit changes that file's row in the ledger. The row is
/// where the doc's admission test gets answered, in review, rather than after the tab is full.
///
/// The doc's table is the pin. There is no second copy of the numbers in this file, so one edit
/// satisfies both and the two cannot drift (docs/REGRESSIONS.md entry 16).
///
/// What is counted is a **control site**: a place in the source that builds a control. It is a
/// proxy for what the user sees, chosen because it can be read from the source without running the
/// app. Per file, outside comments and string literals:
/// - a SwiftUI control's constructor (`Button`, `Menu`, `Toggle`, `TextField` and the rest of
///   `controlTypes`);
/// - a call to one of the notch's shared controls (`HoverButton`, `TaskDoneTick` and the rest of
///   `sharedControls`);
/// - a gesture modifier (`.onTapGesture` and the rest of `gestureModifiers`).
///
/// Not counted: what sits inside a `Menu`, a `.contextMenu`, an `.alert`, a `.confirmationDialog`,
/// an `.accessibilityRepresentation` or a `#Preview`. Those are not resting controls, so moving a
/// control into a menu lowers its file's count, which is the direction the rules push. A `Menu`
/// itself counts once. A row built in a `ForEach` counts once however many rows show, and a helper
/// called twice counts once at its definition, so the number is a floor on what is drawn.
///
/// Every file with a control site is in the ledger or in the doc's "Not counted" table with a
/// reason, so a new notch view cannot arrive unnoticed.
final class NotchControlBudgetRulesTests: XCTestCase {
    private typealias Lexer = NotchTooltipCoverageRulesTests

    static let docPath = "docs/NOTCH-DESIGN.md"
    static let agentsPath = "AGENTS.md"

    /// The doc's two tables sit between these markers, so prose around them can change freely.
    static let ledgerMarkers = (start: "<!-- ledger:start -->", end: "<!-- ledger:end -->")
    static let exemptMarkers = (start: "<!-- exempt:start -->", end: "<!-- exempt:end -->")

    /// The notch's view folders: the tooltip test's eight, and Calls, whose page is the Home tab's.
    static let scannedFolders = NotchTooltipCoverageRulesTests.scannedFolders + ["Kannu/components/Calls"]

    /// SwiftUI's controls. Each constructor is one control site.
    static let controlTypes = [
        "Button", "Menu", "Toggle", "TextField", "TextEditor", "SecureField",
        "Picker", "DatePicker", "Slider", "Stepper", "Link"
    ]

    /// The notch's own controls. Each call is one control site; a declaration is not.
    static let sharedControls = NotchTooltipCoverageRulesTests.tooltipButtons
        + NotchTooltipCoverageRulesTests.accessibilityLabelButtons
        + ["TaskDoneTick", "DurationDigitField"]

    /// Modifiers that make any view respond to a click, a press or a drag.
    static let gestureModifiers = [
        ".onTapGesture", ".onLongPressGesture", ".gesture", ".highPriorityGesture", ".simultaneousGesture"
    ]

    /// Modifiers whose content is not a resting control. Neither they nor what they hold count.
    static let uncountedContainers = [
        ".contextMenu", ".alert", ".confirmationDialog", ".accessibilityRepresentation"
    ]

    private static func read(_ path: String) throws -> String {
        try String(contentsOf: Lexer.repoRoot.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - The rules, on the real source

    func testTheLedgerMatchesTheSource() throws {
        let doc = try Self.read(Self.docPath)
        let ledger = Self.ledgerRows(in: doc)
        XCTAssertGreaterThanOrEqual(ledger.count, 15, "The ledger table was not found between its markers in \(Self.docPath).")
        let problems = Self.problems(counts: Self.controlSiteCounts(), ledger: ledger, exempt: Self.exemptRows(in: doc))
        XCTAssertEqual(
            problems, [],
            """
            The notch's control sites no longer match the ledger in \(Self.docPath).
            A control added to a notch view first has to pass that doc's admission test. If it does, \
            change its file's row in the same commit; if a control went, lower the row. A new view \
            file needs a row of its own, or a line in "Not counted" with the reason.
            """
        )
    }

    /// The rule passes vacuously if the walker looks at the wrong tree or the counter stops matching.
    func testTheScanIsNotVacuous() {
        let counts = Self.controlSiteCounts()
        XCTAssertGreaterThan(Self.sources().count, 60, "The notch scan found almost nothing — check the path, not the rule.")
        XCTAssertGreaterThan(counts.count, 25, "Almost no notch file holds a control site — check the counter, not the tree.")
        XCTAssertGreaterThanOrEqual(counts.values.reduce(0, +), 120, "Found almost no control sites — check the counter, not the tree.")
        XCTAssertNotNil(counts["Kannu/components/Notch/KannuHeader.swift"])
    }

    /// AGENTS.md sends every agent to the doc and names this test. A pointer that nothing checks
    /// goes stale without anyone noticing (docs/REGRESSIONS.md entry 16).
    func testAgentsFilePointsAtTheDocAndThisTest() throws {
        let agents = try Self.read(Self.agentsPath)
        XCTAssertTrue(agents.contains("`\(Self.docPath)`"), "\(Self.agentsPath) no longer names \(Self.docPath).")
        XCTAssertTrue(
            agents.contains("`KannuTests/NotchControlBudgetRulesTests.swift`"),
            "\(Self.agentsPath) no longer names this test."
        )
    }

    /// The parts of the doc that AGENTS.md, the `notch` spec and this test's messages send people to.
    func testTheDocKeepsTheSectionsItIsCitedFor() throws {
        let doc = try Self.read(Self.docPath)
        for heading in ["## The ladder", "## The rules", "## The admission test", "## The ledger",
                        "## Standing exceptions", "## Not counted"] {
            XCTAssertTrue(doc.contains("\n\(heading)\n"), "\(Self.docPath) lost its \"\(heading)\" section.")
        }
    }

    // MARK: - The counter (planted sources)

    func testCounterCountsEachKindOfControlOnce() {
        let planted = """
        Button(action: go) { Image(systemName: "plus") }
        Button { go() } label: { Text("Go") }
        Button("Done") { save() }
        Toggle(isOn: $on) { Text("On") }
        TextField("Name", text: $name)
        Picker("Tag", selection: $tag) { Text("All").tag(0) }
        Slider(value: $volume)
        Text("Rename").onTapGesture { rename() }
        HoverButton(icon: "shuffle", tooltip: label) { shuffle() }
        TaskDoneTick(title: title, isTicked: false) { toggle() }
        """
        XCTAssertEqual(Self.controlSites(in: planted), 10)
    }

    /// A menu is one resting control, whatever it holds. Its label is not a second one.
    func testCounterCountsAMenuOnceAndNothingInsideIt() {
        let planted = """
        Menu {
            Toggle(isOn: $local) { Text("Local") }
            Button("Show all") { showAll() }
            Picker("Tag", selection: $tag) { Text("All").tag(0) }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
        }
        Button("Outside") { run() }
        """
        XCTAssertEqual(Self.controlSites(in: planted), 2)
    }

    func testCounterSkipsContextMenusAlertsDialogsAndAccessibilityStandIns() {
        let planted = """
        Text(title)
            .contextMenu {
                Button("Copy") { copy() }
                Button("Delete", role: .destructive) { delete() }
            }
            .alert("Delete?", isPresented: $asks) {
                Button("Keep", role: .cancel) {}
                Button("Delete", role: .destructive) { delete() }
            } message: {
                Text("It cannot be undone.")
            }
            .confirmationDialog("Clear?", isPresented: $clears) {
                Button("Clear") { clear() }
            }
            .accessibilityRepresentation {
                Picker("Page", selection: $page) { Text("Tasks").tag(0) }
            }
        """
        XCTAssertEqual(Self.controlSites(in: planted), 0)
    }

    func testCounterSkipsPreviews() {
        let planted = """
        #Preview {
            Button("Preview only") {}
        }
        #Preview("Named") {
            Toggle(isOn: .constant(true)) { Text("On") }
        }
        Button("Real") { run() }
        """
        XCTAssertEqual(Self.controlSites(in: planted), 1)
    }

    /// A declaration, a type name, a comment and a string are not control sites.
    func testCounterIgnoresDeclarationsTypesCommentsAndStrings() {
        let planted = """
        private func controlButton(icon: String) -> some View { EmptyView() }
        private struct TabButton: View { var body: some View { EmptyView() } }
        let style: PlainButtonStyle = .init()
        let effect: HoverButton.PressEffect = .nudge(2)
        // Button(action: go) { } in a comment
        let note = "Button(action:) and .onTapGesture { } in a string"
        var gestureProgress: CGFloat = vm.gestureProgress
        view.buttonStyle(.plain)
        """
        XCTAssertEqual(Self.controlSites(in: planted), 0)
    }

    func testCounterCountsEveryGestureModifier() {
        let planted = """
        Text("a").onTapGesture { a() }
        Text("b").onTapGesture(count: 2) { b() }
        Text("c").onLongPressGesture { c() }
        Text("d").gesture(DragGesture().onChanged { _ in d() })
        Text("e").highPriorityGesture(TapGesture().onEnded { e() })
        Text("f").simultaneousGesture(TapGesture().onEnded { f() })
        """
        XCTAssertEqual(Self.controlSites(in: planted), 6)
    }

    // MARK: - The ledger check (planted tables)

    private static let plantedDoc = """
    ## The ledger

    <!-- ledger:start -->
    | File | Surface | Control sites |
    |---|---|---|
    | `Kannu/components/Notch/A.swift` | Header | 5 |
    | `Kannu/components/Notch/B.swift` | Timer | 2 |
    <!-- ledger:end -->

    ## Not counted

    <!-- exempt:start -->
    | File | Why it is not counted |
    |---|---|
    | `Kannu/components/Notch/P.swift` | A popover on its own dark material, opened from the header. |
    <!-- exempt:end -->
    """

    func testLedgerParserReadsBothTables() {
        let ledger = Self.ledgerRows(in: Self.plantedDoc)
        XCTAssertEqual(ledger.map(\.path), ["Kannu/components/Notch/A.swift", "Kannu/components/Notch/B.swift"])
        XCTAssertEqual(ledger.map(\.count), [5, 2])
        let exempt = Self.exemptRows(in: Self.plantedDoc)
        XCTAssertEqual(exempt.map(\.path), ["Kannu/components/Notch/P.swift"])
        XCTAssertEqual(exempt.first?.reason, "A popover on its own dark material, opened from the header.")
    }

    func testAMatchingLedgerHasNoProblems() {
        let counts = ["Kannu/components/Notch/A.swift": 5, "Kannu/components/Notch/B.swift": 2, "Kannu/components/Notch/P.swift": 9]
        XCTAssertEqual(
            Self.problems(counts: counts, ledger: Self.ledgerRows(in: Self.plantedDoc), exempt: Self.exemptRows(in: Self.plantedDoc)),
            []
        )
    }

    func testLedgerCheckCatchesAnAddedControlANewFileAndAStaleRow() {
        let ledger = Self.ledgerRows(in: Self.plantedDoc)
        let exempt = Self.exemptRows(in: Self.plantedDoc)

        // One more control in A.
        var counts = ["Kannu/components/Notch/A.swift": 6, "Kannu/components/Notch/B.swift": 2, "Kannu/components/Notch/P.swift": 9]
        XCTAssertEqual(Self.problems(counts: counts, ledger: ledger, exempt: exempt).count, 1)

        // A new view file with controls and no row.
        counts = ["Kannu/components/Notch/A.swift": 5, "Kannu/components/Notch/B.swift": 2, "Kannu/components/Notch/P.swift": 9,
                  "Kannu/components/Notch/New.swift": 1]
        XCTAssertEqual(Self.problems(counts: counts, ledger: ledger, exempt: exempt).count, 1)

        // B lost its controls, or was renamed or deleted: its row pins nothing.
        counts = ["Kannu/components/Notch/A.swift": 5, "Kannu/components/Notch/P.swift": 9]
        XCTAssertEqual(Self.problems(counts: counts, ledger: ledger, exempt: exempt).count, 1)

        // An exempt file with no control left exempts nothing.
        counts = ["Kannu/components/Notch/A.swift": 5, "Kannu/components/Notch/B.swift": 2]
        XCTAssertEqual(Self.problems(counts: counts, ledger: ledger, exempt: exempt).count, 1)
    }

    func testLedgerCheckCatchesABadRow() {
        let counts = ["Kannu/components/Notch/A.swift": 5]
        // No number in the last cell.
        XCTAssertEqual(Self.problems(counts: counts, ledger: [("Kannu/components/Notch/A.swift", nil)], exempt: []).count, 1)
        // The same file twice.
        XCTAssertEqual(
            Self.problems(counts: counts, ledger: [("Kannu/components/Notch/A.swift", 5), ("Kannu/components/Notch/A.swift", 5)], exempt: []).count,
            1
        )
        // Counted and exempt at once.
        XCTAssertEqual(
            Self.problems(counts: counts, ledger: [("Kannu/components/Notch/A.swift", 5)],
                          exempt: [("Kannu/components/Notch/A.swift", "A reason long enough to pass the length check.")]).count,
            1
        )
        // An exemption with no real reason.
        XCTAssertEqual(Self.problems(counts: counts, ledger: [], exempt: [("Kannu/components/Notch/A.swift", "Popover.")]).count, 1)
    }
}

// MARK: - Counting

extension NotchControlBudgetRulesTests {

    /// Every Swift file under the notch's view folders, keyed by repo-relative path.
    static func sources() -> [String: String] {
        Lexer.notchSources(in: scannedFolders)
    }

    /// The control sites in each notch file that has any.
    static func controlSiteCounts() -> [String: Int] {
        sources().mapValues(controlSites(in:)).filter { $0.value > 0 }
    }

    /// How many control sites `source` holds (the class comment says what one is).
    static func controlSites(in source: String) -> Int {
        let code = Lexer.code(source)
        let skipped = skippedRanges(in: code)
        func isCounted(_ offset: Int) -> Bool { !skipped.contains { $0.contains(offset) } }

        var sites = 0
        for name in controlTypes + sharedControls {
            for offset in Lexer.wordOffsets(of: name, in: code) where isCounted(offset) {
                guard isCall(code, nameEnd: offset + name.utf8.count),
                      Lexer.precedingWord(code, before: offset) != "func" else { continue }
                sites += 1
            }
        }
        for name in gestureModifiers {
            for offset in Lexer.wordOffsets(of: name, in: code) where isCounted(offset) {
                if isCall(code, nameEnd: offset + name.utf8.count) { sites += 1 }
            }
        }
        return sites
    }

    /// The name is used as a call: an argument list or a trailing closure follows it on its line.
    /// `struct TabButton: View` and `HoverButton.PressEffect` are not calls.
    static func isCall(_ code: [UInt8], nameEnd: Int) -> Bool {
        let next = Lexer.skipSpace(code, from: nameEnd, newlines: false)
        return next < code.count && (code[next] == .openParen || code[next] == .openBrace)
    }

    /// Where the call whose name ends at `nameEnd` ends: after its argument list, its trailing
    /// closure and any labeled closures that follow (`label: { … }`, `message: { … }`).
    static func callEnd(_ code: [UInt8], nameEnd: Int) -> Int {
        var end = nameEnd
        var next = Lexer.skipSpace(code, from: end, newlines: false)
        if next < code.count, code[next] == .openParen, let close = Lexer.matchClose(code, open: next) {
            end = close + 1
            next = Lexer.skipSpace(code, from: end, newlines: false)
        }
        if next < code.count, code[next] == .openBrace, let close = Lexer.matchClose(code, open: next) {
            end = Lexer.labeledClosures(code, after: close + 1).end
        }
        return end
    }

    /// The parts of a file whose controls are not resting controls: a menu's content and label,
    /// the uncounted containers whole, and previews.
    static func skippedRanges(in code: [UInt8]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        // A menu counts once, so the range starts after its name.
        for offset in Lexer.wordOffsets(of: "Menu", in: code) {
            let nameEnd = offset + "Menu".utf8.count
            guard isCall(code, nameEnd: nameEnd) else { continue }
            ranges.append(nameEnd..<callEnd(code, nameEnd: nameEnd))
        }
        for name in uncountedContainers {
            for offset in Lexer.wordOffsets(of: name, in: code) {
                let nameEnd = offset + name.utf8.count
                guard isCall(code, nameEnd: nameEnd) else { continue }
                ranges.append(offset..<callEnd(code, nameEnd: nameEnd))
            }
        }
        // `#Preview { … }` and `#Preview("Name") { … }`.
        for offset in Lexer.wordOffsets(of: "Preview", in: code) where offset > 0 && code[offset - 1] == .hash {
            let nameEnd = offset + "Preview".utf8.count
            ranges.append(offset..<callEnd(code, nameEnd: nameEnd))
        }
        return ranges
    }
}

// MARK: - The ledger

extension NotchControlBudgetRulesTests {

    /// The cells of each table row between `markers` whose first cell is a path in backticks, so
    /// the header and the separator row are left out.
    static func tableRows(in doc: String, between markers: (start: String, end: String)) -> [[String]] {
        guard let start = doc.range(of: markers.start),
              let end = doc.range(of: markers.end, range: start.upperBound..<doc.endIndex) else { return [] }
        return doc[start.upperBound..<end.lowerBound].split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("|") else { return nil }
            var cells = trimmed.dropFirst().split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.last == "" { cells.removeLast() }
            guard let first = cells.first, first.hasPrefix("`"), first.hasSuffix("`"), first.count > 2 else { return nil }
            cells[0] = String(first.dropFirst().dropLast())
            return cells
        }
    }

    /// The ledger's rows: a file and the control sites it may hold. The count is nil when the
    /// row's last cell is not a number.
    static func ledgerRows(in doc: String) -> [(path: String, count: Int?)] {
        tableRows(in: doc, between: ledgerMarkers).map { ($0[0], $0.count > 1 ? Int($0[$0.count - 1]) : nil) }
    }

    /// The "Not counted" rows: a file and the reason it is left out.
    static func exemptRows(in doc: String) -> [(path: String, reason: String)] {
        tableRows(in: doc, between: exemptMarkers).map { ($0[0], $0.count > 1 ? $0[1] : "") }
    }

    /// Everything wrong between the source's counts and the doc's two tables, one line each.
    static func problems(
        counts: [String: Int],
        ledger: [(path: String, count: Int?)],
        exempt: [(path: String, reason: String)]
    ) -> [String] {
        var problems: [String] = []
        var seen: Set<String> = []
        let exemptPaths = Set(exempt.map(\.path))

        for row in ledger {
            if !seen.insert(row.path).inserted {
                problems.append("\(row.path) has two ledger rows.")
                continue
            }
            if exemptPaths.contains(row.path) {
                problems.append("\(row.path) is in the ledger and in \"Not counted\". Keep one.")
                continue
            }
            guard let pinned = row.count else {
                problems.append("\(row.path): the row's last cell is not a number.")
                continue
            }
            guard let found = counts[row.path] else {
                problems.append("\(row.path) has a ledger row but no control site (renamed, deleted or emptied). Remove the row.")
                continue
            }
            if found != pinned {
                problems.append("\(row.path) holds \(found) control sites; its ledger row says \(pinned).")
            }
        }
        for row in exempt {
            if row.reason.count <= 20 {
                problems.append("\(row.path) is in \"Not counted\" without a real reason.")
            } else if counts[row.path] == nil {
                problems.append("\(row.path) is in \"Not counted\" but holds no control site. Remove the line.")
            }
        }
        for (path, found) in counts where !seen.contains(path) && !exemptPaths.contains(path) {
            problems.append("\(path) holds \(found) control sites and has no ledger row.")
        }
        return problems.sorted()
    }
}

private extension UInt8 {
    static let hash = UInt8(ascii: "#")
    static let openParen = UInt8(ascii: "(")
    static let openBrace = UInt8(ascii: "{")
}
