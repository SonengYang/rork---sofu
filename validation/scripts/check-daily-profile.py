"""Real Profile/Store, daily finishing prompt and rules. No image or service calls."""
from pathlib import Path
import tempfile, subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
def read(f): return (root/(f+'.swift')).read_text()
def between(s,a,b): return s[s.index(a):s.index(b,s.index(a))]
src='\n'.join(read('Models/'+n) for n in ['Models','Models+V11','TasteModels','V8Models'])
src+='\n'+'enum DateKey'+read('Models/Seed').split('nonisolated enum DateKey')[1]+'\n' + read('Engine/StylingCore/TravelPackingUsage') + read('Models/PackingTrip') + read('Models/WearSummary')
for name,stop in [('StyleProfileEngine','nonisolated struct StyleTrack'),('Proportion','struct BodyMeasurementEvidence'),('StyleDNA','extension StyleDNA')]:
    src+=read('Engine/'+name).split(stop)[0]+'\n'
store=read('Store/SofuStore')
book=read('Engine/StyleBook')
src+="""
enum OccasionBook { static func rule(_ o:Occasion)->OccasionBookRule {OccasionBookRule()} }
struct OccasionBookRule {var formality=4}
enum LuckyColor { static func of(_ d:Date)->String {"雾蓝"} }
enum StyleBook { static let rules="" }
enum StyleCurator { static func describe(_ i:Item)->String {i.name} }

enum SixScore { struct Score { var total=0.0 }; static func score(_ a:[Item],_ b:Int)->Score {Score()} }
enum SceneBook { static func marker(_ t:String?)->String? {nil} }
"""+between(book,'nonisolated enum DailyStyler','        let schema:')+"""
        lastPrompt=prompt
        during()
        return DailyStyle(hair:"test",makeup:"saved",accessory:"test",luckyName:"",luckyHex:"",detail:"",byAI:true)
    }
    static var lastPrompt=""
    static var during:()->Void={}
"""+between(book,'    /// Offline / no-consent','/// "周五')+"""
@MainActor final class Store {
 var state=AppState(),stylingKey:String?,styleFailed=Set<String>(),today=Date(),displayDate=Date()
 let displayKey=DateKey.string(DateKey.today),lucky=""
 var plan:DayPlan? {state.plans[displayKey]}
 let city=(weatherLine:"",other:"")
 let finishingLimits=(blocked:[String](),reusable:[String]())
 func items()->[Item] {[]}
 func noteFinishing(_ s:DailyStyle){notes+=1}
 var v11=V11State()
 var itemsById=[String:Item]()
 func sixContext(occasion:Occasion,intent:DayIntent?)->Int {0}
 var notes=0
 func logWrite(_ msg:String) {}
"""+between(read('Store/SofuStore+V11'),'    func chooseSock(', '    var accDeclineTotal:' )+"""

"""+between(store,'    func curationKey(', '    private var look')+between(store,'    func isPicked(', '    /// The home page')+between(store,'    // MARK: Daily hair','    // MARK: Try-on images')+between(store,'    func tryOnKey(', '    /// Where the picture')+between(read('Store/SofuStore+V8'),'    static func stableHash','    /// Keeps every image')+"""
}
@main struct Check {
 @MainActor static func main() async throws {
 let s=Store(), ids=["shirt","shoe"]
 s.state.plans[s.displayKey]=DayPlan(date:s.displayKey,occasion:.commute,baseItemIds:ids,picked:true)
 s.state.profile.portraitInfo=PortraitInfo(faceShape:"圆脸",hair:"短发",hairLength:"short",body:"test",undertone:"warm")
 let old=s.tryOnKey(ids)
 s.state.tryOns[old]="old"
 var failures=0, count=0
 func check(_ ok:Bool,_ label:String){count+=1;if !ok {failures+=1;print("FAIL",label)}}
 var trip = PackingTrip(destination:"测试", start:"2026-12-31")
 let primary = Curation(ids:ids,reason:"",finishing:[],byAI:false)
 let altLook = Curation(ids:ids+["bag"],reason:"",finishing:[],byAI:false)
 trip.looks = [trip.start:[primary,altLook],"2027-01-01":[primary]]
 trip.packed = Set(ids)
 trip.departed = true
 s.state.packingTrips = [trip]
 let restored = try JSONDecoder().decode(AppState.self,from:JSONEncoder().encode(s.state))
 check(restored.packingTrips == [trip] && trip.dates == ["2026-12-31","2027-01-01"],"trip round trip")
 check(trip.usage["shoe"]?.primaryDays == [1,2] && trip.usage["bag"]?.requirement == .optional,"actual IDs across days")
 var draft = PackingTrip(destination:"测试", start:"2027-01-28", count:14)
 draft.purpose = "通勤"
 draft.scenes["2027-01-29"] = "约会"
 draft.locks["2027-01-29"] = "shoe"
 draft.goals["2027-01-29"] = .bold
 s.state.packingTrips = [draft]
 let draftRead = try JSONDecoder().decode(AppState.self,from:JSONEncoder().encode(s.state))
 check(draftRead.packingTrips == [draft] && draft.looks.isEmpty && draft.dates.last=="2027-02-10","saved before generate")
 draft.looks[draft.start] = [primary]
 draft.reschedule(to:"2027-03-01",days:2)
 check(draft.activity(draft.start)=="通勤" && draft.activity("2027-03-02")=="约会" && draft.looks.isEmpty,"move trip")
 check(draft.locks["2027-03-02"]=="shoe" && draft.goals["2027-03-02"] == .bold,"move lock and goal")
 func piece(_ id:String,_ slot:Slot)->Item {
    Item(id:id,name:id,slot:slot,color:"#000000",colorName:"黑色",tone:.neutral,isAccent:false,style:[],tags:[],formality:3,minTemp:5,maxTemp:25,owned:true,img:"")
 }
 var shirt = piece("shirt",.top)
 var boot = piece("shoe",.shoes)
 draft.packed = Set(ids)
 check(draft.space(in:["shirt":shirt,"shoe":boot]).unknown == 1,"no inferred thickness")
 shirt.thickness="轻薄"
 draft.looks[draft.start] = [primary,altLook]
 let estimate = draft.space(in:["shirt":shirt,"shoe":boot])
 check(estimate.low==4 && estimate.high==11 && estimate.unknown==0,"exclude spare, no duplicate")
 draft.departed=true
 boot.status = .washing
 draft.reschedule(to:"2027-04-01",days:3)
 check(draft.start=="2027-03-01" && draft.pool([shirt,boot,piece("other",.top)]) == [shirt],"departed pool")
 let legacy = try JSONDecoder().decode(AppState.self,from:Data("{}".utf8))
 check(legacy.packingTrips.isEmpty,"legacy")
 let logs = ["2026-12-01","2026-12-01","2026-12-02","2026-11-11","2027-01-01"].map { WearLog(date:$0,itemIds:["a","a","wish"]) }
 let rows = WearSummary.counts(logs,owned:["a"],through:"2026-12-31",month:"2026-12")
 check(rows.count == 1 && rows.first?.days == 2,"owned item per day")
 for (key, expected) in [("2026-12-14",false),("2026-12-15",true),("2026-12-31",true),("2027-01-01",false)] {
    check(WearSummary.reportSeason(DateKey.date(key)!) == expected,key)
 }
 var history = AppState()
 var pants = piece("pants",.bottom)
 shirt.style=["极简","随意"]
 pants.style=["极简"]
 history.items=[shirt,pants,boot]
 history.logs=[WearLog(date:"2026-01-01",itemIds:["shoe"]),
               WearLog(date:"2026-01-03",itemIds:["shirt","pants"]),
               WearLog(date:"2026-01-03",itemIds:["shirt","pants"]),
               WearLog(date:"2026-02-05",itemIds:["pants","shirt"]),
               WearLog(date:"2026-02-06",itemIds:["pants","missing","shirt"])]
 func progress() -> WearSummary.Progress { WearSummary.progress(history,through:"2026-03-01",vocabulary:["极简","复古"]) }
 check(progress().outfits==1 && progress().firstStyles==["极简":"2026-01-03"],"complete known set once")
 check(progress().returns["2026-02-05"]?.sorted()==["pants","shirt"],"actual 30 day return")
 history.items[0].unconfirmedAttributes=["style"]
 check(progress().firstStyles.isEmpty,"unconfirmed garment")
 history.journalConsent=true
 history.profile.preferredStyleTags=[StyleTagEvidence(date:"2026-01-03",source:"journal",scene:"work",tags:StyleTagSet(styles:["复古"]),journalEntryID:"entry")]
 check(progress().firstStyles.isEmpty,"absent photo")
 history.journal=[JournalEntry(id:"entry",date:"2026-01-03",img:"synthetic")]
 check(progress().firstStyles["复古"]=="2026-01-03","dated evidence")
 history.personalization=false
 check(progress().firstStyles.isEmpty,"opt out")
 history.logs=[]
 check(progress().days.isEmpty && progress().outfits==0,"photo only")
 var pack=AccPack()
 pack.sock="酒红中筒袜；备选深灰中筒袜。"
 s.state.plans[s.displayKey]?.pack=pack
 s.chooseSock(alternate:true,expected:pack,date:DateKey.string(DateKey.add(-1)))
 check(s.tryOnKey(ids)==old,"other day")
 s.chooseSock(alternate:true,expected:pack,date:s.displayKey)
 let alt=s.tryOnKey(ids)
 let saved=try JSONDecoder().decode(AccPack.self,from:JSONEncoder().encode(s.plan!.pack!))
 check(saved.selectedSock=="深灰中筒袜。" && alt != old && s.reusableTryOn(for:alt)==nil,"alternate persisted")
 s.state.plans[s.displayKey]?.worn=true
 s.chooseSock(alternate:false,expected:saved,date:s.displayKey)
 check(s.tryOnKey(ids)==alt,"worn protected")
 s.state.plans[s.displayKey]?.worn=false
 s.chooseSock(alternate:false,expected:saved,date:s.displayKey)
 check(s.tryOnKey(ids)==old && s.state.tryOns[old]=="old","restore primary")
 check(s.dailyStyle.makeup.contains("砖红"),"legacy")
 s.state.profile.skinTone="cool"; s.state.profile.faceShapeManual="方脸"
 s.state.profile=try JSONDecoder().decode(Profile.self,from:JSONEncoder().encode(s.state.profile))
 check(s.dailyStyle.makeup.contains("玫瑰") && s.dailyStyle.accessory.contains("银色"),"cool rules")
 let key=s.tryOnKey(ids)
 s.state.plans[s.displayKey]?.picked=nil
 check(s.isPicked(s.plan!),"legacy selection")
 s.state.plans[s.displayKey]?.picked=true
 check(key != old && s.reusableTryOn(for:key)==nil && s.state.tryOns[old]=="old","stale image")
 s.state.tryOns[key]="cool"
 check(s.reusableTryOn(for:s.tryOnKey(ids,date:DateKey.string(DateKey.tomorrow)))=="cool","same profile reuse")
 s.state.curatorConsent=true
 await s.styleIfNeeded()
 check(DailyStyler.lastPrompt.contains("脸型方脸") && DailyStyler.lastPrompt.contains("肤色冷暖 cool"),"prompt")
 check(s.dailyStyle.byAI,"valid save")
 s.state.profile.reminderOn.toggle()
 check(s.dailyStyle.byAI && s.tryOnKey(ids)==key,"unrelated")
 s.state.profile.skinTone="neutral"
 check(!s.dailyStyle.byAI && s.dailyStyle.makeup.contains("裸粉") && s.dailyStyle.accessory.contains("和包扣同色"),"neutral")
 DailyStyler.during={s.state.profile.skinTone=nil}
 await s.styleIfNeeded()
 check(s.notes==1 && !s.dailyStyle.byAI && s.dailyStyle.makeup.contains("砖红"),"late response")
 check(s.state.profile.portraitInfo?.faceShape=="圆脸" && s.state.profile.portraitInfo?.undertone=="warm","raw retained")
 s.state.profile.faceShapeManual=nil
 check(s.tryOnKey(ids)==old,"clear")
 s.state.dailyStyles=[:]; s.state.profile.portraitInfo=nil
 s.state.profile.skinTone="cool"
 DailyStyler.during={}
 await s.styleIfNeeded()
 check(DailyStyler.lastPrompt.contains("肤色冷暖 cool") && !DailyStyler.lastPrompt.contains("脸型圆脸"),"manual only")
 var attachments=AccPack()
 attachments.accIds=["locked","other"]
 attachments.accPrompts=["locked":"keep","other":"drop"]
 var chosen=DayPlan(date:s.displayKey,occasion:.commute,baseItemIds:ids+attachments.accIds,picked:true)
 chosen.lockedItemId="locked"
 chosen.pack=attachments
 s.state.plans[s.displayKey]=chosen
 s.hideAccessories()
 check(s.plan?.baseItemIds==ids+["locked"],"protect locked accessory")
 check(s.plan?.pack?.accPrompts==["locked":"keep"],"remove only discarded prompt")
 print(count,"checks",failures,"failures")
 if failures>0 {exit(1)}
 }
}
"""
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/'test.swift'
    f.write_text(src.replace('nonisolated ',''))
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library',str(f),'-o',d+'/test'],check=True)
    subprocess.run([d+'/test'],check=True)
