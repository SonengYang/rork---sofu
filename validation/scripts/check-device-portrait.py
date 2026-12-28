"""Extract production methods. No UIKit, files, secrets or network transport."""
from pathlib import Path
import subprocess, tempfile

root = Path(__file__).resolve().parents[2] / 'ios-sofu/Sofu'
store = (root/'Store/SofuStore.swift').read_text()
draw = (root/'Store/SofuStore+V4.swift').read_text()
client = (root/'Engine/AIClient.swift').read_text()
assert not any(word in file.read_text() for file in root.rglob("*.swift") for word in ("AIConfig.secretKey", "toolkit.rork.com", "RORK_TOOLKIT_SECRET_KEY", "devCode"))
def part(s, a, b):
    i = s.index(a)
    return s[i:s.index(b, i)]

src = """
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum RecognizeError: Error { case unavailable, unreadable, tooLarge, network }
enum Backend { static let baseURL = "https://offline.invalid" }
enum SessionKeychain {
    static var token: String?
    static func read() -> String? { token }
}
enum Fake {
    static var probes = [String]()
    static var paths = [String]()
    static var switchAt = ""
    static var status = 200
    static var error = ""
    static func data(for request: URLRequest, delegate: URLSessionTaskDelegate) async throws -> (Data,URLResponse) {
        let url = request.url!
        precondition(url.host == "offline.invalid" && request.value(forHTTPHeaderField:"Authorization") == "Bearer session")
        paths.append(url.path)
        if switchAt == url.lastPathComponent { SessionKeychain.token = "other" }
        let reply: [String:Any]
        switch url.lastPathComponent {
        case "status":
            precondition(request.httpBody == nil)
            probes.append(url.query ?? "")
            reply = status == 200 ? ["ready":true] : ["error":error]
        case "image": reply = ["choices":[["message":["images":[["image_url":["url":"data:image/jpeg;base64,AQ=="]]]]]]]
        case "json": reply = ["choices":[["message":["content":"{}"]]]]
        case "search": reply = ["results":[["title":"test"]]]
        default: fatalError()
        }
        return (try JSONSerialization.data(withJSONObject:reply),HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!)
    }
}
enum AIConfig {
    static let visionModel = "", imageModel = "", visionFallbacks = [String](), imageFallbacks = [String]()
}
""" + part(client, 'enum AIClient', '/// Shared JSON-schema').replace('URLSession.shared.data', 'Fake.data') + """
struct UIImage { func jpeg(maxEdge: Int) -> Data? { Data([1]) } }
struct Profile {
    var portraitVersion = 1, bodyPhotos = ["A"]
    var portraitFace: String? = "oldFace", portraitBody: String? = "oldBody", portraitDate: String? = "old"
    var manual = "manual"
}
struct AppState { var profile = Profile(); var portraitConsent: Bool? = true }
enum BodyProfileEvidence { static func applyAIObservation(_ info: Int, to profile: inout Profile) {} }
@MainActor enum Imagery {
    static var calls = [Bool]()
    static var hook: () -> Void = {}
    static var fail = Set<Bool>()
    static func portrait(person: [Data], body: Bool) async throws -> UIImage {
        calls.append(body)
        hook()
        if fail.contains(body) { throw RecognizeError.unavailable }
        return UIImage()
    }
}
@MainActor final class Store {
    init() { state = AppState() }
    static var saves = [String]()
    static func saveImage(_ image: UIImage, prefix: String) -> String? {
        saves.append(prefix)
        return prefix
    }
    static func deleteImage(_ ref: String) {}
    static func loadImage(_ ref: String) -> UIImage? { ref == "missing" ? nil : UIImage() }
    let todayKey = "today"
    func analyzeStyleDNA() async {}
    func portraitAnalyzer(_ photos: [Data]) async throws -> Int { throw RecognizeError.unavailable }
""" + part(store,'    var state: AppState {','            itemsCache = nil') + """
        }
    }
""" + part(store,'    var analyzingPortrait','    @ObservationIgnored var portraitAnalyzer') + part(store,'    var tryOnReady:', '\n') + chr(10) + part(store,'    func setBodyPhotos','    func removeBodyPhoto') + part(store,'    func analyzePortrait()', '    // MARK:') + part(draw,'    func regeneratePortrait()', '    func deletePortrait') + """
}
@main struct Check {
    @MainActor static func main() async {
        var samples = (1...6).map { PhotoSelection(data: Data([UInt8($0)])) }
        let original = samples.map { $0.data }
        precondition(PhotoSelection.choose(samples,limit:3,faceFirst:false) == Array(original.prefix(3)))
        samples[1].ambiguous = true
        samples[2].face = 0.1
        samples[4].face = 0.8
        samples[5].full = 0.95
        precondition(PhotoSelection.choose(samples,limit:3,faceFirst:false) == [original[5],original[4],original[2]])
        precondition(PhotoSelection.choose(samples,limit:4,faceFirst:true) == [original[4],original[5],original[2],original[0]])
        precondition(PhotoSelection.choose([samples[1]],limit:3,faceFirst:true).isEmpty)
        print("PASS neutral order, late full body, late face, multiple people")

        let s = Store()
        _ = try? await AIClient.json(name:"",schema:[:],content:[],actionId:"")
        _ = try? await AIClient.generateImage(prompt:"",images:[],actionId:"")
        _ = try? await AIClient.search("")
        await s.setBodyPhotos([UIImage(),UIImage(),UIImage()])
        precondition(s.onboardingPhotoNotice?.contains("登录") == true)
        await s.regeneratePortrait()
        precondition(Imagery.calls.isEmpty && s.portraitMessage?.contains("登录") == true)
        precondition(Fake.paths.isEmpty)
        SessionKeychain.token = "session"
        for (code,reason,expected) in [(404,"",AIClient.BridgeFailure.unavailable),(503,"disabled",.disabled),(503,"images_disabled",.imagesDisabled),(503,"unconfigured",.configuration),(401,"",.login),(403,"",.forbidden),(429,"",.limit),(409,"",.duplicate)] {
            Fake.status = code
            Fake.error = reason
            do {
                _ = try await AIClient.generateImage(prompt:"fixture",images:[Data([1])],actionId:"fixture01")
                fatalError()
            } catch { precondition((error as? AIClient.BridgeFailure) == expected) }
        }
        precondition(Fake.paths == Array(repeating:"/v1/ai/status",count:8))
        Fake.paths = []
        Fake.status = 200
        let data = try! await AIClient.json(name:"portrait",schema:[:],content:[],actionId:"fixture02")
        let image = try! await AIClient.generateImage(prompt:"fixture",images:[],actionId:"fixture03")
        let search = try! await AIClient.search("fixture")
        precondition(data == Data("{}".utf8) && image == Data([1]) && search.first?.title == "test")
        precondition(Fake.paths == ["status","json","status","image","status","search"].map { "/v1/ai/" + $0 })
        precondition(Fake.probes == Array(repeating:"kind=image",count:8) + ["kind=json","kind=image","kind=search"])
        print("PASS 8 bridge errors, 3 response contracts and status-before-upload")
        let onboarding = Store()
        await onboarding.setBodyPhotos([UIImage()])
        var failures = 0
        if onboarding.onboardingPhotoNotice?.contains("请登录") != false {
            print("FAIL signed-in onboarding requested login")
            failures += 1
        }
        for step in ["status","json","image","search"] {
            SessionKeychain.token = "session"
            Fake.switchAt = step
            Fake.paths = []
            do {
                switch step {
                case "json": _ = try await AIClient.json(name:"portrait",schema:[:],content:[],actionId:"fixture04")
                case "search": _ = try await AIClient.search("fixture")
                default: _ = try await AIClient.generateImage(prompt:"fixture",images:[Data([1])],actionId:"fixture05")
                }
                failures += 1
                print("FAIL accepted stale",step)
            } catch {
                precondition((error as? AIClient.BridgeFailure) == .sessionChanged)
            }
            precondition(Fake.paths.count == (step == "status" ? 1 : 2))
        }
        guard failures == 0 else {exit(1)}
        print("PASS signed-in notice, session change during status and 3 payloads")
        Fake.switchAt = ""
        Fake.paths = []
        SessionKeychain.token = nil
        do {
            _ = try await AIClient.search("signed out")
            fatalError("signed-out search succeeded")
        } catch { precondition(error as? AIClient.BridgeFailure == .login) }
        precondition(Fake.paths.isEmpty)
        SessionKeychain.token = "session"
        await s.addBodyPhotos([UIImage()])
        precondition(s.portraitAnalysisError != nil && !s.analyzingPortrait && Imagery.calls.isEmpty)
        Store.saves = []
        for change in 0...2 {
            Imagery.hook = {
                if change == 0 { s.state.portraitConsent = false; s.state.portraitConsent = true }
                if change == 1 { s.state.profile.bodyPhotos = ["B"] }
                if change == 2 { s.state.profile.portraitVersion += 1 }
            }
            await s.regeneratePortrait()
            precondition(Store.saves.isEmpty && !s.drawingPortrait && s.portraitMessage == nil)
        }
        Imagery.hook = {}
        Imagery.calls = []
        s.state.profile.bodyPhotos = ["missing"]
        await s.regeneratePortrait()
        precondition(Imagery.calls.isEmpty && s.portraitMessage != nil)
        s.state.profile.bodyPhotos = ["C"]
        Imagery.fail = [true,false]
        await s.regeneratePortrait()
        precondition(s.state.profile.portraitDate == "old" && Store.saves.isEmpty)
        Imagery.fail = [true]
        await s.regeneratePortrait()
        precondition(s.state.profile.portraitBody == "oldBody" && s.state.profile.portraitFace == "pface" && s.portraitRetryBody == true && s.state.profile.portraitDate == nil)
        Imagery.calls = []
        Imagery.fail = []
        await s.regeneratePortrait()
        precondition(Imagery.calls == [true] && Store.saves == ["pface","pbody"] && s.state.profile.manual == "manual" && s.state.profile.portraitDate == "today")
        print("PASS configuration, 3 blocked transports, onboarding/add, analysis error, consent ABA, refs, version, unreadable, total/partial failure, retry")
    }
}
"""
with tempfile.TemporaryDirectory() as d:
    source = Path(d)/'probe.swift'
    source.write_text((root/'Engine/PhotoSelection.swift').read_text().replace('nonisolated struct','struct')+'\n'+src)
    subprocess.run(['swiftc','-module-cache-path',d+'/cache','-swift-version','5','-parse-as-library',source,'-o',d+'/probe'],check=True)
    subprocess.run([d+'/probe'],check=True)
