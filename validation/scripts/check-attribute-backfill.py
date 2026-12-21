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
stub = (here / "AdoptionFixture.swift").read_text()
item = decl(stub, "struct Item:").replace("// REC_POOL", """
    var originalImg, structure, sheen, knit, neckline, sleeveType, jewelrySub, metal, hatStyle, glassesStyle: String?
    var attrsChecked, ripped: Bool?
""")
item = item.replace("let slot: Slot", "var slot: Slot")
taste = decl((app / "Models/TasteModels.swift").read_text(), "nonisolated struct ItemTaste:").removeprefix("nonisolated ")
parts = [taste, "extension Item {\n" + decl((engine / "GarmentKind.swift").read_text(), "    nonisolated mutating func setKind(") + "\n}",
         "enum PipelineProbe {\n" + decl((engine / "FivePipeline.swift").read_text(), "    static func tabooHit(") + "\n}",
         next(l for l in stub.splitlines() if l.startswith("enum Slot:")), next(l for l in stub.splitlines() if l.startswith("enum ClothingStatus")), item,
         (core / "LegacyItemAdapter.swift").read_text()]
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
