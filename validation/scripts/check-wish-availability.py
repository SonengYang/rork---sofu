"""Run actual wishlist and GapAdvisor pairing methods against synthetic Item records."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
app=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
models=(app/'Models/Models.swift').read_text()
s=(app/'Engine/Insights.swift').read_text()
src=models[:models.index('nonisolated enum Occasion:')].replace('nonisolated ','')
src+="""
struct ItemTaste: Codable, Hashable, Sendable {}
struct SizeAdvice: Codable, Hashable, Sendable {}
struct Profile {}
enum Insights {
"""+s[s.index('    static func compatibleOutfits'):s.index('\n    }',s.index('    static func tryOn('))+6]+"""
}
var failures=0
func check(_ ok:Bool,_ label:String) {if !ok {failures+=1; print("FAIL",label)}}
var top=Item(id:"a",name:"衬衫",slot:.top,color:"#000000",colorName:"黑色",tone:.neutral,isAccent:false,style:[],tags:[],formality:3,minTemp:0,maxTemp:32,owned:true,img:"",fit:"slim")
top.thickness="薄"
var wish=top; wish.id="wish"; wish.owned=false
var pants=top; pants.id="b"; pants.slot = .bottom; pants.name="裤子"
var other=top; other.id="other"
var wash=pants; wash.id="wash"; wash.status = .washing; wash.name="洗涤中"
var stored=other; stored.status = .stored
var inner=top; inner.id="inner"; inner.isUnderlayerOnly=true
var dirty=pants; dirty.id="dirty"; dirty.status = .dirty
var coat=wish; coat.slot = .outer
var jeans=wish; jeans.slot = .bottom
let pool=[top,stored,inner,pants,wash,dirty]
func count(_ item:Item,_ pool:[Item])->Int { Insights.compatibleOutfits(for:item,owned:pool) }
let report=Insights.tryOn(wish,owned:pool,profile:Profile())
print(report.checks[0],count(coat,pool))
check(report.checks[0].hasSuffix("1 件下装：裤子"),"available only")
check(Insights.tryOn(jeans,owned:pool,profile:Profile()).checks[0].hasSuffix("1 件上装：衬衫"),"no stored or underwear")
check(Insights.tryOn(wish,owned:[stored],profile:Profile()).similar?.id == stored.id,"still owned")
check(count(coat,pool)==1,"one pair")
check(count(coat,[top,wash])==0,"no pair")
check(count(wish,[top,other,pants])==1,"no same slot multiplication")
check(count(jeans,[top])==1,"first trousers")
check(count(jeans,[wish])==0,"wishlist isolation")
wash.status = .clean
check(count(coat,[top,other,pants,wash])==4,"restored")
print("failures",failures)
exit(failures == 0 ? 0 : 1)
"""
with TemporaryDirectory() as d:
    path=Path(d)/'main.swift'
    path.write_text(src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache',path,'-o',d+'/check'],check=True)
    raise SystemExit(subprocess.call([d+'/check']))
