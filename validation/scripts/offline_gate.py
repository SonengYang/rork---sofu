"""Local source preflight. Never invokes Xcode or a remote runner."""
import argparse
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
    args = parser.parse_args()
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    dirty = subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)
    print("HEAD", sha, "DIRTY (local changes included)" if dirty else "clean")
    return run(steps(args))


if __name__ == "__main__":
    sys.exit(main())
