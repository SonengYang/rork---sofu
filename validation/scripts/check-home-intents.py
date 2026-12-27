"""Run actual Home scene mapping and anchor ranker with synthetic design parameters."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
def read(path):return (root/path).read_text()
def extract(path,key,end='\n}'):
    s=read(path)
    i=s.index(key)
    return s[i:s.index(end,i)+len(end)]+'\n'
store=read('Store/SofuStore+V10.swift')
chain=read('Engine/DressChain.swift')
if 'var input = FiveInput(items: state.items, occasion: occasion, intent: nil' in store:
    raise SystemExit('FAIL Home drops intent before FivePipeline')
code='import Foundation\n'+extract('Models/Models.swift','enum Occasion:')+extract('Models/Models.swift','enum DayIntent:')
code+='enum Home {\n'+extract('Store/SofuStore+V10.swift','static func occasion(forPurpose','\n    }')
code+=chain[chain.index('    static let homeScenes'):chain.index('    static let purposeOrder')]
code+="""
}
struct InspirationAnchor:Sendable, Decodable {
 var id:String,scene:[String],designParams:[String:String]; var items:String {""}
}
struct Item {let name="shoe"}
struct StyleTrack {var kind="workday"}
enum StyleProfileEngine {static func anchorBonus(_ a:InspirationAnchor,track:StyleTrack)->Double{0}}
enum OccasionBook {static func rule(_ o:Occasion)->Rule{Rule()};struct Rule {var formality=2}}
enum AnchorParser {static func pieces(_ a:InspirationAnchor)->[Int]{[]}}
enum FivePipeline {
 static func lockSlot(_ i:Item,pieces:[Int],anchor:InspirationAnchor)->Int? {nil}
 static func closeness(_ i:Item,_ j:Int,anchor:InspirationAnchor)->Double{0}
}
"""+extract('Engine/Anchors.swift','enum AnchorRanker {')+"""
let expected:[Occasion]=[.casual,.commute,.party,.date,.business,.casual]
precondition(Home.homeScenes.map{Home.occasion(forPurpose:$0.key)}==expected)
precondition(Home.homeGoals.count==6 && Set(Home.homeGoals.map{$0.intent}).count==6)
let a=InspirationAnchor(id:"A",scene:["通勤"],designParams:["materialTendency":"natural"])
let b=InspirationAnchor(id:"B",scene:["通勤"],designParams:["materialTendency":"structured"])
func rank(_ intents:[DayIntent])->[AnchorRanker.Ranked] {
 AnchorRanker.rank([a,b],occasion:.commute,intent:intents.first,coldest:nil,warmest:nil,dateKey:"D",secondary:Array(intents.dropFirst()))
}
let neutral=rank([])
let goal:DayIntent=neutral[0].anchor.id=="A" ? .sharp : .relaxed
let tie=rank([.gentle,goal])
precondition(tie[0].anchor.id != neutral[0].anchor.id && tie.map{$0.score}==neutral.map{$0.score})
precondition(rank([.sharp,.relaxed])[0].anchor.id=="B" && rank([.relaxed,.sharp])[0].anchor.id=="A")
precondition(rank([]).map{$0.anchor.id}==neutral.map{$0.anchor.id})
let library=try JSONDecoder().decode([InspirationAnchor].self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
for goal in Home.homeGoals {
    let hits=AnchorRanker.rank(library,occasion:.commute,intent:goal.intent,coldest:nil,warmest:nil,dateKey:"D",limit:library.count)
        .filter { $0.why.contains(where:{$0.contains("合「")}) }.count
    print(goal.label,goal.intent.rawValue,hits)
    precondition(hits>0)
}
print("PASS scenes",expected.count,"goals",Home.homeGoals.count,"tie",neutral[0].anchor.id,tie[0].anchor.id,tie.map{$0.score})
"""
assert 'intent: plan.intent' in store and 'input.secondaryIntents' in store
assert read('Engine/FivePipeline.swift').count('secondary: input.secondaryIntents')==2
assert 'intents: intents' in read('Views/Today/TodayView.swift')
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'main.swift'
    p.write_text(code)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',str(p),'-o',d+'/check'],check=True)
    subprocess.run([d+'/check',str(root/'Resources/anchors.json')],check=True)
