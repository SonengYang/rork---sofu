"""Local Swift probe: production batch, attribute mapping and planner projection, fake photo service."""
from pathlib import Path
import subprocess
import tempfile
from swift_declaration import declaration as decl, one_line, bottom_length_rules

here = Path(__file__).resolve().parent
app = here.parents[1] / "ios-sofu/Sofu"
engine = app / "Engine"
core = engine / "StylingCore"
models = (core / "StylingCoreModels.swift").read_text()
v9 = (app / "Store/SofuStore+V9.swift").read_text()
store = (app / "Store/SofuStore.swift").read_text()
attrs = (engine / "ItemAttrs.swift").read_text()
wardrobe = (app / "Models/Models.swift").read_text()
taste = (app / "Models/TasteModels.swift").read_text()
parts = [decl(wardrobe, "nonisolated " + kind).removeprefix("nonisolated ") for kind in
         ("enum Slot:", "enum AccKind:", "enum ColorTone:", "enum ClothingStatus:", "struct Item:")]
parts += [decl(taste, "nonisolated struct " + name + ":").removeprefix("nonisolated ") for name in ("ItemTaste", "SizeAdvice")]
parts += ["extension Item {\n" + decl((engine / "GarmentKind.swift").read_text(), "    nonisolated mutating func setKind(") + "\n}",
         "enum PipelineProbe {\n" + decl((engine / "FivePipeline.swift").read_text(), "    static func tabooHit(") + "\n}",
         (core / "LegacyItemAdapter.swift").read_text()]
review = (app / "Views/Wardrobe/AddItemSheet.swift").read_text()
detail = (app / "Views/Wardrobe/ItemDetailView.swift").read_text()
assert "MiddleLayerToggle(item: $draft)" in review and "MiddleLayerToggle(item: $item)" in detail
assert "i.selectReviewedKind(k)" in review and "item.selectReviewedKind(kind)" in detail
assert 'flag != "slot"' in decl(review, "    private func sheetRow(")
batch = (app / "Views/Wardrobe/BatchAddView.swift").read_text()
assert "AddItemSheet.item(from: guess)" in batch and "draft = Self.item(from: guess)" in review
assert "item.recordLayerUncertainty(" in decl(review, "    static func item(from g:")
parts.append("extension Item {\n" + decl(review, "    mutating func recordLayerUncertainty(") +
             "\n" + decl(review, "    mutating func selectReviewedKind(") + "\n}")
parts += [decl(models, prefix).removeprefix("nonisolated ") for prefix in (
    "enum StylingGarmentRole:", "enum GarmentAvailability:", "enum GarmentFitObservation:",
    "struct StylingGarment:", "nonisolated func plannerMaterialFeel(", "nonisolated func styleFitTag(")]
code = (here / "AttributeBackfillFixture.swift").read_text().replace("// MODELS", "\n".join(parts))
code += "\nenum Stylist {\n" + one_line((engine / "Stylist.swift").read_text(), "isSkirt") + "\n}\n"
code += bottom_length_rules(engine) + "\n"
code += "extension ItemAttrs {\n" + "\n".join([decl(attrs, "    static func set(")]) + "\n}\n"
code = code.replace("// OPTIONS", attrs[attrs.index("    static let options:"):].split("\n    ]", 1)[0] + "\n    ]")
code = code.replace("// APPLY", decl((engine / "GarmentRecognizer.swift").read_text(), "    static func applyAttrs("))
code = code.replace("// BATCH", decl(v9, "    func backfillAttrsIfNeeded("))
assert "retireStaleAttrSources()" in decl(store, "    var state: AppState {")
job = store[store.index("    @ObservationIgnored var attrBatchID:"):store.index("    @ObservationIgnored private var itemsCache")]
code = code.replace("// JOB", job.replace("@ObservationIgnored ", "")).replace("/* OBSERVE */", "retireStaleAttrSources()")
with tempfile.TemporaryDirectory() as tmp:
    src = Path(tmp) / "Batch.swift"
    src.write_text(code)
    exe = src.with_suffix("")
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
