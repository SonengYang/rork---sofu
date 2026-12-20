import Foundation
import Testing
#if DEBUG && SOFU_OFFLINE_TEST_HOST
import SwiftUI
#endif
@testable import Sofu

@MainActor
struct RecommendationComparisonTests {
    // 同一双鞋可搭多套。只按完整、忽略顺序的单品组合计重。
    private struct Report {
        let engine: String
        let combinations: [[String]]
        let violations: [String]
        let duplicateCount: Int

        init(engine: String, looks: [[String]], input: FiveInput) {
            self.engine = engine
            let sorted = looks.map { $0.sorted() }
            combinations = sorted
            duplicateCount = sorted.count - Set(sorted).count

            let available = Set(input.items.filter(\.inRecPool).map(\.id))
            var errors = [String]()
            if looks.isEmpty { errors.append("未返回候选") }
            for (index, ids) in sorted.enumerated() {
                let unique = Set(ids)
                if ids.isEmpty || ids.count != unique.count || !unique.isSubset(of: available) {
                    errors.append("第\(index + 1)套为空、重复使用单品或含不可用单品")
                }
                if let lock = input.lockedItemId, !unique.contains(lock) {
                    errors.append("第\(index + 1)套缺少锁定单品 \(lock)")
                }
            }
            violations = errors
        }
    }

    #if DEBUG
    #if SOFU_OFFLINE_TEST_HOST
    @Test func sparseWardrobeUsesOnlyPriorHistory() async throws {
        func item(_ id: String, _ slot: Slot) -> Item {
            Item(id: id, name: id, slot: slot, color: "#223344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 12, maxTemp: 27, owned: true, img: id)
        }
        var state = AppState()
        state.items = [item("worn", .top), item("picked", .top), item("unknown", .top),
                       item("pants", .bottom), item("shoe", .shoes)]
        state.items[0].inHamper = true
        state.logs = [WearLog(date: "2026-05-17", itemIds: ["worn", "pants", "shoe"])]
        // A stale dictionary key must not backdate a future selection. Keep a
        // genuine older signature intact even if its bag has since been removed.
        var stale = DayPlan(date: "2026-05-19", occasion: .commute, baseItemIds: ["unknown", "pants", "shoe"])
        stale.picked = true
        state.plans["2026-05-17"] = stale
        var earlier = stale
        earlier.date = "2026-05-15"
        earlier.baseItemIds.append("removedBag")
        state.plans[earlier.date] = earlier
        var choices = V8State()
        choices.outfits = ["2026-05-16": "pants,picked,shoe", "2026-05-19": "pants,shoe,unknown"]
        state.v8 = choices
        let store = SofuStore(previewFixture: state)
        let (recent, penalties) = store.wearInputs(key: "2026-05-18")
        #expect(recent == [["pants", "shoe", "worn"], ["pants", "picked", "shoe"],
                           ["pants", "removedBag", "shoe", "unknown"]])
        #expect(penalties == ["worn": 5, "pants": 5, "shoe": 5])
        var input = FiveInput(items: state.items, occasion: .commute, intent: nil, city: .unknown,
                              ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                              waist: nil, hips: nil, coldest: nil),
                              anchors: [], dateKey: "2026-05-18")
        input.recentOutfits = recent
        input.wornPenalty = penalties
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.map(\.signature) == ["pants|shoe|unknown", "pants|picked|shoe"])
        let diversity = result.evaluations.compactMap { $0.dimensionScores.first { $0.dimension == .diversity }?.score }
        #expect(diversity == [75, 0])
        input.avoid = ["unknown"]
        let fallback = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(fallback.candidates.map(\.signature) == ["pants|picked|shoe"])
    }

    // Exercise the manual save used by AddItemSheet and layout without launching
    // TodayView's automatic tasks. No image, permission or real persistence.
    @Test func manualWardrobeCompletesEmptyHomePlanAfterConfirmation() async throws {
        let (fixture, _) = commuteFixture(lockShirt: false)
        var state = AppState()
        state.onboarded = true
        state.personalization = false
        state.aiConsent = false
        state.curatorConsent = false
        state.portraitConsent = false
        let store = SofuStore(previewFixture: state)
        let key = store.displayKey
        let empty = DayPlan(date: key, occasion: .commute, baseItemIds: [])
        store.state.plans[key] = empty
        for id in ["blue", "black"] {
            let draft = try #require(fixture.items.first { $0.id == id })
            store.addItem(draft, image: nil, recognized: false)
        }
        #expect(store.needsColdStart && store.canDress)
        #expect(store.starterPlannerTitle?.contains("未含鞋") == true)
        let card = UIHostingController(rootView: ColdStartCard().environment(store))
        let bounds = CGSize(width: 390, height: 844)
        #expect(card.sizeThatFits(in: bounds).height > 0)
        let partial = StylingPreviewSnapshot(store: store)
        let before = try await partial.shadow()
        let incomplete = try #require(before.looks.first)
        #expect(incomplete.title(number: 1, shoeIDs: []).contains("未含鞋"))

        let shoe = try #require(fixture.items.first { $0.slot == .shoes })
        store.addItem(shoe, image: nil, recognized: false)
        let savedShoe = try #require(store.state.items.first { $0.slot == .shoes })
        #expect(savedShoe.id != shoe.id)
        #expect(store.starterPlannerTitle == "用现有衣物搭配")
        let page = UIHostingController(rootView: StylingPreviewView(compareLegacy: false).environment(store))
        #expect(page.sizeThatFits(in: bounds).height > 0)
        let snapshot = StylingPreviewSnapshot(store: store)
        let results = try await snapshot.shadow()
        let look = try #require(results.looks.first)
        #expect(Set(look.ids) == Set(incomplete.ids + [savedShoe.id]))
        #expect(snapshot.input.dateKey == key && snapshot.input.occasion == empty.occasion)
        #expect(store.plan == empty && store.state.logs.isEmpty && !store.tryOnReady)

        let pieces = look.ids.compactMap { store.itemsById[$0] }
        let issue = store.adoptInspiration(date: key, expected: empty, occasion: snapshot.input.occasion,
                                           intent: snapshot.input.intent, lock: nil, pieces: pieces, reasons: look.reasons)
        try #require(issue == nil)
        let adopted = try #require(store.journalInspiration(on: key))
        #expect(store.plan == adopted && adopted.baseItemIds == look.ids)
        #expect(store.items().map(\.id).sorted() == look.ids.sorted())
        #expect(!adopted.worn && store.state.logs.isEmpty)
    }

    @Test func restoredWearLogProtectsLockedPlanBeforeFlagSyncs() throws {
        let (input, _) = commuteFixture(lockShirt: false)
        var state = AppState()
        state.items = input.items
        state.personalization = false
        state.portraitConsent = false
        let original = SofuStore(previewFixture: state)
        let key = original.displayKey
        let ids = ["blue", "black", "heels"]
        let pieces = ids.compactMap { original.itemsById[$0] }
        let issue = original.adoptInspiration(date: key, expected: nil, occasion: .commute,
            intent: nil, lock: "blue", pieces: pieces, reasons: [], updateLock: true)
        try #require(issue == nil)
        let selected = try #require(original.rejectablePlan(on: key))
        #expect(selected.lockedItemId == "blue" && selected.baseItemIds == ids)

        // The wearer swapped the shirt. The log has arrived before the plan flag.
        let actual = WearLog(date: key, itemIds: ["white", "black", "heels"])
        var snapshot = original.state
        snapshot.logs = [actual]
        snapshot.writeLog = ["100 adopt \(key)"]
        var cloud = try JSONDecoder().decode(AppState.self, from: CloudSync.encode(snapshot))
        var peer = state
        peer.plans[key] = DayPlan(date: key, occasion: .casual, baseItemIds: ["white", "khaki", "heels"])
        peer.writeLog = ["101 routine \(key)"]
        CloudSync.mergePlans(local: peer, into: &cloud)

        let restored = SofuStore(previewFixture: cloud)
        let before = restored.previewSaveAttempts
        #expect(restored.plan == selected && !selected.worn)
        #expect(restored.rejectablePlan(on: key) == nil)
        #expect(restored.journalInspiration(on: key) == nil)
        restored.rejectToday()
        restored.toggleWear(key)
        #expect(restored.plan == selected)
        #expect(restored.state.logs == [actual])
        #expect(restored.state.writeLog == cloud.writeLog)
        #expect(restored.previewSaveAttempts == before)
    }

    @Test func selectedLookBecomesCalendarPlanBeforeWear() async throws {
        let (fixture, _) = commuteFixture(lockShirt: true)
        var state = AppState()
        state.items = fixture.items
        state.personalization = false
        state.portraitConsent = false
        let store = SofuStore(previewFixture: state)
        let key = store.displayKey
        var city = fixture.city
        city.forDate = key
        store.state.forecast = [city]
        let session = StylingPreviewSession(occasion: .commute, lockID: "blue", useSavedLock: false)
        let snapshot = StylingPreviewSnapshot(store: store, session: session)
        let results = try await snapshot.shadow()
        let look = try #require(results.looks.first)
        let pieces = look.ids.compactMap { store.itemsById[$0] }
        #expect(look.ids.contains("blue"))
        #expect(store.state.plans[key] == nil && store.state.logs.isEmpty)
        let error = store.adoptInspiration(date: key, expected: nil, occasion: .commute,
                                           intent: nil, lock: "blue", pieces: pieces, reasons: look.reasons)
        #expect(error == nil)
        let home = try #require(store.state.plans[key])
        #expect(home.baseItemIds == look.ids && home.picked == true && !home.worn)
        let planned = try #require(store.journalInspiration(on: key))
        #expect(planned == home)
        let contents = store.journalInspirationContents(planned)
        #expect(contents.issue == nil)
        #expect(contents.pieces.map(\.id).sorted() == look.ids.sorted())
        #expect(store.state.logs.isEmpty)
        #expect((store.previewSaveAttempts ?? 0) > 0)

        // After 20:00, first prove tomorrow cannot be worn. Re-date only
        // the in-memory fixture for the same confirmation on today's key.
        let today = store.todayKey
        if today != key {
            store.toggleWear(key)
            #expect(store.state.logs.isEmpty && store.state.plans[key] == home)
            var due = home
            due.date = today
            store.state.plans[today] = due
        }
        #expect(store.journalInspiration(on: today) != nil)
        store.toggleWear(today)
        #expect(store.state.plans[today]?.worn == true)
        #expect(store.journalInspiration(on: today) == nil)
        #expect(store.state.logs.count == 1)
        let log = try #require(store.state.logs.first)
        #expect(log.date == today && log.itemIds.sorted() == look.ids.sorted())
    }

    // Synthetic only. Exercise the actual view layout and the session behind its controls.
    // This does not launch the normal app or synthesize taps.
    @Test func debugPreviewLayoutAndPairedSessionResults() async throws {
        let (fixture, _) = commuteFixture(lockShirt: false)
        var state = AppState()
        state.items = fixture.items
        state.profile.gender = "male"
        state.personalization = false
        state.portraitConsent = false
        var city = fixture.city
        city.forDate = SofuStore(previewFixture: state).displayKey
        state.forecast = [city]
        let store = SofuStore(previewFixture: state)
        let host = UIHostingController(rootView: StylingPreviewView().environment(store))
        let size = host.sizeThatFits(in: CGSize(width: 390, height: 844))
        #expect(size.width > 0 && size.height > 0)
        #expect(!store.tryOnReady)

        var session = StylingPreviewSession(occasion: .commute, intent: .relaxed,
                                            lockID: "blue", useSavedLock: false)
        for round in 1...2 {
            let snapshot = StylingPreviewSnapshot(store: store, session: session)
            let old = await snapshot.legacy()
            let new = try await snapshot.shadow()
            for result in [old, new] {
                for look in result.looks {
                    #expect(look.ids.contains("blue"))
                    #expect(!session.skipped.contains(look.ids.sorted()))
                }
            }
            if round == 1 { #expect(!old.looks.isEmpty) }
            let first = try #require(new.looks.first)
            session.skip(first.ids)
        }
        #expect(store.previewSaveAttempts == 0)
        #expect(store.state.plans.isEmpty)

        for (label, count, scene, commute, measured) in BusinessWardrobe.fixtures {
            var sample = AppState()
            sample.items = BusinessWardrobe.items(count)
            sample.profile.gender = "male"
            sample.personalization = false
            sample.portraitConsent = false
            sample.commuteMode = commute
            if measured == true {
                sample.profile.height = 165
                sample.profile.legLengthCm = 91
            }
            if commute != nil {
                let date = SofuStore(previewFixture: sample).displayKey
                sample.forecast = [City(name: "上海", district: "徐汇", low: 20, high: 20,
                                        sky: "小雨", wind: 2, forDate: date, feelsLow: 20,
                                        feelsHigh: 20, humidity: 86)]
            }
            let source = SofuStore(previewFixture: sample)
            var controls = StylingPreviewSession(occasion: scene, intent: .relaxed, useSavedLock: false)
            let initial = try await pairedRound(label, source, controls, round: 1)
            let first = try #require(initial.looks.first)
            let top = try #require(sample.items.first { $0.slot == .top && first.ids.contains($0.id) })
            controls.lockID = top.id
            controls.skip(first.ids)
            let changed = try await pairedRound(label, source, controls, round: 2)
            #expect(!changed.looks.isEmpty)
            #expect(source.previewSaveAttempts == 0)
            #expect(source.state.plans.isEmpty)
        }
    }

    // Run each engine once per snapshot. Retain deductions before the screen truncates reasons.
    private func pairedRound(_ label: String, _ store: SofuStore, _ session: StylingPreviewSession,
                             round: Int) async throws -> StylingPreviewResults {
        let snapshot = StylingPreviewSnapshot(store: store, session: session)
        let input = snapshot.input
        #expect(input.items.count == store.state.items.count)
        #expect(input.lockedItemId == session.lockID)
        #expect(input.excluding.isSuperset(of: session.skipped))
        let run = FivePipeline.run(input, cancelWithPreview: true)
        let old = StylingPreviewResults.legacy(run, session: session, lockID: input.lockedItemId)
            .withTripAdvice(snapshot.travel, items: input.items)
        let body = ProportionCalculator.from(snapshot.profile)
        let raw = try await LegacyStylingShadowRunner.outfitPlanner.run(
            input: input, profile: snapshot.profile, personalizationEnabled: snapshot.personalizationEnabled,
            noGuidance: snapshot.noGuidance, measuredHigherWaistCue: body.legMeasured ? body.legStatus == "short" : nil, currentFormStyle: snapshot.formStyle?.label)
        let new = StylingPreviewResults.shadow(raw, formStyle: snapshot.formStyle, noGuidance: snapshot.noGuidance,
                                               trip: (snapshot.travel, input.items))
            .withTripAdvice(snapshot.travel, items: input.items)
        for (engine, result) in [("FivePipeline", old), ("Shadow", new)] {
            let opposite = engine == "FivePipeline" ? new : old
            var rows = [[String: Any]]()
            var previous = [[String]]()
            for look in result.looks {
                let ids = look.ids.sorted()
                var risks = [String]()
                if engine == "FivePipeline" {
                    let original = try #require(run.looks.first { $0.ids == ids })
                    risks = original.result.dims.flatMap { $0.lines.filter { $0.delta < 0 }.map(\.text) }
                    if let note = original.degradeNote { risks.append(note) }
                } else {
                    let candidate = try #require(raw.candidates.first { $0.garmentIDs.sorted() == ids })
                    let evaluation = try #require(raw.evaluations.first { $0.candidateID == candidate.id })
                    risks = evaluation.findings.filter { $0.severity == .soft }.map(\.message)
                    for dimension in evaluation.dimensionScores where dimension.dimension == .lifestyleFit
                        && dimension.score < StylingRuleEvaluator.weatherBaseline && !dimension.explanation.isEmpty {
                        risks.append(dimension.explanation)
                    }
                }
                let names = look.ids.map { id in input.items.first { $0.id == id }?.name ?? id }
                let row: [String: Any] = [
                    "ids": look.ids, "items": names, "score": look.score as Any,
                    "reasons": look.reasons, "risks": (risks.isEmpty ? nil : risks) as Any,
                    "vsOtherEngine": BusinessWardrobe.repeats(ids, against: opposite.looks.map(\.ids), in: input.items),
                    "withinRound": BusinessWardrobe.repeats(ids, against: previous, in: input.items),
                    "vsSkipped": BusinessWardrobe.repeats(ids, against: Array(session.skipped), in: input.items)
                ]
                rows.append(row)
                previous.append(ids)
                #expect(ids.contains("shoes"))
                if let lock = session.lockID { #expect(ids.contains(lock)) }
                #expect(!session.skipped.contains(ids))
            }
            let record: [String: Any] = [
                "wardrobe": label, "count": input.items.count, "round": round, "engine": engine,
                "date": input.dateKey, "scene": input.occasion.rawValue, "locked": session.lockID as Any,
                "commute": input.commuteMode as Any, "weather": input.city.isUnknown ? "未知" : input.city.sky,
                "skipped": Array(session.skipped), "looks": rows, "empty": rows.isEmpty ? result.emptyMessage : "",
                "scale": engine == "FivePipeline" ? "SixResult.total /100 (不含排序加成)" : "weightedScore /100",
                "riskSource": engine == "FivePipeline" ? "扣分与降级记录" : "软提醒与生活场景限制"
            ]
            let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            print("SOFU_PAIR " + String(decoding: data, as: UTF8.self))
        }
        return new
    }

    @Test func debugProfileEvidenceChangesScoreForRecordedHighWaistOnly() async throws {
        var state = AppState()
        state.items = [
            Seed.item("white", "白衬衫", .top, "#EEEEEE", "白", .neutral, f: 2, temp: 0...35),
            Seed.item("high", "高腰长裤", .bottom, "#333333", "深灰", .neutral, f: 2, temp: 0...35),
            Seed.item("unknown", "另一条裤子", .bottom, "#253451", "深蓝", .neutral, f: 2, temp: 0...35),
            Seed.item("flat", "平底鞋", .shoes, "#111111", "黑", .neutral, f: 2, temp: 0...35)
        ]
        state.items[1].waistRise = "high"
        state.profile.height = 165
        state.personalization = false
        let session = StylingPreviewSession(occasion: .casual, lockID: "white", useSavedLock: false)
        let unknown = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        state.profile.legLengthCm = 91
        let measured = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        let baselineHigh = try #require(unknown.looks.first { $0.ids.contains("high") })
        let measuredHigh = try #require(measured.looks.first { $0.ids.contains("high") })
        let baselineOther = try #require(unknown.looks.first { $0.ids.contains("unknown") })
        let measuredOther = try #require(measured.looks.first { $0.ids.contains("unknown") })
        let baselineScore = try #require(baselineHigh.score)
        let measuredScore = try #require(measuredHigh.score)
        #expect(measuredScore > baselineScore)
        #expect(measuredHigh.reasons.contains { $0.contains(StylingRuleEvaluator.measuredHigherWaistReason) })
        #expect(baselineOther.score == measuredOther.score)
        #expect(!measuredOther.reasons.contains { $0.contains(StylingRuleEvaluator.measuredHigherWaistReason) })

        // Exercise the Store's actual workday/weekend track and planner, including
        // the case where a synthetic photo tag remains stored after opting out.
        state.profile.preferredStyleTags = [
            StyleTagEvidence(date: SofuStore(previewFixture: state).displayKey, source: "photo",
                             scene: "work", tags: StyleTagSet(colors: ["藏青"]))
        ]
        state.personalization = true
        let enabled = StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session)
        #expect(enabled.input.styleTrack?.colors["藏青"] == 1)
        let colored = try await enabled.shadow()
        let navy = try #require(colored.looks.first { $0.ids.contains("unknown") })
        #expect(navy.reasons.joined().contains("「另一条裤子」的颜色（深蓝）"))
        state.personalization = false
        let disabled = StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session)
        #expect(disabled.input.styleTrack == nil)
        let after = try await disabled.shadow()
        #expect(after.looks.map(\.ids) == measured.looks.map(\.ids))
        #expect(after.looks.map(\.score) == measured.looks.map(\.score))
        #expect(after.looks.map(\.reasons) == measured.looks.map(\.reasons))

        state.items[2].fit = "loose"
        state.items[2].fitExtreme = "oversize"
        state.profile.preferredStyleTags = [
            StyleTagEvidence(date: SofuStore(previewFixture: state).displayKey, source: "photo",
                             scene: "work", tags: StyleTagSet(fits: ["Oversize"]))
        ]
        state.personalization = true
        let withCut = StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session)
        #expect(withCut.input.styleTrack?.fits["Oversize"] == 1)
        let cutLooks = try await withCut.shadow()
        let cut = try #require(cutLooks.looks.first { $0.ids.contains("unknown") })
        #expect(cut.reasons.joined().contains("「另一条裤子」记录的版型「Oversize」"))
        state.personalization = false
        let off = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        #expect(off.looks.allSatisfy { !$0.reasons.joined().contains("记录的版型") })
        let stillMeasured = try #require(off.looks.first { $0.ids.contains("high") })
        #expect(stillMeasured.reasons.joined().contains(StylingRuleEvaluator.measuredHigherWaistReason))

        // The planner must not learn the fabric of a liked garment from its name.
        var inferred = state.items[0]
        inferred.name = "挺括白衬衫"
        inferred.materialFeel = nil
        #expect(StyleProfileEngine.tags(of: [inferred]).materials == ["挺括"])
        #expect(StyleProfileEngine.tags(of: [inferred], recordedMaterialsOnly: true).materials.isEmpty)
        state.items[2].materialFeel = "drape"
        state.profile.preferredStyleTags = [
            StyleTagEvidence(date: SofuStore(previewFixture: state).displayKey, source: "photo",
                             scene: "work", tags: StyleTagSet(materials: ["垂坠"]))
        ]
        state.personalization = true
        let withTexture = StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session)
        #expect(withTexture.input.styleTrack?.materials["垂坠"] == 1)
        // Use a fixed workday regardless of the simulator's current weekday.
        let day = "2026-12-18"
        let textureOnly = StyleTagEvidence(date: day, source: "photo", scene: "work",
                                           tags: StyleTagSet(materials: ["垂坠"]))
        let built = try #require(StyleProfileEngine.build([textureOnly], today: day))
        let work = built.track(for: day)
        #expect(work.styles["极简"] == 0.3)
        #expect(work.styles["干练"] == 0.3)
        let projected = LegacyStylingInputAdapter.preferences(profile: state.profile, track: work)
        #expect(projected.preferredStyleFamilies.isEmpty)
        #expect(projected.preferredMaterials == ["垂坠"])
        let liked = StyleTagEvidence(date: day, source: "journal", scene: "work",
                                     tags: StyleTagSet(styles: ["极简"]))
        let actual = try #require(StyleProfileEngine.build([textureOnly, liked], today: day))
        let personal = LegacyStylingInputAdapter.preferences(profile: state.profile, track: actual.workday)
        #expect(personal.preferredStyleFamilies == ["极简"])
        let textureLooks = try await withTexture.shadow()
        let drape = try #require(textureLooks.looks.first { $0.ids.contains("unknown") })
        #expect(drape.reasons.joined().contains("「另一条裤子」记录的材质感「垂坠」"))
        state.personalization = false
        let stopped = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        #expect(stopped.looks.allSatisfy { !$0.reasons.joined().contains("记录的材质感") })

        // The form can explore a preferred direction without the outfit proving it.
        state.personalization = true
        state.items.removeAll { $0.id == "unknown" }
        for index in state.items.indices {
            state.items[index].style = []
            state.items[index].styleName = nil
        }
        state.profile.preferredStyleTags = [
            StyleTagEvidence(date: SofuStore(previewFixture: state).displayKey, source: "photo",
                             scene: "work", tags: StyleTagSet(styles: ["干练"]))
        ]
        let proposed = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        state.items[1].styleName = "阔腿西裤"
        let named = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        #expect(named.looks.first?.score == proposed.looks.first?.score)
        state.items[1].setGarmentStyle("干练", selected: true)
        state.items = try JSONDecoder().decode([Item].self, from: JSONEncoder().encode(state.items))
        #expect(state.items[1].styleName == "阔腿西裤")
        #expect(LegacyItemAdapter.project(state.items[1]).styleCues == ["干练"])
        let supported = try await StylingPreviewSnapshot(store: SofuStore(previewFixture: state), session: session).shadow()
        let plain = try #require(proposed.looks.first)
        let tagged = try #require(supported.looks.first)
        #expect(Set(plain.ids) == Set(tagged.ids))
        let plainTotal = try #require(plain.score)
        let taggedTotal = try #require(tagged.score)
        #expect(taggedTotal > plainTotal)
        #expect(!plain.reasons.joined().contains("记录的风格"))
        #expect(tagged.reasons.joined().contains("「高腰长裤」记录的风格「干练」"))
    }

    @Test func debugSessionPassesSceneLockAndWholeLookSkipWithoutSaving() {
        let (input, _) = commuteFixture(lockShirt: false)
        var state = AppState()
        state.items = input.items
        let key = SofuStore(previewFixture: state).displayKey
        var plan = DayPlan(date: key, occasion: .commute, baseItemIds: [])
        plan.occasionText = "通勤"
        plan.lockedItemId = "black"
        state.plans[key] = plan
        let store = SofuStore(previewFixture: state)
        var session = StylingPreviewSession(occasion: .casual, intent: .relaxed,
                                            lockID: "blue", useSavedLock: false)
        session.skip(["heels", "blue", "black"])
        let preview = StylingPreviewSnapshot(store: store, session: session)
        let request = LegacyStylingInputAdapter.request(from: preview.input)
        #expect(preview.input.occasion == .casual)
        #expect(preview.input.intent == .relaxed)
        #expect(request.preferredGarmentIDs == ["blue"])
        #expect(request.excludedOutfitSignatures == ["black|blue|heels"])
        #expect(!request.excludedGarmentIDs.contains("heels"))
        session.restoreSkipped()
        let restored = StylingPreviewSnapshot(store: store, session: session)
        #expect(restored.input.excluding.isEmpty)
        #expect(restored.input.lockedItemId == "blue")
        #expect(restored.input.occasion == .casual)
        #expect(restored.input.intent == .relaxed)
        #expect(store.state.plans[key] == plan)
    }

    @Test func recentHistoryOmitsOnlySeparatelyDecidedAccessories() {
        let (base, _) = commuteFixture(lockShirt: false)
        var state = AppState()
        state.items = base.items + [
            Seed.item("ear", "耳环", .acc, "#FFFFFF", "白", .neutral, f: 3, temp: 0...35),
            Seed.item("belt", "皮带", .acc, "#222222", "黑", .neutral, f: 3, temp: 0...35)
        ]
        let full = ["blue", "black", "heels", "ear", "belt", "bag"]
        state.logs = [WearLog(date: "2026-05-17", itemIds: full)]
        let store = SofuStore(previewFixture: state)
        var input = base
        input.items = state.items
        input.recentOutfits = store.wearInputs(key: base.dateKey).0
        input.excluding = [full.sorted()]
        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(request.recentHistoryOmittedIDs == ["ear"])
        #expect(request.recentOutfitSignatures.contains("bag|belt|black|blue|heels"))
        #expect(request.excludedOutfitSignatures == [full.sorted().joined(separator: "|")])
    }

    @Test func previewRejectsFallbackWeatherAndKeepsSameDayShift() {
        let (base, _) = commuteFixture(lockShirt: false)
        let key = SofuStore(previewFixture: AppState()).displayKey
        var state = AppState()
        state.profile.gender = "male"
        state.plans[key] = DayPlan(date: key, occasion: .commute, baseItemIds: [])
        var city = base.city
        city.sky = "小雨"
        city.humidity = 88
        for date in ["2000-01-01", nil] {
            city.forDate = date
            state.liveCity = city
            let store = SofuStore(previewFixture: state)
            #expect(store.displayCity.isUnknown)
            #expect(store.fiveInput(state.plans[key]!).city.isUnknown)
            let preview = StylingPreviewSnapshot(store: store)
            #expect(preview.input.city.isUnknown)
            #expect(preview.input.ctx.coldest == nil)
            #expect(preview.input.acc?.warmest == nil)
            #expect(!preview.travel.rain && !preview.travel.humid)
            #expect(LegacyStylingInputAdapter.request(from: preview.input).lifestyle.weather.isRaining == nil)
        }
        city.forDate = key
        state.forecast = [city]
        var settings = V11State()
        settings.todayInput[key] = TodayInput(text: "", occasion: .commute, intent: nil,
                                              styleGroup: nil, tempShift: -3, byAI: false)
        state.v11 = settings
        let preview = StylingPreviewSnapshot(store: SofuStore(previewFixture: state))
        #expect(preview.input.city.coldest == city.coldest - 3)
        #expect(preview.input.ctx.coldest == city.coldest - 3)
        #expect(preview.input.acc?.warmest == city.warmest - 3)
        #expect(preview.travel.warmest == city.warmest - 3)
        #expect(preview.travel.rain && preview.travel.humid)
    }

    @Test func mismatchedPlanCannotRejectAnotherDatesOutfit() {
        let (base, _) = commuteFixture(lockShirt: true)
        let key = SofuStore(previewFixture: AppState()).displayKey
        var state = AppState()
        state.items = base.items
        state.profile.gender = "male"
        let ids = ["blue", "black", "heels"]
        var stale = DayPlan(date: "2000-01-01", occasion: .commute, baseItemIds: ids)
        stale.recordSkip(ids)
        stale.lockedItemId = "blue"
        state.plans[key] = stale
        let store = SofuStore(previewFixture: state)
        let preview = StylingPreviewSnapshot(store: store)
        #expect(preview.isDefault)
        #expect(preview.input.dateKey == key)
        #expect(preview.input.excluding.isEmpty)
        #expect(preview.input.lockedItemId == nil)
        store.rejectToday()
        #expect(store.state.plans[key]?.rejected == stale.rejected)
        #expect(store.state.plans[key]?.baseItemIds == ids)
    }

    @Test func previewLeavesStoreAndSaveQueueUntouched() async throws {
        let (base, _) = commuteFixture(lockShirt: true)
        let clock = SofuStore(previewFixture: AppState())
        let key = clock.displayKey
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for hasPlan in [false, true] {
            var state = AppState()
            state.items = base.items
            state.profile.gender = "male" // Avoid reading the separate period settings.
            state.personalization = false
            state.noGuidance = true
            state.commuteMode = "步行"
            state.commuteLength = "1小时以上"
            var city = base.city
            city.forDate = key
            state.forecast = [city]
            let ids = ["blue", "black", "heels"]
            state.logs = [WearLog(date: "2025-01-01", itemIds: ids)]
            state.journal = [JournalEntry(id: "fixture", date: "2025-01-01", img: "fixture")]
            if hasPlan {
                var plan = DayPlan(date: key, occasion: .commute, baseItemIds: ids)
                plan.lockedItemId = "blue"
                plan.overrides[Slot.bottom.rawValue] = "khaki"
                plan.recordSkip(["black", "heels", "white"])
                plan.picked = true
                state.plans[key] = plan
                let choice = Curation(ids: ids, reason: "已选方案", finishing: [], byAI: false)
                let choiceKey = clock.curationKey(plan)
                state.curations[choiceKey] = choice
                state.choiceSets[choiceKey] = [choice]
            }
            let store = SofuStore(previewFixture: state)
            let before = try encoder.encode(store.state)
            for _ in 0..<2 {
                let snapshot = StylingPreviewSnapshot(store: store)
                #expect(snapshot.isDefault == !hasPlan)
                #expect(snapshot.input.dateKey == key)
                #expect(snapshot.input.lockedItemId == (hasPlan ? "blue" : nil))
                #expect(snapshot.input.excluding.contains(["black", "heels", "white"]) == hasPlan)
                if hasPlan {
                    // rejectToday signs the displayed outfit, including manual swaps.
                    // Merely comparing must neither reject it nor undo the swap.
                    let displayed = Stylist.signature(store.items().map(\.id), items: store.itemsById)
                    #expect(displayed == ["blue", "heels", "khaki"])
                    #expect(!snapshot.input.excluding.contains(displayed))
                    #expect(snapshot.input.excluding.count == 1)
                }
                #expect(!snapshot.personalizationEnabled && snapshot.noGuidance)
                let old = await snapshot.legacy()
                #expect(!old.looks.isEmpty || !old.emptyMessage.isEmpty)
                let shadow = try await snapshot.shadow()
                try #require(!shadow.looks.isEmpty)
                if hasPlan { #expect(shadow.looks.allSatisfy { $0.ids.contains("blue") }) }
                if hasPlan {
                    #expect(store.items().map(\.id).sorted() == ["blue", "heels", "khaki"])
                    #expect(store.items(baseOnly: true).map(\.id).sorted() == ids.sorted())
                }
                let after = try encoder.encode(store.state)
                #expect(before == after)
                #expect(store.previewSaveAttempts == 0)
                #expect(store.curatingKey == nil && store.stylingKey == nil)
            }
        }
    }
    #endif

    @Test func previewUsesDailyWeatherEvidence() {
        let ctx = SixContext(occasion: .commute, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 19)
        var city = City(name: "上海", district: "徐汇", low: 19, high: 25, sky: "晴", wind: 2)
        city.humidity = 79
        let cases: [(String, Bool?)] = [
            (WeatherService.sky(95), true), (WeatherService.sky(61), true),
            (WeatherService.sky(0), false), ("雷电", nil), ("", nil)
        ]
        for (sky, rain) in cases {
            city.sky = sky
            city.nowSky = rain == true ? "晴" : "小雨"
            let base = FiveInput(items: [], occasion: .commute, intent: nil, city: city, ctx: ctx,
                                 anchors: [], dateKey: "2026-05-18")
            let input = StylingPreviewResults.sceneInput(base, mode: "步行")
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            #expect(weather.isRaining == rain)
            #expect(weather.humidityPercent == 79)
        }
    }

    @Test func previewForwardsTravelToBothEnginesWithoutMutatingHistory() {
        let heels = Seed.item("heels", "黑色高跟鞋", .shoes, "#222222", "黑色", .neutral, f: 3, temp: 15...28)
        let city = City(name: "上海", district: "徐汇", low: 19, high: 25, sky: "晴", wind: 2)
        let ctx = SixContext(occasion: .commute, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 19)
        let base = FiveInput(items: [heels], occasion: .commute, intent: nil, city: city, ctx: ctx,
                             anchors: [], dateKey: "2026-05-18", wornPenalty: ["heels": 2])
        let cycling = StylingPreviewResults.sceneInput(base, mode: "骑行")
        #expect(cycling.wornPenalty["heels"] == 7)
        #expect(LegacyStylingInputAdapter.request(from: cycling).lifestyle.commuteMode == .cycling)
        let long = StylingPreviewResults.sceneInput(base, mode: "地铁公交", length: "1小时以上")
        let short = StylingPreviewResults.sceneInput(base, mode: "地铁公交", length: "20分钟内")
        #expect(long.wornPenalty["heels"] == 6)
        #expect(short.wornPenalty["heels"] == 2)
        #expect(LegacyStylingInputAdapter.request(from: long).lifestyle.expectedOutdoorExposureMinutes == nil)
        #expect(base.wornPenalty["heels"] == 2)
        let unknown = StylingPreviewResults.sceneInput(base, mode: "未选择")
        #expect(unknown.wornPenalty == base.wornPenalty)
        #expect(LegacyStylingInputAdapter.request(from: unknown).lifestyle.commuteMode == .unknown)
    }
    #endif

    private func commuteFixture(lockShirt: Bool) -> (FiveInput, Profile) {
        let items = [
            Seed.item("white", "挺括白衬衫", .top, "#FFFFFF", "白色", .neutral, f: 3, temp: 15...28),
            Seed.item("blue", "浅蓝衬衫", .top, "#B0C4DE", "浅蓝", .cool, f: 3, temp: 15...28),
            Seed.item("khaki", "卡其高腰阔腿裤", .bottom, "#C3B091", "卡其", .warm, f: 3, temp: 15...28),
            Seed.item("black", "黑色直筒西裤", .bottom, "#202020", "黑色", .neutral, f: 3, temp: 15...28),
            Seed.item("heels", "黑色尖头低跟鞋", .shoes, "#222222", "黑色", .neutral, f: 3, temp: 15...28),
            Seed.item("bag", "棕色小挎包", .bag, "#805030", "棕色", .warm, f: 3, temp: 10...35)
        ]
        var profile = Profile()
        profile.height = 162
        let city = City(name: "上海", district: "徐汇", low: 21, high: 25, sky: "晴", wind: 2,
                        feelsLow: 21, feelsHigh: 25)
        let context = SixContext(occasion: .commute, intent: nil, height: profile.height,
                                 bust: profile.bust, waist: profile.waist, hips: profile.hips, coldest: city.feelsLow)
        let input = FiveInput(items: items, occasion: .commute, intent: nil, city: city, ctx: context,
                              anchors: AnchorFixtures.all(), dateKey: "2026-05-18",
                              lockedItemId: lockShirt ? "blue" : nil)
        return (input, profile)
    }

    #if DEBUG
    @Test func legacyCancellationIsPreviewOnly() async {
        let (input, _) = commuteFixture(lockShirt: false)
        let (baseline, cancelled, ordinary) = await Task.detached {
            let baseline = FivePipeline.run(input)
            withUnsafeCurrentTask { $0?.cancel() }
            return (baseline, FivePipeline.run(input, cancelWithPreview: true), FivePipeline.run(input))
        }.value
        #expect(!baseline.log.isEmpty)
        #expect(cancelled.looks.isEmpty)
        #expect(cancelled.log.isEmpty)
        #expect(!ordinary.log.isEmpty)
        let expected = baseline.looks.map { $0.items.map(\.id) }
        let actual = ordinary.looks.map { $0.items.map(\.id) }
        #expect(actual == expected)
        #expect(ordinary.belowBar == baseline.belowBar)
    }

    @Test func previewLearningOffIgnoresPhotoTags() async throws {
        let (base, neutral) = commuteFixture(lockShirt: false)
        let input = StylingPreviewResults.sceneInput(base, mode: nil)
        var learned = neutral
        let tags = StyleTagSet(styles: ["复古"], colors: ["红"], fits: ["宽松"])
        learned.preferredStyleTags = [StyleTagEvidence(date: input.dateKey, source: "photo", scene: "work", tags: tags)]
        let old = StylingPreviewResults.legacy(FivePipeline.run(input))
        try #require(!old.looks.isEmpty)
        let runner = LegacyStylingShadowRunner()
        let control = try await runner.run(input: input, profile: neutral)
        let off = try await runner.run(input: input, profile: learned, personalizationEnabled: false)
        try #require(!off.candidates.isEmpty)
        #expect(off == control)
        #expect(LegacyStylingInputAdapter.preferences(profile: learned).preferredStyleFamilies.contains("复古"))
        #expect(LegacyStylingInputAdapter.preferences(profile: learned, personalizationEnabled: false) == StylingPreferenceProfile())
    }

    @Test func explicitLockOverridesItemSkipButNotDirtyStatus() async throws {
        let (base, profile) = commuteFixture(lockShirt: true)
        var input = StylingPreviewResults.sceneInput(base, mode: nil)
        let index = try #require(input.items.firstIndex { $0.id == "blue" })
        input.avoid = ["blue"]
        input.items[index].userDisliked = true
        let old = StylingPreviewResults.legacy(FivePipeline.run(input))
        let runner = LegacyStylingShadowRunner()
        let clean = try await runner.run(input: input, profile: profile)
        let newLooks = StylingPreviewResults.shadow(clean).looks
        try #require(!old.looks.isEmpty && !newLooks.isEmpty)
        #expect((old.looks + newLooks).allSatisfy { $0.ids.contains("blue") })
        #expect(input.avoid.contains("blue"))
        #expect(input.items[index].userDisliked == true)

        input.items[index].inHamper = true
        let dirty = try await runner.run(input: input, profile: profile)
        let preview = StylingPreviewResults.shadow(dirty)
        #expect(preview.looks.isEmpty)
        #expect(preview.emptyMessage.contains("待洗"))
    }

    @Test func previewDistinguishesSkippedLookFromMissingPieces() async throws {
        let (base, profile) = commuteFixture(lockShirt: true)
        var input = StylingPreviewResults.sceneInput(base, mode: nil)
        input.items = input.items.filter { ["blue", "black", "heels"].contains($0.id) }
        let runner = LegacyStylingShadowRunner()
        let initial = try await runner.run(input: input, profile: profile)
        let only = try #require(initial.candidates.first)
        #expect(only.signature == "black|blue|heels")
        input.excluding = [only.garmentIDs.sorted()]
        let skipped = try await runner.run(input: input, profile: profile)
        #expect(skipped.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(skipped).emptyMessage.contains("已跳过"))

        input.items.removeAll { $0.id == "black" }
        let incomplete = try await runner.run(input: input, profile: profile)
        let preview = StylingPreviewResults.shadow(incomplete)
        #expect(preview.looks.isEmpty)
        #expect(preview.emptyMessage.contains("上装和下装"))
        #expect(!preview.emptyMessage.contains("已跳过"))
    }

    @Test func quietPreviewKeepsSafetyAndFormEvidence() async throws {
        let (base, profile) = commuteFixture(lockShirt: true)
        var input = StylingPreviewResults.sceneInput(base, mode: "骑行")
        let anchor = try #require(input.anchors.first { $0.designParams["colorStrategy"] == "monochrome" })
        let tag = try #require(anchor.styleTags.first)
        input.anchors = [anchor]
        input.items = input.items.filter { ["blue", "black", "heels"].contains($0.id) }
        let shirt = try #require(input.items.firstIndex { $0.id == "blue" })
        let pants = try #require(input.items.firstIndex { $0.id == "black" })
        let bottom = input.items[pants]
        input.items[shirt].name = "黑色衬衫"
        input.items[shirt].color = bottom.color
        input.items[shirt].colorName = bottom.colorName
        input.items[shirt].materialFeel = "glossy"
        input.items[pants].materialFeel = "matte"
        input.items[pants].legLength = "floor"
        let style = try #require(StylingPreviewResults.FormStyle(tag, choices: [(anchor.id, anchor.styleTags)]))
        let runner = LegacyStylingShadowRunner()
        let guided = try await runner.run(input: input, profile: profile)
        let quiet = try await runner.run(input: input, profile: profile, noGuidance: true)
        let before = StylingPreviewResults.shadow(guided).looks.flatMap(\.reasons)
        let after = StylingPreviewResults.shadow(quiet, formStyle: style, noGuidance: true).looks.flatMap(\.reasons)
        #expect(before.contains { $0.contains("同色异质") })
        #expect(!after.contains { $0.contains("可选") })
        #expect(after.contains { $0.contains("骑行") })
        #expect(after.contains { $0.contains("当前表单") && $0.contains(tag) })
        #expect(quiet.candidates == guided.candidates)
        #expect(quiet.evaluations.map(\.weightedScore) == guided.evaluations.map(\.weightedScore))
    }

    @Test func previewLabelsPartialLookAndPreservesTravelAdvice() async throws {
        let (base, profile) = commuteFixture(lockShirt: true)
        var input = base
        input.items = input.items.filter { ["blue", "black", "heels"].contains($0.id) }
        let shoe = try #require(input.items.firstIndex { $0.slot == .shoes })
        input.items[shoe].name = "黑色高跟鞋"
        let trip = StylingPreviewResults.trip(input, mode: "地铁公交", length: "1小时以上", outdoor: nil)
        let runner = LegacyStylingShadowRunner()
        let full = try await runner.run(input: StylingPreviewResults.sceneInput(input, travel: trip), profile: profile)
        let preview = StylingPreviewResults.shadow(full).withTripAdvice(trip, items: input.items)
        let look = try #require(preview.looks.first)
        #expect(look.title(number: 1, shoeIDs: ["heels"]) == "第 1 套")
        #expect(look.reasons.contains { $0.contains("累脚") })
        input.items[shoe].laundry = true
        let partial = try await runner.run(input: StylingPreviewResults.sceneInput(input, travel: trip), profile: profile)
        let other = StylingPreviewResults.shadow(partial).withTripAdvice(trip, items: input.items)
        let remaining = try #require(other.looks.first)
        #expect(remaining.title(number: 1, shoeIDs: ["heels"]).contains("未含鞋"))
        #expect(!remaining.reasons.contains { $0.contains("累脚") })
    }

    @Test func reopeningPreviewKeepsRequestLooksAndReasonsStable() async throws {
        for locked in [false, true] {
            let (input, profile) = commuteFixture(lockShirt: locked)
            let runner = LegacyStylingShadowRunner()
            let first = try await runner.run(input: StylingPreviewResults.sceneInput(input, mode: "步行"), profile: profile)
            let second = try await runner.run(input: StylingPreviewResults.sceneInput(input, mode: "步行"), profile: profile)
            let before = StylingPreviewResults.shadow(first).looks
            let after = StylingPreviewResults.shadow(second).looks
            try #require(!before.isEmpty)
            #expect(first.requestID == second.requestID)
            #expect(before.map(\.ids) == after.map(\.ids))
            #expect(before.map(\.reasons) == after.map(\.reasons))
            if locked { #expect(before.allSatisfy { $0.ids.contains("blue") }) }
        }
    }
    #endif

    @Test(arguments: [false, true])
    func commute(lockShirt: Bool) async throws {
        let (input, profile) = commuteFixture(lockShirt: lockShirt)
        try #require(!input.anchors.isEmpty)

        let old = FivePipeline.run(input)
        let shadow = try await LegacyStylingShadowRunner().run(input: input, profile: profile, requestedLookCount: 3)
        #if DEBUG
        let legacyPreview = StylingPreviewResults.legacy(old)
        let shadowPreview = StylingPreviewResults.shadow(shadow)
        #expect(legacyPreview.looks.map { $0.ids.sorted() } == old.looks.prefix(3).map(\.ids))
        #expect(shadowPreview.looks.map(\.ids) == shadow.candidates.prefix(3).map(\.garmentIDs))
        #expect((legacyPreview.looks + shadowPreview.looks).allSatisfy { !$0.reasons.isEmpty })
        #endif
        let reports = [
            Report(engine: "FivePipeline", looks: old.looks.map(\.ids), input: input),
            Report(engine: "Shadow", looks: shadow.candidates.map(\.garmentIDs), input: input)
        ]
        print("通勤 lock=\(input.lockedItemId ?? "无") belowBar=\(old.belowBar) shadowFallback=\(shadow.usedFallback) \(reports)")
        for report in reports {
            #expect(report.violations.isEmpty, "\(report)")
        }
    }
}
