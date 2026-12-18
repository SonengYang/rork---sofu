"""Offline Store/selection probe. Actual DayPlan Codable, no SwiftUI or user data."""
from pathlib import Path
import subprocess
import tempfile
from swift_declaration import declaration as decl

here = Path(__file__).resolve().parent
app = here.parents[1] / "ios-sofu/Sofu"
store = (app / "Store/SofuStore.swift").read_text()
models = (app / "Models/Models.swift").read_text()
view = (app / "Views/Profile/StylingPreviewView.swift").read_text()
v11 = (app / "Store/SofuStore+V11.swift").read_text()
parts = [decl(models, "struct DayPlan:"), decl(models, "extension DayPlan {"),
         decl(models, "struct WearLog:"), decl(models, "extension WearLog {")]
methods = [decl(store, "    func " + name + "(") for name in
           ("curationKey", "adoptInspiration", "toggleWear", "isPicked", "setPersonalization")]
methods.append(decl(v11, "    static func usable("))
ui = [decl(view, "    private struct Adoption {"), decl(view, "    private func offerAdoption("),
      decl(view, "    private func adopt(")]
fixture = (here / "AdoptionFixture.swift").read_text()
code = fixture.replace("// MODELS", "\n".join(parts)).replace("// STORE", "\n".join(methods)).replace("// VIEW", "\n".join(ui))
with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "Adoption.swift"
    src.write_text(code)
    exe = src.with_suffix("")
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
