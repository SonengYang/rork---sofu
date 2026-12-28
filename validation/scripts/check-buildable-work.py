"""Production CIEDE2000 and probe/score dispatch, with instrumented dimensions."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Engine'
def method(file,key):
 s=(root/(file+'.swift')).read_text()
 i=s.index('    static func '+key+'(')
 return s[i:s.index('\n    }',i)+6]+'\n'
s=(root/'OutfitScorer.swift').read_text()
src=s[:s.index('\n}',s.index('enum ColorScience'))+2].replace('nonisolated ','').replace('let rad = Double.pi','calls += 1; let rad = Double.pi')
src+="""
var calls=0
struct Item { let id:Int, color:String }
enum Pipeline {
"""+method('FivePipeline','nearest')+"""
}
let colors=["#113355","#CCCCCC","#113355","#ABCDEF","#AAAAAA","#FF0022"]
let ref=ColorScience.lab(hex:"#304050")
let items=(0..<120).map{Item(id:$0,color:colors[($0*5)%6])}
for list in [items,Array(items.reversed())] {
 calls=0
 let original=list.sorted{ColorScience.ciede2000(ColorScience.lab(hex:$0.color),ref).e00 < ColorScience.ciede2000(ColorScience.lab(hex:$1.color),ref).e00}
 let before=calls
 calls=0
 let result=Pipeline.nearest(list,to:ref)
 precondition(original.map{$0.id}==result.map{$0.id} && calls==120 && before>calls)
 print("120 IDs stable, distance calls",before,calls)
}
typealias SixDimScore=Int
struct SixContext {let p:Bool, s:Bool}
struct SixResult {var dims:[Int],fail:String?}
enum SixScore {
 static var reads=0
 static func proportion(_ o:[Item],_ c:SixContext,fail:inout String?)->Int{if c.p {fail="p"};return 1}
 static func scene(_ o:[Item],_ c:SixContext,fail:inout String?)->Int{if c.s {fail=fail ?? "s"};return 4}
 static func colour(_ o:[Item])->Int{reads+=1;return 2}
 static func silhouette(_ o:[Item],_ c:SixContext)->Int{reads+=1;return 3}
 static func body(_ o:[Item],_ c:SixContext)->Int{reads+=1;return 5}
 static func detail(_ o:[Item])->Int{reads+=1;return 6}
"""+method('SixScore','eligibility')+method('SixScore','score')+"""
}
for p in [true,false] {for s in [true,false] {
 let ctx=SixContext(p:p,s:s)
 SixScore.reads=0
 let gate=SixScore.eligibility(items,ctx)
 precondition(SixScore.reads==0)
 let full=SixScore.score(items,ctx)
 precondition(full.dims==[1,2,3,4,5,6] && full.fail==gate.fail && full.fail==(p ? "p" : s ? "s" : nil) && SixScore.reads==4)
}}
print("4 probe/full veto combinations")
"""
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'main.swift'; p.write_text(src)
 subprocess.run(['swift','-module-cache-path',d,p],check=True)
