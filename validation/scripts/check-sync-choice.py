"""Run extracted CloudSync reconciliation and choice with synthetic Store and network boundaries."""
from pathlib import Path
import subprocess
import tempfile
from swift_declaration import declaration

source = (Path(__file__).resolve().parents[2] / "ios-sofu/Sofu/Store/CloudSync.swift").read_text()
methods = [declaration(source, p) for p in (
    "    private func reconcile(", "    func choose(", "    static func hasContent(")]
if "    private static func carriesPortrait(" in source:
    methods.append(source[source.index("    private static func carriesPortrait("):source.index("    // MARK: First sign-in")])
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "Probe.swift"
    path.write_text(Path(__file__).with_name("SyncChoiceFixture.swift").read_text()
                    .replace("// METHODS", "\n".join(methods)))
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", path, "-o", path.with_suffix("")], check=True)
    subprocess.run([path.with_suffix("")], check=True)
