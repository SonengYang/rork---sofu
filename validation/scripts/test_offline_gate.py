import argparse
import contextlib
import io
import sys
import unittest

from offline_gate import run, steps


class OfflineGateTests(unittest.TestCase):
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
