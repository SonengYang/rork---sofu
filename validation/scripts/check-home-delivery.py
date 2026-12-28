"""Execute Home's automatic Store entry points with an in-memory day and counting planners."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
def method(file,name):
    src=(root/f'Store/SofuStore{file}.swift').read_text()
    start=src.index('    func '+name+'()')
    return src[start:src.index('\n    }',start)+6]+chr(10)
def model(file, name):
    src=(root/file).read_text()
    start=src.index('struct '+name+':')
    return src[start:src.index('\n}',start)+2]+'\n'
code="import Foundation\n"
code+=model('Models/Models.swift','WearLog')+model('Models/Models.swift','WearTasteUndo')
code+=model('Models/TasteModels.swift','TasteProfile')+model('Engine/StyleDNA.swift','StyleEvidenceSource')
code+="""
struct DayPlan {
 var date:String,occasion:String,occasionText:String?=nil,baseItemIds:[String],makeupId:String
 var picked:Bool?=nil,worn=false,source:String?=nil,intent:String?=nil,lockedItemId:String?=nil
}
struct Future { var chosen:Int?; var goals:[String]?=["sharp","gentle"],lockedItemId:String?="chosen"; let text="会议",occasion="正式",outfits=[["other"],["chosen"]] }
enum Copywriter { static func suggestedLook(for:String)->String { "" } }
final class Home {
 var wearTasteUndo:WearTasteUndo?
 var state:Home {self}
 var onboarded=true,canDress=true,needsColdStart=false
 var todayKey="D",displayKey="D",plans=[String:DayPlan](),choiceSets=[String:Int]()
 var routine=[String](),daily=[String](),future:Future?
 static var dailyTried=Set<String>()
 func ensurePlan(for key:String) {
    guard plans[key]==nil else { return }
    routine.append(key)
    plans[key]=DayPlan(date:key,occasion:"通勤",baseItemIds:["routine"],makeupId:"",source:"routine")
 }
 func curationKey(_ p:DayPlan)->String {p.date}
 func isPicked(_ p:DayPlan)->Bool {p.picked==true}
 func futurePlan(on:String)->Future? { future }
 func generateDress(auto:Bool,key:String,daily:Bool) async {self.daily.append(key)}
"""+method('','ensurePlan')+method('+Chain','autoDailyIfNeeded')+method('+V4','applyChosenFuturePlan')+"""
}
@main struct Run {
 static func main() async {
    let h=Home()
    h.ensurePlan(); await h.autoDailyIfNeeded()
    h.wearTasteUndo=WearTasteUndo(log:WearLog(date:"D",itemIds:["shoe"]),withoutWear:TasteProfile(),
                                  priorFeedback:nil,recordedFeedback:false)
    h.displayKey="D+1"
    h.ensurePlan(); await h.autoDailyIfNeeded()
    h.ensurePlan(); await h.autoDailyIfNeeded()
    print("19:59 → 20:00 → reopen",h.routine,h.daily)
    let undoKept=h.wearTasteUndo?.log.date=="D"
    let idle=h.routine==["D"] && h.daily==["D"]
    h.plans["D+1"]=DayPlan(date:"D+1",occasion:"约会",baseItemIds:["shirt","shoe"],makeupId:"",picked:true,source:"tomorrow")
    h.todayKey="D+1"; h.future=Future(chosen:nil)
    h.applyChosenFuturePlan(); h.ensurePlan(); await h.autoDailyIfNeeded()
    print("midnight picked",h.plans[h.todayKey]!.baseItemIds)
    let kept=h.plans[h.todayKey]?.baseItemIds==["shirt","shoe"]
    h.plans[h.todayKey]?.picked=false; h.plans[h.todayKey]?.worn=true; h.future=Future(chosen:1)
    h.applyChosenFuturePlan()
    let worn=h.plans[h.todayKey]?.worn==true
    h.plans[h.todayKey]=nil; h.applyChosenFuturePlan()
    await h.autoDailyIfNeeded()
    let chosen=h.plans[h.todayKey]?.baseItemIds==["chosen"] && h.daily==["D"]
    precondition(h.plans[h.todayKey]?.intent=="sharp" && h.plans[h.todayKey]?.lockedItemId=="chosen")
    let n=Home(); n.displayKey="E"; n.ensurePlan(); await n.autoDailyIfNeeded()
    let waited=n.daily.isEmpty && n.plans["E"]==nil
    n.todayKey="E"; n.ensurePlan(); await n.autoDailyIfNeeded()
    print("untouched midnight",n.daily,"worn protected",worn,"calendar activation",chosen)
    print("evening undo retained",undoKept,"expired next day",h.wearTasteUndo==nil)
    if !undoKept || h.wearTasteUndo != nil || !waited || !idle || !kept || !worn || !chosen || n.daily != ["E"] {exit(1)}
 }
}
"""
# First-use empty routine plan survives addItem. Exercise the actual SwiftUI
# guard with the App's real wardrobe eligibility and cold-start conditions.
view=(root/'Views/Today/TodayView.swift').read_text()
guard=view.split('private func content(_ plan: DayPlan)',1)[1].split('if showsChoices(plan) || plan.worn',1)[0].rsplit('if ',1)[1].split('{')[0]
def block(file,marker):
    src=(root/file).read_text()
    start=src.index(marker)
    return src[start:src.index('\n    }',start)+6]+'\n'
code+="""
enum Slot {case top,bottom,outer,shoes}
struct Item {var slot:Slot;var isOnePiece=false;var isUnderlayerOnly=false}
struct Closet {
 var owned:[Item]=[]
 var needsColdStart:Bool {Self.needed(owned)}
""" + block('Engine/V11Engines.swift','static func needed(_ owned:') + block('Store/SofuStore.swift','var canDress: Bool') + """
 func canStart(_ items:[Item])->Bool {
    let store=self
    return """+guard+"""
 }
}
"""
code=code.replace('let h=Home()', """
    var closet=Closet()
    precondition(!closet.canStart([]))
    closet.owned=[.top,.top,.top,.bottom,.bottom,.shoes].map { Item(slot:$0) }
    print("empty plan with completed closet",closet.canStart([]))
    if !closet.canStart([]) || !closet.canStart(closet.owned) {exit(1)}
    closet.owned=[Item(slot:.top,isUnderlayerOnly:true),Item(slot:.bottom)]
    precondition(!closet.canDress)
    let h=Home()""")
source=(root/'Store/SofuStore.swift').read_text()
mode=source[source.index('    var eveningMode:'):source.index('    var displayDate:')].replace('Calendar.current.component(.hour, from: .now)','hour').replace('DateKey.string(DateKey.tomorrow)','next')
code+='struct Screen { var selectedHomeDay:String?, todayKey="D", next="E", hour=10\n'+mode+'}\n'
code=code.replace('let h=Home()',"""
    var screen=Screen(selectedHomeDay:"E")
    guard screen.displayKey=="E" else {print("FAIL morning tomorrow");exit(1)}
    screen.todayKey="E";screen.next="F";screen.hour=0
    precondition(screen.displayKey=="E")
    screen.hour=21;precondition(screen.displayKey=="E")
    screen.selectedHomeDay=nil;precondition(screen.displayKey=="F")
    print("PASS morning, midnight, explicit today, evening default")
    let h=Home()""")
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'Home.swift'
    p.write_text(code)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library',str(p),'-o',d+'/home'],check=True)
    raise SystemExit(subprocess.call([d+'/home']))
