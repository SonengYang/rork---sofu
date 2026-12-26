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

    
    @Test func unrelatedDuplicateItemIDFailsClosedWithoutCrashing() {
        let original = sourceItems()
        var unrelated = original[0]
        unrelated.id = "unrelated-third-item"
        let items = original + [unrelated, unrelated]
        #expect(event().resolvingOriginalItems(from: items) == nil)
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

    @Test func sixActionsKeepPreferenceAndBehaviorSemanticsDistinct() {
        let liked = event(action: .liked)
        let disliked = event(action: .disliked)
        let favorited = event(action: .favorited)
        let skipped = event(action: .skipped)
        let worn = event(action: .worn)
        let ratedHigh = StylingFeedbackEvent(
            userID: "user-1", candidateID: "candidate-1", outfitSignature: "shirt|trousers",
            garmentIDs: ["shirt", "trousers"], action: .rated, confidence: 0.8, rating: 5
        )
        let ratedNeutral = StylingFeedbackEvent(
            userID: "user-1", candidateID: "candidate-1", outfitSignature: "shirt|trousers",
            garmentIDs: ["shirt", "trousers"], action: .rated, rating: 3
        )

        #expect(liked.interpretation.kind == .positivePreference)
        #expect(liked.interpretation.preferenceSignal == 0.51)
        #expect(disliked.interpretation.kind == .negativePreference)
        #expect(disliked.interpretation.preferenceSignal == -0.595)
        #expect(favorited.interpretation.preferenceSignal == 0.68)
        #expect(skipped.interpretation.kind == .neutralObservation)
        #expect(skipped.interpretation.preferenceSignal == nil)
        #expect(!skipped.isEligibleForPreferenceLearning)
        #expect(worn.interpretation.kind == .usageObservation)
        #expect(worn.interpretation.preferenceSignal == nil)
        #expect(!worn.isEligibleForPreferenceLearning)
        #expect(ratedHigh.interpretation.preferenceSignal == 0.8)
        #expect(ratedNeutral.interpretation.preferenceSignal == nil)
    }

    @Test func feedbackLearningRemainsScopedToTheExplicitTargetAndReversal() {
        let outfitDislike = event(action: .disliked)
        let garmentDislike = event(
            id: "feedback-garment",
            target: StylingFeedbackTarget(level: .garment, identifier: "shirt"),
            action: .disliked
        )
        #expect(outfitDislike.interpretation.target.level == .outfit)
        #expect(garmentDislike.interpretation.target.level == .garment)
        #expect(outfitDislike.interpretation.target != garmentDislike.interpretation.target)

        var ledger = StylingFeedbackLedger(events: [outfitDislike])
        let reverted = ledger.revert(feedbackID: outfitDislike.feedbackID, at: Date(timeIntervalSince1970: 1_800_000_100))
        #expect(reverted)
        let stored = ledger.events.first
        #expect(stored?.isReverted == true)
        #expect(stored?.interpretation.preferenceSignal == -0.595)
        #expect(stored?.isEligibleForPreferenceLearning == false)
        #expect(ledger.activeEvents(for: "user-1").isEmpty)
    }

    @Test func repeatedSubmissionsAreDeduplicatedWithoutMergingDifferentTargets() {
        var ledger = StylingFeedbackLedger()
        let first = event(action: .liked)
        var retry = event(id: "feedback-retry", action: .liked)
        retry.occurredAt = first.occurredAt.addingTimeInterval(1)
        #expect(ledger.append(first) == .inserted)
        #expect(ledger.append(retry) == .duplicate)
        #expect(ledger.events.count == 1)

        let garmentFeedback = event(
            id: "feedback-garment",
            target: StylingFeedbackTarget(level: .garment, identifier: "shirt"),
            action: .liked
        )
        #expect(ledger.append(garmentFeedback) == .inserted)
        #expect(ledger.events.count == 2)

        var laterIntentional = event(id: "feedback-later", action: .liked)
        laterIntentional.occurredAt = first.occurredAt.addingTimeInterval(10)
        #expect(ledger.append(laterIntentional) == .inserted)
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

    @Test func missingFeedbackIDDecodesEmptyAndFailsClosed() throws {
        let json = """
        {
          "userID": "user-1",
          "candidateID": "candidate-1",
          "outfitSignature": "shirt",
          "garmentIDs": ["shirt"],
          "action": "liked"
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(StylingFeedbackEvent.self, from: json)

        #expect(decoded.feedbackID.isEmpty)
        #expect(!decoded.hasValidIdentity)
        #expect(decoded.resolvingCandidate(in: [
            StylingCandidate(id: "candidate-1", garmentIDs: ["shirt"], styleDirection: "日常")
        ]) == nil)
        var ledger = StylingFeedbackLedger()
        #expect(ledger.append(decoded) == .invalid)
    }

    @Test func duplicateGarmentIDsRemainVisibleAndFailClosedWithoutCrashing() {
        let duplicated = StylingFeedbackEvent(
            feedbackID: "duplicate-garments",
            userID: "user-1",
            candidateID: "candidate-1",
            outfitSignature: "shirt|trousers",
            garmentIDs: ["trousers", "shirt", "shirt"],
            action: .liked
        )

        #expect(duplicated.garmentIDs == ["shirt", "shirt", "trousers"])
        #expect(!duplicated.hasValidIdentity)
        #expect(duplicated.resolvingCandidate(in: [
            StylingCandidate(id: "candidate-1", garmentIDs: ["shirt", "trousers"], styleDirection: "日常")
        ]) == nil)
        #expect(duplicated.resolvingOriginalItems(from: sourceItems()) == nil)
        #expect(StylingFeedbackLedger(events: [duplicated]).events.isEmpty)
    }
    @Test func feedbackLedgerDecodingReappliesIdentityAndDeduplicationGuards() throws {
        let original = event()
        var duplicateID = event(id: original.feedbackID, target: StylingFeedbackTarget(level: .detail, identifier: "color"))
        duplicateID.occurredAt = original.occurredAt.addingTimeInterval(10)
        var semanticRetry = event(id: "semantic-retry")
        semanticRetry.occurredAt = original.occurredAt.addingTimeInterval(1)
        let invalidIdentity = StylingFeedbackEvent(
            feedbackID: "invalid-identity", userID: "", candidateID: "candidate-1",
            outfitSignature: "shirt|trousers", garmentIDs: ["shirt", "trousers"],
            action: .liked, occurredAt: original.occurredAt
        )
        let sourceEvents = [original, duplicateID, semanticRetry, invalidIdentity]
        let encodedEvents = try sourceEvents.map {
            try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) as? [String: Any])
        }
        let data = try JSONSerialization.data(withJSONObject: ["events": encodedEvents])
        let decoded = try JSONDecoder().decode(StylingFeedbackLedger.self, from: data)
        let directlyInitialized = StylingFeedbackLedger(events: sourceEvents)
        #expect(decoded.events == directlyInitialized.events)
        #expect(decoded.events == [original])
    }

    @Test func feedbackLedgerAppendRejectsNonFiniteOccurredAt() {
        let invalidDates = [
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: -.infinity),
            Date(timeIntervalSinceReferenceDate: .nan)
        ]
        for (index, date) in invalidDates.enumerated() {
            var invalid = event(id: "non-finite-\(index)")
            invalid.occurredAt = date
            var ledger = StylingFeedbackLedger()
            #expect(ledger.append(invalid) == .invalid)
            #expect(ledger.events.isEmpty)
        }
        var validLedger = StylingFeedbackLedger()
        #expect(validLedger.append(event(id: "finite-event")) == .inserted)
        #expect(validLedger.events.count == 1)
    }

}


extension StylingFeedbackModelTests {
    @Test func isRepeatedSubmissionUsesConsistentDuplicateWindowFallback() {
        let first = event()
        for window in [Double.nan, Double.infinity, -Double.infinity, -1] {
            var second = event(id: "window-retry")
            second.occurredAt = first.occurredAt.addingTimeInterval(10)
            #expect(!first.isRepeatedSubmission(of: second, within: window))
        }
        var boundary = event(id: "window-boundary")
        boundary.occurredAt = first.occurredAt.addingTimeInterval(3)
        #expect(first.isRepeatedSubmission(of: boundary, within: 3))
        var outside = event(id: "window-outside")
        outside.occurredAt = first.occurredAt.addingTimeInterval(3.001)
        #expect(!first.isRepeatedSubmission(of: outside, within: 3))
    }
}
