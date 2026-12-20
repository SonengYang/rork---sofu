"""Exercise the result guard with synthetic xcresult nodes, without invoking Xcode."""
from pathlib import Path
import re
import unittest

from validate_preview import SUITES, destination, verify_tests


class PreviewGuardTests(unittest.TestCase):
    def setUp(self):
        self.report = {"testNodes": [
            {"name": suite, "children": [
                {"nodeIdentifier": f"SofuTests/{suite}/{method}()", "result": "Passed"}
                for method in methods
            ]} for suite, methods in SUITES.items()
        ]}

    def test_destination_ignores_malformed_uuid_like_identifier(self):
        valid = "12345678-abcd-1234-abcd-123456789abc"
        malformed = "aaaaaaaaaa-bbbb-cccc-dd-eeeeeeeeeeee"
        output = (
            "Available destinations for the Sofu scheme:\n"
            f"{{ platform:iOS Simulator, id:{valid}, OS:26.9, name:iPhone 17 }}\n"
            f"{{ platform:iOS Simulator, id:{malformed}, OS:26.10, name:iPhone 17 }}\n"
        )
        self.assertEqual(destination(output), valid)

    def test_destination_chooses_latest_eligible_iphone_numerically(self):
        older = "12345678-abcd-1234-abcd-123456789abc"
        recent = "12345678-abcd-1234-abcd-123456789abd"
        other = "12345678-abcd-1234-abcd-123456789abe"
        output = (
            "Available destinations for the Sofu scheme:\n"
            f"{{ platform:iOS Simulator, id:{older}, OS:26.9, name:iPhone 17 }}\n"
            f"{{ platform:iOS Simulator, id:{recent}, OS:26.10, name:iPhone 17 }}\n"
            f"{{ platform:iOS Simulator, id:{other}, OS:99, name:iPad }}\n"
            "Ineligible destinations for the Sofu scheme:\n"
            f"{{ platform:iOS Simulator, id:{other}, OS:99, name:iPhone 17 }}\n"
        )
        self.assertEqual(destination(output), recent)

    def test_complete_report(self):
        verify_tests(self.report)

    def test_same_method_in_another_bundle_cannot_replace_a_skip(self):
        suite = self.report["testNodes"][0]
        method = suite["children"][0]
        identifier = method["nodeIdentifier"].removeprefix("SofuTests/")
        method["result"] = "Skipped"

        def bundle(name):
            return {"nodeType": "Unit test bundle", "name": name, "children": [
                {"nodeType": "Test Suite", "name": suite["name"], "children": [
                    {"nodeType": "Test Case", "nodeIdentifier": identifier, "result": "Passed"}
                ]}
            ]}

        self.report["testNodes"].append(bundle("OtherTests"))
        with self.assertRaisesRegex(SystemExit, identifier.split("/")[-1][:-2]):
            verify_tests(self.report)
        self.report["testNodes"][-1] = bundle("SofuTests")
        verify_tests(self.report)

    def test_wrong_target_in_qualified_identifier_cannot_pass(self):
        method = self.report["testNodes"][0]["children"][0]
        method["nodeIdentifier"] = method["nodeIdentifier"].replace("SofuTests/", "OtherTests/")
        with self.assertRaisesRegex(SystemExit, "StylingCoreTests"):
            verify_tests(self.report)

    def test_bundle_relative_methods_require_the_selected_target(self):
        suites = self.report["testNodes"]
        for suite in suites:
            suite["nodeType"] = "Test Suite"
            for child in suite["children"]:
                identifier = child["nodeIdentifier"].removeprefix("SofuTests/")
                child.update(nodeType="Test Case", nodeIdentifier=identifier.replace(
                    "commute()", "commute(lockShirt:)"))
        with self.assertRaisesRegex(SystemExit, "StylingCoreTests"):
            verify_tests(self.report)
        self.report = {"testNodes": [{"nodeType": "Test Plan", "children": [
            {"nodeType": "Unit test bundle", "name": "SofuTests", "children": suites}
        ]}]}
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
            "EffectiveProfileTests": [
                "missingValuesNeverConfirmSizingDefaults",
                "legacyAndExplicitMeasurementEvidenceStayDistinct",
                "manualOverridesResolveIndependently",
                "observedTraitsNeverBecomeMeasurementsOrChoices",
                "unreadableReferenceDoesNotMakeNewPortraitHistorical",
                "portraitDatesBelongToSavedResultsOnly",
            ],
            "RecommendationComparisonTests": [
                "debugProfileEvidenceChangesScoreForRecordedHighWaistOnly",
                "debugSessionPassesSceneLockAndWholeLookSkipWithoutSaving",
                "debugPreviewLayoutAndPairedSessionResults",
                "selectedLookBecomesCalendarPlanBeforeWear",
                "restoredWearLogProtectsLockedPlanBeforeFlagSyncs",
                "manualWardrobeCompletesEmptyHomePlanAfterConfirmation",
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
        self.assertEqual(set(required), set(SUITES))
        for suite, methods in required.items():
            self.assertCountEqual(methods, SUITES[suite])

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
