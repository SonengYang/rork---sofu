"""Run the Store's actual observation and DNA methods with suspended local fakes."""
from pathlib import Path
import subprocess
import tempfile
from swift_declaration import declaration

root = Path(__file__).resolve().parents[2]
s = (root / "ios-sofu/Sofu/Store/SofuStore.swift").read_text()
code = declaration(s, "    var state: AppState {")
code += "\n" + declaration(s, "    func retireDirectionJobs(")
code += "\n" + s[s.index("    var analyzingDNA"):s.index("    var tripBusy")]
for prefix in ["var likePhotos:", "var canReadLikes:"]:
    code += next(line for line in s.splitlines() if line.startswith("    " + prefix)) + "\n"
code += declaration(s, "    private func acceptsJournalPortrait(") + "\n"
for name in ["analyzeStyleDNA", "refineStyleDNA", "checkJournalPortrait"]:
    code += declaration(s, "    func " + name + "(") + "\n"
fixture = Path(__file__).with_name("StyleDNAFixture.swift").read_text()
v8 = (root / "ios-sofu/Sofu/Store/SofuStore+V8.swift").read_text()
# Retain the existing unstructured task handle solely to await its actual completion.
add = declaration(s, "    func addJournalPhoto(")
assert add.count("        Task {") == 1
code += add.replace("        Task {", "        tasks[image.ref] = Task {") + "\n"
review = declaration(v8, "    func readJournalPhoto(")
fixture += Path(__file__).with_name("JournalReviewFixture.swift").read_text().replace("// REVIEW_METHOD", review)
with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "Probe.swift"
    src.write_text(fixture.replace("// STORE_METHODS", code))
    # Linux Swift 6.1 Observation cannot link here. Check macro expansion
    # separately, then execute the same didSet and async bodies without UIKit.
    observed = Path(temp) / "Observed.swift"
    observed.write_text("import Observation\n" + src.read_text().replace("@MainActor final class Store", "@MainActor @Observable final class Store"))
    subprocess.run(["swiftc", "-typecheck", "-parse-as-library", "-swift-version", "6", str(observed)], check=True)
    exe = src.with_suffix("")
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True, timeout=15)
