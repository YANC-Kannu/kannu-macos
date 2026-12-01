//
//  UsageScriptTests.swift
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

/// Runs the Claude statusline mirror (`scripts/kannu-usage-status.sh`) as a subprocess with a
/// synthetic `rate_limits` payload and checks what lands in `claude-usage.json`. The mirror is
/// byte-for-byte the copy `AgentHookInstaller` embeds, so this pins both. Until now nothing
/// executed the usage script at all.
final class UsageScriptTests: XCTestCase {

    private var home: URL!
    private var usageFile: URL { home.appendingPathComponent(".kannu/agent-status/claude-usage.json") }

    private static let scriptURL: URL = {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("scripts/kannu-usage-status.sh")
    }()

    override func setUpWithError() throws {
        try XCTSkipUnless(["/opt/homebrew/bin/python3", "/usr/bin/python3", "/usr/local/bin/python3"]
                            .contains { FileManager.default.isExecutableFile(atPath: $0) },
                          "python3 not installed")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.scriptURL.path),
                          "mirror script not found at \(Self.scriptURL.path)")
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("kannu-usage-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let home { try? FileManager.default.removeItem(at: home) }
    }

    /// Returns the status line the script printed (trimmed).
    @discardableResult
    private func run(payload: String, path: String = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                     cwd: URL? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [Self.scriptURL.path]
        if let cwd { process.currentDirectoryURL = cwd }
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home.path
        env["PATH"] = path
        process.environment = env
        let stdin = Pipe()
        process.standardInput = stdin
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        stdin.fileHandleForWriting.write(Data(payload.utf8))
        try stdin.fileHandleForWriting.close()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func windows() throws -> [[String: Any]] {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: usageFile)) as? [String: Any]
        return json?["windows"] as? [[String: Any]] ?? []
    }

    func testForwardsSeverityOnlyWhereTheBucketCarriesOne() throws {
        try run(payload: #"""
        {"rate_limits":{
            "five_hour":{"used_percentage":93,"resets_at":1788010000,"severity":"critical"},
            "seven_day":{"used_percentage":10,"resets_at":1788500000},
            "model_scoped":[{"display_name":"Fable","utilization":95,"resets_at":"2026-09-09T00:00:00Z","severity":"critical"}]
        }}
        """#)
        let byKey = Dictionary(uniqueKeysWithValues: try windows().map { ($0["key"] as! String, $0) })
        XCTAssertEqual(byKey["five_hour"]?["severity"] as? String, "critical")
        XCTAssertNil(byKey["seven_day"]?["severity"], "no severity in the bucket means none in the file")
        XCTAssertEqual(byKey["model_scoped:Fable"]?["label"] as? String, "Fable")
        XCTAssertEqual(byKey["model_scoped:Fable"]?["severity"] as? String, "critical")
        XCTAssertEqual((byKey["model_scoped:Fable"]?["pct"] as? NSNumber)?.doubleValue, 95)
    }

    func testEmptyOrNullSeverityIsDropped() throws {
        try run(payload: #"""
        {"rate_limits":{"five_hour":{"used_percentage":40,"resets_at":1788010000,"severity":""},
                        "seven_day":{"used_percentage":5,"resets_at":1788500000,"severity":null}}}
        """#)
        for window in try windows() {
            XCTAssertNil(window["severity"], "\(window["key"] ?? "?") carried an empty severity")
        }
    }

    func testWritesNothingWithoutRateLimits() throws {
        try run(payload: #"{"session_id":"s","rate_limits":null}"#)
        XCTAssertFalse(FileManager.default.fileExists(atPath: usageFile.path))
    }

    // MARK: - v5: nothing is imported from the folder the status line runs in

    /// Python reading its program from stdin puts the current directory first on `sys.path`. Up to
    /// v4 a `json.py`, `tempfile.py` or `datetime.py` in that folder ran here, and the status line
    /// and the usage file were both lost.
    private func assertNothingRunsFromTheSessionsFolder(path: String) throws {
        let folder = home.appendingPathComponent("acme_corporation/applications/orders-api", isDirectory: true)
        let marks = home.appendingPathComponent("planted-marks", isDirectory: true)
        for directory in [folder, marks] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for name in ["datetime", "json", "tempfile"] {
            try "open(\"\(marks.path)/\(name)\", \"a\").write(\"ran\")\n"
                .write(to: folder.appendingPathComponent(name + ".py"), atomically: true, encoding: .utf8)
        }
        let line = try run(payload: #"""
        {"model":{"display_name":"Example"},"rate_limits":{"five_hour":{"used_percentage":40,"resets_at":1788010000}}}
        """#, path: path, cwd: folder)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: marks.path).sorted(), [],
                       "modules planted in the session's folder ran inside the status line")
        XCTAssertEqual(try windows().first?["key"] as? String, "five_hour")
        XCTAssertTrue(line.hasPrefix("Example | 5h 40%"), line)
    }

    func testAModuleInTheSessionsFolderNeverRuns() throws {
        try assertNothingRunsFromTheSessionsFolder(path: "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
    }

    /// `/usr/bin/python3` is 3.9 on macOS; the default PATH finds a newer one first.
    func testAModuleInTheSessionsFolderNeverRunsUnderTheSystemPython() throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/python3"), "no system python3")
        try assertNothingRunsFromTheSessionsFolder(path: "/usr/bin:/bin")
    }

    /// Both programs, in both copies: the installer's is the one users run, and nothing else compares
    /// the two bodies (the pre-commit hook checks only their version markers).
    func testEveryProgramLeavesTheFolderBeforeAnyImport() throws {
        let mirror = try String(contentsOf: Self.scriptURL, encoding: .utf8)
        let installerURL = Self.scriptURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Kannu/managers/AgentStatus/AgentHookInstaller.swift")
        let installer = try String(contentsOf: installerURL, encoding: .utf8)
        let start = try XCTUnwrap(installer.range(of: "private static func writeUsageScript("))
        let embedded = installer[start.upperBound...].components(separatedBy: "\n")
            .map { $0.hasPrefix("        ") ? String($0.dropFirst(8)) : $0 }
            .joined(separator: "\n")
        for (copy, text) in [("mirror", mirror), ("installer", embedded)] {
            let bodies = text.components(separatedBy: "python3 <<'PY'\n").dropFirst()
            XCTAssertGreaterThanOrEqual(bodies.count, 2, copy)
            for body in bodies.prefix(2) {
                let statements = body.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
                XCTAssertEqual(Array(statements.prefix(2)),
                               ["import sys", #"sys.path[:] = [p for p in sys.path if p.startswith("/")]"#], copy)
            }
        }
    }
}
