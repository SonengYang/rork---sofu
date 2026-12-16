"""Negative controls run only in temporary fixture trees."""
from pathlib import Path
import tempfile
import unittest

from check_source_parity import CORE, ENGINE, PACKAGE, COPIES, LINKS, STUB, check


class SourceParityTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for folder in (CORE, PACKAGE):
            (self.root / folder).mkdir(parents=True)
            for name in COPIES:
                (self.root / folder / name).write_text("shared")
        (self.root / PACKAGE / STUB).write_text("fixture")
        for name in LINKS:
            (self.root / ENGINE / name).write_text("shared")
            (self.root / PACKAGE / name).symlink_to(Path("../../..") / ENGINE / name)
        self.assertEqual(check(self.root), [])

    def test_drift_missing_pair_and_unclassified_sources(self):
        for folder in (CORE, PACKAGE):
            (self.root / folder / "StylingEngine.swift").unlink()
            (self.root / folder / "Extra.swift").touch()
        (self.root / PACKAGE / "StylingCandidateRanker.swift").write_text("drift")
        errors = "\n".join(check(self.root))
        for folder in (CORE, PACKAGE):
            for name in ["StylingCandidateRanker.swift", "StylingEngine.swift", "Extra.swift"]:
                self.assertIn(str(folder / name), errors)

    def test_broken_link_wrong_target_and_stub_substitution(self):
        (self.root / ENGINE / "WearHistory.swift").unlink()
        link = self.root / PACKAGE / "FlairTechniques.swift"
        link.unlink()
        link.symlink_to("TravelAdvisor.swift")  # identical bytes, wrong file
        stub = self.root / PACKAGE / STUB
        stub.unlink()
        stub.symlink_to("StylingEngine.swift")
        errors = "\n".join(check(self.root))
        for path in [ENGINE / "WearHistory.swift", PACKAGE / link.name, PACKAGE / STUB]:
            self.assertIn(str(path), errors)


if __name__ == "__main__":
    unittest.main()
