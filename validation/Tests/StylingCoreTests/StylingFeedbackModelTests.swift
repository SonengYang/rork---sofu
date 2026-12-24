import Foundation
import Testing
@testable import StylingCore

struct StylingFeedbackModelTests {
    private func sourceItems() -> [Item] {
        [
            Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白",
                 tone: .neutral, isAccent: false, style: ["日常"], tags: [], formality: 2,
                 minTemp: 10, maxTemp: 28, owned: true, img: "shirt"),
            Item(id: "trousers", name: "黑色直筒裤", slot: .bottom, color: "#111111", colorName: "黑",
                 tone: .neutral, isAccent: false, style: ["日常"], tags: [], formality: 2,
                 minTemp: 10, maxTemp: 28, owned: true, img: "trousers")
        ]
    }

    private func event(
        id: String = "feedback-1",
        target: StylingFeedbackTarget = StylingFeedbackTarget(),
        action: StylingFeedbackAction = .liked
    ) -> StylingFeedbackEvent {
        StylingFeedbackEvent(
            feedbackID: id, userID: "user-1", candidateID: "candidate-1",
            outfitSignature: "shirt|trousers", garmentIDs: ["trousers", "shirt"],
            action: action, target: target,
            context: StylingFeedbackContext(
                lifestyle: StylingLifestyleContext(occasion: "通勤", venue: "办公室",
                    weather: StylingWeather(feelsLikeCelsius: 18, humidityPercent: 55, isRaining: false)),
                profileVersion: "profile-v3"
            ),
            occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            confidence: 0.85, source: "recommendation_card"
        )
    }

    @Test func feedbackEventCodableRoundTripsWithoutLosingTargetOrProvenance() throws {
        let original = event(target: StylingFeedbackTarget(level: .detail, identifier: "silhouette", attribute: "宽松上衣"))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StylingFeedbackEvent.self, from: data)
        #expect(decoded == original)
        #expect(decoded.target.level == .detail)
        #expect(decoded.context.occasion == "通勤")
        #expect(decoded.context.profileVersion == "profile-v3")
        #expect(decoded.confidence == 0.85)
    }

    @Test func wholeOutfitAndNarrowTargetsRemainDistinct() {
        let whole = event()
        let garment = event(id: "feedback-2", target: StylingFeedbackTarget(level: .garment, identifier: "shirt"))
        let style = event(id: "feedback-3", target: StylingFeedbackTarget(level: .style, identifier: "Cityboy"))
        let scene = event(id: "feedback-4", target: StylingFeedbackTarget(level: .scene, identifier: "通勤"))
        #expect(whole.target.level == .outfit)
        #expect(garment.target.identifier == "shirt")
        #expect(style.target.level == .style)
        #expect(scene.target.level == .scene)
        #expect(whole.garmentIDs == ["shirt", "trousers"])
    }

    @Test func feedbackResolvesExactCandidateAndOriginalOwnedItems() {
        let candidate = StylingCandidate(id: "candidate-1", garmentIDs: ["shirt", "trousers"], styleDirection: "日常")
        let feedback = event()
        #expect(feedback.resolvingCandidate(in: [candidate]) == candidate)
        let resolved = feedback.resolvingOriginalItems(from: sourceItems())
        #expect(resolved?.map(\.id) == ["shirt", "trousers"])
    }

    @Test func mismatchedCandidateSignatureAndInvalidOriginalItemIDsFailClosed() {
        let candidate = StylingCandidate(id: "candidate-1", garmentIDs: ["shirt", "other"], styleDirection: "日常")
        #expect(event().resolvingCandidate(in: [candidate]) == nil)
        #expect(event().resolvingOriginalItems(from: [sourceItems()[0]]) == nil)
        #expect(event().resolvingOriginalItems(from: sourceItems() + [sourceItems()[0]]) == nil)
        var unavailable = sourceItems()
        unavailable[0].status = .dirty
        #expect(event().resolvingOriginalItems(from: unavailable) == nil)
    }

    @Test func ledgerDeduplicatesByFeedbackIDAndSupportsReversibleEvents() {
        var ledger = StylingFeedbackLedger()
        let feedback = event()
        #expect(ledger.append(feedback) == .inserted)
        #expect(ledger.append(feedback) == .duplicate)
        #expect(ledger.activeEvents(for: "user-1").count == 1)
        let firstRevert = ledger.revert(feedbackID: "feedback-1", at: Date(timeIntervalSince1970: 1_800_000_100))
        #expect(firstRevert)
        #expect(ledger.activeEvents(for: "user-1").isEmpty)
        #expect(ledger.events.first?.isReverted == true)
        let repeatedRevert = ledger.revert(feedbackID: "feedback-1")
        let missingRevert = ledger.revert(feedbackID: "missing")
        #expect(!repeatedRevert)
        #expect(!missingRevert)
    }

    @Test func malformedEventsAreRejectedAndDuplicateHistoricalIDsAreCollapsed() {
        let invalid = StylingFeedbackEvent(
            feedbackID: "bad", userID: "", candidateID: "candidate-1",
            outfitSignature: "shirt|trousers", garmentIDs: ["shirt"],
            action: .disliked
        )
        var ledger = StylingFeedbackLedger()
        #expect(ledger.append(invalid) == .invalid)
        #expect(ledger.events.isEmpty)
        let valid = event()
        ledger = StylingFeedbackLedger(events: [valid, valid])
        #expect(ledger.events.count == 1)
    }

    @Test func olderPayloadDecodesWithNeutralDefaults() throws {
        let json = """
        {
          "feedbackID": "legacy-feedback",
          "userID": "user-1",
          "candidateID": "candidate-1",
          "outfitSignature": "shirt",
          "garmentIDs": ["shirt"],
          "action": "liked"
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(StylingFeedbackEvent.self, from: json)
        #expect(decoded.target.level == .outfit)
        #expect(decoded.confidence == 0)
        #expect(decoded.occurredAt == .distantPast)
        #expect(decoded.source == "legacy_unknown")
        #expect(decoded.isReverted == false)
    }

    @Test func confidenceAndRatingAreBoundedWithoutChangingFeedbackMeaning() {
        let high = StylingFeedbackEvent(
            userID: "user-1", candidateID: "candidate-1", outfitSignature: "shirt",
            garmentIDs: ["shirt"], action: .rated, confidence: 2, rating: 9
        )
        let invalid = StylingFeedbackEvent(
            userID: "user-1", candidateID: "candidate-1", outfitSignature: "shirt",
            garmentIDs: ["shirt"], action: .rated, confidence: .nan, rating: 0
        )
        #expect(high.confidence == 1)
        #expect(high.rating == 5)
        #expect(invalid.confidence == 0)
        #expect(invalid.rating == 1)
    }
}
