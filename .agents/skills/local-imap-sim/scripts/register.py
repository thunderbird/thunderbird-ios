#!/usr/bin/env python3
"""Drive the Thunderbird iOS onboarding in a booted simulator with idb and register a local IMAP account.

Usage: UDID=<simulator udid> register.py [email] [name] [password] [expected inbox subject]
Needs idb_companion running for the simulator and `idb connect localhost <port>` done once.
Exit code 0 only if the expected subject shows up in the inbox.
"""
import json, os, subprocess, sys, time

U = os.environ["UDID"]
EMAIL, NAME, PASSWORD, SUBJECT = (sys.argv[1:] + [None] * 4)[:4]
EMAIL, NAME = EMAIL or "alice@localhost", NAME or "Alice"
PASSWORD, SUBJECT = PASSWORD or "password", SUBJECT or "Hello from GreenMail"


def tree():
    for attempt in range(5):  # the accessibility service sometimes times out while a system alert is up
        try:
            return json.loads(subprocess.check_output(["idb", "ui", "describe-all", "--udid", U], stderr=subprocess.DEVNULL))
        except subprocess.CalledProcessError:
            time.sleep(1)
    sys.exit("idb describe-all keeps failing: is idb_companion running and connected?")


def idb(*args):
    subprocess.check_call(["idb", "ui", *args, "--udid", U], stdout=subprocess.DEVNULL)


def find(pred):
    return next((e for e in tree() if pred(e)), None)


def center(e):
    f = e["frame"]
    return str(int(f["x"] + f["width"] / 2)), str(int(f["y"] + f["height"] / 2))


def tap(label, optional=False, prefix=False):
    e = find(lambda e: (e.get("AXLabel") or "").startswith(label) if prefix else e.get("AXLabel") == label)
    if not e:
        if optional:
            return False
        sys.exit(f"missing button: {label}")
    idb("tap", *center(e))
    time.sleep(1)
    return True


def field(placeholder, text, clear=False):
    # A password left in the keychain by an earlier run (it survives uninstall) is prefilled as dots.
    e = find(lambda e: e.get("role") == "AXTextField" and (e.get("AXValue") == placeholder or (placeholder == "Password" and (e.get("AXValue") or "").startswith("•"))))
    if not e:
        sys.exit(f"missing field: {placeholder}")
    idb("tap", *center(e))
    time.sleep(0.8)
    if clear:  # prefilled ports: backspace and forward-delete
        for _ in range(12):
            idb("key", "42")
            idb("key", "76")
    idb("text", text)
    time.sleep(0.3)
    tap("return", optional=True)  # hide the keyboard so the sheet stops scrolling


tap("Get started")
tap("Continue", optional=True)  # typing-tip popup
# Email and name go on the first screen: the manual form copies them from here (#601).
field("your.email@example.com", EMAIL)
field("Pat Example", NAME)
tap("Manual Account Setup")
field("imap.example.com", "localhost")
field("993", "3143", clear=True)
field("smtp.example.com", "localhost")
field("587", "3025", clear=True)
tap("Authentication Type,", prefix=True)
tap("Password")
field("Password", PASSWORD, clear=True)
save = find(lambda e: e.get("AXLabel") == "Save")
if save and save["frame"]["y"] + save["frame"]["height"] < 900:
    tap("Save")
else:  # the Save button can be below the visible area; the toolbar's blue check (not in the tree) does the same
    idb("tap", "398", "104")
    time.sleep(1)

for _ in range(20):  # wait for the first fetch
    time.sleep(1)
    tap("Not Now", optional=True)  # iOS "Save Password?" prompt
    if find(lambda e: SUBJECT in (e.get("AXLabel") or "")):
        print(f"OK: inbox lists {SUBJECT!r}")
        sys.exit(0)
    err = find(lambda e: e.get("AXLabel") == "Error")
    if err:
        msg = find(lambda e: e.get("role") == "AXStaticText" and e.get("AXLabel") not in ("Error", None))
        sys.exit(f"FAIL: alert: {msg and msg.get('AXLabel')}")
sys.exit(f"FAIL: {SUBJECT!r} not in the inbox")
