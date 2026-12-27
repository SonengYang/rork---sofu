"""Exercise real Codable Item, both FivePipeline filters and manual choice eligibility."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
app=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
models=(app/'Models/Models.swift').read_text()
def method(path, start):
    s=(app/path).read_text()
    i=s.index(start)
    return s[i:s.index('\n    }',i)+6]+'\n'
src=models[:models.index('nonisolated enum Occasion:')].replace('nonisolated ','')
src+="""
struct ItemTaste: Codable, Hashable, Sendable {}
struct SizeAdvice: Codable, Hashable, Sendable {}
struct City {var coldest=4,warmest=10,isUnknown=true}
struct OccasionRule {var formality=2,taboos=[String](),tabooLabels=[String]()}
enum OccasionBook {static func rule(_ o:Int)->OccasionRule {OccasionRule()}}
struct FiveInput {var items:[Item],lockedItemId:String?,occasion=0,city=City(),avoid=Set<String>(),fatigue=false}
enum Stylist {static func isSkirt(_ i:Item)->Bool {false}}
enum ItemAttrs {static func isShorts(_ i:Item)->Bool {false}}
enum Warmth {
 static func value(_ i:Item)->Double {0}
"""+method('Engine/Warmth.swift','static func generic(')+"""
}
enum FivePipeline {
 static func warmLayer(_ i:Item)->Bool {false}
 static func tabooHit(_ i:Item,_ t:String)->Bool {false}
 static func isHeel(_ i:Item)->Bool {false}
 static func isTight(_ i:Item)->Bool {false}
"""
for m in ['static func reject(', 'static func rejectBasic(']:
    src+=method('Engine/FivePipeline.swift',m)
src+=method('Engine/FreeCombinator.swift','static func pool(')
src+=method('Store/SofuStore+V11.swift','static func usable(')
src+="""
}
let enc=JSONEncoder(), dec=JSONDecoder()
var failures=0
func check(_ ok:Bool,_ label:String) {if !ok {failures+=1; print("FAIL",label)}}
for slot in [Slot.top,.bottom] {
 let item=Item(id:"a",name:slot == .top ? "秋衣长袖" : "紧身裤",slot:slot,color:"#000000",colorName:"黑色",tone:.neutral,isAccent:false,style:[],tags:["long"],formality:3,minTemp:0,maxTemp:32,owned:true,img:"",fit:"slim")
 var json=try JSONSerialization.jsonObject(with:enc.encode(item)) as! [String:Any]
 check(json["underlayerOnly"] == nil,"no default")
 let old=try dec.decode(Item.self,from:JSONSerialization.data(withJSONObject:json))
 check(old.inRecPool && FivePipeline.reject(old,rule:OccasionRule(),city:City()) == nil,"unknown remains usable")
 json["underlayerOnly"]=true
 var marked=try dec.decode(Item.self,from:JSONSerialization.data(withJSONObject:json))
 marked.name="改名"
 let saved=try dec.decode(Item.self,from:enc.encode(marked))
 check(saved.owned && saved.status == .clean && !saved.inRecPool,"saved pool")
 check(FivePipeline.reject(saved,rule:OccasionRule(),city:City()) != nil,"normal")
 check(FivePipeline.rejectBasic(saved,city:City()) != nil,"relaxed")
 check(!FivePipeline.usable(saved,skip:[]),"cached choice")
 check(FivePipeline.pool(FiveInput(items:[saved],lockedItemId:"a")).isEmpty,"locked free pool")
 marked.status = .washing
 check(marked.status == .washing && !marked.inRecPool,"wash")
 marked.status = .clean
 check(!marked.inRecPool,"clean again")
 marked.isUnderlayerOnly=false
 check(marked.inRecPool && marked.underlayerOnly == nil,"restore")
 marked.isUnderlayerOnly=true
 check(!marked.inRecPool && marked.underlayerOnly == true,"manual confirmation")
}
check(Warmth.generic(City(isUnknown:false)).contains("建议穿秋衣秋裤"),"thermal advice")
print("failures",failures)
exit(failures == 0 ? 0 : 1)
"""
with TemporaryDirectory() as d:
    path=Path(d)/'main.swift'
    path.write_text(src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',path,'-o',d+'/check'],check=True)
    raise SystemExit(subprocess.call([d+'/check']))
