"""Offline only. Extract the schedule path and the actual shoe filter, with no network implementations."""
from pathlib import Path
import os
import subprocess
import tempfile
from swift_declaration import declaration as decl, bottom_length_rules

here = Path(__file__).resolve().parent
app = here.parents[1] / "ios-sofu/Sofu"
models = (app / "Models/Models.swift").read_text()
stylist = (app / "Engine/Stylist.swift").read_text()
v4 = (app / "Store/SofuStore+V4.swift").read_text()
store = (app / "Store/SofuStore.swift").read_text()
parts = [decl(models, name) for name in ("nonisolated enum Occasion:", "nonisolated struct OccasionRule:",
    "nonisolated struct City:", "struct FuturePlan:", "extension FuturePlan {")]
parts.append(bottom_length_rules(app / "Engine"))
parts.append(decl((app / "Models/Seed.swift").read_text(), "nonisolated enum DateKey {"))
parts.append(stylist[stylist.index("nonisolated enum OccasionBook"):stylist.index("    static func readback(")] + "\n}")
methods = [decl(store, "    var city: City {"),
           next(line for line in store.splitlines() if "static let eveningStartHour =" in line),
           decl(store, "    var displayKey: String {").replace("let now = Date.now", "let now = instant"),
           next(line for line in store.splitlines() if line.startswith("    var displayCity: City"))]
# Exercise the actual weather argument used when seeding a dated DayPlan.
seed = next(line for line in store.splitlines() if line.startswith("        let dayCity = "))
methods.append("    func initialCity(_ key: String) -> City {\n" + seed + "\n        return dayCity\n    }")
methods.extend(decl(v4, "    " + name) for name in ("private static func cityName(", "func weather(", "func addFuturePlan(", "private func scheduleWeather(",
    "static func occasion(", "func outfits(", "func tuneFuturePlans("))
# Run the actual selected-day binding and grid condition without SwiftUI.
journal = (app / "Views/Journal/JournalView.swift").read_text()
binding = "\n".join(line for line in journal.splitlines()
                    if line.startswith(("        let schedule = ", "        let weather = ")))
assert "if let line = schedule?.weatherLine" in journal and "else if let weather {" in journal
grid = next(line.strip() for line in journal.splitlines() if "if isFuture," in line and "let w =" in line)
methods.append(decl(v4, "    func futurePlan("))
methods.append("""
    func detailWeather(_ key: String) -> City? {
        let store = self
""" + binding + """
        return weather
    }
    func gridWeather(_ key: String) -> City? {
        let store = self
        let isFuture = key > todayKey
        let planned = futurePlan(on: key) != nil
        """ + grid + """
            return w
        }
        return nil
    }
""")
filters = [decl(stylist, "    func passesHardFilter("), decl(stylist, "    static func signature(")]
code = (here / "FutureWeatherFixture.swift").read_text().replace("// MODELS", "\n".join(parts).replace("nonisolated ", ""))
code = code.replace("// STORE", "\n".join(methods)).replace("// FILTER", "\n".join(filters))
with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "Calendar.swift"
    src.write_text(code)
    exe = src.with_suffix("")
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", str(src), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True, env={**os.environ, "TZ": "Asia/Shanghai"})
