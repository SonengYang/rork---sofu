"""Run the dated history fixture against extracted methods, not the iOS Store."""
from pathlib import Path
import os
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


# Cairo skipped 00:00 on 2026-04-24. Set TZ only for this test process.
DST_CASE = "midnightGapKeepsThePlanAndPreviousWear"
DST_TEST = """
    @Test func midnightGapKeepsThePlanAndPreviousWear() throws {
        let clock = ISO8601DateFormatter()
        let evening = try #require(clock.date(from: "2026-04-23T18:00:00Z"))
        #expect(Calendar.current.component(.hour, from: evening) == 20)
        let next = try #require(Calendar.current.date(byAdding: .day, value: 1, to: evening))
        let key = DateKey.string(next)
        #expect(key == "2026-04-24")
        let first = DateKey.date(key)
        #expect(first == clock.date(from: "2026-04-23T22:00:00Z"))
        #expect(DateKey.date("2026-02-30") == nil)
        for (plan, worn) in [(key, "2026-04-23"), ("2026-04-25", key)] {
            let history = SofuStore.wearAdjust(key: plan, plans: [:],
                logs: [WearLog(date: worn, itemIds: ["shirt"])], mainIds: { $0 })
            #expect(history.recentPenalties == ["shirt": 5])
        }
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
        DST_TEST,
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
                                env={**os.environ, "TZ": "Africa/Cairo"}, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(result.stdout)
        result.check_returncode()
        for case in (CASE, DST_CASE):
            if f"Test {case}() passed" not in result.stdout:
                raise SystemExit(f"Missing passing Swift test: {case}")
        print("PASS extracted history only (synthetic Store, no iOS build)")


if __name__ == "__main__":
    main()
