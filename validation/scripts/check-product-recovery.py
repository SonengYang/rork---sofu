"""Production title recognition and wishlist write path, fake pages, no network or files."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
s=(root/'Views/Wardrobe/PasteProductSheet.swift').read_text()
st=(root/'Store/SofuStore.swift').read_text()
def part(s,a,b):
    i=s.index(a)
    return s[i:s.index(b,i)]
fetch=(root/'Engine/ProductFetcher.swift').read_text()
review=(root/'Views/Wardrobe/AddItemSheet.swift').read_text()
src="""
import Foundation
typealias UIImage=String
typealias SizeAdvice=String
struct Slot {var symbol="shoe",label="shoe"}
struct Item {
    var id="draft",name="",img="",source=""
    var link:String?, brand:String?,sizeAdvice:String?,owned=true,slot=Slot()
    var colorName="",color="",tone=ColorTone.neutral,isAccent=false,fabric:String?
    var unconfirmedAttributes:[String]?=["slot","colorName"]
}
struct SharedProduct {var url:URL?; var title:String; var platform:String}
enum ColorTone {case neutral,cool,warm}
"""+part(fetch,'nonisolated struct ProductPage:', '    static let mobileUA').replace('nonisolated ','')+"""
    static func html(_ url:URL) async -> (String,URL)? {
        switch url.lastPathComponent {
        case "1": return (#"<script type='application/ld+json'>{"@graph":[{"@type":"Product","name":"test title","brand":{"name":"Brand"},"color":"藏青","size":"M","material":"棉","image":{"url":"/main.jpg"}}]}</script>"#,url)
        case "2": return ("<meta content='valid' property='og:title'><meta content='/shoe.jpg' property='og:image'>",url)
        case "3": return ("<script type='application/ld+json'>invalid</script>",url)
        case "4": return (#"<script type="application/ld+json">[{"@type":"Product","name":"a"},{"@type":"Product","name":"b"}]</script>"#,url)
        case "5": return (#"<script type="application/ld+json">{"@type":"Product","name":"单衣","image":"https://else.invalid/private","size":["S","L"]}</script>"#,url)
        case "6": return ("<title>登录</title>",url)
        case "7": return ("<meta property='og:image' content='https://cdn.invalid/a.jpg'><title>正常商品</title>",url)
        default: return nil
        }
    }
"""+part(fetch,'    static func generic(', '    static func download(')+part(fetch,'    static func cleanTitle(', '/// Taobao / Tmall')+"""
enum ShareParser {
    static func allLinks(_ text:String)->[URL]{[]}
    static func parse(_ text:String)->SharedProduct{SharedProduct(url:URL(string:text),title:"",platform:"web")}
    static func fetchTitle(_ url:URL) async ->String? {nil}
}
extension ProductFetcher {static func download(_ url:URL) async ->String? {"image"}}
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
enum ItemReviewForm {
"""+part(review,'    static let colorTiers:', '    static let fits:')+part(review,'    static func setColor(', '    // MARK: 视图')+"""
static func canSubmit(_ item:Item, manual:Bool)->Bool {item.unconfirmedAttributes==nil}}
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
    var pageEvidence:ProductPage?
    var batch=[BatchRow](),reading=false,focused=false,text="https://example.invalid/1"
    var store=SofuStore()
    func fetchPage(_ p:SharedProduct) async ->ProductPage? {await ProductFetcher.generic(p.url!)}
    func runBatch(_ links:[URL]) async {}
"""+part(s,'    struct BatchRow:', '    var body:')+part(s,'    private func process(', '    /// Open the product')+part(s,'    private func recognize()', '    private func readChart(')+part(s,'    private func addBatchRow(', '    // MARK: Bottom')+"""
    func run() async {
        await recognize()
        guard product?.title=="test title",product?.url?.absoluteString==text,photo=="cut",draft==nil else {
            print("FAIL: lost title, URL or cutout after single AI failure");exit(1)
        }
        let a=await process(BatchRow(url:URL(string:text)!,platform:"web"))
        let b=await process(BatchRow(url:URL(string:"https://example.invalid/2")!,platform:"web"))
        precondition(!a.done && b.done && store.state.items.isEmpty)
        precondition(b.page?.images.first?.path=="/shoe.jpg" && b.item?.fabric==nil && b.item?.brand==nil)
        for n in [3,4,6,8] {
            let url=URL(string:"https://example.invalid/"+String(n))!
            let empty=await process(BatchRow(url:url,platform:"web"))
            precondition(empty.failed != nil && empty.title.isEmpty && empty.photo==nil)
        }
        let ambiguous=await ProductFetcher.generic(URL(string:"https://example.invalid/5")!)
        precondition(ambiguous?.title=="单衣" && ambiguous?.listedSize==nil && ambiguous?.images.isEmpty==true)
        let legacy=await ProductFetcher.generic(URL(string:"https://example.invalid/7")!)
        precondition(legacy?.images.first?.host=="cdn.invalid" && legacy?.title=="正常商品")
        // RECOVERY
    }
}
@main struct Test {static func main() async {await Sheet().run()}}
"""
src=src.replace('// RECOVERY','''
        startManual(product!)
        var item=manual!
        precondition(item.name=="test title" && !item.owned && item.link==text)
        precondition(item.brand=="Brand" && item.fabric=="棉" && item.colorName=="藏青" && item.color=="#2C3550")
        precondition(pageEvidence?.listedSize=="M" && pageEvidence?.images.first?.absoluteString=="https://example.invalid/main.jpg")
        precondition(item.unconfirmedAttributes==["slot","colorName"])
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
        precondition(corrected.brand=="Brand" && corrected.fabric=="棉" && corrected.colorName=="藏青")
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
        precondition(items[0].brand=="fixture" && items[1].brand=="Brand" && items[1].fabric=="棉")
        batch=[]
        manual=nil
        draft=nil
        text="https://example.invalid/8"
        await recognize()
        precondition(product?.title=="" && pageEvidence==nil && photo==nil && error != nil)
        startManual(product!)
        precondition(manual?.link==text && manual?.brand==nil && manual?.fabric==nil && manual?.owned==false)
        print("PASS single and mixed links, manual confirmation, image, title, URL, brand, advice, unique wishes, repeat save")
    ''')
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/'test.swift'
    f.write_text(src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library',f,'-o',d+'/test'],check=True)
    subprocess.run([d+'/test'],check=True)
