"""Run the production advice and prompt with synthetic garment facts, without images."""
from pathlib import Path
import subprocess, tempfile
engine = Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Engine'
def part(file, start, end):
    source=(engine/(file+'.swift')).read_text()
    i=source.index(start)
    return source[i:source.index(end,i)+len(end)]+'\n'
swift = """
import Foundation
enum Slot {case top,bottom,outer,shoes,bag}
enum Occasion {case commute,interview,business,client,wedding,casual,date}
struct Item {
 let slot:Slot, name:String,color:String
 var length:String?=nil,legLength:String?=nil,tags:[String]=[],isOnePiece=false
}
enum Stylist {static func isSkirt(_ i:Item)->Bool {i.name.contains("裙")}}
enum ItemAttrs {
 static func resolve(_ i:Item)->Item {i}
 static func text(_ i:Item)->String {i.name}
 static func isPants(_ i:Item)->Bool {i.name.contains("裤")}
 static func isShorts(_ i:Item)->Bool {i.name.contains("短裤")}
}
"""
swift+=part('OutfitScorer','struct LabColor:', 'return LabColor(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))').replace('nonisolated enum','enum')+'}}\n'
swift+=part('AccessoryMount','enum SockAdvisor {','\n}')
swift+='enum Detail {\n'+part('TryOnDetail','static func sockPrompt','\n    }')+'}\n'
swift+="""
let shoe=Item(slot:.shoes,name:"皮鞋",color:"#121212")
let skirt=Item(slot:.bottom,name:"短裙",color:"#121212",length:"short")
let pants=Item(slot:.bottom,name:"西裤",color:"#222222",legLength:"cropped")
var failed=0
func check(_ ok:Bool,_ name:String){if !ok {print("FAIL",name); failed+=1}}
func pair(_ b:Item,_ t:Int?,_ occasion:Occasion = .commute)->(String,String){
 let items=[b,shoe]
 let a=SockAdvisor.advise(items:items,occasion:occasion,male:false,warmest:t)!
 let p=Detail.sockPrompt(a,items:items)!
 print(a,p)
 return (a,p)
}
let unknown=pair(skirt,nil,.interview)
check(!unknown.1.contains("stockings"),"unknown temperature")
let cold=pair(pants,6)
check(!cold.1.contains("bare") && cold.1.contains("mid-calf"),"cold ankles")
let mild=pair(pants,18)
check(mild.0.contains("隐形船袜") && mild.1.contains("no-show"),"mild cropped")
let winter=pair(skirt,8)
check(winter.0.contains("厚打底袜") && !winter.0.contains("风大") && winter.1.contains("tights"),"no inferred wind")
let formal=pair(skirt,18,.interview)
check(formal.0.contains("裸色丝袜") && formal.1.contains("nude"),"formal primary")
check(Detail.sockPrompt("搭配厚打底袜", items:[shoe])?.contains("black")==false,"legacy unknown colour")
check(Detail.sockPrompt("隐形船袜",items:[pants])==nil,"no shoe")
check(SockAdvisor.advise(items:[skirt],occasion:.date,male:false,warmest:8)==nil,"no shoe advice")
let relaxed=pair(skirt,18,.casual)
check(relaxed.1.contains("black") && !relaxed.1.contains("nude"),"only primary")
let full=Item(slot:.bottom,name:"西裤",color:"#222222",legLength:"full")
check(pair(full,18).1.contains("dark grey"),"dark trousers")
check(pair(full,18,.casual).1.contains("burgundy"),"plain casual")
check(pair(full,18,.casual).0.contains("备选深灰中筒袜"),"calm alternate")
check(Detail.sockPrompt("裤同色及膝袜",items:[shoe])?.contains("knee-high")==true,"knee high")
check(Detail.sockPrompt("米色中筒袜",items:[shoe])?.contains("cream")==true,"cream")
let white=Item(slot:.shoes,name:"白鞋",color:"#F5F5F0")
let light=SockAdvisor.advise(items:[full,white],occasion:.commute,male:false,warmest:18)!
check(Detail.sockPrompt(light,items:[full,white])?.contains("white mid-calf")==true,"light shoes")
check(!winter.0.contains("备选"),"same colour duplicate")
exit(failed==0 ? 0 : 1)
"""
with tempfile.TemporaryDirectory() as d:
    path=Path(d)/'main.swift'
    path.write_text(swift)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',str(path),'-o',d+'/check'],check=True)
    raise SystemExit(subprocess.call([d+'/check']))
