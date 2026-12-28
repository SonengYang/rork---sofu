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
# Compile the actual App Item, including user-only eligibility, not a second copy of it.
models = (app/'Models/Models.swift').read_text()
stubs = (models[:models.index('nonisolated enum Occasion:')].replace('nonisolated ', '') +
         'struct SizeAdvice: Codable, Hashable, Sendable {}\n' + stubs[stubs.index('enum Occasion:'):])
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
struct DayPlan: Equatable {
    var baseItemIds: [String] = []; var genSets: [[String]]?; var solid = false
    var pack: AccPack?; var gapAdvice: String?; var styleRelaxed: Bool?
    var date: String; var occasion: Occasion; var effectiveIntent: DayIntent?
    var occasionText: String?; var lockedItemId: String?; var worn = false; var rejected: [[String]]?
}
// Fixtures have one plain top, trousers and at most one jacket.
struct Stylist {
    var items: [Item]
    var rows: [[String]]
    struct Ranked { let itemIds: [String] }
    func rank(_ o: Occasion, limit: Int) -> [Ranked] { rows.prefix(limit).map { Ranked(itemIds:$0) } }
    func validate(_ pieces: [Item], occasion: Occasion) -> Double? {
        pieces.allSatisfy(\.inRecPool) ? 1 : nil
    }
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
stubs += 'enum TravelAdvisor {\n' + extract('Engine/TravelAdvisor.swift', 'static func isDelicateShoeText(', '\n    }') + '\n}\n'
# Exercise the same Store publication boundary, with in-memory state and no disk or service.
stubs += r"""
enum FinishingAdvisor {
    static func rules(outfit:[Item], occasion:Occasion, profile:Profile, look:String?) -> [FinishingTip] { [] }
}
struct LocalState {
    var plans: [String:DayPlan] = [:], choiceSets: [String:[Curation]] = [:]
    var personalization = false, profile = Profile(), userStyleBoundaries: [String] = []
    var commuteMode: String?, commuteLength: String?, outdoorTime: String?
}
final class Home {
    var state = LocalState()
    var displayKey: String; var todayKey: String { displayKey }
    var personalDNA: StyleDNA?, effectiveTaste: TasteProfile?
    var input: FiveInput
    var revision = UUID()
    var invalidate = false
    init(_ plan: DayPlan, _ input: FiveInput) {
        self.input = input; displayKey = plan.date; state.plans[plan.date] = plan
    }
    func weather(on day:String) -> City? { input.city }
    func memo(_ key:String, _ make:()->UUID) -> UUID {
        defer { if invalidate { revision = make() } }
        return revision
    }
    func fiveInput(_ plan:DayPlan) -> FiveInput { input }
    func noteRedo(_ key:String) {}
    func logWrite(_ value:String) {}
"""
stubs += extract('Store/SofuStore.swift','static func wishLooks(', '\n    }') + '\n'
stubs += extract('Store/SofuStore.swift','func curationKey(', '\n    }') + '\n'
stubs += extract('Store/SofuStore+V10.swift','func previewHome(', '\n    }') + '\n}\n'
anchors = (app/'Engine/Anchors.swift').read_text()
stubs += 'extension InspirationAnchor {\n' + anchors[anchors.index('    var isDetail:'):anchors.index('\n}',anchors.index('    func genderOK('))] + '\n}\n'
stubs += 'enum AnchorRanker {\n' + extract('Engine/Anchors.swift','static func occasions(', '\n    }') + '\n}\n'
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
            if n == 5 {
                let t = piece(1,.top,"上衣","白色","#FFFFFF")
                let b = piece(2,.bottom,"裤子","黑色","#111111")
                let duplicate = piece(3,.top,"另一个名字","白色","#FFFFFF")
                var coat = piece(4,.outer,"外套","黑色","#111111")
                let bag = piece(5,.bag,"目标包","棕色","#804020")
                let ranked = [[t.id,b.id], [t.id,b.id,shoe.id], [duplicate.id,b.id,shoe.id],
                              [t.id,b.id,coat.id,shoe.id]]
                func looks(_ outer: Item) -> [[String]] {
                    Home.wishLooks(for: bag, stylist: Stylist(items:[t,b,duplicate,outer,shoe,bag],rows:ranked))
                        .map { $0.items.map(\.id) }
                }
                let plain = [t.id,b.id,shoe.id,bag.id]
                precondition(looks(coat) == [plain,[t.id,b.id,coat.id,shoe.id,bag.id]])
                coat.status = .washing
                precondition(looks(coat) == [plain])
                print("PASS wish projection: anchor, no partial or duplicate, shared shoe, washing")
            }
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
            if n == 81 {
                var copies = [shoe]
                for i in 1...80 {
                    let upper = i % 2 == 1
                    var copy = upper ? piece(i,.top,"衬衫","白色","#FFFFFF") : piece(i,.bottom,"西裤","黑色","#111111")
                    copy.fit = upper ? "slim" : "straight"
                    copy.material = upper ? "棉" : "羊毛"
                    copies.append(copy)
                }
                var probe = input
                probe.items = copies
                var pair = probe
                pair.items = Array(copies.prefix(3))
                var restricted = pair
                restricted.items[1].isUnderlayerOnly = true
                precondition(LegacyItemAdapter.project(restricted.items[1]).availability == .unavailable)
                let filtered = try await runner.preflight(plan:plan,input:restricted,profile:profile)
                precondition(filtered.isEmpty)
                let fixed = try await runner.preflight(plan:plan,input:pair,profile:profile)
                precondition(fixed.count == 1 && fixed[0].choice.ids == ["i1","i2","i0"])
                precondition(abs(fixed[0].evaluation.weightedScore - 87.87619047619047) < 0.000001)
                print("fixed",fixed[0].choice.ids,fixed[0].evaluation.weightedScore,fixed[0].choice.reason)
                precondition(fixed[0].choice.reason.contains("白色衬衫搭配黑色西裤"))
                var palette = pair
                var alternate = pair.items[2]
                alternate.id = "alternate"; alternate.color = "#EEDDBB"; alternate.colorName = "米色"; alternate.fit = nil
                palette.items.append(alternate)
                let colourRows = try await runner.preflight(plan:plan,input:palette,profile:profile)
                let offered = LegacyStylingShadowRunner.homeChoices(from: colourRows)
                precondition(offered.count == 1, "changing only trouser colour should not fill both Home slots")
                var blue = pair
                blue.items[1].color = "#183EBB"; blue.items[1].colorName = "蓝色"
                blue.items[2].color = "#102050"; blue.items[2].colorName = "藏蓝"
                let tonal = try await runner.preflight(plan:plan,input:blue,profile:profile)
                precondition(tonal.count == 1 && tonal[0].choice.reason.contains("同色/近同色"))
                pair.city = .unknown
                let unknown = try await runner.preflight(plan:plan,input:pair,profile:profile)
                precondition(unknown.count == 1 && unknown[0].shoeWarning == nil)
                pair.city = input.city
                pair.items[0].unconfirmedAttributes = ["fabric"]
                let unverified = try await runner.preflight(plan:plan,input:pair,profile:profile)
                precondition(unverified.count == 1 && unverified[0].shoeWarning == nil)
                let raw = try await runner.run(input:probe,profile:profile,requestedLookCount:2)
                let mapped = try await runner.preflight(plan:plan,input:probe,profile:profile)
                print("clone probe",raw.candidates.map(\.garmentIDs),raw.evaluations.map(\.weightedScore),mapped.count,mapped.first?.choice.reason ?? "")
                precondition(raw.candidates.count == 2 && mapped.count == 1)
                precondition(!mapped[0].choice.reason.contains("同色") && mapped[0].choice.ids.contains(shoe.id))
                for i in 1...80 { probe.items[i].fit = nil }
                let uncertain = try await runner.preflight(plan:plan,input:probe,profile:profile)
                precondition(uncertain.count == 2)
            }
            if n == 5 {
                var styled = input
                let slots = [AnchorSlot(slot:"top",type:"衬衫",color:"白",fit:""),
                             AnchorSlot(slot:"bottom",type:"西裤",color:"蓝",fit:"")]
                styled.anchors = ["极简通勤","复古学院"].map {
                    InspirationAnchor(id:$0,category:$0,scene:["通勤"],designParams:[:],slots:slots,tips:"")
                }
                for (group,expected) in [("极简","极简通勤"),("复古","复古学院")] {
                    styled.styleGroup = "复古"
                    let h = Home(plan,styled)
                    let error = await h.previewHome(plan,previous:plan,redo:false,style:group)
                    precondition(error == nil, "supported Home style blocked")
                    let cards = h.state.choiceSets[h.curationKey(plan)]!
                    precondition(!cards.isEmpty && cards.allSatisfy { $0.anchorStyle == expected && $0.ids.contains(shoe.id) })
                    print("style",group,cards.map{$0.anchorStyle ?? "-"},cards.map{$0.ids})
                }
                styled.anchors[1].scene = ["婚礼"]
                let mismatch = Home(plan,styled)
                let unavailable = await mismatch.previewHome(plan,previous:plan,redo:false)
                precondition(unavailable != nil && mismatch.state.choiceSets.isEmpty && mismatch.state.plans[plan.date] == plan)
            }
            let home = Home(plan,input)
            home.state.profile = profile
            home.invalidate = true
            let stale = await home.previewHome(plan,previous:plan,redo:false)
            precondition(stale != nil && home.state.choiceSets.isEmpty && home.state.plans[plan.date] == plan)
            home.invalidate = false
            let started = await home.previewHome(plan,previous:plan,redo:false)
            let saved = home.state.plans[plan.date]!
            let options = home.state.choiceSets[home.curationKey(saved)]!
            precondition(started == nil && saved.baseItemIds == options[0].ids && !saved.worn)
            precondition(options.allSatisfy { $0.ids.contains(shoe.id) && $0.reason.contains(shoe.name) })
            home.input.items[0].status = .washing
            let unavailable = await home.previewHome(saved,previous:saved,redo:true)
            precondition(unavailable != nil && home.state.plans[plan.date] == saved && home.state.choiceSets[home.curationKey(saved)] == options)
            let rows = try await runner.preflight(plan:plan,input:input,profile:profile)
            let cards = LegacyStylingShadowRunner.homeChoices(from: rows)
            precondition(!cards.isEmpty && cards.count <= 2)
            for (card,row) in zip(cards,rows) {
                precondition(card.ids == row.choice.ids && card.stylingScore == row.evaluation.weightedScore && card.sixTotal == nil)
                precondition(card.reason.contains(row.choice.reason) && card.reason.contains(shoe.name))
            }
            print("home",n,cards.map{$0.ids})
            precondition((1...2).contains(rows.count))
            for row in rows {
                precondition(row.shoeWarning?.contains(shoe.name) == true)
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
