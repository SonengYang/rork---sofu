"""Run with python3 and swiftc. Check source guards, without importing the iOS SDK."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
# The same declaration can be required in multiple configurations.
MARKERS = {
    "Sofu/SofuApp.swift": {"struct SofuApp: App": "normal", "struct OfflineTestHost: App": "host"},
    "Sofu/Views/Profile/ProfileView.swift": {
        'row("搭配灵感"': "planner",
        'row("新版穿搭试用"': "trial",
        'row("推荐对照"': "debugOnly",
    },
    "Sofu/Views/Profile/StylingPreviewView.swift": {
        "struct StylingPreviewSnapshot {": "preview",
        "struct StylingPreviewView: View": "preview",
        'Button("确认生成")': "preview",
        'Label("已采用", systemImage: "checkmark")': "preview",
        'Button("换掉这套")': "preview",
        'Button("试穿这套")': "preview",
        'Picker("穿搭场景"': "preview",
        "AddItemSheet()": "preview",
        "DailyPhotosView()": "preview",
        "Task.detached(": "preview",
    },
    "Sofu/Views/Today/V11Cards.swift": {"StylingPreviewView(compareLegacy: false)": "planner"},
    "Sofu/Views/Today/TodayView.swift": {"NavigationLink(title) { StylingPreviewView(compareLegacy: false)": "planner"},
    "Sofu/Engine/StylingPreviewResults.swift": {"struct StylingPreviewResults {": "preview"},
    "Sofu/Store/SofuStore.swift": {
        "init(previewFixture:": "host",
        "var previewSaveAttempts:": "host",
        "previewSaveAttempts = count + 1": "host",
    },
    "SofuTests/RecommendationComparisonTests.swift": {
        "func debugProfileEvidenceChangesScoreForRecordedHighWaistOnly(": "host",
        "func debugSessionPassesSceneLockAndWholeLookSkipWithoutSaving(": "host",
        "func debugPreviewLayoutAndPairedSessionResults(": "host",
        "func selectedLookBecomesCalendarPlanBeforeWear(": "host",
        "func manualWardrobeCompletesEmptyHomePlanAfterConfirmation(": "host",
        "func previewLeavesStoreAndSaveQueueUntouched(": "host",
        "func previewRejectsFallbackWeatherAndKeepsSameDayShift(": "host",
        "func recentHistoryOmitsOnlySeparatelyDecidedAccessories(": "host",
        "func quietPreviewKeepsSafetyAndFormEvidence(": "debug",
    },
}


def probe(root, debug, host, trial=False, planner=False):
    """Keep original nested Swift directives. Replace SDK-dependent code with unique types."""
    active = {"normal": not host, "debug": debug, "host": host, "trial": trial,
              "debugOnly": debug and not trial, "preview": debug or trial or planner,
              "planner": planner or (debug and not trial)}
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
            expected = 2 if marker in ("previewSaveAttempts = count + 1", "DailyPhotosView()") else 1
            if count != expected:
                raise ValueError(f"{path}: expected {expected} occurrences of {marker}, found {count}")
    return "\n".join(source + checks)


def check_direction_card():
    # Type-check the actual conditional and modifier with a tiny result builder.
    # This checks Swift expression placement only, not SwiftUI rendering.
    source = (ROOT / "Sofu/Views/Today/DirectionView.swift").read_text()
    start = source.index("} else if store.needsNewDirections {") + len("} else if store.needsNewDirections {")
    modifier = ".card(padding: 16)"
    block = source[start:source.index(modifier, start) + len(modifier)]
    probe = """
struct Node {
    func card(padding: Int) -> Node { self }
    func buttonStyle(_ style: OutlineButtonStyle) -> Node { self }
}
@resultBuilder enum Builder {
    static func buildBlock(_ nodes: Node...) -> Node { Node() }
    static func buildOptional(_ node: Node?) -> Node { Node() }
    static func buildEither(first: Node) -> Node { first }
    static func buildEither(second: Node) -> Node { second }
}
struct OutlineButtonStyle {}
func Text(_ value: String) -> Node { Node() }
func Button(_ title: String, action: () -> Void) -> Node { Node() }
func VStack(@Builder content: () -> Node) -> Node { content() }
struct Store {
    let state = (curatorConsent: true, unused: false)
    let tryOnFailed = Set<String>()
    let tryOnReady = true
    func buildDirections() async {}
}
@Builder func cardBody(store: Store) -> Node {
""" + block + "\n}"
    subprocess.run(["swiftc", "-swift-version", "5", "-typecheck", "-"], input=probe, text=True, check=True)
    print("PASS direction card Swift result-builder placement")


def main():
    check_direction_card()
    project = (ROOT / "Sofu.xcodeproj/project.pbxproj").read_text()
    app = project.split('Build configuration list for PBXNativeTarget "Sofu" */ = {', 1)[1].split(");", 1)[0]
    release = re.search(r"(\w+) /\* Release \*/", app).group(1)
    settings = project.split(f"{release} /* Release */ = {{", 1)[1].split("};", 1)[0]
    if ('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) SOFU_OUTFIT_PLANNER";' not in settings
            or project.count("SOFU_OUTFIT_PLANNER") != 1 or "SOFU_RORK_TRIAL" in project):
        raise ValueError("Expected planner only in Sofu App Release, without trial flags")
    print("PASS Sofu App Release planner setting")
    for debug in (False, True):
        for mode in ("normal", "offline", "trial", "planner"):
            offline, trial, planner = mode == "offline", mode == "trial", mode == "planner"
            flags = (["-D", "DEBUG"] if debug else []) + (["-D", "SOFU_OFFLINE_TEST_HOST"] if offline else [])
            if trial:
                flags += ["-D", "SOFU_RORK_TRIAL"]
            if planner:
                flags += ["-D", "SOFU_OUTFIT_PLANNER"]
            subprocess.run(["swiftc", "-typecheck", *flags, "-"], check=True, text=True,
                           input=probe(ROOT, debug, debug and offline, trial, planner))
            print("PASS", *flags or ["Release"])


if __name__ == "__main__":
    main()
