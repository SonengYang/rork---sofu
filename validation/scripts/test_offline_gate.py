import argparse
import contextlib
import io
import sys
import unittest
from unittest.mock import patch
from pathlib import Path
import subprocess
import tempfile
import offline_gate

from offline_gate import run, steps


class OfflineGateTests(unittest.TestCase):
    def test_pinned_checkout(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(offline_gate, "ROOT", Path(directory)):
            def git(*args):
                return subprocess.check_output(["git", *args], cwd=directory, text=True).strip()

            git("init", "-q")
            git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                "commit", "--allow-empty", "-qm", "fixture")
            sha = git("rev-parse", "HEAD")

            def exercise(args, error=None):
                stderr = io.StringIO()
                with patch.object(sys, "argv", ["gate", *args]), patch.object(offline_gate, "run", return_value=0) as run_checks, \
                        contextlib.redirect_stderr(stderr), contextlib.redirect_stdout(io.StringIO()):
                    if error:
                        with self.assertRaises(SystemExit) as failure:
                            offline_gate.main()
                        self.assertNotEqual(failure.exception.code, 0)
                        self.assertIn(error, stderr.getvalue())
                        run_checks.assert_not_called()
                    else:
                        self.assertEqual(offline_gate.main(), 0)
                        run_checks.assert_called_once()

            exercise(["--expect-sha", sha[:7]], "40 hexadecimal")
            exercise(["--expect-sha", "0" * 40], "found HEAD")
            exercise(["--expect-sha", sha])
            (Path(directory) / "local.swift").touch()
            exercise(["--expect-sha", sha], "dirty worktree")
            exercise([])
            git("add", "local.swift")
            exercise(["--expect-sha", sha], "dirty worktree")

    def test_quick_default(self):
        plan = steps(argparse.Namespace(swift=False, weather=False))
        self.assertEqual([name for name, enabled, _ in plan if enabled],
                         ["source-parity", "parity-selftest", "preview-guards", "result-selftest"])

    def test_child_failure_stops_requested_work(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            status = run([("broken", True, [sys.executable, "-c", "raise SystemExit(7)"]),
                          ("later", True, [sys.executable, "-c", "pass"])])
        self.assertNotEqual(status, 0)
        self.assertIn("FAIL broken", output.getvalue())
        self.assertIn("SKIP later (prior failure)", output.getvalue())
        self.assertNotIn("PASS", output.getvalue())


if __name__ == "__main__":
    unittest.main()
