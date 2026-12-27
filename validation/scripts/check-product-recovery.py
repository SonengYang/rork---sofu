"""Production title recognition and wishlist write path, fake pages, no network or files."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
s=(root/'Views/Wardrobe/PasteProductSheet.swift').read_text()
st=(root/'Store/SofuStore.swift').read_text()
def part(s,a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]
src="""
import Foundation
typealias UIImage=String
typealias SizeAdvice=String
struct Slot {var symbol="shoe",label="shoe"}
struct Item {
    var id="draft",name="",img="",source=""
    var link:String?, brand:String?,sizeAdvice:String?,owned=true,slot=Slot()
    var unconfirmedAttributes:[String]?=["slot","colorName"]
}
struct SharedProduct {var url:URL?; var title:String; var platform:String}
struct ProductPage {var title="test title",images=[URL(string:"https://example.invalid/image")!]}
enum ShareParser {
    static func allLinks(_ text:String)->[URL]{[]}
    static func parse(_ text:String)->SharedProduct{SharedProduct(url:URL(string:text),title:"",platform:"jd")}
    static func fetchTitle(_ url:URL) async ->String? {nil}
}
enum ProductFetcher {static func download(_ url:URL) async ->String? {"image"}}
enum Cutout {static func make(_ image:String) async ->String {"cut"}}
enum RecognizeError: Error {case notClothing, offline}
enum ProductRecognizer {
    static func fromTitle(_ title:String,actionId:String) async throws ->String {
        if title=="valid" {return title}
        throw RecognizeError.offline
    }
}
enum TasteEngine {static let wish=1}
enum AddItemSheet {static var manualReviewDraft:Item{Item()}}
enum ItemReviewForm {static func canSubmit(_ item:Item, manual:Bool)->Bool {item.unconfirmedAttributes==nil}}
enum Animation {case smooth}
func withAnimation(_ a:Animation,_ f:()->Void){f()}
class SofuStore {
    struct State {var items=[Item]()}
    var state=State()
    static func saveImage(_ image:UIImage,prefix:String)->String? {prefix+image}
    static func draft(from guess:String,product:SharedProduct)->Item {Item(name:guess,link:product.url?.absoluteString,owned:false,unconfirmedAttributes:nil)}
    func canonicalBrand(_ name:String?)->String?{name}
    func learn(_ items:[Item],weight:Int){}
    func matchGap(itemId:String){}
    func brand(for item:Item)->String?{item.brand}
    func sizeAdvice(for item:Item,brand:String?)->String?{"size"}
"""+part(st,'    func addWish(', '    /// Two outfits from')+"""
}
@MainActor final class Sheet {
    var wishId:String?,product:SharedProduct?,draft:Item?,manual:Item?,brand:String?,photo:String?,advice:String?,error:String?
    var batch=[BatchRow](),reading=false,focused=false,text="https://example.invalid/1"
    var store=SofuStore()
    func fetchPage(_ p:SharedProduct) async ->ProductPage? {ProductPage(title:p.url?.lastPathComponent=="2" ? "valid":"test title")}
    func runBatch(_ links:[URL]) async {}
"""+part(s,'    struct BatchRow:', '    var body:')+part(s,'    private func process(', '    /// Open the product')+part(s,'    private func recognize()', '    private func readChart(')+part(s,'    private func addBatchRow(', '    // MARK: Bottom')+"""
    func run() async {
        await recognize()
        guard product?.title=="test title",product?.url?.absoluteString==text,photo=="cut",draft==nil else {
            print("FAIL: lost title, URL or cutout after single AI failure");exit(1)
        }
        let a=await process(BatchRow(url:URL(string:text)!,platform:"jd"))
        let b=await process(BatchRow(url:URL(string:"https://example.invalid/2")!,platform:"jd"))
        precondition(!a.done && b.done && store.state.items.isEmpty)
        // RECOVERY
    }
}
@main struct Test {static func main() async {await Sheet().run()}}
"""
src=src.replace('// RECOVERY','''
        startManual(product!)
        var item=manual!
        precondition(item.name=="test title" && !item.owned && item.link==text)
        finishManual(item)
        precondition(draft==nil)
        item.unconfirmedAttributes=nil
        item.brand="fixture"
        finishManual(item)
        precondition(draft?.brand=="fixture" && advice=="size" && store.state.items.isEmpty)
        _ = store.addWish(draft!,image:photo,advice:advice)
        batch=[a,b]
        precondition(a.title=="test title" && a.photo=="cut")
        startManual(SharedProduct(url:a.url,title:a.title,platform:a.platform),rowID:a.id)
        var corrected=manual!
        corrected.unconfirmedAttributes=nil
        corrected.name="shoe"
        finishManual(corrected)
        precondition(batch[0].done && batch[1].item?.name=="valid" && store.state.items.count==1)
        let snapshot=batch[0]
        addBatchRow(snapshot)
        addBatchRow(snapshot)
        addBatchRow(b)
        let items=store.state.items
        precondition(items.count==3 && items.allSatisfy{!$0.owned && $0.img=="wishcut" && $0.sizeAdvice=="size"})
        precondition(Set(items.map{$0.id}).count==3 && items[1].name=="shoe" && items[1].link==text)
        print("PASS single and mixed links, manual confirmation, image, title, URL, brand, advice, unique wishes, repeat save")
    ''')
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/'test.swift'
    f.write_text(src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library',f,'-o',d+'/test'],check=True)
    subprocess.run([d+'/test'],check=True)
