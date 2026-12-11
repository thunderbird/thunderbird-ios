// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Extends `Locale` with  an accessor for the devices configured preferred languages.
extension Locale {

    /// Generate a weighted `Accept-Language` HTTP request header matching the device's configured locales. The list is limited to the first five preferred languages and includes a wildcard fallback.
    /// JMAP services _should_ [localize user-facing strings](https://jmap.io/spec/rfc8620/#section-3.8) according to  header value.
    /// 
    /// - Returns: A header value suitable for the `Accept-Language` HTTP header.
    public static func acceptedLanguages() -> String {
        var languages: [String] = []
        for (index, language) in preferredLanguages.prefix(5).enumerated() {
            languages.append("\(language)\(index > 0 ? ";q=0.\(10 - index)" : "")")
        }
        languages.append("*;q=0.5")
        return languages.joined(separator: ", ")
    }
}
