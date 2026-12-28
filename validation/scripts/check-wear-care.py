"""Offline production Store methods. Synthetic clock, clothes and dirt increments."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
store=(root/'Store/SofuStore.swift').read_text()
models=(root/'Models/Models.swift').read_text()
taste=(root/'Engine/TasteEngine.swift').read_text()
def block(src, marker, end='\n}'):
    start=src.index(marker)
    return src[start:src.index(end,start)+len(end)]+'\n'
def method(src, marker): return block(src,marker,'\n    }')
code='import Foundation\n'
for name in ['ItemTaste','TasteProfile']:
    code+=block((root/'Models/TasteModels.swift').read_text(),'struct '+name+':')
code+=block(models,'struct WearLog:')+block((root/'Engine/StyleDNA.swift').read_text(),'struct StyleEvidenceSource:')
undo='struct WearTasteUndo:' in models
if undo: code+=block(models,'struct WearTasteUndo:')
code+="""
enum Slot {case top,acc}
enum Status {case clean,dirty}
struct Item {var id:String,slot=Slot.top,taste:ItemTaste?=nil,dirt:Int?=85,status=Status.clean}
struct DayPlan {var worn=false,overrides=["top":"replacement"],occasionText:String?=nil}
struct DNA {var sourceBreakdown:[StyleEvidenceSource]?}
struct City {let isUnknown=true,warmest=0,humidity=0}
struct Input {let text:String}
struct Care {var todayInput=[String:Input](),dirtAdded=[String:[String:Int]]()}
enum DateKey {static func string(_ d:Date)->String {"today"}}
enum DirtEngine {static func settle(items:[Item],warmest:Int?,humidity:Int,text:String)->[String:Int]{[items[0].id:40]}}
enum TasteEngine {
 static func tag(_ item:Item)->ItemTaste {ItemTaste(silhouette:item.id=="replacement" ? 1 : -1,formality:0,ornament:0,energy:0,color:"earth",texture:"tech",culture:"street",era:"classic")}
"""
code+='\n'.join(l for l in taste.splitlines() if any('static let '+k+' =' in l for k in ('scalarKeys','catKeys','wore')))+'\n'
code+=taste[taste.index('    static func scalar('):taste.index('    // MARK: Matching')]
code+="""
}
struct State {
 var personalization=true,taste=TasteProfile(),styleDNA:DNA?=DNA(),items=[Item(id:"replacement")],logs=[WearLog(date:"past",itemIds:["old"])],plans=["today":DayPlan(),"tomorrow":DayPlan()]
"""
if undo: code+='var wearTasteUndo:WearTasteUndo?\n'
code+="""
}
final class Home {
 var state=State(),todayKey="today",displayKey="today",v11=Care(),displayCity=City()
 func weather(on:String)->City? {nil}
 func shifted(_ c:City,_ n:Int)->City {c}
 func checkMilestones(){}
 func items(_ plan:DayPlan)->[Item]{state.items.filter{$0.id==plan.overrides["top"]}}
 var count:Int {state.styleDNA?.sourceBreakdown?.first?.count ?? 0}
"""
for marker in ['func learn(_ items:', 'private func recordStyleFeedbackSource()', 'func toggleWear(']:
    code+=method(store,marker)
code+=method((root/'Store/SofuStore+V11.swift').read_text(),'func settleDirt(')
code+="""
 func independent(){learn([Item(id:"other")],weight:0.2);recordStyleFeedbackSource()}
}
var failures=0
func check(_ ok:Bool,_ msg:String){if !ok {print("FAIL",msg);failures+=1}}
let h=Home()
h.toggleWear()
let once=h.state.taste
check(h.state.logs.last?.itemIds==["replacement"] && h.state.items[0].status == .dirty,"first wear")
h.toggleWear()
check(h.state.logs.map({$0.date})==["past"] && h.state.items[0].dirt==85 && h.state.items[0].status == .clean,"undo dirt")
h.toggleWear()
print("signals",once.signals,h.state.taste.signals,"feedback",h.count)
check(once==h.state.taste && h.count==1 && h.state.logs.count==2,"reconfirm")
let manual=Home(); manual.state.items[0].status = .dirty
manual.settleDirt("today",plan:DayPlan(),worn:true);manual.settleDirt("today",plan:DayPlan(),worn:false)
check(manual.state.items[0].status == .dirty,"manual hamper survives undo")
let j=Home(), k=Home()
j.toggleWear();j.independent();j.toggleWear();k.independent()
check(j.state.taste==k.state.taste && j.count==k.count,"independent feedback")
let e=Home();e.displayKey="tomorrow";e.toggleWear()
check(e.state.plans["tomorrow"]?.worn==false && e.v11.dirtAdded.isEmpty,"tomorrow")
e.state.personalization=false;e.toggleWear("today")
check(e.state.logs.last?.date=="today" && e.state.taste.signals==0 && e.count==0,"evening today, learning off")
e.toggleWear("today")
check(e.state.logs.count==1 && e.state.plans["today"]?.worn==false,"evening undo")
let old=Home()
old.toggleWear()
old.state.wearTasteUndo=nil
old.toggleWear()
check(old.state.taste==once && old.count==1,"no rollback guessed for legacy logs")
let reopened=Home()
reopened.toggleWear()
let saved=try JSONEncoder().encode(reopened.state.wearTasteUndo!)
reopened.state.wearTasteUndo=try JSONDecoder().decode(WearTasteUndo.self,from:saved)
reopened.toggleWear()
check(reopened.state.taste==TasteProfile() && reopened.count==0,"saved undo evidence")
reopened.state.plans["yesterday"]=DayPlan()
reopened.toggleWear("yesterday")
check(reopened.state.logs.count==1 && reopened.state.plans["yesterday"]?.worn==false,"stale date")
exit(failures==0 ? 0 : 1)
"""
with tempfile.TemporaryDirectory() as d:
    path=Path(d)/'main.swift'
    path.write_text(code)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',str(path),'-o',d+'/check'],check=True)
    raise SystemExit(subprocess.call([d+'/check']))
