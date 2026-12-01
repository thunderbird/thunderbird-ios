---
name: local-imap-sim
description: Start a local GreenMail IMAP/SMTP server, seed a test email, run the Thunderbird iOS app in the simulator, and register a throwaway account (alice@localhost) through the manual-configuration flow. Use when asked to test against a local mail server, reproduce inbox behavior with real mail, or sign in with a temp/local email address.
---

# Local IMAP server + simulator account

Background and plans: `notes/imap-integration-tests.md`. The whole flow below was run end to end on 2026-11-09 (iOS 27.0,
GreenMail 2.1.15) and ends with `scripts/register.py` exiting 0.

## Blockers to check first

1. **Plain IMAP.** Fixed on `main` by PR 678 (merge `3f2a840`, 2026-11-24): the TLS handler is only added when
   `connectionSecurity` isn't `.none`, so the app can talk to GreenMail's plain port 3143. A branch cut before that
   merge still wraps IMAP in TLS and can't: rebase it first (check with `git merge-base --is-ancestor 3f2a840 HEAD`).
   The TLS port (3993) uses a self-signed certificate the app will reject.
2. **Build.** Do **not** pass `CODE_SIGNING_ALLOWED=NO`: without the entitlements the app's permanent `URLCredentialStorage` writes
   silently fail, so the saved password is never found ("Authentication credential not found"). Build the **workspace** (`Thunderbird.xcworkspace`), as CI does. Building `Thunderbird.xcodeproj` directly
   resolves a different swift-nio-imap revision and fails with `type 'Command' has no member 'Tag'` (verified 2026-11-09).
3. **Toolchain.** The Command Line Tools are selected, so `simctl` is missing. Use
   `export DEVELOPER_DIR=/Applications/Xcode-27.1.0.app/Contents/Developer` (check the Xcode version with `ls /Applications`).
4. **Docker.** Docker here is Colima; `docker` fails until `colima start` has run.

## 1. Server (verified 2026-11-09, GreenMail 2.1.15, Colima)

```sh
colima start   # if `docker ps` can't connect
docker run -d --rm --name greenmail \
  -p 127.0.0.1:3025:3025 -p 127.0.0.1:3143:3143 -p 127.0.0.1:3465:3465 -p 127.0.0.1:3993:3993 -p 127.0.0.1:8080:8080 \
  -e GREENMAIL_OPTS='-Dgreenmail.setup.test.all -Dgreenmail.hostname=0.0.0.0 -Dgreenmail.auth.disabled' \
  greenmail/standalone
```

Keep the ports bound to `127.0.0.1`: auth is disabled, so anything else is an open mail server.

Wait for the REST API before seeding. Don't poll the mail ports with `nc`: Docker's port proxy accepts connections
before GreenMail is up, and the first seed then fails (use `curl -sS` so the failure shows):

```sh
until curl -sf localhost:8080/api/user >/dev/null; do sleep 1; done
```

## 2. Seed a message

Write a CRLF `message.eml` to a scratch dir (not the repo) with `From`, `To: alice@localhost`, `Subject: Hello from GreenMail`,
`Date`, and a body, then:

```sh
curl -sS --url smtp://localhost:3025 --mail-from sender@localhost --mail-rcpt alice@localhost -T message.eml
curl localhost:8080/api/user/alice@localhost/messages/   # confirm it arrived
```

`/api/user` lists `alice@localhost` once the message is delivered. Seed **before** launching the app: the inbox fetches once on appear and on pull to refresh.

## 3. Run the app (build, install and launch verified 2026-11-09)

Use the iOS 27 simulator that is already booted (`xcrun simctl list devices booted`) rather than booting another
device. Pass its UDID explicitly. Installing replaces any Thunderbird build already on it, and `uninstall` deletes
that app's data, so tell the user before doing either. If nothing is booted, boot an iOS 27 device from
`xcrun simctl list devices available`.

```sh
export DEVELOPER_DIR=/Applications/Xcode-27.1.0.app/Contents/Developer
U=<simulator udid>
xcodebuild -workspace Thunderbird.xcworkspace -scheme Thunderbird -destination "platform=iOS Simulator,id=$U" \
  -derivedDataPath /tmp/tb-dd -disableAutomaticPackageResolution -quiet build
xcrun simctl install $U /tmp/tb-dd/Build/Products/Debug-iphonesimulator/Thunderbird.app
xcrun simctl launch $U net.thunderbird.ios
xcrun simctl io $U screenshot /tmp/shot.png
```

If the build stops at `Could not resolve package dependencies` with a `Package.swift` that "doesn't exist in file
system" under the derived data path, macOS has cleaned part of `/tmp/tb-dd` out. Build into a new
`-derivedDataPath` (for example `/tmp/tb-dd-<branch>`) and install from there; a clean build takes several minutes
(seen 2026-11-24).

A fresh install opens the Welcome screen with a **Get started** button (verified on iPhone 18 Pro Max, iOS 27.0). On `main` the inbox shows the built-in sample emails (Sender1 / "Email one", ...) whenever the account has no mail, so
"an inbox appears" proves nothing. Assert on the seeded subject, which is in no sample data.

Accounts persist in `Documents/Accounts.json` and passwords in `URLCredentialStorage`, so for a clean start use
`xcrun simctl uninstall $U net.thunderbird.ios` first. There is no reset launch argument yet.

## 4. Register the account

Start the idb helper once per simulator boot, then run the bundled driver (setup for idb is below):

```sh
export PATH=$HOME/.local/bin:$PATH
export DEVELOPER_DIR=/Applications/Xcode-27.1.0.app/Contents/Developer   # idb_companion exits with "Xcode is required" without it
idb_companion --udid $U >/tmp/companion.log 2>&1 &   # note the port in the log, normally 10882
sleep 4; idb connect localhost 10882
UDID=$U python3 .agents/skills/local-imap-sim/scripts/register.py   # args: email name password expected-subject
```

`scripts/register.py` taps through Welcome -> Add Account (email and name) -> Manual Account Setup -> IMAP `localhost:3143`,
SMTP `localhost:3025`, security None, password auth -> Save, then waits up to 20 s for the seeded subject to appear in
the inbox. It exits 0 on success; on failure it prints the alert text (e.g. "IMAP: Authentication credential not found").
It also dismisses the typing-tip popup and iOS's "Save Password?" prompt.

Why the flow is shaped this way:
- The email and name go on the **first** Add Account screen: the manual form copies them from there (#601). Typing the
  email only in the manual form loses the password (audit item 1).
- There is no username field; the email address is the login, and the seeded recipient must equal it exactly (GreenMail
  silently creates an empty mailbox for any other name; check `curl localhost:8080/api/user`).
- The "Use SSL/TLS" picker already reads "None". Do not use Settings > Add Account: it is a different flow (`ManualAccount`).
- A password saved by an earlier run **survives uninstall** (simulator keychain) and comes back prefilled; the script
  replaces it.
- The Save button can sit below the visible area, so the script taps the toolbar's blue check instead.
- The sheet scrolls when the keyboard opens, so the script re-reads the accessibility tree before every tap.

Setting up idb (one time): `brew tap facebook/fb && brew trust --formula facebook/fb/idb-companion && brew install idb-companion pipx && pipx install fb-idb`.
Manual driving: `idb ui describe-all --udid $U` (JSON tree, frames in points), `idb ui tap --udid $U <x> <y>`,
`idb ui text --udid $U "<text>"`, `idb ui key --udid $U 42` (backspace) and `76` (forward delete). If idb reports
the simulator is "Shutdown", boot it again (it happened once mid-run) and restart the companion.

**On a branch without PR 678** the app connects, but GreenMail logs `ProtocolException: End of stream` (a TLS handshake sent to the
plain port) and the inbox keeps showing the sample emails with no error, so `scripts/register.py` fails.
The empty-inbox state shows a raw `inbox_empty` string (missing localization key).

## 5. Clean up

```sh
docker stop greenmail
xcrun simctl shutdown $U   # only if you booted it yourself
pkill -f "idb_companion --udid"
```
