"""Offline App shadow path. No Store writes, network, UI or image generation."""
from pathlib import Path
import tempfile, subprocess
root = Path(__file__).resolve().parents[2]
app = root / 'ios-sofu/Sofu'
engine = app / 'Engine/StylingCore'
stubs = (root / 'validation/Sources/StylingCore/LegacyValidationStubs.swift').read_text()
def extract(path, start, end='\n}'):
    src = (app / path).read_text()
    i = src.index(start)
    return src[i:src.index(end,i)+len(end)]
stubs += extract('Models/TasteModels.swift', 'struct Curation:') + '\n'
stubs += r"""
struct AccPack: Codable, Hashable, Sendable {}
struct FinishingTip: Codable, Hashable, Sendable {}
extension StyleDNA { var preferences: [String]? { nil } }
struct BodyProfileEvidence {
    var description: String?
    var descriptionEvidence: (confidence: Double, source: Slot)?
    static func resolve(_ profile: Profile) -> Self { Self() }
}
struct DayPlan {
    var date: String; var occasion: Occasion; var effectiveIntent: DayIntent?
    var occasionText: String?; var lockedItemId: String?; var worn = false; var rejected: [[String]]?
}
// Fixtures have one plain top, trousers and at most one jacket.
enum Stylist {
    static func opensOver(_ i: Item) -> Bool { false }
    static func isLayerOver(_ i: Item) -> Bool { false }
    static func isSkirt(_ i: Item) -> Bool { false }
}
enum Warmth { static func value(_ i: Item) -> Double { 0 } }
enum Layering {
"""
for start in ['enum Level:', 'static func level(', 'static func wearOrder(']:
    stubs += extract('Engine/Layering.swift', start, '\n    }') + '\n'
stubs += '}\n'
fixture = r"""
@main struct Check {
    static func main() async throws {
        let runner = LegacyStylingShadowRunner()
        for n in [5,17,81] {
            func piece(_ i: Int, _ slot: Slot, _ name: String, _ color: String, _ hex: String) -> Item {
                Item(id: "i\(i)", name: name, slot: slot, color: hex, colorName: color,
                     tone: .neutral, isAccent: false, style: ["极简"], tags: [],
                     formality: 3, minTemp: 12, maxTemp: 28, owned: true, img: "")
            }
            var shoe = piece(0,.shoes,"短靴","棕色","#804020")
            shoe.material = "麂皮"
            if n == 17 { shoe.fitFeedback = "small" }
            var items = [shoe]
            for i in 1..<n {
                let options: [(Slot,String,String,String)] = [
                    (.top,"衬衫","白色","#FFFFFF"), (.bottom,"直筒裤","藏蓝","#102050"),
                    (.outer,"夹克","黑色","#141414"), (.top,"针织衫","灰色","#888888"),
                    (.bottom,"长裤","米色","#EEDDBB"), (.outer,"风衣","卡其","#C3B080"),
                    (.top,"圆领衫","蓝色","#204090"), (.bottom,"西裤","黑色","#111111")]
                let (slot,name,color,hex) = options[(i-1)%options.count]
                var item = piece(i,slot,name,color,hex)
                if slot == .bottom { item.waistRise = "高腰" }
                items.append(item)
            }
            var profile = Profile()
            profile.height = 170; profile.legLengthCm = 93
            let ctx = SixContext(occasion:.commute,intent:nil,height:170,bust:nil,waist:nil,hips:nil,coldest:18)
            var input = FiveInput(items:items,occasion:.commute,intent:nil,
                city:City(sky:"小雨",feelsLike:18,humidity:65,wind:1,isUnknown:false),
                ctx:ctx,anchors:[],dateKey:"2026-01-05",lockedItemId:shoe.id)
            var plan = DayPlan(date:input.dateKey,occasion:.commute,lockedItemId:shoe.id)
            let rows = try await runner.preflight(plan:plan,input:input,profile:profile)
            precondition((1...2).contains(rows.count))
            for row in rows {
                let ids = row.choice.ids
                precondition(ids == row.items.map(\.id) && ids.sorted() == row.candidate.garmentIDs && ids.last == shoe.id)
                precondition(row.choice.sixTotal == nil && row.choice.reason == row.evaluation.reason)
                precondition(row.evaluation.candidateID == row.candidate.id && !row.evaluation.hasHardViolation)
                if n == 17 {
                    precondition(row.evaluation.findings.contains { $0.code == "check_tight_fit_comfort" && $0.affectedGarmentIDs.contains(shoe.id) })
                }
                print(row.evaluation.dimensionScores.filter { [.proportion,.occasionFit,.practicality].contains($0.dimension) }.map { "\($0.dimension) \($0.score) \($0.explanation)" })
                print(n,ids,row.items.map{$0.colorName+$0.name},row.evaluation.weightedScore,row.choice.reason,row.evaluation.findings.map(\.message))
            }
            input.excluding.insert(rows[0].choice.ids.sorted())
            let next = try await runner.preflight(plan:plan,input:input,profile:profile)
            precondition(!next.isEmpty && next.allSatisfy { $0.choice.ids.contains(shoe.id) && $0.choice.ids != rows[0].choice.ids })
            print("swap",next.map{$0.choice.ids})
            input.items[0].status = .washing
            let blocked = try await runner.preflight(plan:plan,input:input,profile:profile)
            precondition(blocked.isEmpty)
            input.items = items
            plan.date = "2026-01-06"
            let wrongDay = try await runner.preflight(plan:plan,input:input,profile:profile)
            precondition(wrongDay.isEmpty)
            plan.date = input.dateKey
            plan.worn = true
            let worn = try await runner.preflight(plan:plan,input:input,profile:profile)
            precondition(worn.isEmpty)
        }
    }
}
"""
with tempfile.TemporaryDirectory() as d:
    src = Path(d)/'Check.swift'
    src.write_text(stubs + fixture)
    out = Path(d)/'check'
    subprocess.run(['swiftc','-module-cache-path',d,'-swift-version','5','-parse-as-library',*sorted(engine.glob('*.swift')),src,'-o',out],check=True)
    subprocess.run([out],check=True)
