"""Exercise the result guard with synthetic xcresult nodes, without invoking Xcode."""
from pathlib import Path
import re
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
            "DailySkipTests": ["skipIsLocalToOnePlanAndSurvivesEmptyResults", "skipAllowsSameShoesWithAnotherTop"],
            "FlowAuditTests": ["wearAdjustKeepsSelectionSeparateFromConfirmedWear",
                               "backfillUsesSwappedItemAndNeverRestoresMissingReplacement"],
            "WeatherForecastDecodingTests": [
                "knownAndUnrecognizedCodesRemainDistinct",
                "snowAndThunderstormsStayAlignedAcrossMissingCodes",
                "missingOrShortCodesDoNotDropTemperatureForecasts",
            ],
            "StylingCoreTests": [
                "legacyAdapterSeparatesDesignFromPersonalFitFeedback",
                "generatorRespectsCandidateLimitForLargerWardrobes",
            ],
            "RecommendationComparisonTests": [
                "quietPreviewKeepsSafetyAndFormEvidence",
                "previewLabelsPartialLookAndPreservesTravelAdvice",
                "commute",
                "previewForwardsTravelToBothEnginesWithoutMutatingHistory",
                "previewUsesDailyWeatherEvidence",
                "previewLeavesStoreAndSaveQueueUntouched",
                "mismatchedPlanCannotRejectAnotherDatesOutfit",
                "previewRejectsFallbackWeatherAndKeepsSameDayShift",
                "recentHistoryOmitsOnlySeparatelyDecidedAccessories",
                "sparseWardrobeUsesOnlyPriorHistory",
                "reopeningPreviewKeepsRequestLooksAndReasonsStable",
                "legacyCancellationIsPreviewOnly",
                "previewLearningOffIgnoresPhotoTags",
                "explicitLockOverridesItemSkipButNotDirtyStatus",
                "previewDistinguishesSkippedLookFromMissingPieces",
            ],
        }
        for suite, methods in required.items():
            self.assertTrue(set(methods).issubset(SUITES[suite]))

    def test_methods_belong_to_expected_ios_suites(self):
        root = Path(__file__).resolve().parents[1] / "SofuTests"
        sources = "\n".join(path.read_text() for path in root.rglob("*.swift"))
        for suite, methods in SUITES.items():
            body = re.search(rf"^struct {suite}\b.*?^\}}", sources, re.M | re.S)
            self.assertIsNotNone(body, suite)
            for method in methods:
                self.assertRegex(body.group(), rf"\bfunc\s+{method}\(")

    def test_skipped_parent_cannot_supply_a_pass(self):
        self.report["testNodes"][0]["result"] = "Skipped"
        with self.assertRaisesRegex(SystemExit, "StylingCoreTests"):
            verify_tests(self.report)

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
                    children[index] = dict(child, result="Failed")
                    with self.assertRaisesRegex(SystemExit, method):
                        verify_tests(self.report)
                    children[index] = {"name": method + "Extra()", "result": "Passed"}
                    with self.assertRaisesRegex(SystemExit, method):
                        verify_tests(self.report)
                    children[index] = child


if __name__ == "__main__":
    unittest.main()
