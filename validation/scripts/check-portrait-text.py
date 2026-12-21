"""Exercise actual Store methods with in-memory fakes only. No UIKit, AI or files from the app."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from swift_declaration import declaration

package = Path(__file__).resolve().parents[1]
store = (package.parent / "ios-sofu/Sofu/Store/SofuStore.swift").read_text()
block = store[store.index("    var generatingTryOns:"):store.index("    var analyzingDNA")]
block += store[store.index("    struct JournalReview {"):store.index("    var tripBusy")]
block += declaration(store, "    private func acceptsJournalPortrait(") + "\n"
methods = ["setPortraitConsent", "setBodyPhotos", "addBodyPhotos", "removeBodyPhoto",
           "analyzePortrait", "declinePendingPortrait", "acceptPendingPortrait", "checkJournalPortrait"]
block += declaration(store, "    private func retirePortraitText(") + "\n"
code = block.replace("@ObservationIgnored ", "") + "\n".join(declaration(store, "    func " + name + "(") for name in methods)
v4 = (package.parent / "ios-sofu/Sofu/Store/SofuStore+V4.swift").read_text()
code += "\n" + declaration(v4, "    func generateFlat(") + "\n"
code += "\n" + v4[v4.index("    // MARK: Portrait images"):v4.index("    // MARK:", v4.index("    func deletePortraitAndPhotos"))]
fixture = Path(__file__).with_name("PortraitTextFixture.swift").read_text()
retire = next(line.strip() for line in store.splitlines() if " { retireDirectionJobs() }" in line)
assert "itemsCache = nil\n            retireStaleFlats()" in store
fixture = fixture.replace("var state = State()", "var state = State() { didSet { " + retire + "; retireStaleFlats(); retireInvalidAdoptedTryOns() } }")
models = (package.parent / "ios-sofu/Sofu/Models/Models.swift").read_text()
fixture = fixture.replace("// PORTRAIT_RESULTS", models[models.index("    struct PortraitStamp:"):models.index("    // End portrait results")])
v8 = (package.parent / "ios-sofu/Sofu/Store/SofuStore+V8.swift").read_text()
code += "\n" + next(line for line in v8.splitlines() if line.startswith("    func hairIdeaKey("))
for source, prefix in [(store, "    static func selectedAccessories("), (store, "    static func hasTryOnFile("), (store, "    func availableTryOn("), (store, "    func currentDayTryOn("), (store, "    func tryOnActionTitle("), (store, "    func generateTryOn("), (v8, "    func reusableTryOn("),
                       (v8, "    static func stableHash("), (v8, "    func availableHairIdea("), (v8, "    func generateHairIdea("), (store, "    static func completeInspiration("), (store, "    static func hasClothingBase("),
                       ((package.parent / "ios-sofu/Sofu/Store/SofuStore+V11.swift").read_text(), "    static func usable("),
                       (v8, "    var needsNewDirections:"), (v8, "    func directionPieces("), (v8, "    func chooseDirection("), (v8, "    func directionKey("), (v8, "    func drawDirectionImages("), (v8, "    func generateDirectionTryOn(")]:
    code += "\n" + declaration(source, prefix)
engine = package.parent / "ios-sofu/Sofu/Engine"
code += "\n" + declaration(store, "    static func setting(") + "\n" + declaration(store, "    func tryOnSetting(")
fixture += "\n" + (engine / "SceneBook.swift").read_text().replace("nonisolated enum", "enum")
book = (engine / "Stylist.swift").read_text()
for prefix in ("nonisolated enum Occasion:", "nonisolated struct OccasionRule:", "nonisolated struct DailyStyle:"):
    fixture += "\n" + declaration(models, prefix).removeprefix("nonisolated ")
fixture += "\nenum OccasionBook {\n" + book[book.index("    static let rules:"):book.index("    static func rule(")]
fixture += declaration(book, "    static func rule(") + "\n}\n"
fixture += "private extension Profile {\n" + declaration((engine.parent / "Models/Models+V11.swift").read_text(), "    nonisolated var skin: String {") + "\n}\n"
fixture += "private enum DailyStyler {\n" + declaration((engine / "StyleBook.swift").read_text(), "    static func rules(outfit:") + "\n}\n"
fixture += Path(__file__).with_name("TryOnFixture.swift").read_text()
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    shutil.copyfile(package / "Package.swift", root / "Package.swift")
    src = root / "Sources/StylingCore"
    src.mkdir(parents=True)
    (src / "Empty.swift").touch()
    tests = root / "Tests/StylingCoreTests"
    tests.mkdir(parents=True)
    (tests / "Portrait.swift").write_text(fixture.replace("// STORE_METHODS", code))
    subprocess.run(["swift", "test", "--package-path", temp], check=True, timeout=120)
