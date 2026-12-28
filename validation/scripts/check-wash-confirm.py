"""Real Item state, reminder and confirmation with a synthetic clock."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
m=(root/'Models/Models.swift').read_text()
src=m[:m.index('nonisolated enum Occasion:')].replace('nonisolated ','')
s=(root/'Store/SofuStore+Hamper.swift').read_text()
src+=r"""
struct ItemTaste: Codable, Hashable, Sendable {}
struct SizeAdvice: Codable, Hashable, Sendable {}
struct State {var items=[Item]()}
class Store {
 var state=State()
 var owned:[Item] {state.items.filter(\.owned)}
 func logWrite(_ line:String){}
 func scheduleWashReminders(_ items:[Item]){}
 func cancelWashReminders(_ ids:[String]){}
"""+s[s.index('    var hamperItems:'):s.index('    private func cancelWashReminders')]+"""
}
let store=Store(), t=Date(timeIntervalSince1970:10000)
for id in ["one","two","wet","legacy"] {
 store.state.items.append(Item(id:id,name:id,slot:.top,color:"#111111",colorName:"黑",tone:.neutral,isAccent:false,style:[],tags:[],formality:2,minTemp:1,maxTemp:25,owned:true,img:""))
}
store.toHamper(["one","two","wet"])
store.sendToWash(["one","two"],now:t)
precondition(store.hamperItems.map(\\.id)==["wet"] && !store.hamperItems[0].inRecPool)
store.sendToWash(["wet"],now:t)
store.state.items[3].status = .washing
store.releaseWashed(now:t.addingTimeInterval(49*3600))
guard store.washingItems.count == 4, store.washingItems.allSatisfy({!$0.inRecPool && $0.washStartTime != nil}) else {print("FAIL automatic release");exit(1)}
"""
src+=r"""
store.confirmDry(["one","two","unknown"])
store.confirmDry(["two"])
precondition(store.washingItems.map(\.id)==["wet","legacy"])
precondition(store.owned.filter(\.inRecPool).map(\.id)==["one","two"])
print("PASS 49h, legacy, batch, repeat, wet")
"""
e=(root/'Engine/V11Engines.swift').read_text()
src+=e[e.index('nonisolated enum DirtEngine'):e.index('// MARK: - 缺件池')].replace('nonisolated ','')
src+="""
enum Layering {enum Level {case mid}; static func level(_ i:Item)->Level{.mid}}
func rate(_ kind:String, _ slot: Slot, _ name:String="", hot:Bool=false, inner:Bool=false)->Int? {
 var item=store.owned[0];item.kind=kind;item.slot=slot;item.name=name;item.isUnderlayerOnly=inner
 let result = DirtEngine.settle(items:[item],warmest:hot ? 32:18,humidity:nil,text:"")[item.id]
 return result
}
guard rate("shirt",.top)==34, rate("shirt",.top,hot:true)==50, rate("jeans",.bottom,hot:true)==25, rate("knit",.top)==15,rate("hoodie",.top)==20,rate("tee",.top,inner:true)==34, rate("",.top,"文胸")==25,rate("",.acc,"袜子")==100,rate("",.shoes,"运动鞋")==nil,rate("sweatpants",.bottom)==100 else {print("FAIL care");exit(1)}
print("PASS 10 care cases")
"""
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'main.swift';p.write_text(src)
 raise SystemExit(subprocess.call(['swift','-module-cache-path',d,p]))
