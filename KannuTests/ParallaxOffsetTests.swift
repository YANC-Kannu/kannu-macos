//
//  ParallaxOffsetTests.swift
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

/// Pins the album art's tilt maths, and the floor under which a pointer move starts no new spring
/// (docs/REGRESSIONS.md, entry 26).
final class ParallaxOffsetTests: XCTestCase {

    private let size = CGSize(width: 200, height: 100)

    func testTheCentreIsFlatAndTheEdgesAreFull() throws {
        let centre = try XCTUnwrap(ParallaxOffset.offset(for: CGPoint(x: 100, y: 50), in: size))
        XCTAssertEqual(centre.width, 0, accuracy: 1e-9)
        XCTAssertEqual(centre.height, 0, accuracy: 1e-9)

        let topLeft = try XCTUnwrap(ParallaxOffset.offset(for: .zero, in: size))
        XCTAssertEqual(topLeft.width, -1, accuracy: 1e-9)
        XCTAssertEqual(topLeft.height, -1, accuracy: 1e-9)

        let bottomRight = try XCTUnwrap(ParallaxOffset.offset(for: CGPoint(x: 200, y: 100), in: size))
        XCTAssertEqual(bottomRight.width, 1, accuracy: 1e-9)
        XCTAssertEqual(bottomRight.height, 1, accuracy: 1e-9)
    }

    func testEachAxisIsMeasuredAgainstItsOwnSide() throws {
        let quarter = try XCTUnwrap(ParallaxOffset.offset(for: CGPoint(x: 50, y: 75), in: size))
        XCTAssertEqual(quarter.width, -0.5, accuracy: 1e-9)
        XCTAssertEqual(quarter.height, 0.5, accuracy: 1e-9)
    }

    func testAViewWithNoSizeYetGivesNoOffset() {
        XCTAssertNil(ParallaxOffset.offset(for: CGPoint(x: 10, y: 10), in: .zero))
        XCTAssertNil(ParallaxOffset.offset(for: CGPoint(x: 10, y: 10), in: CGSize(width: 200, height: 0)))
        XCTAssertNil(ParallaxOffset.offset(for: CGPoint(x: 10, y: 10), in: CGSize(width: 0, height: 100)))
    }

    /// The loop this entry fixed kept re-aiming the spring at values a rounding error apart.
    func testAChangeUnderTheFloorStartsNoSpring() {
        let current = CGSize(width: 0.4, height: -0.2)
        XCTAssertFalse(ParallaxOffset.isWorthUpdating(from: current, to: current))
        XCTAssertFalse(ParallaxOffset.isWorthUpdating(from: current, to: CGSize(width: 0.4 + 1e-12, height: -0.2 - 1e-12)))
        XCTAssertFalse(ParallaxOffset.isWorthUpdating(from: current, to: CGSize(width: 0.409, height: -0.191)))
    }

    func testAChangeAtTheFloorOnEitherAxisStartsOne() {
        let current = CGSize(width: 0.4, height: -0.2)
        XCTAssertTrue(ParallaxOffset.isWorthUpdating(from: current, to: CGSize(width: 0.42, height: -0.2)))
        XCTAssertTrue(ParallaxOffset.isWorthUpdating(from: current, to: CGSize(width: 0.4, height: -0.22)))
        XCTAssertTrue(ParallaxOffset.isWorthUpdating(from: current, to: CGSize(width: 0.38, height: -0.18)))
    }

    /// One pixel of pointer travel on the open notch's art (about 50 pt across) clears the floor, so a
    /// moving pointer still tilts the art smoothly.
    func testOnePointOfTravelOnSmallArtClearsTheFloor() throws {
        let art = CGSize(width: 50, height: 50)
        let a = try XCTUnwrap(ParallaxOffset.offset(for: CGPoint(x: 20, y: 20), in: art))
        let b = try XCTUnwrap(ParallaxOffset.offset(for: CGPoint(x: 21, y: 20), in: art))
        XCTAssertTrue(ParallaxOffset.isWorthUpdating(from: a, to: b))
    }

    // MARK: - The hover's decision

    func testTheFirstHoverAlwaysSprings() throws {
        let at = try XCTUnwrap(ParallaxOffset.target(for: CGPoint(x: 100, y: 50), in: size, from: .zero, isHovering: false))
        XCTAssertEqual(at.width, 0, accuracy: 1e-9)
        XCTAssertEqual(at.height, 0, accuracy: 1e-9)
    }

    func testAHoverUnderTheFloorWhileTiltedStartsNoSpring() {
        let current = CGSize(width: 0, height: 0)
        XCTAssertNil(ParallaxOffset.target(for: CGPoint(x: 100.5, y: 50.2), in: size, from: current, isHovering: true))
    }

    func testAHoverPastTheFloorWhileTiltedSpringsToTheNewOffset() throws {
        let next = try XCTUnwrap(ParallaxOffset.target(for: CGPoint(x: 150, y: 25), in: size, from: .zero, isHovering: true))
        XCTAssertEqual(next.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(next.height, -0.5, accuracy: 1e-9)
    }

    func testAViewWithNoSizeYetStartsNoSpring() {
        XCTAssertNil(ParallaxOffset.target(for: CGPoint(x: 10, y: 10), in: .zero, from: .zero, isHovering: false))
    }
}
