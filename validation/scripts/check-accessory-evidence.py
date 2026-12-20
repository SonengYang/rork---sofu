"""Offline daily accessory match and card note, synthetic Item with real category lookup."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
from swift_declaration import declaration as decl, one_line

app = Path(__file__).resolve().parents[2] / "ios-sofu/Sofu"
mount = (app / "Engine/AccessoryMount.swift").read_text()
detail = (app / "Engine/TryOnDetail.swift").read_text()
color = (app / "Engine/OutfitScorer.swift").read_text()
models = (app / "Models/Models.swift").read_text()
parts = ["""import Foundation
enum Slot { case acc }
struct Item {
    var name: String, color: String
    var metal: String?, jewelrySub: String?, styleName: String?, hatStyle: String?, glassesStyle: String?
    var slot = Slot.acc, tags: [String] = []
    var accKind: AccKind? { AccKind.of(self) }
}
""", decl(models, "nonisolated enum AccKind:"), decl(color, "nonisolated struct LabColor:"),
"enum ColorScience {", decl(color, "    static func lab(hex:"), "}",
"enum Jewelry {", *[one_line(mount, n) for n in ("text","isRingSub","isGeometric","isNecklaceSub","isEarSub")],
*[decl(mount, "    static func "+n+"(") for n in ("sub","metal","hat","isSportWatch")],
"}", "enum TryOnDetail {", decl(detail, "    static func accessoryWord("),
decl(detail, "    static func accessoryLine("), "}", "enum AccessoryMount {", decl(mount, "    static func fits("), decl(mount, "    static func metalNote("),
"""}
var failures = 0
for (hex, skin, label, code) in [("#FFFFFF","cool","银色","silver"),("#FFCC33","warm","金色","gold")] {
    var item = Item(name:"项链", color:hex)
    let match = AccessoryMount.fits(label+"项链", item)
    let note = AccessoryMount.metalNote([item], skin:skin)
    print(hex, match, note ?? "-")
    if match || note != nil { failures += 1 }
    precondition(AccessoryMount.fits("项链", item))
    precondition(TryOnDetail.accessoryLine([item]) == "Accessories must be clearly visible in the photo: a delicate fine necklace.")
    item.metal = code
    precondition(TryOnDetail.accessoryLine([item])?.contains(code+" necklace") == true)
    precondition(AccessoryMount.fits(label+"项链", item))
    precondition(AccessoryMount.metalNote([item], skin:skin)?.contains(label) == true)
    for name in ["皮带", "手表"] {
        precondition(AccessoryMount.metalNote([Item(name:name, color:hex)], skin:skin) == nil)
    }
}
let pearl = Item(name:"项链", color:"#FFFFFF", metal:"pearl")
if AccessoryMount.metalNote([pearl], skin:"cool")?.contains("银色") == true { failures += 1 }
precondition(AccessoryMount.metalNote([pearl], skin:"cool")?.contains("珍珠") == true)
precondition(AccessoryMount.fits("珍珠项链", pearl))
print("failures", failures)
exit(Int32(failures))
"""]
with TemporaryDirectory() as tmp:
    path = Path(tmp) / "Accessory.swift"
    path.write_text("\n".join(parts).replace("nonisolated ", ""))
    run(["swift", str(path)], check=True)
