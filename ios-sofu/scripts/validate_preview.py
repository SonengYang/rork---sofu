"""Run from a clean repository root on a Mac with Xcode and an iOS simulator."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

TARGET = "SofuTests"
SUITES = {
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
        "previewLeavesStoreAndSaveQueueUntouched",
        "mismatchedPlanCannotRejectAnotherDatesOutfit",
        "previewRejectsFallbackWeatherAndKeepsSameDayShift",
        "recentHistoryOmitsOnlySeparatelyDecidedAccessories",
        "sparseWardrobeUsesOnlyPriorHistory",
        "previewLearningOffIgnoresPhotoTags",
        "explicitLockOverridesItemSkipButNotDirtyStatus",
        "previewDistinguishesSkippedLookFromMissingPieces",
        "reopeningPreviewKeepsRequestLooksAndReasonsStable",
        "legacyCancellationIsPreviewOnly",
        "previewForwardsTravelToBothEnginesWithoutMutatingHistory",
        "previewUsesDailyWeatherEvidence",
    ],
    "WeatherForecastDecodingTests": [
        "knownAndUnrecognizedCodesRemainDistinct",
        "snowAndThunderstormsStayAlignedAcrossMissingCodes",
        "missingOrShortCodesDoNotDropTemperatureForecasts",
    ],
    "DailySkipTests": ["skipIsLocalToOnePlanAndSurvivesEmptyResults", "skipAllowsSameShoesWithAnotherTop"],
    "FlowAuditTests": ["wearAdjustKeepsSelectionSeparateFromConfirmedWear",
                       "backfillUsesSwappedItemAndNeverRestoresMissingReplacement"],
}


def destination(output):
    # Let Xcode restrict devices to those eligible for this scheme and deployment target.
    available = output.split("Ineligible destinations")[0]
    phones = []
    for line in available.splitlines():
        fields = dict(part.strip().split(":", 1) for part in line.strip(" \t{}").split(",") if ":" in part)
        uid = fields.get("id", "").strip()
        version = fields.get("OS", "").strip()
        if (fields.get("platform", "").strip() == "iOS Simulator"
                and fields.get("name", "").strip().startswith("iPhone")
                and re.fullmatch(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", uid)
                and re.fullmatch(r"\d+(\.\d+)*", version)):
            phones.append((tuple(map(int, version.split("."))), uid))
    return max(phones)[1] if phones else None


def verify_tests(report):
    passed = set()

    def visit(node, in_target=False, suite=None):
        if node.get("result") == "Skipped":
            return
        name = node.get("name", "")
        kind = node.get("nodeType", "").lower()
        # xcresulttool can put the target on the bundle and use relative
        # Suite/method identifiers below it. Never borrow a sibling's target.
        if kind.endswith("test bundle"):
            if name.removesuffix(".xctest") != TARGET:
                return
            in_target, suite = True, None
        if kind == "test suite" or (not kind and name in SUITES):
            suite = name
        if node.get("result") == "Passed" and kind in ("", "test case"):
            parts = node.get("nodeIdentifier", "").split("/")
            if len(parts) == 3 and parts[0] == TARGET:
                in_target, parts = True, parts[1:]
            if in_target and len(parts) in (1, 2):
                owner = parts[0] if len(parts) == 2 else suite
                method = (parts[-1] or name).split("(", 1)[0]
                if owner in SUITES and method in SUITES[owner]:
                    passed.add((owner, method))
        for child in node.get("children", []):
            visit(child, in_target, suite)

    for root in report["testNodes"]:
        visit(root)
    missing = [f"{suite}/{method}" for suite, methods in SUITES.items()
               for method in methods if (suite, method) not in passed]
    if missing:
        raise SystemExit("Missing passing tests: " + ", ".join(missing))
    print("Verified:", sorted(passed))


def main(sha):
    deadline = time.monotonic() + 1200

    def run(*args, capture=False):
        print("+", *args, flush=True)
        return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE if capture else None,
                              timeout=max(1, deadline - time.monotonic())).stdout

    if not re.fullmatch("[0-9a-f]{40}", sha) or run("git", "rev-parse", "HEAD", capture=True).strip() != sha:
        raise SystemExit("Expected a full SHA matching the checked-out preview commit")
    if run("git", "status", "--porcelain", capture=True).strip():
        raise SystemExit("Use a clean checkout")
    project = ["-project", "ios-sofu/Sofu.xcodeproj", "-scheme", "Sofu", "-configuration", "Debug"]
    candidates = sorted(Path("/Applications").glob("Xcode_26*.app"),
                        key=lambda p: tuple(map(int, re.findall(r"\d+", p.name))), reverse=True)
    candidates.append(Path("/Applications/Xcode.app"))
    for app in candidates:
        developer = app / "Contents/Developer"
        if not developer.is_dir():
            continue
        os.environ["DEVELOPER_DIR"] = str(developer)
        print("Developer directory:", developer, flush=True)
        try:
            run("xcodebuild", "-version")
            output = run("xcodebuild", *project, "-showdestinations", capture=True)
        except subprocess.CalledProcessError:
            continue
        print(output, flush=True)
        uid = destination(output)
        if uid:
            break
    else:
        raise SystemExit("No eligible installed iPhone simulator for Sofu")
    directory = Path(tempfile.mkdtemp(prefix="sofu-preview-"))
    results = directory / "Tests.xcresult"
    print("Local diagnostics:", directory, flush=True)
    run("xcodebuild", *project, "-destination", "platform=iOS Simulator,id=" + uid,
        "-destination-timeout", "45", "-parallel-testing-enabled", "NO",
        "-derivedDataPath", str(directory / "DerivedData"), "-resultBundlePath", str(results),
        *[f"-only-testing:{TARGET}/{suite}" for suite in SUITES],
        "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG SOFU_OFFLINE_TEST_HOST", "test")
    report = run("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(results), capture=True)
    verify_tests(json.loads(report))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 ios-sofu/scripts/validate_preview.py FULL_SHA")
    main(sys.argv[1])
