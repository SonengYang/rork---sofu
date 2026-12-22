import Foundation
import Testing
@testable import StylingCore

struct StylingIntegrationTests {
    @Test func lockedItemAndRejectedOutfitFlowFromLegacyInput() async throws {
        let shirt = Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["日系"], tags: [], formality: 2, minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fitFeedback: "large")
        let trousers = Item(id: "trousers", name: "深色直筒裤", slot: .bottom, color: "#333333", colorName: "深灰", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "trousers")
        let shoes = Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        let rejected: Set<[String]> = [["shirt", "trousers", "shoes"]]
        let input = FiveInput(
            items: [shirt, trousers, shoes], occasion: .casual, intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-15", excluding: rejected,
            lockedItemId: "shirt"
        )
        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(request.preferredGarmentIDs == ["shirt"])
        #expect(request.excludedOutfitSignatures.contains("shirt|shoes|trousers"))

        let projected = LegacyItemAdapter.project(input.items)
        #expect(projected.first(where: { $0.id == "shirt" })?.fitObservation == .tooLarge)
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.isEmpty) // The only available complete look was explicitly rejected today.
    }

    @Test func lockedItemIsNeverSilentlyDroppedByCandidateGeneration() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "用户指定上衣", role: .top),
            StylingGarment(id: "other-top", name: "备用上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("locked-top") })
    }

    @Test func unavailableLockedItemReturnsExplicitDiagnostic() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "待洗上衣", role: .top, availability: .washing),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(result.candidates.isEmpty)
        #expect(result.diagnostics.contains { $0.contains("指定的单品当前不可用") })
    }

    @Test func sameDayRejectedCombinationNeverReturns() async throws {
        let garments = [
            StylingGarment(id: "top", name: "上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedOutfitSignatures: ["bottom|shoes|top"])
        )
        #expect(result.candidates.isEmpty)
    }

    @Test func rejectingAnOutfitDoesNotExcludeItsShoesFromOtherCandidates() async throws {
        let garments = [
            StylingGarment(id: "top-a", name: "上衣A", role: .top),
            StylingGarment(id: "top-b", name: "上衣B", role: .top),
            StylingGarment(id: "bottom-a", name: "裤子A", role: .bottom),
            StylingGarment(id: "bottom-b", name: "裤子B", role: .bottom),
            StylingGarment(id: "daily-shoes", name: "日常鞋", role: .shoes)
        ]
        let rejectedSignature = "bottom-a|daily-shoes|top-a"
        let candidates = try await StylingCandidateGenerator().generate(
            garments: garments,
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["日常"]),
            body: nil,
            request: StylingRequest(
                excludedOutfitSignatures: [rejectedSignature],
                requestedLookCount: 3
            ),
            principles: []
        )

        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.garmentIDs.contains("daily-shoes") })
        #expect(candidates.allSatisfy { $0.signature != rejectedSignature })
        #expect(candidates.contains { $0.garmentIDs.contains("top-b") })
    }


    @Test func shadowRunnerUsesStyleTrackAndProjectsOnlyOwnedWardrobeItems() async throws {
        let top = Item(
            id: "owned-top", name: "白衬衫", slot: .top,
            color: "#FFFFFF", colorName: "白", tone: .neutral,
            isAccent: false, style: ["极简"], tags: [],
            formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "top"
        )
        let bottom = Item(
            id: "owned-bottom", name: "深色直筒裤", slot: .bottom,
            color: "#222222", colorName: "黑", tone: .neutral,
            isAccent: false, style: ["Cityboy"], tags: [],
            formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "bottom"
        )
        let wish = Item(
            id: "wishlist-shoes", name: "愿望鞋", slot: .shoes,
            color: "#333333", colorName: "灰", tone: .neutral,
            isAccent: false, style: [], tags: [],
            formality: 2, minTemp: 0, maxTemp: 35, owned: false, img: "wish"
        )
        let input = FiveInput(
            items: [top, bottom, wish],
            occasion: .casual,
            intent: .relaxed,
            city: .unknown,
            ctx: SixContext(
                occasion: .casual, intent: .relaxed,
                height: nil, bust: nil, waist: nil, hips: nil, coldest: nil
            ),
            anchors: [],
            dateKey: "2026-12-22",
            styleTrack: StyleTrack(styles: ["Cityboy": 0.95], colors: ["黑": 0.8], fits: ["直筒": 0.9])
        )

        let result = try await LegacyStylingShadowRunner().run(
            input: input,
            profile: Profile()
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.contains { $0.styleDirection == "Cityboy" })
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("wishlist-shoes") })
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("owned-top") && $0.garmentIDs.contains("owned-bottom") })
    }

}