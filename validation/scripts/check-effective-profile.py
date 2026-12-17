"""Run real Profile decoding and read projections with synthetic data, without UIKit."""
from pathlib import Path
import shutil
import subprocess
import tempfile

from swift_declaration import declaration

package = Path(__file__).resolve().parents[1]
ios = package.parent / "ios-sofu"
models = (ios / "Sofu/Models/Models.swift").read_text()
v11 = (ios / "Sofu/Models/Models+V11.swift").read_text()
styles = (ios / "Sofu/Engine/StyleProfileEngine.swift").read_text()
source = ["import Foundation"]
for file, prefix in [(styles, "nonisolated struct StyleTagSet:"),
                     (styles, "nonisolated struct StyleTagEvidence:"),
                     (models, "nonisolated struct PortraitInfo:"),
                     (models, "struct Profile:"),
                     (v11, "extension Profile {")]:
    # Linux Swift 6.1 lacks type-level nonisolated.
    source.append(declaration(file, prefix).removeprefix("nonisolated "))

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    shutil.copyfile(package / "Package.swift", root / "Package.swift")
    src = root / "Sources/StylingCore"
    src.mkdir(parents=True)
    (src / "Profile.swift").write_text("\n".join(source))
    cases = root / "Tests/StylingCoreTests"
    cases.mkdir(parents=True)
    tests = (ios / "SofuTests/EffectiveProfileTests.swift").read_text()
    (cases / "EffectiveProfileTests.swift").write_text(
        tests.replace("@testable import Sofu", "@testable import StylingCore"))
    subprocess.run(["swift", "test", "--package-path", temp], check=True)
