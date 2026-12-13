"""Run the tap-through smoke test on the iPhone on the cable and pull its screenshots.

There is no Mac here, and GitHub's simulator runners are slow or missing, so the same XCUITest that CI
runs on the simulator is also built as an app of its own (the CI job "runner"), sideloaded next to the
app, and started over USB with pymobiledevice3. It drives the real app on the real phone.

  python tools/phone_test.py                  # the walk in English
  python tools/phone_test.py --language ne    # the same walk in Nepali
  python tools/phone_test.py --shots-only     # only pull the screenshots of the last run

Needs: the app and the runner sideloaded (tools/sideload.py, twice), Developer Mode on, the phone
UNLOCKED and left alone while the test taps through the app (about four minutes). A locked phone
answers "Locked" to every request to open an app, and the developer image cannot be mounted on it.
The app's test mode shows only its own "Sample" project: real videos are never shown, changed or deleted.

Exit codes: 0 the test passed, 1 it failed, 2 it could not be started.
"""
from __future__ import annotations

import argparse
import asyncio
import contextlib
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


def test_service_listed() -> bool | None:
    """True when the phone offers the service that runs UI tests (testmanagerd). It is listed only while
    Apple's developer image is mounted. "developer dvt proclist" is no proof: on iOS 26 it answers without
    the image. None when the phone could not be asked."""
    if not RSD:
        return None

    async def ask() -> bool:
        from pymobiledevice3.remote.remote_service_discovery import RemoteServiceDiscoveryService

        rsd = RemoteServiceDiscoveryService((RSD[1], int(RSD[2])))
        await rsd.connect()
        try:
            services = (rsd.peer_info or {}).get("Services", {})
            return any("testmanagerd" in name for name in services)
        finally:
            with contextlib.suppress(Exception):
                await rsd.close()

    try:
        return asyncio.run(asyncio.wait_for(ask(), 45))
    except Exception:  # noqa: BLE001 - a probe: no answer is an answer too
        return None


def mount_developer_image() -> bool:
    """The test service needs Apple's developer image. It stays mounted until the phone restarts. Mounting
    needs the phone unlocked: on a locked phone the mount command waits without a word."""
    if test_service_listed():
        print("developer image: already mounted")
        return True
    started = time.time()
    res = pmd3("mounter", "auto-mount", timeout=300, tunnel=True)
    took = int(time.time() - started)
    for _ in range(6):
        if test_service_listed():
            print(f"developer image: mounted ({took} s)")
            return True
        time.sleep(5)
    if res is None:
        print("the developer image could not be mounted in 300 s: is the phone unlocked and on the cable?")
    else:
        out = clean((res.stdout or "") + (res.stderr or "")).strip().splitlines()
        print(f"the test service is not offered after the mount command ({took} s):",
              (out[-1][-200:] if out else "no message"))
    return False


def phone_is_locked(app: str) -> bool | None:
    """True when the phone is locked, False when it is unlocked, None when it could not be asked.
    It asks the phone to bring the app to the front: a locked phone refuses with the reason "Locked"
    ("Unable to launch ... because the device was not, or could not be, unlocked"). On an unlocked phone
    the app simply opens, which the test does a moment later anyway."""
    if not RSD:
        return None

    def words(value: object, depth: int = 0) -> str:
        if depth > 6:
            return ""
        info = getattr(value, "user_info", None)
        parts = [str(getattr(value, "domain", "")), str(getattr(value, "code", ""))]
        if isinstance(info, dict):
            for item in info.values():
                parts.append(item if isinstance(item, str) else words(item, depth + 1))
        return " ".join(parts)

    async def ask() -> bool | None:
        from pymobiledevice3.remote.remote_service_discovery import RemoteServiceDiscoveryService
        from pymobiledevice3.services.dvt.instruments.dvt_provider import DvtProvider
        from pymobiledevice3.services.dvt.instruments.process_control import ProcessControl

        rsd = RemoteServiceDiscoveryService((RSD[1], int(RSD[2])))
        await rsd.connect()
        try:
            async with DvtProvider(rsd) as dvt, ProcessControl(dvt) as control:
                await control.launch(bundle_id=app, arguments=[], kill_existing=False,
                                     start_suspended=False, environment={})
            return False
        except Exception as error:  # noqa: BLE001 - every refusal is read for its reason
            text = words(getattr(error, "error", error)) + " " + str(error)
            return True if "Locked" in text or "unlocked" in text else None
        finally:
            with contextlib.suppress(Exception):
                await rsd.close()

    try:
        return asyncio.run(asyncio.wait_for(ask(), 45))
    except Exception:  # noqa: BLE001 - the probe must never stop the test
        return None


def run_test(app: str, runner: str, language: str, timeout: int, log: Path, walk: str = "all") -> int:
    """Starts the XCUITest runner. pymobiledevice3 writes one line per event into `log`:
    "[case]  start  Class/method", "[case]  finish Class/method  status=passed dur=...",
    "[case]  FAIL   Class/method  message  (file:line)", "[suite] finish ... run=1 fail=0 ..."."""
    log.parent.mkdir(parents=True, exist_ok=True)
    if log.exists():
        log.unlink()
    console = log.with_name("phone_test.console.log")
    cmd = [sys.executable, "-m", "pymobiledevice3", "developer", "dvt", "xcuitest", runner,
           "--target-bundle-id", app, "--env", f"TARGET_BUNDLE_ID={app}", "--env", f"UI_LANGUAGE={language}", "--env", f"WALK={walk}",
           "--timeout", str(timeout), "--output-log", str(log), *RSD]
    # PYTHONUTF8: pymobiledevice3 opens the --output-log file with the default encoding, and on Windows
    # that is cp1252: the first Nepali label in the log ended the whole run.
    env = dict(os.environ, MSYS_NO_PATHCONV="1", PYTHONUNBUFFERED="1", PYTHONIOENCODING="utf-8", PYTHONUTF8="1")
    started = time.time()
    interesting = re.compile(r"^\[(case|suite|plan)\]|SAJILO-UI|error:|XCTAssert|crash", re.I)
    shown = 0
    with console.open("w", encoding="utf-8", errors="replace") as out:
        proc = subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT, env=env)
        while True:
            code = proc.poll()
            if log.exists():
                lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
                for line in lines[shown:]:
                    if interesting.search(line):
                        print(f"[{int(time.time() - started):4d}s] {clean(line)[:220]}", flush=True)
                shown = len(lines)
            if code is not None:
                break
            if time.time() - started > timeout + 120:
                proc.kill()
                print("the test ran past its time limit and was stopped")
                code = proc.wait()
                break
            time.sleep(2)
    tail = clean(console.read_text(encoding="utf-8", errors="replace")).strip().splitlines()
    if code != 0 and tail:
        for line in tail[-12:]:
            print("  tool:", line[:220])
    print(f"test process ended with {code} after {int(time.time() - started)} s; log: {log}")
    return int(code or 0)


def pull_shots(runner: str, dest: Path) -> int:
    """Screenshots lie in the runner's own Documents/shots; the folder is pulled as a whole."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    res = pmd3("apps", "pull", runner, "/Documents/shots", str(dest), timeout=300)
    if res is None or res.returncode != 0:
        why = clean(((res.stdout or "") + (res.stderr or "")) if res else "timed out").strip().splitlines()
        print("screenshots could not be pulled:", (why[-1][-160:] if why else "no message"))
    return len(list(dest.rglob("*.png"))) if dest.exists() else 0


def verdict(log: Path) -> tuple[int, int, int, list[str]]:
    """Passed, skipped and failed test cases, and the failure lines. A skipped case is no failure: the hands
    test (HandsUITests) is in every runner and skips itself unless it was started with HANDS=1."""
    text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    finished = re.findall(r"^\[case\]\s+finish\s+(\S+)\s+status=(\S+)", text, re.M)
    statuses = [status.lower() for _, status in finished]
    passed = sum(1 for status in statuses if "pass" in status)
    skipped = sum(1 for status in statuses if "skip" in status)
    failed = len(statuses) - passed - skipped
    problems = [clean(line)[-260:] for line in re.findall(r"^\[case\]\s+FAIL.*$", text, re.M)]
    return passed, skipped, failed, problems[:40]


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--language", default="en", choices=["en", "ne"])
    ap.add_argument("--timeout", type=int, default=900)
    ap.add_argument("--walk", default="all",
                    help="parts of the walk-through: all, or tools such as visual,filter (start and save always run)")
    ap.add_argument("--name", default="", help="folder name under build_artifacts (default: phone-<language>-<time>)")
    ap.add_argument("--shots-only", action="store_true")
    ap.add_argument("--keep-awake", action="store_true",
                    help="afterwards leave the normal app in front with the screen kept on (for a next run)")
    ap.add_argument("--wait-unlock", type=int, default=0, metavar="MINUTES",
                    help="when the phone is locked, wait up to this many minutes for it to be unlocked")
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
            if phone_is_locked(app):
                print("THE PHONE IS LOCKED: unlock it and leave it on the cable, then run this again"
                      " (or use --wait-unlock to start by itself once it is unlocked)")
                if not args.wait_unlock:
                    return 2
                waited = time.time()
                while phone_is_locked(app):
                    if time.time() - waited > args.wait_unlock * 60:
                        print(f"still locked after {args.wait_unlock} minutes: giving up")
                        return 2
                    time.sleep(20)
                print(f"unlocked after {int((time.time() - waited) / 60)} min: starting in 20 s")
                time.sleep(20)
            if not mount_developer_image():
                return 2
            code = run_test(app, runner, args.language, args.timeout, log, walk=args.walk)
            # The test leaves the app in test mode (only "Sample" is shown). Start it again as the normal
            # app, so whoever picks the phone up sees the real videos. With --keep-awake the screen then
            # stays on while the app is in front (the app's -keepAwake switch): the next run needs no unlock.
            extra = " -keepAwake" if args.keep_awake else ""
            pmd3("developer", "dvt", "launch", app + extra, timeout=60, tunnel=True)
    finally:
        if tunnel is not None:
            tunnel.kill()

    got = pull_shots(runner, dest / "shots")
    passed, skipped, failed, problems = verdict(log)
    print(f"screenshots: {got} pulled into {dest / 'shots'}")
    print(f"test cases passed: {passed}, skipped: {skipped}, failed: {failed}")
    for line in problems:
        print("  problem:", line)
    if failed or (passed == 0 and not args.shots_only):
        return 1
    return 0 if code == 0 or passed else 1


if __name__ == "__main__":
    sys.exit(main())
