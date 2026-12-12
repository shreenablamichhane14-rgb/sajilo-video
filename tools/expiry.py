"""When does the free signature of the app on the connected iPhone run out?

A free Apple ID signs an app for 7 days. The end date is written inside the provisioning profile that
Apple signed, so nothing on the phone can move it: only a new install (or Sideloadly's own automatic
renewal, which is a new install done by its background helper) gives 7 fresh days.

This script reads the profiles from the phone and prints, for the app and for its test runner, when the
newest profile was made and when it ends, in this PC's time zone. It prints no device or account
identifiers.

  python tools/expiry.py             # exit 0: more than 48 hours left, 1: less, 2: nothing found
  python tools/expiry.py --all       # every profile of this app that is still on the phone

Needs pymobiledevice3 and the iPhone on the cable (or reachable over Wi-Fi) and trusted.
"""
from __future__ import annotations

import argparse
import datetime
import os
import plistlib
import subprocess
import sys
import tempfile

APP_ID = "com.shreehub.sajilo"
RUNNER_MARK = "uitests.xctrunner"


def read_profiles() -> list[dict]:
    """Every provisioning profile on the phone, as the plist that sits inside its signed envelope."""
    found: list[dict] = []
    with tempfile.TemporaryDirectory(prefix="sajilo-profiles-") as folder:
        env = dict(os.environ, MSYS_NO_PATHCONV="1", PYTHONUTF8="1")
        done = subprocess.run([sys.executable, "-m", "pymobiledevice3", "provision", "dump", folder],
                              capture_output=True, text=True, encoding="utf-8", errors="replace",
                              env=env, timeout=120)
        if done.returncode != 0:
            last = (done.stderr or done.stdout).strip().splitlines()[-1:] or ["no output"]
            raise RuntimeError("the phone did not answer: " + last[0][:160])
        for name in os.listdir(folder):
            with open(os.path.join(folder, name), "rb") as handle:
                raw = handle.read()
            start = raw.find(b"<?xml")
            end = raw.find(b"</plist>")
            if start < 0 or end < 0:
                continue
            try:
                found.append(plistlib.loads(raw[start:end + len(b"</plist>")]))
            except Exception:  # noqa: BLE001 - one unreadable profile must not hide the others
                continue
    return found


def local(stamp: datetime.datetime) -> datetime.datetime:
    """plistlib gives UTC without a zone; this is the same moment on this PC's clock."""
    return stamp.replace(tzinfo=datetime.timezone.utc).astimezone()


def main() -> int:
    parser = argparse.ArgumentParser(description="Print when the app's free signature on the iPhone runs out.")
    parser.add_argument("--all", action="store_true", help="list every profile of this app, not only the newest")
    args = parser.parse_args()

    try:
        profiles = read_profiles()
    except (RuntimeError, subprocess.TimeoutExpired, OSError) as problem:
        print(problem)
        return 2

    mine: dict[str, list[dict]] = {"app": [], "test runner": []}
    for profile in profiles:
        identifier = str((profile.get("Entitlements") or {}).get("application-identifier", ""))
        if APP_ID not in identifier:
            continue
        if not isinstance(profile.get("ExpirationDate"), datetime.datetime):
            continue
        mine["test runner" if RUNNER_MARK in identifier else "app"].append(profile)

    if not mine["app"]:
        print("No profile of the app was found on the phone.")
        return 2

    now = datetime.datetime.now(datetime.timezone.utc)
    hours_left_app = 0.0
    for what, group in mine.items():
        group.sort(key=lambda p: p["CreationDate"], reverse=True)
        for index, profile in enumerate(group if args.all else group[:1]):
            made = local(profile["CreationDate"])
            ends = local(profile["ExpirationDate"])
            left = (ends - now).total_seconds() / 3600
            if what == "app" and index == 0:
                hours_left_app = left
            newest = "newest" if index == 0 else "older "
            print(f"{what:11s} {newest}: signed {made:%Y-%m-%d %H:%M}, ends {ends:%Y-%m-%d %H:%M} "
                  f"({left:.0f} hours left)")
    print("Times are in this PC's time zone. iOS goes by the profile inside the installed app, which is the")
    print("newest one after an install or a renewal.")
    return 0 if hours_left_app > 48 else 1


if __name__ == "__main__":
    sys.exit(main())
