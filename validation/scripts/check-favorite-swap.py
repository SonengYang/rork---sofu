"""Exercise the real favorite mutation, resolved items and delayed wear logging."""
from pathlib import Path
import subprocess,tempfile
s=(Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Store/SofuStore.swift').read_text()
def fn(marker):
    i=s.index(marker)
    return s[i:s.index('\n    }',i)+6]+'\n'
src=r"""
enum Slot:String { case top,bottom,outer,shoes,bag,acc }
struct Item {var id:String,slot:Slot,isOnePiece=false,inRecPool=true}
struct DayPlan {var date="d",occasion=0,baseItemIds=["old","pants"],overrides=["top":"new"],favoriteItemId:String?,picked:Bool?,worn=false,rejected:[[String]]?}
struct WearLog {var date:String,itemIds:[String],unchanged:Bool}
enum Stylist {static func isSkirt(_ i:Item)->Bool{false}}
enum Layering {static func level(_ i:Item)->Int{0};static func wearOrder(_ a:[Item])->[Item]{a}}
struct Home {
 var state=State(),displayKey="d",todayKey="d"
 struct State {var plans=["d":DayPlan()],logs=[WearLog]()}
 var itemsById=Dictionary(uniqueKeysWithValues:[Item(id:"old",slot:.top),Item(id:"new",slot:.top),Item(id:"pants",slot:.bottom),Item(id:"shoe",slot:.shoes),Item(id:"dress",slot:.top,isOnePiece:true)].map{($0.id,$0)})
 func curationKey(_ p:DayPlan)->String{p.date}
 mutating func learn(_ items:[Item],weight:Double){}
 mutating func recordStyleFeedbackSource(){}
 enum TasteEngine {static let swapIn=0.1}
"""
# No alternative sets in this fixture. Omit unrelated AI copy and unlock regeneration.
fav=fn('func setFavoriteItem(')
src+=fav[:fav.index('            // Both outfits')].replace('func setFavoriteItem','mutating func setFavoriteItem')+'        }\n        state.plans[displayKey] = plan\n    }\n'
src+=fn('private func withFavorite(')+fn('func items(_ dayPlan:')+fn('private func syncWornPlans()').replace('private func','mutating func')
src+=r"""
}
var h=Home()
h.setFavoriteItem("shoe")
h.state.plans["d"]!.worn=true
h.syncWornPlans();h.syncWornPlans()
print(h.state.logs[0].itemIds)
guard h.state.logs.count==1,h.state.logs[0].itemIds==["new","pants","shoe"] else {fatalError("lost swap")}
var d=Home()
d.state.plans["d"]!.overrides["bottom"]="pants"
d.setFavoriteItem("dress")
precondition(d.items(d.state.plans["d"]!).map(\.id)==["dress"])
var w=Home()
w.itemsById["new"]!.inRecPool=false
w.setFavoriteItem("shoe")
precondition(w.state.plans["d"]!.overrides.isEmpty)
"""
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'main.swift'
    p.write_text(src)
    subprocess.run(['swift','-module-cache-path',d,p],check=True)
