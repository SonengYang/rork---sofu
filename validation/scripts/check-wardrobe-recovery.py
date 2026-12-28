"""Compile actual batch actions with in-memory images, store and recognizer."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu/Views/Wardrobe'
batch=(root/'BatchAddView.swift').read_text()
add=(root/'AddItemSheet.swift').read_text()
def part(s,a,b):
    start=s.index(a)
    return s[start:s.index(b,start)]
src="""
import Foundation
typealias UIImage = String
struct Item: Equatable {
    var name="", unconfirmedAttributes:[String]?, metal:String?
    var slot:Slot = Slot()
    var colorName = "白色"
    struct Slot:Equatable { let label="上装" }
}
enum GarmentGuess {typealias Uncertain=String}
enum AddItemSheet {static var blankDraft: Item { Item() }
"""+(part(add,'    static var manualReviewDraft','    var body:'))+"""
}
enum ItemReviewForm {
    static func needsMetalConfirm(_ item:Item)->Bool { item.name=="手表" }
"""+(part(add,'    static func canSubmit','    static func needsMetalConfirm'))+"""
}
@MainActor class Store {
    var owned=[Item]()
    var wishes=[String]()
    func addWish(_ item:Item,image:String?,advice:String?)->String {
        wishes.append(item.name+"/"+(image ?? ""))
        return item.name
    }
    var saved=[String](), flats=[String]()
    func addItemReturningId(_ item:Item,image:String?,original:String?,recognized:Bool)->String {
        saved.append([item.name,image!,original!,String(recognized)].joined(separator:"/"))
        return item.name
    }
    func generateFlat(itemId:String,photo:String) async { flats.append(itemId) }
}
@MainActor final class Batch {
"""+part(batch,'    private enum Status','    @State private var entries')+"""
    private var entries=[Entry]()
    var review:ReviewTarget?
    let store=Store()
    var wishMode=false
    var drawFlat=false
    func pump(){}
"""+part(batch,'    private var readyCount:', '    private func row(')+part(batch,'    private func retry(', '    private func cancelAll()')+"""
    func run() async {
        let good=Entry(original:"A",cutout:"cutA",status:.ready(draft:Item(name:"shirt"),uncertain:[],seconds:2,manual:false))
        let failed=Entry(original:"B",cutout:"cutB",status:.failed("offline"))
        let blank=Entry(original:"C",status:.ready(draft:AddItemSheet.blankDraft,uncertain:[],seconds:0,manual:true))
        entries=[good]
        store.owned=[Item(name:"shirt")]
        saveAllReady()
        precondition(store.saved.isEmpty && readyCount == 0)
        store.owned=[]
        saveAllReady()
        precondition(store.saved==["shirt/cutA/A/true"] && store.flats.isEmpty)
        store.saved=[]
        drawFlat=true
        entries=[good,failed,blank]
        openReview(failed)
        guard let target=review else {print("FAIL: failed row cannot open manual review; bulk-ready =",readyCount);exit(1)}
        precondition(target.manual && target.image=="cutB" && target.entryId==failed.id)
        review=nil
        precondition(readyCount==1)
        precondition(!ItemReviewForm.canSubmit(Item(name:"手表"),manual:true))
        openReview(good)
        precondition(readyCount==0)
        review=nil
        saveAllReady()
        saveAllReady()
        openReview(failed)
        var item=target.draft
        item.name="shoe"
        saveDraft(failed.id,item)
        precondition(entries[1].status == failed.status)
        item.unconfirmedAttributes=nil
        saveDraft(failed.id,item)
        saveDraft(failed.id,item)
        for _ in 0..<20 { await Task.yield() }
        precondition(store.saved.sorted()==["shirt/cutA/A/true","shoe/cutB/B/false"])
        precondition(store.flats==["shirt"])
        retry(failed.id)
        precondition(entries[1].status == .saved)
        entries=[failed]
        review=nil
        retry(failed.id)
        precondition(entries[0].status == .queued)
        wishMode=true
        entries=[good,failed]
        saveAllReady()
        saveDraft(failed.id,item)
        saveAllReady()
        for _ in 0..<20 { await Task.yield() }
        guard store.saved.count==2, store.wishes.sorted()==["shirt/cutA","shoe/cutB"],store.flats==["shirt"] else {
            print("FAIL owned",store.saved.count,"wishes",store.wishes.count);exit(1)
        }
        print("PASS batch wish destination, manual and recognized")
        print("PASS mixed batch, failure review, bulk isolation, confirmation, single save, original image, manual provenance, retry")
    }
}
@main struct Run {static func main() async {await Batch().run()}}
"""
with tempfile.TemporaryDirectory() as d:
    f=Path(d)/'test.swift'
    f.write_text(src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library',f,'-o',d+'/test'],check=True)
    subprocess.run([d+'/test'],check=True)
