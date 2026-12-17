"""Run with python3 and swiftc. Check source guards, without importing the iOS SDK."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
# The same declaration can be required in multiple configurations.
MARKERS = {
    "Sofu/SofuApp.swift": {"struct SofuApp: App": "normal", "struct OfflineTestHost: App": "host"},
    "Sofu/Views/Profile/ProfileView.swift": {"StylingPreviewView()": "debug"},
    "Sofu/Views/Profile/StylingPreviewView.swift": {
        "struct StylingPreviewSnapshot {": "debug",
        "struct StylingPreviewView: View": "debug",
        "Task.detached(": "debug",
    },
    "Sofu/Engine/StylingPreviewResults.swift": {"struct StylingPreviewResults {": "debug"},
    "Sofu/Store/SofuStore.swift": {
        "init(previewFixture:": "host",
        "var previewSaveAttempts:": "host",
        "previewSaveAttempts = count + 1": "host",
    },
    "SofuTests/RecommendationComparisonTests.swift": {
        "func debugProfileEvidenceChangesScoreForRecordedHighWaistOnly(": "host",
        "func debugSessionPassesSceneLockAndWholeLookSkipWithoutSaving(": "host",
        "func debugPreviewLayoutAndPairedSessionResults(": "host",
        "func previewLeavesStoreAndSaveQueueUntouched(": "host",
        "func previewRejectsFallbackWeatherAndKeepsSameDayShift(": "host",
        "func recentHistoryOmitsOnlySeparatelyDecidedAccessories(": "host",
        "func quietPreviewKeepsSafetyAndFormEvidence(": "debug",
    },
}


def probe(root, debug, host):
    """Keep original nested Swift directives. Replace SDK-dependent code with unique types."""
    active = {"normal": not host, "debug": debug, "host": host}
    source, checks = [], []
    for path, markers in MARKERS.items():
        counts = dict.fromkeys(markers, 0)
        for number, line in enumerate((root / path).read_text().splitlines(), 1):
            if re.match(r"\s*#(?:if|elseif|else|endif)\b", line):
                source.append(line)
            if line.lstrip().startswith("//"):
                continue
            for marker, group in markers.items():
                if marker not in line:
                    continue
                counts[marker] += 1
                name = f"Guard{len(checks)}"
                declaration = f"enum {name} {{}} // {path}:{number}"
                source.append(declaration)
                # Missing expected names and duplicate forbidden names both fail type checking.
                checks.append(f"typealias Required{name} = {name} // {path}:{number}"
                              if active[group] else declaration)
        for marker, count in counts.items():
            expected = 2 if marker == "previewSaveAttempts = count + 1" else 1
            if count != expected:
                raise ValueError(f"{path}: expected {expected} occurrences of {marker}, found {count}")
    return "\n".join(source + checks)


def main():
    for debug, offline in [(False, False), (False, True), (True, False), (True, True)]:
        flags = (["-D", "DEBUG"] if debug else []) + (["-D", "SOFU_OFFLINE_TEST_HOST"] if offline else [])
        subprocess.run(["swiftc", "-typecheck", *flags, "-"], check=True, text=True,
                       input=probe(ROOT, debug, debug and offline))
        print("PASS", *flags or ["Release"])


if __name__ == "__main__":
    main()
