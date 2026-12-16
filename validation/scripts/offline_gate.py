"""Local source preflight. Never invokes Xcode or a remote runner."""
import argparse
import re
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def steps(args):
    py = [sys.executable, "-B"]
    yield "source-parity", True, py + ["validation/scripts/check_source_parity.py"]
    yield "parity-selftest", True, py + ["validation/scripts/test_source_parity.py"]
    yield "preview-guards", True, py + ["ios-sofu/scripts/check_preview_modes.py"]
    yield "result-selftest", True, py + ["ios-sofu/scripts/test_validate_preview.py"]
    yield "swift-tests", args.swift, ["swift", "test", "--package-path", "validation"]
    yield "swift-release", args.swift, ["swift", "build", "--package-path", "validation", "-c", "release"]
    yield "weather", args.weather, py + ["validation/scripts/check-weather.py"]


def run(plan):
    failed = False
    for name, enabled, command in plan:
        if not enabled or failed:
            print("SKIP", name, "(prior failure)" if enabled else "(not requested)")
            continue
        print("RUN", name, flush=True)
        try:
            subprocess.run(command, cwd=ROOT, check=True)
        except (OSError, subprocess.CalledProcessError) as error:
            print("FAIL", name, error)
            failed = True
        else:
            print("PASS", name)
    print("FAIL" if failed else "PASS", "requested offline checks only. iOS not built.")
    return int(failed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--swift", action="store_true", help="Include SwiftPM tests and release build")
    parser.add_argument("--weather", action="store_true", help="Include offline forecast decoding")
    parser.add_argument("--expect-sha", help="Require a clean checkout of this full Git SHA")
    args = parser.parse_args()
    if args.expect_sha is not None and not re.fullmatch(r"[0-9a-fA-F]{40}", args.expect_sha):
        parser.error("--expect-sha requires exactly 40 hexadecimal characters")
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    status = ["git", "status", "--porcelain"]
    if args.expect_sha is not None:
        if sha != args.expect_sha.lower():
            parser.error(f"expected {args.expect_sha}, found HEAD {sha}")
        status.extend(["--untracked-files=all", "--ignore-submodules=none"])
    dirty = subprocess.check_output(status, cwd=ROOT)
    if args.expect_sha is not None and dirty:
        parser.error(f"dirty worktree at {sha}: staged, unstaged or untracked changes")
    print("HEAD", sha, "DIRTY (local changes included)" if dirty else "clean")
    return run(steps(args))


if __name__ == "__main__":
    sys.exit(main())
