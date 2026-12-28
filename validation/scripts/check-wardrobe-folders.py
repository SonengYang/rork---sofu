"""Exercise actual wardrobe grouping and review category against stored Items."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
v=(root/'Views/Wardrobe/WardrobeView.swift').read_text()
m=(root/'Models/Models.swift').read_text()
a=(root/'Views/Wardrobe/AddItemSheet.swift').read_text()
def body(src,start):
 i=src.index(start)
 return src[i:src.index('\n    }',i)+6]+'\n'
src=m[:m.index('nonisolated enum Occasion:')].replace('nonisolated ','')
src+="""
struct ItemTaste: Codable, Hashable, Sendable {}
struct SizeAdvice: Codable, Hashable, Sendable {}
enum ItemReviewForm {
"""+body(a,'static func category(_ i: Item)')+"}\nenum Folders {\n"+next(line for line in v.splitlines() if 'static let tabsList' in line)+'\n'+body(v,'static func tab(of i: Item)')+"""
}
var i=Item(id:"original",name:"A",slot:.top,color:"#111111",colorName:"黑",tone:.neutral,isAccent:false,style:[],tags:[],formality:2,minTemp:1,maxTemp:25,owned:true,img:"")
for slot:Slot in [.top,.bottom,.outer,.shoes,.bag,.acc] {
 i.slot=slot;precondition(Folders.tabsList.contains(Folders.tab(of:i)))
}
i.slot = .top; i.tags=["onepiece"]
guard Folders.tabsList.count==6, Folders.tab(of:i)=="下装", ItemReviewForm.category(i)=="连衣裙",i.id=="original" else {print("FAIL dress");exit(1)}
print("PASS 6 slots, presentation only dress")
"""
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'main.swift';p.write_text(src)
 raise SystemExit(subprocess.call(['swift','-module-cache-path',d,p]))
