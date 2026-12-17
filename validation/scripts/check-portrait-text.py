"""Exercise actual Store methods with in-memory fakes only. No UIKit, AI or files from the app."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from swift_declaration import declaration

package = Path(__file__).resolve().parents[1]
store = (package.parent / "ios-sofu/Sofu/Store/SofuStore.swift").read_text()
block = store[store.index("    var tryOnFailed:"):store.index("    var analyzingDNA")]
methods = ["setPortraitConsent", "setBodyPhotos", "addBodyPhotos", "removeBodyPhoto",
           "analyzePortrait", "declinePendingPortrait", "acceptPendingPortrait", "checkJournalPortrait"]
block += declaration(store, "    private func retirePortraitText(") + "\n"
code = block + "\n".join(declaration(store, "    func " + name + "(") for name in methods)
v4 = (package.parent / "ios-sofu/Sofu/Store/SofuStore+V4.swift").read_text()
code += "\n" + v4[v4.index("    // MARK: Portrait images"):v4.index("    // MARK:", v4.index("    func deletePortraitAndPhotos"))]
fixture = Path(__file__).with_name("PortraitTextFixture.swift").read_text()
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
