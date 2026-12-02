// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import NIOIMAPCore

public typealias UID = NIOIMAPCore.UID
public typealias UIDSet = NIOIMAPCore.UIDSetNonEmpty

/// A mailbox's UIDVALIDITY: the number that says which messages its UIDs refer to.
///
/// A `UID` names a message only within one mailbox, and only together with that mailbox's UIDVALIDITY. The server
/// reports it when the mailbox is selected or examined. If the server can't keep its UIDs, for example because the
/// mailbox was deleted and recreated under the same name, it gives the mailbox a new UIDVALIDITY, and every UID from
/// before then may now name a different message or none. A client that keeps UIDs to use later must keep the
/// UIDVALIDITY with them, and stop using them once it changes
/// ([RFC 9051, section 2.3.1.1](https://www.rfc-editor.org/rfc/rfc9051#section-2.3.1.1)).
public typealias UIDValidity = NIOIMAPCore.UIDValidity

extension UID: @retroactive CustomStringConvertible {

    // MARK: CustomStringConvertible
    public var description: String { debugDescription }
}

extension UIDSet {
    init(_ uid: UID) {
        self.init(range: MessageIdentifierRange(uid))
    }
}
