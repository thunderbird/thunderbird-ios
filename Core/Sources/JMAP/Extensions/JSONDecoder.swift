// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// Extends `JSONDecoder` to allow initialization from different decoding strategies.
/// https://jmap.io/spec/rfc8620/#section-1.4
extension JSONDecoder {

    /// Creates a decoder with the provided date decoding strategy.
    /// - Parameter decodingStrategy: The date decoding strategy to apply (e.g., `.iso8601`).
    convenience init(date decodingStrategy: DateDecodingStrategy) {
        self.init()
        dateDecodingStrategy = decodingStrategy
    }
}
