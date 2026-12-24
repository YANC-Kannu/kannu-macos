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

import Foundation

/// Safari keeps a cancelled or failed download in ~/Downloads as its `.download` bundle, so the user
/// can resume it, and writes the error into the bundle's Info.plist (a cancel is -999,
/// NSURLErrorCancelled). A bundle that is still there is therefore not proof of a live download.
enum SafariDownloadBundle {
    static let errorCodeKey = "DownloadEntryErrorCodeDictionaryKey"

    static func hasEnded(_ info: [String: Any]) -> Bool {
        info[errorCodeKey] != nil
    }

    /// False for anything without a readable Info.plist, which includes Chromium's `.download` files.
    static func hasEnded(at bundleURL: URL) -> Bool {
        let plistURL = bundleURL.appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: plistURL) as? [String: Any] else { return false }
        return hasEnded(info)
    }
}
