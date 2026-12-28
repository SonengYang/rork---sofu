"""Count attribute reads and membership calls on the production match/lock paths."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Engine'
def fn(path,name):
 s=(root/(path+'.swift')).read_text()
 i=s.index('    static func '+name+'(')
 return s[i:s.index('\n    }',i)+6]+'\n'
src='''
import Foundation
enum Slot {case top,bottom,outer,shoes,bag,acc}
struct Item {var id:Int,slot:Slot,isOnePiece=false,formality=3,color="",accKind:String?=nil}
enum PieceFamily:String {case dress,top,outer,pants,skirt,shoes,bag,acc}
struct AnchorPiece {var raw:String,family:PieceFamily,subtype=[[String]](),colourHex:String?=nil,materials=[String](),fit:String?=nil,waistHigh=false,accKind:String?=nil}
struct InspirationAnchor {var pieces:[AnchorPiece],designParams=[String:String]()}
struct Occasion {}
struct City {}
enum OccasionBook {static func rule(_ o:Occasion)->Int {0}}
enum AnchorParser {static let materialWords=[String:[String]]();static func pieces(_ a:InspirationAnchor)->[AnchorPiece]{a.pieces}}
enum Warmth {static func isCardigan(_ i:Item)->Bool{false}; static func isSweater(_ i:Item)->Bool{false}}
enum Stylist {static func isSkirt(_ i:Item)->Bool{false}}
enum StyleElements {static func has(_ i:Item,_ g:String)->Bool{false}}
enum ColorScience {static func lab(hex:String)->Int{0};struct D{let e00=0.0};static func ciede2000(_ a:Int,_ b:Int)->D{D()}}
enum ItemAttrs {
 static var reads=0
 struct Attr {var fit="regular",structure="crisp",knit:String?,sheen="matte",waistRise="high"}
 static func resolve(_ i:Item)->Attr{reads+=1;return Attr()}
 static func text(_ i:Item)->String{"衬衫"}
 static func isPants(_ i:Item)->Bool{i.slot == .bottom}
}
enum FivePipeline {
 static var calls=0
 static func reject(_ i:Item,rule:Int,city:City)->String?{nil}
'''
src+=fn('FivePipeline','belongs').replace('switch p.family','calls += 1; switch p.family')
src+=fn('FivePipeline','targetFormality')+fn('FivePipeline','closeness')+fn('DressChain','locks')+'''
}
let items=(0..<120).map{Item(id:$0,slot:[Slot.top,.bottom,.shoes,.outer][$0%4])}
let plain=AnchorPiece(raw:"衬衫",family:.top)
let anchor=InspirationAnchor(pieces:[plain,AnchorPiece(raw:"裤",family:.pants),AnchorPiece(raw:"夹克",family:.top)])
for i in items {precondition(FivePipeline.closeness(i,plain,anchor:anchor)==4)}
let detailed=AnchorPiece(raw:"衬衫",family:.top,materials:["挺括"],fit:"regular",waistHigh:true)
for i in items {precondition(FivePipeline.closeness(i,detailed,anchor:anchor)==7)}
let locks=FivePipeline.locks(items:items,anchors:Array(repeating:anchor,count:50),occasion:nil,city:City())
precondition(locks.map{$0.id}==items.filter{$0.slot != .shoes}.map{$0.id})
print("scores 240, locks",locks.count,"reads",ItemAttrs.reads,"checks",FivePipeline.calls)
if ItemAttrs.reads != 120 || FivePipeline.calls > 360 {exit(1)}
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'main.swift';p.write_text(src)
 raise SystemExit(subprocess.call(['swift','-module-cache-path',d,p]))
