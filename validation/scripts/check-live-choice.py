"""Home candidate actions, production Store methods with synthetic UI and image service."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Store'
def method(name,file=''):
    src=(root/f'SofuStore{file}.swift').read_text()
    start=src.index(name)
    return src[start:src.index('\n    }',start)+6]+'\n'
live='func liveChoiceItems' in (root/'SofuStore+V10.swift').read_text()
code="""
import Foundation
struct Item:Equatable {let id:String; var inRecPool=true,userDisliked:Bool?=nil,color="blue"}
struct Curation:Equatable {var ids:[String],pack:String?=nil,isStep:Bool?=nil}
struct DayPlan:Equatable {
 var date="today",worn=false,baseItemIds=["top","shoe"],pack:String?=nil,overrides=[String:String](),picked:Bool?=nil,occasion="meeting",lockedItemId:String?="shoe"
}
enum TasteEngine {static let swapIn=1}
enum StyleDNAReader {static let defaultStretch=0.5}
struct Profile:Equatable {var portraitVersion=1,bodyPhotos=["test"]}
enum ColorCalibrator {
 static func calibrateOutfit(_ image:Int,pieces:()->Void) async -> Int {pieces();return image}
}
final class Home {
 var finishingSuffix=""
 var state:Home {self}
 var v11:Home {self}
 var skipped=[String:[String]](),plans=["today":DayPlan()],displayKey="today",profile=Profile(),portraitConsent:Bool?=true
 var itemsById=["top":Item(id:"top"),"shoe":Item(id:"shoe"),"alt":Item(id:"alt")]
 var choiceSets=["today":[Curation(ids:["top","shoe"]),Curation(ids:["alt","shoe"])]]
 var portraitEpoch=UUID()
 var curations=[String:Curation](),personalization=false,stretch:Double?=nil,requests=0,writes=0,learned=0
 var plan:DayPlan? {plans[displayKey]}
 var choices:[Curation] {choiceSets[displayKey] ?? []}
 func curationKey(_ p:DayPlan)->String {p.date}
 func learn(_ items:[Item],weight:Int){learned+=1}
 func recordStyleFeedbackSource(){}
 func notePick(_ c:Curation,among:[Curation]){}
 func logWrite(_ text:String){}
 func choiceTryOnKey(_ c:Curation)->String {displayKey}
 var during:()->Void={}, calibrating=false, throwsError=false,tryOnFailed=Set<String>(),tryOns=[String:Int]()
 static func saveImage(_ image:Int,prefix:String)->Int? {image}
 func pruneTryOns(){writes+=1}
 func generateTryOn(items:[Item],key:String,occasion:String,pack:String?,stillCurrent:()->Bool = {true}) async {
    requests+=1
    let finishing=finishingSuffix
    let sourceEpoch=portraitEpoch
    let portraitVersion=profile.portraitVersion,portraitRefs=profile.bodyPhotos
    do {
        let image=1
        if !calibrating {during()}
        if throwsError {throw CancellationError()}
"""
# Execute the original post-service guards, save and catch. Inject a change during calibration.
generate=method('func generateTryOn(items:')
tail=generate[generate.index('            guard ',generate.index('avoid: TryOnDetail.avoid')):]
code+=tail.replace('Self.calibrationPieces(items)','calibrating ? during : {}')+'\n'
code+=method('static func usable(', '+V11')+method('func pickChoice(')
if live: code+=method('func liveChoiceItems(', '+V10')
code+=method('func generateChoiceTryOn(', '+V10')
code+="""
 func tap() async {
    let choice=choices[0]
"""
code+=('    guard await generateChoiceTryOn(choice,index:0,expected:plan) else {return}' if live else '    await generateChoiceTryOn(choice)')+"""
    pickChoice(0)
 }
}
@main struct Run {
 static func main() async {
    var failures=0
    func check(_ ok:Bool,_ name:String){if !ok {failures+=1;print("FAIL",name)}}
    for mode in ["wash","deleted","skip","locked","worn"] {
        let h=Home()
        switch mode {
        case "wash": h.itemsById["shoe"]?.inRecPool=false
        case "deleted": h.itemsById["shoe"]=nil
        case "skip": h.skipped["today"]=["shoe"]
        case "locked": h.plans["today"]?.lockedItemId="alt"
        default: h.plans["today"]?.worn=true
        }
        await h.tap(); h.pickChoice(0)
        check(h.requests==0 && h.learned==0 && h.curations.isEmpty,mode)
    }
    for mode in ["wash","edit","profile","date","swap"] {
        let h=Home()
        h.during={
            switch mode {
            case "wash": h.itemsById["shoe"]?.inRecPool=false
            case "edit": h.itemsById["shoe"]?.color="white"
            case "profile": h.profile.portraitVersion+=1
            case "date": h.displayKey="next"
            default: h.choiceSets["today"]?.swapAt(0,1)
            }
        }
        await h.tap()
        check(h.writes==0 && h.learned==0,"late "+mode)
    }
    for mode in ["calibration","failure","retry"] {
        let h=Home()
        h.calibrating=mode=="calibration"
        h.throwsError = !h.calibrating
        if mode != "retry" {h.during={h.itemsById["shoe"]?.inRecPool=false}}
        await h.tap()
        if mode=="retry" {check(h.tryOnFailed.contains("today") && h.learned==1,"normal failure")}
        else {check(h.tryOns.isEmpty && h.tryOnFailed.isEmpty && h.learned==0,mode)}
    }
    let h=Home();await h.tap()
    check(h.writes==1 && h.curations["today"]?.ids==["top","shoe"],"valid")
    let b=Home();b.pickChoice(1)
    check(b.curations["today"]?.ids==["alt","shoe"],"shared shoe")
    for mode in ["response","calibration","error"] {
        let g=Home()
        g.calibrating=mode=="calibration"
        g.throwsError=mode=="error"
        g.during={g.finishingSuffix="changed"}
        await g.generateTryOn(items:[],key:"active",occasion:"meeting",pack:nil)
        check(g.writes==0 && g.tryOnFailed.isEmpty,"finishing "+mode)
    }
    print("18 cases, failures",failures)
    exit(failures==0 ? 0 : 1)
 }
}
"""
with tempfile.TemporaryDirectory() as d:
    path=Path(d)/'Home.swift'
    path.write_text(code)
    subprocess.run(['swiftc','-parse-as-library','-module-cache-path',d+'/cache',str(path),'-o',d+'/check'],check=True)
    raise SystemExit(subprocess.call([d+'/check']))
