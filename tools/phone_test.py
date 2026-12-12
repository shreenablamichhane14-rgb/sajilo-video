"""Run the tap-through smoke test on the iPhone on the cable and pull its screenshots.

There is no Mac here, and GitHub's simulator runners are slow or missing, so the same XCUITest that CI
runs on the simulator is also built as an app of its own (the CI job "runner"), sideloaded next to the
app, and started over USB with pymobiledevice3. It drives the real app on the real phone.

  python tools/phone_test.py                  # the walk in English
  python tools/phone_test.py --language ne    # the same walk in Nepali
  python tools/phone_test.py --shots-only     # only pull the screenshots of the last run

Needs: the app and the runner sideloaded (tools/sideload.py, twice), Developer Mode on, the phone
UNLOCKED and left alone while the test taps through the app (about four minutes).
The app's test mode shows only its own "Sample" project: real videos are never shown, changed or deleted.

Exit codes: 0 the test passed, 1 it failed, 2 it could not be started.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "build_artifacts"
APP_PREFIX = "com.shreehub.sajilo."
RUNNER_MARK = "uitests.xctrunner"
ANSI = re.compile(r"\x1b\[[0-9;]*m")
UDID = re.compile(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}")


def clean(text: str) -> str:
    return UDID.sub("[udid]", ANSI.sub("", text))


RSD: list[str] = []  # ["--rsd", host, port] once a tunnel is open; empty means "let pymobiledevice3 find a way"


def pmd3(*args: str, timeout: float = 120, tunnel: bool = False) -> subprocess.CompletedProcess[str] | None:
    env = dict(os.environ, MSYS_NO_PATHCONV="1")
    extra = RSD if tunnel else []
    try:
        return subprocess.run([sys.executable, "-m", "pymobiledevice3", *args, *extra], capture_output=True, text=True,
                              encoding="utf-8", errors="replace", env=env, timeout=timeout)
    except subprocess.TimeoutExpired:
        return None


def open_tunnel() -> subprocess.Popen[str] | None:
    """The developer services of iOS 17 and later live behind a tunnel. Without one pymobiledevice3 falls
    back to a pure-Python tunnel per command, which is far slower (the developer image took over 15 minutes
    and never arrived; through this tunnel it is quick). Needs an elevated shell on Windows."""
    env = dict(os.environ, MSYS_NO_PATHCONV="1", PYTHONUNBUFFERED="1")
    proc = subprocess.Popen([sys.executable, "-m", "pymobiledevice3", "lockdown", "start-tunnel", "--script-mode"],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=env)
    assert proc.stdout is not None
    line = proc.stdout.readline().strip()
    parts = line.split()
    if len(parts) == 2 and parts[1].isdigit():
        RSD[:] = ["--rsd", parts[0], parts[1]]
        return proc
    proc.kill()
    return None


def bundles() -> tuple[str | None, str | None]:
    """(app bundle id, runner bundle id) as they are on the phone, with the signing team's suffix."""
    res = pmd3("apps", "list", timeout=90)
    if res is None or res.returncode != 0:
        return None, None
    try:
        apps = json.loads(res.stdout)
    except json.JSONDecodeError:
        return None, None
    app = next((b for b in apps if b.startswith(APP_PREFIX) and RUNNER_MARK not in b), None)
    runner = next((b for b in apps if b.startswith(APP_PREFIX) and RUNNER_MARK in b), None)
    return app, runner


def developer_services_answer() -> bool:
    """True when the phone's developer services can be reached, which means the developer image is mounted."""
    res = pmd3("developer", "dvt", "proclist", timeout=60, tunnel=True)
    if res is None or res.returncode != 0:
        return False
    try:
        return len(json.loads(res.stdout)) > 0
    except json.JSONDecodeError:
        return False


def mount_developer_image() -> bool:
    """The developer services need Apple's developer image. It stays mounted until the phone restarts, so
    ask first: the mount command itself can wait for minutes on a phone that already has the image."""
    if developer_services_answer():
        print("developer image: already mounted")
        return True
    res = pmd3("mounter", "auto-mount", timeout=240, tunnel=True)
    if developer_services_answer():
        print("developer image: mounted")
        return True
    if res is None:
        print("the developer image could not be mounted in 240 s: is the phone unlocked and on the cable?")
    else:
        out = clean((res.stdout or "") + (res.stderr or "")).strip().splitlines()
        print("the developer services do not answer:", (out[-1][-160:] if out else "no message"))
    return False


def run_test(app: str, runner: str, language: str, timeout: int, log: Path) -> int:
    cmd = [sys.executable, "-m", "pymobiledevice3", "developer", "dvt", "xcuitest", runner,
           "--target-bundle-id", app, "--env", f"TARGET_BUNDLE_ID={app}", "--env", f"UI_LANGUAGE={language}",
           "--timeout", str(timeout), *RSD]
    env = dict(os.environ, MSYS_NO_PATHCONV="1", PYTHONUNBUFFERED="1", PYTHONIOENCODING="utf-8")
    log.parent.mkdir(parents=True, exist_ok=True)
    started = time.time()
    interesting = re.compile(r"Test Case|Test Suite|SAJILO-UI|error:|failed|passed|Executed \d+ test|XCTAssert|Terminating|crash", re.I)
    with log.open("w", encoding="utf-8", errors="replace") as out:
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                                errors="replace", env=env)
        assert proc.stdout is not None
        try:
            for raw in proc.stdout:
                line = clean(raw.rstrip())
                out.write(line + "\n")
                out.flush()
                if interesting.search(line):
                    print(f"[{int(time.time() - started):4d}s] {line[-200:]}", flush=True)
                if time.time() - started > timeout + 120:
                    proc.kill()
                    print("the test ran past its time limit and was stopped")
                    break
        finally:
            code = proc.wait()
    print(f"test process ended with {code} after {int(time.time() - started)} s; full log: {log}")
    return code


def pull_shots(runner: str, dest: Path, labels: list[str]) -> int:
    """Screenshots lie in the runner's own Documents/shots. Pulled one by one: their names are in the log."""
    dest.mkdir(parents=True, exist_ok=True)
    got = 0
    for label in labels:
        local = dest / (label + ".png")
        res = pmd3("apps", "pull", runner, f"/Documents/shots/{label}.png", str(local), timeout=60)
        if res is not None and res.returncode == 0 and local.exists() and local.stat().st_size > 0:
            got += 1
    return got


def verdict(log: Path) -> tuple[int, int, list[str]]:
    text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    passed = len(re.findall(r"Test Case '.*' passed", text))
    failed = len(re.findall(r"Test Case '.*' failed", text))
    problems = sorted(set(m.strip()[-220:] for m in re.findall(r".*(?:error: |XCTAssert|not on screen|cannot tap|did not ).*", text)))
    return passed, failed, problems[:40]


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--language", default="en", choices=["en", "ne"])
    ap.add_argument("--timeout", type=int, default=900)
    ap.add_argument("--name", default="", help="folder name under build_artifacts (default: phone-<language>-<time>)")
    ap.add_argument("--shots-only", action="store_true")
    ap.add_argument("--rsd", nargs=2, metavar=("HOST", "PORT"), default=None,
                    help="use a tunnel that is already open (from: pymobiledevice3 lockdown start-tunnel)")
    args = ap.parse_args()

    app, runner = bundles()
    if not app or not runner:
        print(f"not both on the phone: app {'yes' if app else 'NO'}, test runner {'yes' if runner else 'NO'}"
              " (sideload both, and check the cable)")
        return 2
    name = args.name or f"phone-{args.language}-{time.strftime('%H%M%S')}"
    dest = ARTIFACTS / name
    log = dest / "phone_test.log"

    tunnel: subprocess.Popen[str] | None = None
    code = 0
    try:
        if not args.shots_only:
            if args.rsd:
                RSD[:] = ["--rsd", args.rsd[0], args.rsd[1]]
            else:
                tunnel = open_tunnel()
                if tunnel is None:
                    print("no fast tunnel (needs an elevated shell): going on with the slow built-in one")
            if not mount_developer_image():
                return 2
            code = run_test(app, runner, args.language, args.timeout, log)
    finally:
        if tunnel is not None:
            tunnel.kill()

    text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    labels = re.findall(r"SAJILO-UI: shot (ui-\d+-[A-Za-z0-9._-]+)", text)
    seen: list[str] = []
    for label in labels:
        if label not in seen:
            seen.append(label)
    got = pull_shots(runner, dest / "shots", seen) if seen else 0
    passed, failed, problems = verdict(log)
    print(f"screenshots: {got} of {len(seen)} pulled into {dest / 'shots'}")
    print(f"test cases passed: {passed}, failed: {failed}")
    for line in problems:
        print("  problem:", line)
    if failed or (passed == 0 and not args.shots_only):
        return 1
    return 0 if code == 0 or passed else 1


if __name__ == "__main__":
    sys.exit(main())
