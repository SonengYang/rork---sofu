"""Exercise the App stylist's actual scorer inputs with synthetic records only."""
from pathlib import Path
import subprocess, tempfile
app = Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
stylist = (app/'Engine/Stylist.swift').read_text()
scorer = (app/'Engine/OutfitScorer.swift').read_text()
store = (app/'Store/SofuStore.swift').read_text()
def section(s,a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]
code = '''import Foundation
struct Item {var id="a"; var owned = true}
struct WearLog {var date:String; var itemIds:[String]}
enum DateKey {static func date(_ s:String)->Date? { .distantPast }}
struct OccasionRule {}
struct City {}
struct Profile {}
struct TasteProfile {}
enum DesignLanguage {struct Profile {}}
struct ScoringWeights {static let standard=Self()}
struct OutfitScorer {let ctx:ScoringContext;init(_ c:ScoringContext){ctx=c}}
struct ScoringContext {
''' + section(scorer,'    var rule: OccasionRule','\n}\n') + '\n}\n'
code += section(stylist,'struct Stylist {','    // MARK: Wear stats') + section(stylist,'    func makeScorer(', '    /// The six-dimension breakdown') + '}\n'
code += '''
enum TasteEngine {static func effective(_ t:TasteProfile,items:[Item])->TasteProfile {t}}
struct V11 {var skipped=[String:[String]]()}
struct State {
 var v11:V11?; var taste=TasteProfile()
 var profile=Profile(); var personalization:Bool
 var items=[Item()]
 var logs=[WearLog(date:"yesterday",itemIds:["a","pants","shoe"])]
 var plans=["old":Plan()]
}
struct Plan { var rejected:[[String]]? = [["b","pants","shoe"]] }
struct Store {
 var state:State
 var displayKey="today",todayKey="today",displayCity=City(),displayDate=Date()
 var styleBoundaryExcludedItemIDs=Set<String>()
 var effectiveDesign:DesignLanguage.Profile? {nil}
 func memo<T>(_ key:String,_ build:()->T)->T {build()}
 func run()->Stylist {makeStylist()}
'''
code+=section(store,'    var effectiveTaste:', '\n    }')+'\n    }\n'
if 'var rejectedOutfits:' in store:
    code+=section(store,'    var rejectedOutfits:', '\n    }')+'\n    }\n'
code+=section(store,'    private func makeStylist()', '\n    }')+'\n    }\n}\n'
code+='''
var errors=0
for on in [false,true] {
 let st=Store(state:State(personalization:on)).run()
 let c=st.makeScorer(OccasionRule()).ctx
 print("learning",on,"history",c.feedbackCount,"co-wear",c.pairWorn.count,"rejected",c.pairRejected.count)
 if c.feedbackCount != (on ? 1 : 0) || !c.pairRejected.isEmpty || c.pairWorn.count != (on ? 3 : 0) {errors+=1}
 if st.logs.count != 1 || (on && c.pairWorn["pants|shoe"] != 1) {errors+=1}
}
exit(errors == 0 ? 0 : 1)
'''
assert 'if excluded.contains(sig) { continue }' in stylist
assert 'stylist.recommend(plan.occasion, excluding: rejected)' in store
with tempfile.TemporaryDirectory() as d:
    src=Path(d)/'main.swift'
    src.write_text(code)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',src,'-o',d+'/check'],check=True)
    subprocess.run([d+'/check'],check=True)
