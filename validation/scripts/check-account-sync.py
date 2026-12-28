"""Run real Codable models and sync methods with isolated disk, defaults and fake vault."""
from pathlib import Path
import tempfile, subprocess
root=Path(__file__).resolve().parents[2]/'ios-sofu/Sofu'
def read(f): return (root/(f+'.swift')).read_text()
def between(s,a,b): return s[s.index(a):s.index(b,s.index(a))]
src='\n'.join(read('Models/'+n) for n in ['Models','Models+V11','TasteModels','V8Models'])
src+='\n'+'enum DateKey'+read('Models/Seed').split('nonisolated enum DateKey')[1]+'\n' + read('Engine/StylingCore/TravelPackingUsage') + read('Models/PackingTrip') + read('Models/WearSummary')
for name,stop in [('StyleProfileEngine','nonisolated struct StyleTrack'),('Proportion','struct BodyMeasurementEvidence'),('StyleDNA','extension StyleDNA')]:
    src+=read('Engine/'+name).split(stop)[0]+'\n'
v=read('Engine/VaultService')
src+=between(v,'nonisolated struct VaultMeta','    private struct MetaReply')+between(v,'    static func isSyncable','    static let maxImageBytes')
src+="""
 static var states=[String:VaultSnapshot](), photos=[String:Data]()
 static func meta(token:String) async throws -> VaultMeta? { states[token]?.meta }
 static func readState(token:String) async throws -> VaultSnapshot? { states[token] }
 static func imageNames(token:String) async throws -> [String] { [] }
 static var downloads=[(String,String)]()
 static func getImage(token:String,name:String) async throws -> Data { downloads.append((token,name)); guard let data=photos[token] else {throw Failure()} ; return data }
 static func putImage(token:String,name:String,data:Data) async throws { photos[token]=data }
 static func uploadData(forFile url:URL)->Data? {try? Data(contentsOf:url)}
 static func prune(token:String,keep:[String]) async {}
 static func writeState(token:String,data:Data,baseVersion:Int,deviceId:String,force:Bool) async throws -> PutResult {
 let m=VaultMeta(version:baseVersion+1,updatedAt:0,deviceId:deviceId,bytes:data.count)
 states[token]=VaultSnapshot(meta:m,data:data);return .saved(m)
 }
}
struct Failure:Error{}
struct AccountError:Error {var code:String,message:String,retryAfter:Int?,status:Int}
struct AccountUser {var id:String}
class AccountStore {
 var user:AccountUser?
 var isSignedIn:Bool {user != nil}
 var onSignIn:((AccountUser)->Void)?,onSignOut:(()->Void)?
 func refresh() async {}
}
enum SessionKeychain {static var token:String?; static func read()->String? {token}}
let dir=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
var prefs=UserDefaults(suiteName:UUID().uuidString)!
class SofuStore {
 var state=AppState(),savePending=false
 var onSave:(()->Void)?
 static let fileURL=dir.appendingPathComponent("state")
 func migrateLoaded(){ save() }
 func ensurePlan(){}
 func startup() async {}
"""+between(read('Store/SofuStore'),'    func save()','    // MARK: Basics')+"}\n"
c=read('Store/CloudSync')
c=c.replace('import CryptoKit','').replace('import UIKit','').replace(between(c,'    func flush()', '    private func signedOut'), '').replace(between(c,'        SHA256.hash','    }'),'        data.base64EncodedString()\n')
src+=c.replace('URL.documentsDirectory','dir').replace('UserDefaults.standard','prefs').replace('private func push(', 'func push(')
src+="""
@main struct Test {
 static func main() async throws {
 let a=AccountStore(), s=SofuStore()
 let file="item-12345678.jpg",url=dir.appendingPathComponent(file)
 let photo=Data([255,216,255,1])
 try photo.write(to:url)
 s.state.onboarded=true
 s.state.items=[Item(id:"coat",name:"coat",slot:.outer,color:"#fff",colorName:"white",tone:.neutral,isAccent:false,style:[],tags:[],formality:2,minTemp:0,maxTemp:15,owned:true,img:"file:"+file)]
 s.state.logs=[WearLog(date:"2025-03-01",itemIds:["coat"])]
 s.state.tomorrowStyle="minimal"
 s.state.photoConsent=true
 s.save()
 s.state=try JSONDecoder().decode(AppState.self,from:Data(contentsOf:SofuStore.fileURL))
 let sync=CloudSync(store:s,account:a)
 func login(_ id:String){a.user=AccountUser(id:id); SessionKeychain.token=id}
 login("A")
 await sync.refresh()
 precondition(sync.awaitingOwner=="A" && VaultService.states.isEmpty)
 await sync.confirmOwner("A")
 precondition(VaultService.states["A"] != nil && VaultService.photos["A"]==photo)
 a.user=nil; a.onSignOut?()
 login("B")
 await sync.refresh()
 await sync.push()
 print("B received state",VaultService.states["B"] != nil,"photo",VaultService.photos["B"] != nil)
 guard VaultService.states["B"]==nil && VaultService.photos["B"]==nil else {exit(1)}
 login("A")
 await sync.refresh()
 precondition(VaultService.states["A"]!.meta.version==1)
 prefs=UserDefaults(suiteName:UUID().uuidString)!
 try FileManager.default.removeItem(at:url)
 let second=SofuStore(), restore=CloudSync(store:second,account:a)
 second.state.slotRulesVersion=3
 VaultService.downloads=[]
 VaultService.photos["A"]=nil
 await restore.refresh()
 precondition(second.state.items.isEmpty && restore.lastError != nil && restore.phase == .idle)
 print("after failure",restore.phase,restore.lastError ?? "")
 VaultService.photos["A"]=photo
 await restore.refresh()
 let decoded=try JSONDecoder().decode(AppState.self,from:Data(contentsOf:SofuStore.fileURL))
 let bytes=try Data(contentsOf:url)
 precondition(VaultService.downloads.count==2 && VaultService.downloads.allSatisfy{$0.0=="A" && $0.1==file})
 precondition(decoded.items.first?.id=="coat" && decoded.logs.first?.itemIds==["coat"] && decoded.tomorrowStyle=="minimal" && bytes==photo)
 prefs=UserDefaults(suiteName:UUID().uuidString)!
 second.state.items[0].name="local"
 await restore.refresh()
 await restore.confirmOwner("A")
 precondition(restore.isChoosing && second.state.items[0].name=="local" && VaultService.states["A"]!.meta.version==1)
 prefs=UserDefaults(suiteName:UUID().uuidString)!
 let legacy=SofuStore(), legacySync=CloudSync(store:legacy,account:a)
 legacy.state.tomorrowStyle="formal"
 await legacySync.refresh()
 precondition(legacySync.awaitingOwner=="A" && legacy.state.tomorrowStyle=="formal")
 login("B")
 await legacySync.confirmOwner("A")
 precondition(VaultService.states["B"]==nil)
 login("A")
 await legacySync.confirmOwner("A")
 precondition(legacySync.isChoosing && legacy.state.tomorrowStyle=="formal")
 print("PASS account switch, same owner, failed download, restore, conflict, preference-only, stale confirmation")
 }
}
"""
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'check.swift'
    p.write_text(src.replace('nonisolated ','').replace('import Observation','').replace('@Observable','').replace('@ObservationIgnored',''))
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-parse-as-library','-enable-bare-slash-regex',str(p),'-o',d+'/test'],check=True)
    subprocess.run([d+'/test'],cwd=d,check=True)
