//
//  TranscriptListingInvalidationTests.swift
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

import CoreServices
import XCTest

/// The FSEvents flags the transcript listing reads are CoreServices' own. What each event does to
/// the listing (an append, a new, removed or renamed transcript, a hook write, lost events) is now
/// `RecentFileIndexTests`: since 2026-12-18 the listing follows the reported paths instead of
/// dropping a cached list (docs/REGRESSIONS.md entry 11).
final class TranscriptListingInvalidationTests: XCTestCase {
    typealias R = TranscriptListingInvalidation

    func testFlagValuesMatchCoreServices() {
        XCTAssertEqual(R.mustScanSubDirs, UInt32(kFSEventStreamEventFlagMustScanSubDirs))
        XCTAssertEqual(R.userDropped, UInt32(kFSEventStreamEventFlagUserDropped))
        XCTAssertEqual(R.kernelDropped, UInt32(kFSEventStreamEventFlagKernelDropped))
        XCTAssertEqual(R.rootChanged, UInt32(kFSEventStreamEventFlagRootChanged))
        XCTAssertEqual(R.itemCreated, UInt32(kFSEventStreamEventFlagItemCreated))
        XCTAssertEqual(R.itemRemoved, UInt32(kFSEventStreamEventFlagItemRemoved))
        XCTAssertEqual(R.itemRenamed, UInt32(kFSEventStreamEventFlagItemRenamed))
    }
}
