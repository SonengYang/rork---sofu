"""Offline Store/selection probe. Actual DayPlan Codable, no SwiftUI or user data."""
from pathlib import Path
import os
import re
import subprocess
import tempfile
from swift_declaration import declaration as decl, one_line, bottom_length_rules

here = Path(__file__).resolve().parent
app = here.parents[1] / "ios-sofu/Sofu"
store = (app / "Store/SofuStore.swift").read_text()
models = (app / "Models/Models.swift").read_text()
view = (app / "Views/Profile/StylingPreviewView.swift").read_text()
v11 = (app / "Store/SofuStore+V11.swift").read_text()
parts = [decl(models, "struct WearTasteUndo:"), decl(models, "nonisolated enum DayIntent:").removeprefix("nonisolated "),
         decl(models, "struct FuturePlan:"), decl(models, "extension FuturePlan {"),
         decl(models, "struct DayPlan:"), decl(models, "extension DayPlan {"),
         decl(models, "struct WearLog:"), decl(models, "extension WearLog {")]
methods = [decl(store, "    func " + name + "(") for name in
           ("pickChoice", "logWrite", "inspirationFormStyle", "rejectablePlan", "rejectToday", "curationKey", "inspirationAdoptionIssue", "unavailablePins", "adoptInspiration", "toggleWear", "isPicked", "setPersonalization")]
methods.append(decl(store, "    static func matchesDisplayedPieces("))
methods.append(decl(store, "    static func boundedWriteLog("))
# Synchronous active-scene calls only. Weather and cloud tasks never run.
root = (app / "ContentView.swift").read_text()
resume = root.split("if phase == .active, store.state.onboarded {", 1)[1].split("Task {", 1)[0]
startup = decl(store, "    func startup(").split("async {", 1)[1].split("        checkMilestones()", 1)[0]
finishing = (app / "Views/Today/FinishingSheet.swift").read_text()
projection = decl(finishing, "    private var accessory: some View {").split("return VStack", 1)[0].split("{", 1)[1]
methods.append("    func finishingIDs() -> [String] { let store = self\n" + projection + "return picks.map(\\.id)\n    }")
methods.append(next(line for line in store.splitlines() if "private var activatedDay:" in line).replace("@ObservationIgnored ", ""))
methods.append(decl(store, "    func activateDayIfNeeded("))
methods.append("    func resume() { let store = self\n" + resume + "\n    }")
methods.append("    func restart() {\n" + startup + "\n    }")
chain = (app / "Store/SofuStore+Chain.swift").read_text()
gate = chain.split("        guard let p = state.plans[key]", 1)[1].split("else { return }", 1)[0]
methods.append("    func mayAutoReplace(_ key: String) -> Bool { guard let p = state.plans[key]" + gate + "else { return false }; return true }")
generation = decl((app / "Store/SofuStore+V10.swift").read_text(), "    func generateDress(")
fence = generation.split("// An explicit choice may have arrived while the old generator awaited its result.", 1)[1].split("state.choiceSets[key2] =", 1)[0]
stage = generation[generation.index("        plan.occasion = occasion"):generation.index("        await AnchorLibrary")]
methods.append("""
    func stageDress(_ key: String) -> DayPlan {
        var plan = state.plans[key]!
        let occasion = Occasion.casual, purpose = "休闲", source = "auto"
        let lockedId: String? = nil
""" + stage + """
        return plan
    }
""")
inputs = generation[generation.index("        let wardrobe ="):generation.index("        // 复查（12-12）")]
capture = generation[generation.index("        let followsDisplay"):generation.index("        // 12-13：daily")]
methods.append("""
    func pendingDress(key: String? = nil, daily: Bool = false) -> () -> String? {
""" + capture + """
        let before = state.plans[key]!
""" + inputs + """
        return { [self] in
""" + fence + """
            return nil
        }
    }
""")
methods.append("    func lateResultIssue(_ key: String, before: DayPlan) -> String? { let formLock = state.tomorrowLockedId; let followsDisplay = true\n" + inputs + fence + "return nil\n    }")
# Run only the post-migration local activation in CloudSync.apply, never its network calls.
sync = decl((app / "Store/CloudSync.swift").read_text(), "    private func apply(")
post_merge = sync.split("store.migrateLoaded()", 1)[1].split("applying = false", 1)[0]
methods.append("    func resumeMerged(showProgress: Bool = false) { let store = self\n" + post_merge + "\n    }")
core = app / "Engine/StylingCore"
core_models = (core / "StylingCoreModels.swift").read_text()
parts += [decl(core_models, prefix) for prefix in (
    "enum StylingGarmentRole:", "enum GarmentAvailability:", "enum GarmentFitObservation:",
    "struct StylingGarment:", "nonisolated func plannerMaterialFeel(", "nonisolated func styleFitTag(")]
parts.append((core / "LegacyItemAdapter.swift").read_text())
# Single and batch review share the same draft editor. Existing garments edit a local copy.
wardrobe = app / "Views/Wardrobe"
add = (wardrobe / "AddItemSheet.swift").read_text()
fits = add[add.index("    static let fits:"):add.index("    static let necks:")]
parts.append("enum ItemReviewForm {\n" + fits + decl(add, "    static func setFit(") + "\n}")
batch = (wardrobe / "BatchAddView.swift").read_text()
edit = (wardrobe / "ItemDetailView.swift").read_text()
assert all("ItemReviewForm(draft: $draft" in source for source in (add, batch))
assert "GarmentStyleMenu(item: $draft)" in add and "GarmentStyleMenu(item: $item)" in edit, "missing optional garment style editor"
assert "store.updateItem(item)" in edit and "onSave(draft)" in batch
parts.append("extension Item {\n" + decl(add, "    mutating func setGarmentStyle(") + "\n}")
# Keep the real decoded Profile, derived proportions and dated style tracks.
styles = (app / "Engine/StyleProfileEngine.swift").read_text()
proportions = (app / "Engine/Proportion.swift").read_text()
measure = (app / "Views/Profile/BodyMeasureSection.swift").read_text()
assert "editingSavedProfile: true" in (app / "Views/Profile/ProfileView.swift").read_text()
assert "Self.saveLength(" in decl(measure, "    private func commitLength(")
parts.append("enum MeasurementEntry {\n" + decl(measure, "    static func number(") +
             "\n" + decl(measure, "    static func saveLength(") + "\n}")
parts.append(styles.split("    static func anchorBonus(")[0].replace("nonisolated ", "") + "}")
parts.append(proportions.split("    static func parseThree(")[0].replace("nonisolated ", "") + "}")
parts.extend([decl(models, "nonisolated struct PortraitInfo:").removeprefix("nonisolated "),
              decl(models, "struct Profile:"), decl((app / "Models/Models+V11.swift").read_text(), "extension Profile {"),
              decl(core_models, "nonisolated func recordedMaterialTag("), decl(core_models, "nonisolated func styleColorTag("),
              decl((core / "LegacyStylingInputAdapter.swift").read_text(), "extension StyleTrack {")])
profile_store = (app / "Store/SofuStore+StyleProfile.swift").read_text()
methods.extend([decl(profile_store, "    private func likedDayEvidence("), decl(profile_store, "    func makeStyleTracks(")])
# Exercise the actual AppState declarations/decode lines for the form only.
app_state = decl(models, "struct AppState: Codable")
form_lines = [line for line in app_state.splitlines() if line.strip().startswith(
    ("var tomorrowStyle:", "var writeLog:", "tomorrowStyle = try", "writeLog = try"))]
assert len(form_lines) == 4
parts.append("struct StoredForm: Codable {\n" + "\n".join(form_lines[:2]) +
             "\n    init() {}\n    init(from decoder: Decoder) throws {\n        let c = try decoder.container(keyedBy: CodingKeys.self)\n" +
             "\n".join(form_lines[2:]) + "\n    }\n}")
codec = decl((app / "Store/CloudSync.swift").read_text(), "    static func encode(")
parts.append("extension CloudSync {\n" + codec.replace("_ s: AppState", "_ s: StoredForm") + "\n}")
parts.append("enum CloudSync {\n" + decl((app / "Store/CloudSync.swift").read_text(), "    static func mergePlans(") + "\n}")
parts.append(decl((app / "Models/TasteModels.swift").read_text(), "nonisolated struct Curation:").removeprefix("nonisolated "))
parts.append((app / "Engine/SceneBook.swift").read_text().replace("nonisolated enum SceneBook", "enum SceneBook"))
methods.append(decl((app / "Store/SofuStore+V8.swift").read_text(), "    func reusableTryOn("))
methods.append(decl((app / "Store/SofuStore+V8.swift").read_text(), "    static func stableHash("))
methods.append(decl(store, "    static func planCurationKey("))
methods.append(decl(store, "    func memo<T>("))
methods += [decl(store, "    private func inspirationEvidence("), decl(store, "    private func inspirationStamp("), decl(store, "    func inspirationContext("),
            decl(v11, "    func shifted("), decl((app / "Store/SofuStore+V10.swift").read_text(), "    static func autoOccasion(")]
parts += [decl(core_models, "enum StyleExpression:"), decl(core_models, "struct StylingPreferenceProfile:")]
adapter = (core / "LegacyStylingInputAdapter.swift").read_text()
parts.append("enum LegacyStylingInputAdapter {\n" + decl(adapter, "    static func dailyRain(") + "\n" + decl(adapter, "    static func preferences(") +
             "\n" + decl(adapter, "    private static func uniquePreservingOrder(") + "\n}")
travel = (app / "Engine/TravelAdvisor.swift").read_text()
parts.append(travel.split("    static func luminance(")[0].replace("nonisolated ", "")
             + next(line for line in travel.splitlines() if line.startswith("    static func text("))
             + "\n" + travel[travel.index("    static func isHeel("):travel.index("    static func isSandal(")] + "\n}")
methods.append(decl(v11, "    static func usable("))
methods.extend([decl(v11, "    func recPool("), decl(v11, "    var starterPlannerTitle:"),
                decl(store, "    static func hasClothingBase(")])
# Run the real template save; only template construction and automatic plan generation are stubbed.
methods.append(decl(v11, "    func addTemplates("))
parts.append("enum ColdStart { typealias Option = Item; static func item(_ input: Item) -> Item { input }\n" + decl((app / "Engine/V11Engines.swift").read_text(), "    static func needed(") + "\n}")
parts.append(decl((app / "Models/Seed.swift").read_text(), "nonisolated enum DateKey {").removeprefix("nonisolated "))
# Actual dated history; fixture has no separately decided accessories or archived V8 choices.
v10 = (app / "Store/SofuStore+V10.swift").read_text()
parts.append((app / "Engine/WearHistory.swift").read_text().replace("nonisolated struct", "struct"))
parts.append("enum Jewelry { static func isDecided(_ item: Item) -> Bool { false } }")
methods.append(decl(store, "    func plannerWearInputs("))
methods.append(decl(v10, "    func wearInputs(").replace("v8.outfits", "[:]"))
methods.append(decl(v10, "    nonisolated static func wearAdjust("))
# Only the clock and cache collaborators are synthetic. Run the actual local rollover.
methods.append(next(line for line in store.splitlines() if "static let eveningStartHour" in line))
clock = decl(store, "    var displayKey: String {")
assert clock.count("let now = Date.now") == 1
methods.append(clock.replace("let now = Date.now", "let now = instant"))
palette = add[add.index("    static let colorTiers:"):add.index("    static let fits:")]
parts.append("extension ItemReviewForm {\n" + palette.replace("ColorTone", "Item.Tone") +
             decl(add, "    static func setColor(").replace("ColorTone", "Item.Tone") + "\n}")
anchors = (app / "Engine/Anchors.swift").read_text()
def table(prefix):
    return prefix + anchors.split(prefix, 1)[1].split("\n    ]", 1)[0] + "\n    ]"
parts.append("enum AnchorParser {\n" + table("    static let colours:") + "\n" + table("    static let subtypeWords:") + "\n}")
parts.append("enum ColorScience {\n" + decl((app / "Engine/OutfitScorer.swift").read_text(), "    static func isValidHex(") + "\n}")
portrait = next(path for path in app.rglob("Portrait.swift") if "enum TryOnGenerator" in path.read_text())
methods.append(decl(store, "    static func tryOnPiece("))
parts.append("enum TryOnGenerator {\n" + decl(portrait.read_text(), "    struct Piece:") + "\n" + decl(portrait.read_text(), "    static func describe(") + "\n}")
for prefix in ["func tryOnInputStamp(", "static func hasTryOnFile(", "func availableTryOn(", "func journalTryOn(", "func currentDayTryOn(", "func tryOnKey(", "static func completeInspiration(", "func inspirationIssue(", "func items(baseOnly:", "func items(_ dayPlan:", "private static func resolvedItems(",
               "var curation: Curation?", "private func syncWornPlans(", "static func backfilledWearLog("]:
    methods.append(decl(store, "    " + prefix))
# Count direct getter reads in the SwiftUI render path, not live action
# checks, which must still consult the Store after a suspension.
render = view.split("    var body: some View {", 1)[1].split("    private func syncPlanDate(", 1)[0]
reads = len(re.findall(r"\brequest\b", render))
assert reads == 1, f"expected one shared request per render, found {reads} getter sites"
# The request already observes Store items. Closing the sheet must not force
# another task after cancellation or an already observed save.
assert ".sheet(isPresented: $addingItem) {" in view, "add-item dismissal forces a fresh planner request"
parts.append(decl(view, "struct StylingPreviewSession:"))
ui = [decl(view, "    private " + prefix) for prefix in (
    "struct Forecast:", "struct Request:", "var request:", "func isCurrent(", "func changeLock(", "func syncPlanDate(",
    "struct TryOnSelection:", "func clearTryOn(", "func matches(", "func checkLocalSources(", "func offerTryOn(")]
ui.append("    @MainActor\n" + decl(view, "    private func renderTryOn("))
ui += [decl(view, "    private func alreadyAdopted("), decl(view, "    private struct Adoption {"), decl(view, "    private func offerAdoption("),
      decl(view, "    private func adopt(")]
# Exercise the real view task and gate. Count snapshot starts instead of running the engine.
compare = decl(view, "    private func compare(")
gate = decl((app / "Engine/StylingPreviewResults.swift").read_text(), "    @MainActor final class RequestGate")
ui.append(gate)
ui.append("    @MainActor private var gate = RequestGate()")
ui.append(next(line for line in view.splitlines() if "var completedRevision:" in line).replace("@State ", ""))
ui.append("    @MainActor\n" + compare.split("        let snapshot = StylingPreviewSnapshot")[0] + """
        starts += 1
        displayedRequest = current
        if interrupted { return }
        let result = StylingPreviewResults(looks: [.init(ids: ["top", "pants", "shoe"])])
""" + compare.split("            guard gate.accepts(ticket), isCurrent(current) else { return }")[1].split("            return")[0] + "    }")
ui.append(decl(view, "    private static func displayNames("))
assert "names = Self.displayNames(input.items)" in view and "choice.pieceNames" in view
# Execute the snapshot's dated form guard before anchor lookup.
guard = view.split("        self.input = input", 1)[1].split("            let pool = DressChain.pool", 1)[0]
assert "let selection = store.inspirationFormStyle(" in guard
ui.append("""
    private func previewStyle() -> String? {
        let key = store.displayKey
        guard let base = store.state.plans[key] else { return nil }
        let saved: DayPlan? = base
        let plan = session.apply(to: base)
""" + guard + """
            return selection
        }
        return nil
    }
""")
fixture = (here / "AdoptionFixture.swift").read_text().replace("// REC_POOL", "var metal, jewelrySub, glassesStyle, structure: String?\n    // REC_POOL")
layering = (app / "Engine/Layering.swift").read_text()
stylist = (app / "Engine/Stylist.swift").read_text()
warmth = (app / "Engine/Warmth.swift").read_text()
fixture = fixture.replace("    // WEAR_ORDER", layering[layering.index("    enum Level"):layering.index("    static func isTrousers")] + decl(layering, "    static func wearOrder("))
fixture = fixture.replace("struct Stylist {", "struct Stylist {\n" + stylist[stylist.index("    nonisolated static func isShirt("):stylist.index("    /// Whether `base`")])
# No accessory warmth in this fixture. Use production upper-body layer and warmth logic.
parts.append("enum ProbeAcc { case scarf, hat }\nextension Item { var accKind: ProbeAcc? { nil } }\n" +
             warmth[warmth.index("enum Warmth {"):warmth.index("    /// Total warmth")] + "}")
fixture = fixture.replace("    // TRY_ON_ROLE", decl((app / "Engine/Layering.swift").read_text(), "    static func tryOnRole("))
fixture = fixture.replace("    // READY", next(line for line in store.splitlines() if line.startswith("    var tryOnReady:")))
attrs = (app / "Engine/ItemAttrs.swift").read_text()
parts.append(bottom_length_rules(app / "Engine"))
# Only the structure field is consumed by the real try-on fabric line.
structure = next(line.strip() for line in decl(attrs, "    static func resolve(").splitlines() if line.strip().startswith("structure:"))
parts.append("extension ItemAttrs {\n" + decl(attrs, "    static func feelStructure(") +
             "\n    struct Resolved { let structure: String? }\n    static func resolve(_ i: Item) -> Resolved { let t = text(i); return Resolved(" + structure.rstrip(",") + ") }\n}")
parts.append("enum TryOnDetail {\n" + decl((app / "Engine/TryOnDetail.swift").read_text(), "    static func materialLine(") + "\n}")
fixture = fixture.replace("    // SKIRT", one_line((app / "Engine/Stylist.swift").read_text(), "isSkirt"))
fixture = fixture.replace("    // SIGNATURE", decl((app / "Engine/Stylist.swift").read_text(), "    static func signature("))
fixture = fixture.replace("    // REC_POOL", next(line for line in models.splitlines() if line.startswith("    var inRecPool:")))
v4 = (app / "Store/SofuStore+V4.swift").read_text()
parts.append(decl(models, "nonisolated struct City:").removeprefix("nonisolated "))
methods.append(decl(v4, "    private static func cityName("))
methods.append(decl(v4, "    func weather("))
methods.append("    @MainActor\n" + decl(v4, "    func drawFutureTryOn("))
for name in ("updateItem", "futurePlan", "futurePieces", "futureSelectionIssue", "futureTryOnKey", "chooseFuture", "applyChosenFuturePlan", "journalInspiration", "journalInspirationContents"):
    methods.append(decl(v4, "    func " + name + "("))
methods.append(next(line for line in v4.splitlines() if line.startswith("    func journalEntry(")))
# Exercise the actual home card condition. The fixture records SixScore calls, not scores.
today = (app / "Views/Today/TodayView.swift").read_text()
weatherInput = today.split("WeatherCard(outfit: ", 1)[1].split(", cityOverride:", 1)[0]
methods.append("    func weatherPieces(_ plan: DayPlan) -> [Item] { let store = self; let items = store.items(); return " + weatherInput + " }")
assert "if let today = store.eveningWearPlan {" in today and "let plan = store.eveningWearPlan" in today
methods.append(decl(store, "    var eveningWearPlan:"))
tap = today.split('    private var wornSheet:', 1)[1].split('            Button {', 1)[1].split('            } label:', 1)[0]
methods.append("    func tapEveningWear(_ plan: DayPlan?) { let store = self; var showWorn = true\n" + tap + "        _ = showWorn\n    }")
# Drive the actual Home swap/restore actions with a retained rendered plan.
for method in ("swap(", "revertSwaps("):
    methods.append(decl(store, "    func " + method))
for action, prefix in [("tapSwap", "store.swap("), ("tapRestore", "store.revertSwaps(")]:
    [line] = [line for line in today.splitlines() if prefix in line]
    call = line.split("withAnimation(.smooth) { ", 1)[1].split(" }", 1)[0]
    methods.append("    func " + action + "(_ plan: DayPlan, _ item: Item) { let store = self; " + call.replace("(slot,", "(item.slot,") + " }")
# Stop Home at the service await. Drive the real completion with a synthetic response.
ui.append(today[today.index("    @State private var tomorrowError"):today.index("    @State private var tryOnLoadingChoice")].replace("@State ", ""))
ui.append(decl(today, "    private func runDress(")
          .replace("Task {", "do {")
          .replace("let msg = await store.generateDress(auto: auto, relax: relax)", "finishHome = { [self] msg in")
          .replace("withAnimation(.smooth)", "do")
          .replace("FreeCombinator.lowMatch", '"lowMatch"') + "}")
assert "} else if generatingTomorrow {" in today
[condition] = [line.strip() for line in today.splitlines() if "store.outfitScore(items.map" in line]
assert condition.startswith("if ") and condition.endswith("{")
fixture = fixture.replace("// HOME_SCORE", condition)
methods.append(decl(store, "    var canDress:"))
[home_input] = [line.strip() for line in today.splitlines() if line.strip().startswith("if store.canDress && !store.needsColdStart")]
assert "dressInput(plan)" in today.split(home_input, 1)[1].split("}", 1)[0]
fixture = fixture.replace("// HOME_INPUT", home_input)
# The normal Home entry must stay outside the legacy generator's disabled controls.
content = decl(today, "    private func content(")
header = today.split("    /// Evening:", 1)[0].split("    private func header(", 1)[-1]
assert 'NavigationLink("搭配灵感") { StylingPreviewView(compareLegacy: false) }' in header, "normal Home has no direct planner entry"
assert "if showPlanner {" in header and "generatingTomorrow" not in header
[route] = [line.strip() for line in content.splitlines() if line.strip().startswith("header(showPlanner: ")]
fixture = fixture.replace("// HOME_ROUTE", "return " + route[len("header(showPlanner: "):-1])
methods.append(decl(store, "    func outfitScore("))
journal_source = (app / "Views/Journal/JournalView.swift").read_text()
future_view = journal_source.split("struct FuturePlanView:", 1)[1]
[index_binding] = [line.strip() for line in future_view.splitlines() if line.strip() == "let displayedIndex = page"]
[pieces_binding] = [line.strip() for line in future_view.splitlines() if "let displayedPieces = store.futurePieces(" in line]
fixture = fixture.replace("// FUTURE_SELECTION", index_binding + "\n            " + pieces_binding)
[tap] = [line.strip() for line in future_view.splitlines() if "selectionError = store.chooseFuture(" in line]
fixture = fixture.replace("// FUTURE_TAP", "\n                " + tap)
parts.append(decl(journal_source, "enum JournalRoute:"))
fixture = fixture.replace("// OPEN_DAY", decl(journal_source, "    private func open("))
journal = journal_source.splitlines()
reads = [line for line in journal if line.strip().startswith(("let log = store.state.logs.first", "let items = (log?.itemIds"))]
assert len(reads) == 2
fixture = fixture.replace("// JOURNAL_READS", "\n".join(reads))
taste = (app / "Engine/TasteEngine.swift").read_text()
parts.append(taste.split("// MARK: Matching")[0] + "}")
parts.append((app / "Models/TasteModels.swift").read_text().split('/// "不需要"')[0].replace("nonisolated struct", "struct"))
methods.append(decl(store, "    func learn(").replace("{", "{ learning += 1;", 1))
code = fixture.replace("// MODELS", "\n".join(parts)).replace("// STORE", "\n".join(methods)).replace("// VIEW", "\n".join(ui))
with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "Adoption.swift"
    src.write_text(code)
    exe = src.with_suffix("")
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True, env={**os.environ, "TZ": "Asia/Shanghai"})
