"""Run the App's Foundation-only forecast code and Swift Testing cases offline."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

PACKAGE = Path(__file__).resolve().parents[1]
IOS = PACKAGE.parent / "ios-sofu"


def declaration(source, prefix):
    # These declarations close at their original indentation. Fail on source drift.
    matches = list(re.finditer(r"^" + re.escape(prefix) + r".*?^" +
                               " " * (len(prefix) - len(prefix.lstrip())) + r"}$",
                               source, re.MULTILINE | re.DOTALL))
    if len(matches) != 1:
        raise ValueError(f"Expected one declaration for {prefix!r}")
    return matches[0].group()


def main():
    service = (IOS / "Sofu/Engine/WeatherService.swift").read_text()
    models = (IOS / "Sofu/Models/Models.swift").read_text()
    tests = (IOS / "SofuTests/SofuTests.swift").read_text()
    members = ["nonisolated private struct Forecast:", "static func decodeForecastDays(",
               "private static func city(", "static func sky(", "static func beaufort(", "static func symbol("]
    code = "\n".join([
        "import Foundation",
        declaration(models, "nonisolated struct City:"),
        declaration(service, "extension Array {"),
        "enum WeatherService {",
        *(declaration(service, "    " + member) for member in members),
        "}",
    ])
    # Swift 6.1 has no default MainActor isolation or type-level nonisolated.
    code = re.sub(r"nonisolated (?=(?:private )?struct )", "", code)
    suite = declaration(tests, "@MainActor\nstruct WeatherForecastDecodingTests {")
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        shutil.copyfile(PACKAGE / "Package.swift", root / "Package.swift")
        src = root / "Sources/StylingCore"
        cases = root / "Tests/StylingCoreTests"
        src.mkdir(parents=True)
        cases.mkdir(parents=True)
        (src / "Forecast.swift").write_text(code)
        (cases / "WeatherTests.swift").write_text(
            "import Foundation\nimport Testing\n@testable import StylingCore\n" + suite)
        subprocess.run(["swift", "test", "--package-path", temp], check=True)


if __name__ == "__main__":
    main()
