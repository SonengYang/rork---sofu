"""Run the dated history fixture against extracted methods, not the iOS Store."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from swift_declaration import declaration

PACKAGE = Path(__file__).resolve().parents[1]
IOS = PACKAGE.parent / "ios-sofu"
CASE = "sparseWardrobeUsesOnlyPriorHistory"

# Only the fields accessed by this fixture. No persistence, UI, or date logic.
STUBS = """import Foundation
import Testing
@testable import StylingCore

struct DayPlan {
    var date: String
    var occasion: Occasion
    var baseItemIds: [String]
    var worn = false
    var picked: Bool?
}
struct V8State { var outfits: [String: String] = [:] }
struct AppState {
    var items: [Item] = []
    var v8: V8State?
    var plans: [String: DayPlan] = [:]
    var logs: [WearLog] = []
}
final class SofuStore {
    var state: AppState
    init(previewFixture: AppState) { state = previewFixture }
    var itemsById: [String: Item] {
        Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
"""


def main():
    store = IOS / "Sofu/Store"
    source = (store / "SofuStore+V10.swift").read_text()
    tests = (IOS / "SofuTests/RecommendationComparisonTests.swift").read_text()
    date = declaration((IOS / "Sofu/Models/Seed.swift").read_text(), "nonisolated enum DateKey {")
    probe = "\n".join([
        STUBS,
        declaration((store / "SofuStore+V8.swift").read_text(), "    var v8: V8State {"),
        declaration(source, "    func wearInputs("),
        declaration(source, "    nonisolated static func wearAdjust("),
        "}",
        date.removeprefix("nonisolated "),  # Swift 6.1 lacks type-level nonisolated.
        declaration((IOS / "Sofu/Models/Models.swift").read_text(), "struct WearLog:"),
        "struct ExtractedHistoryTests {",
        declaration(tests, f"    @Test func {CASE}("),
        "}",
    ])
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        shutil.copyfile(PACKAGE / "Package.swift", root / "Package.swift")
        shutil.copytree(PACKAGE / "Sources", root / "Sources")
        cases = root / "Tests/StylingCoreTests"
        cases.mkdir(parents=True)
        (cases / "History.swift").write_text(probe)
        result = subprocess.run(["swift", "test", "--package-path", temp],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(result.stdout)
        result.check_returncode()
        if f"Test {CASE}() passed" not in result.stdout:
            raise SystemExit(f"Missing passing Swift test: {CASE}")
        print("PASS extracted history only (synthetic Store, no iOS build)")


if __name__ == "__main__":
    main()
