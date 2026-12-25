"""Read-only contract between the App engine and the SwiftPM validation target."""
import os
from pathlib import Path
import sys

ENGINE = Path("ios-sofu/Sofu/Engine")
CORE = ENGINE / "StylingCore"
PACKAGE = Path("validation/Sources/StylingCore")
# Explicit inventories catch simultaneous deletion as well as one-sided additions.
COPIES = {
    "LegacyItemAdapter.swift", "LegacyStylingInputAdapter.swift",
    "LegacyStylingShadowRunner.swift", "LegacyTechniqueAdvice.swift",
    "StylingCandidateGenerator.swift", "StylingCandidateRanker.swift",
    "StylingCoreModels.swift", "StylingCoreProtocols.swift", "StylingEngine.swift",
    "StylingHardConstraintChecker.swift", "StylingRuleEvaluator.swift",
}
LINKS = {"FlairTechniques.swift", "StylingPreviewResults.swift",
         "TravelAdvisor.swift", "WearHistory.swift", "Warmth.swift"}
STUB = "LegacyValidationStubs.swift"


def check(root):
    errors = []
    for folder in (ENGINE, CORE, PACKAGE):
        if (root / folder).is_symlink():
            errors.append(f"Unexpected directory link: {folder}")
    if errors:
        return errors
    for folder, expected in [(CORE, COPIES), (PACKAGE, COPIES | LINKS | {STUB})]:
        for directory, dirs, files in os.walk(root / folder, onerror=lambda e: errors.append(str(e))):
            for name in dirs + files:
                path = Path(directory) / name
                relative = path.relative_to(root / folder)
                if str(relative) not in expected and (name.endswith(".swift") or path.is_symlink()):
                    errors.append(f"Unclassified source or link: {folder / relative}")

    def regular(path):
        file = root / path
        if file.is_symlink() or not file.is_file():
            errors.append(f"Expected regular file: {path}")
            return False
        return True

    regular(PACKAGE / STUB)
    for name in sorted(COPIES):
        app, package = CORE / name, PACKAGE / name
        valid_app = regular(app)
        if regular(package) and valid_app and (root / app).read_bytes() != (root / package).read_bytes():
            errors.append(f"Content differs: {app} <> {package}")
    for name in sorted(LINKS):
        target, link = ENGINE / name, PACKAGE / name
        valid_target = regular(target)
        src = root / link
        if not valid_target or not src.is_symlink() or os.readlink(src) != os.path.relpath(root / target, src.parent):
            errors.append(f"Expected direct relative symlink: {link} -> {target}")
    return errors


if __name__ == "__main__":
    issues = check(Path(__file__).resolve().parents[2])
    if issues:
        sys.exit("\n".join(issues))
    print(f"PASS: {len(COPIES)} identical copies, {len(LINKS)} direct App links")
    print(f"Validation only (excluded from parity): {PACKAGE / STUB}")
