"""Watch a GitHub Actions run of ios-build, print what failed, fetch the artifacts.

There is no Mac here: every compile and every test happens on a GitHub macOS runner.

  python tools/ci.py --branch main      # the newest run on a branch
  python tools/ci.py --run 123456       # one run
  python tools/ci.py --branch main --no-wait

Artifacts land in build_artifacts/<run id>/ (build-log, test-log, test-shots, SajiloVideo-ipa).
Exit codes: 0 every job passed, 1 the app did not build, 2 no run found, 3 the app was built but
the tests failed or were cancelled.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "build_artifacts"
WORKFLOW = "ios-build"
ERROR_RE = re.compile(r"^(?P<file>/[^:]+\.swift):(?P<line>\d+)(?::(?P<col>\d+))?: error: (?P<msg>.*)$")
TRANSIENT_RE = re.compile(r"HTTP 5\d\d|HTTP 429|timeout|timed out|connection|EOF|TLS|temporar|dial tcp|no such host", re.I)


def gh(*args: str, check: bool = True, tries: int = 6) -> str:
    pause = 5.0
    for attempt in range(tries):
        res = subprocess.run(["gh", *args], capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=ROOT)
        if res.returncode == 0 or not check:
            return res.stdout
        err = res.stderr.strip()
        if attempt + 1 < tries and TRANSIENT_RE.search(err):
            time.sleep(pause)
            pause = min(60.0, pause * 2)
            continue
        sys.exit(f"gh {' '.join(args)} failed: {err[-400:]}")
    return ""


def newest_run(branch: str, tries: int = 12) -> int | None:
    for _ in range(tries):
        out = gh("run", "list", "--workflow", WORKFLOW, "--branch", branch, "--limit", "1",
                 "--json", "databaseId,status,createdAt")
        runs = json.loads(out or "[]")
        if runs:
            return int(runs[0]["databaseId"])
        time.sleep(5)
    return None


def wait_for(run_id: int, poll: float = 15) -> dict:
    started = time.time()
    last = ""
    while True:
        info = json.loads(gh("run", "view", str(run_id), "--json", "status,conclusion,jobs"))
        parts = []
        for job in info.get("jobs", []):
            step = next((s.get("name", "") for s in job.get("steps", []) if s.get("status") == "in_progress"), "")
            parts.append(f"{job.get('name')}={job.get('conclusion') or job.get('status')}" + (f" [{step}]" if step else ""))
        line = f"{info['status']} " + " | ".join(parts)
        if line != last:
            print(f"[{int(time.time() - started):4d}s] {line}", flush=True)
            last = line
        if info["status"] == "completed":
            return info
        time.sleep(poll)


def download(run_id: int, name: str, dest: Path) -> bool:
    """An artifact can lag a few seconds behind the run's 'completed' state, so a miss is tried again."""
    target = dest / name
    target.mkdir(parents=True, exist_ok=True)
    if any(target.iterdir()):
        return True
    for attempt in range(4):
        res = subprocess.run(["gh", "run", "download", str(run_id), "-n", name, "-D", str(target)],
                             capture_output=True, text=True, cwd=ROOT)
        if res.returncode == 0:
            return True
        if "no artifact" in res.stderr.lower() and attempt >= 1:
            return False
        time.sleep(6)
    return False


def errors_in(log: Path, limit: int = 120) -> list[str]:
    if not log.exists():
        return []
    seen: set[str] = set()
    out: list[str] = []
    text = log.read_text(encoding="utf-8", errors="replace").splitlines()
    for i, raw in enumerate(text):
        m = ERROR_RE.match(raw.strip())
        if not m:
            continue
        rel = m["file"].split("/ios/", 1)[-1]
        key = f"{rel}:{m['line']}: {m['msg']}"
        if key in seen:
            continue
        seen.add(key)
        out.append(key)
        for extra in text[i + 1:i + 3]:
            if extra.strip() and not ERROR_RE.match(extra.strip()) and ": note:" not in extra and ": warning:" not in extra:
                out.append("      " + extra.rstrip()[:160])
        if len(seen) >= limit:
            break
    return out


def other_errors(log: Path) -> list[str]:
    if not log.exists():
        return []
    out: list[str] = []
    seen: set[str] = set()
    for raw in log.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if ERROR_RE.match(line):
            continue
        if re.search(r"\berror: |Fatal error|Terminating app|crashed|Restarting after unexpected exit|Testing failed|xcodegen|Undefined symbol|ld: ", line):
            short = line[:260]
            if short not in seen:
                seen.add(short)
                out.append(short)
    return out[:40]


def test_summary(log: Path) -> list[str]:
    if not log.exists():
        return []
    out: list[str] = []
    for raw in log.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if re.search(r"Test Case .* (failed|passed)|Executed \d+ tests?|TEST SUCCEEDED|TEST FAILED|SAJILO-TEST", line):
            if " passed (" in line:
                continue
            out.append(line[:300])
    passed = sum(1 for raw in log.read_text(encoding="utf-8", errors="replace").splitlines() if " passed (" in raw and "Test Case" in raw)
    out.append(f"({passed} test cases passed)")
    return out


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", type=int)
    ap.add_argument("--branch", default="main")
    ap.add_argument("--no-wait", action="store_true")
    args = ap.parse_args()

    run_id = args.run or newest_run(args.branch)
    if run_id is None:
        print(f"no {WORKFLOW} run on {args.branch}")
        return 2
    print(f"run {run_id}")
    if args.no_wait:
        return 0
    info = wait_for(run_id)
    jobs = {j.get("name", "?"): (j.get("conclusion") or "?") for j in info.get("jobs", [])}
    dest = ARTIFACTS / str(run_id)
    for name in ("build-log", "test-log", "test-shots", "SajiloVideo-ipa"):
        download(run_id, name, dest)
    build_log = dest / "build-log" / "build.log"
    test_log = dest / "test-log" / "test.log"

    print("jobs:", ", ".join(f"{n} {c}" for n, c in jobs.items()))
    built = jobs.get("build") == "success"
    if not built:
        errs = errors_in(build_log)
        print(f"--- BUILD FAILED: {len([e for e in errs if not e.startswith(' ')])} compiler error(s) ---")
        print("\n".join(errs) if errs else "(no swift errors found)")
        for line in other_errors(build_log):
            print("  other:", line)
        if not build_log.exists():
            print(gh("run", "view", str(run_id), "--log-failed", check=False)[-2500:])
    else:
        ipa = dest / "SajiloVideo-ipa" / "SajiloVideo.ipa"
        print(f"APP BUILT: {ipa} ({ipa.stat().st_size // 1024} KB)" if ipa.exists() else "APP BUILT (ipa not downloaded)")

    test_state = jobs.get("test", "skipped")
    if test_state not in ("success", "skipped"):
        errs = errors_in(test_log)
        print(f"--- TESTS {test_state.upper()}: {len([e for e in errs if not e.startswith(' ')])} error line(s) ---")
        print("\n".join(errs) if errs else "(no file:line errors)")
        for line in other_errors(test_log):
            print("  other:", line)
        if not test_log.exists():
            print(gh("run", "view", str(run_id), "--log-failed", check=False)[-2500:])
    for line in test_summary(test_log):
        print("  test:", line)
    shots = dest / "test-shots"
    if shots.exists():
        files = sorted(p.name for p in shots.rglob("*") if p.is_file())
        print(f"shots ({len(files)}): {shots}")
    if not built:
        return 1
    return 0 if test_state in ("success", "skipped") else 3


if __name__ == "__main__":
    sys.exit(main())
