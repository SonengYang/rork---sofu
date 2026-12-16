"""Exercise the result guard with synthetic xcresult nodes, without invoking Xcode."""
import unittest

from validate_preview import SUITES, verify_tests


class PreviewGuardTests(unittest.TestCase):
    def setUp(self):
        self.report = {"testNodes": [
            {"name": suite, "children": [
                {"nodeIdentifier": f"SofuTests/{suite}/{method}()", "result": "Passed"}
                for method in methods
            ]} for suite, methods in SUITES.items()
        ]}

    def test_complete_report(self):
        verify_tests(self.report)

    def test_required_coverage(self):
        required = {
            "WeatherForecastDecodingTests": [
                "knownAndUnrecognizedCodesRemainDistinct",
                "missingOrShortCodesDoNotDropTemperatureForecasts",
            ],
            "RecommendationComparisonTests": [
                "commute",
                "previewLeavesStoreAndSaveQueueUntouched",
                "reopeningPreviewKeepsRequestLooksAndReasonsStable",
                "previewLearningOffIgnoresPhotoTags",
                "explicitLockOverridesItemSkipButNotDirtyStatus",
                "previewDistinguishesSkippedLookFromMissingPieces",
            ],
        }
        for suite, methods in required.items():
            self.assertTrue(set(methods).issubset(SUITES[suite]))

    def test_missing_skipped_or_similarly_named_test_cannot_pass(self):
        for suite in self.report["testNodes"]:
            children = suite["children"]
            for index, child in enumerate(children):
                method = child["nodeIdentifier"].split("/")[-1].split("(")[0]
                with self.subTest(suite=suite["name"], method=method):
                    children.pop(index)
                    with self.assertRaisesRegex(SystemExit, method):
                        verify_tests(self.report)
                    children.insert(index, dict(child, result="Skipped"))
                    with self.assertRaisesRegex(SystemExit, method):
                        verify_tests(self.report)
                    children[index] = {"name": method + "Extra()", "result": "Passed"}
                    with self.assertRaisesRegex(SystemExit, method):
                        verify_tests(self.report)
                    children[index] = child


if __name__ == "__main__":
    unittest.main()
