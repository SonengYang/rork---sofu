import Foundation
import Testing
@testable import StylingCore

struct StylingFeedbackLearningTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(
        _ id: String,
        action: StylingFeedbackAction = .liked,
        target: StylingFeedbackTarget = StylingFeedbackTarget(level: .style, identifier: "干练"),
        ageDays: Double = 0,
        user: String = "user-1",
        scene: String = "通勤",
        confidence: Double = 1
    ) -> StylingFeedbackEvent {
        StylingFeedbackEvent(
            feedbackID: id, userID: user, candidateID: "candidate-\(id)",
            outfitSignature: "shirt|trousers", garmentIDs: ["shirt", "trousers"],
            action: action, target: target,
            context: StylingFeedbackContext(lifestyle: StylingLifestyleContext(occasion: scene)),
            occurredAt: now.addingTimeInterval(-ageDays * 86_400), confidence: confidence
        )
    }

    @Test func newerFeedbackHasMoreWeightAndRetainsSceneTimeAndConfidence() {
        let recent = event("recent", ageDays: 0, confidence: 0.8)
        let old = event("old", ageDays: 90)
        let result = StylingFeedbackLearner.learn(events: [old, recent], userID: "user-1", scene: "通勤", asOf: now)
        let recentRecord = result.records.first { $0.feedbackID == "recent" }
        let oldRecord = result.records.first { $0.feedbackID == "old" }
        #expect(recentRecord?.decay == 1)
        #expect(oldRecord?.decay == 0.5)
        #expect(recentRecord?.scene == "通勤")
        #expect(recentRecord?.occurredAt == recent.occurredAt)
        #expect(recentRecord?.confidence == 0.8)
        #expect((recentRecord?.effectiveSignal ?? 0) > (oldRecord?.effectiveSignal ?? 0))
    }

    @Test func skipAndWornNeverBecomePreferenceAndRevertedEventsLeaveNoLearning() {
        let skipped = event("skip", action: .skipped)
        let worn = event("worn", action: .worn)
        let reverted = event("reverted").reverted(at: now)
        let result = StylingFeedbackLearner.learn(events: [skipped, worn, reverted], userID: "user-1", scene: "通勤", asOf: now)
        #expect(result.records.isEmpty)
        #expect(result.positiveStyles.isEmpty)
        #expect(result.negativeStyles.isEmpty)
    }

    @Test func duplicateRetriesDoNotIncreasePreferenceMagnitude() {
        let first = event("first")
        var retry = event("retry")
        retry.occurredAt = first.occurredAt.addingTimeInterval(1)
        let one = StylingFeedbackLearner.learn(events: [first], userID: "user-1", scene: "通勤", asOf: now)
        let two = StylingFeedbackLearner.learn(events: [first, retry], userID: "user-1", scene: "通勤", asOf: now)
        #expect(two.records.count == 1)
        #expect(two.positiveStyles["干练"] == one.positiveStyles["干练"])
    }

    @Test func expiredFutureOtherUserAndOtherSceneEventsAreNeutral() {
        let expired = event("expired", ageDays: 366)
        let future = event("future", ageDays: -1)
        let otherUser = event("other-user", user: "user-2")
        let otherScene = event("other-scene", scene: "周末")
        let result = StylingFeedbackLearner.learn(events: [expired, future, otherUser, otherScene], userID: "user-1", scene: "通勤", asOf: now)
        #expect(result.records.isEmpty)
        #expect(result.positiveStyles.isEmpty)
        #expect(result.ignoredEventCount == 4)
    }

    @Test func wholeOutfitAndGarmentTargetsDoNotLeakIntoStyleOrColorWeights() {
        let outfit = event("outfit", target: StylingFeedbackTarget(level: .outfit))
        let garment = event("garment", target: StylingFeedbackTarget(level: .garment, identifier: "shirt"))
        let style = event("style")
        let result = StylingFeedbackLearner.learn(events: [outfit, garment, style], userID: "user-1", scene: "通勤", asOf: now)
        #expect(result.records.count == 3)
        #expect(result.positiveStyles["干练"] != nil)
        #expect(result.positiveColors.isEmpty)
    }

    @Test func explicitDetailAttributionFeedsExistingColorAndTasteProfileFields() {
        let color = event("color", target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color"))
        let texture = event("texture", target: StylingFeedbackTarget(level: .detail, identifier: "挺括", attribute: "texture"))
        let dislike = event("color-dislike", action: .disliked, target: StylingFeedbackTarget(level: .detail, identifier: "白", attribute: "color"))
        let result = StylingFeedbackLearner.learn(events: [color, texture, dislike], userID: "user-1", scene: "通勤", asOf: now)
        #expect(result.positiveColors["黑"] != nil)
        #expect(result.negativeColors["白"] != nil)
        #expect(result.tasteCategories["texture"]?["挺括"] != nil)
    }

    @Test func adapterFeedsFeedbackIntoExistingSoftPreferenceStructure() {
        let feedback = event("style-feedback")
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: Profile(), feedbackEvents: [feedback], feedbackUserID: "user-1",
            feedbackScene: "通勤", feedbackAsOf: now
        )
        #expect(preferences.styleTrackStyleWeights?["干练"] != nil)
    }

    @Test func missingSceneOrUnknownEvidenceProducesNoGlobalPreference() {
        let feedback = event("scene-feedback")
        let noScene = StylingFeedbackLearner.learn(events: [feedback], userID: "user-1", scene: nil, asOf: now)
        let unknownScene = StylingFeedbackLearner.learn(events: [feedback], userID: "user-1", scene: "未提供", asOf: now)
        #expect(noScene.records.isEmpty)
        #expect(unknownScene.records.isEmpty)
        #expect(noScene.positiveStyles.isEmpty)
    }
    @Test func indexedFeedbackDeduplicationPreservesExactSemanticRetryBoundaries() {
        let original = event("original")
        var sameRetry = event("retry")
        sameRetry.candidateID = original.candidateID
        sameRetry.occurredAt = original.occurredAt.addingTimeInterval(3)
        var outsideWindow = event("outside")
        outsideWindow.candidateID = original.candidateID
        outsideWindow.occurredAt = original.occurredAt.addingTimeInterval(3.001)
        var differentTarget = event("different-target", target: StylingFeedbackTarget(level: .style, identifier: "休闲"))
        differentTarget.candidateID = original.candidateID
        differentTarget.occurredAt = original.occurredAt.addingTimeInterval(1)
        var revertedRetry = event("reverted-retry").reverted(at: now)
        revertedRetry.candidateID = original.candidateID
        revertedRetry.occurredAt = original.occurredAt.addingTimeInterval(1)

        var deduplicator = StylingFeedbackDeduplicator()
        let acceptedOriginal = deduplicator.insertIfUnique(original)
        #expect(acceptedOriginal)
        let rejectedSameRetry = deduplicator.insertIfUnique(sameRetry)
        #expect(!rejectedSameRetry)
        let acceptedOutsideWindow = deduplicator.insertIfUnique(outsideWindow)
        #expect(acceptedOutsideWindow)
        let acceptedDifferentTarget = deduplicator.insertIfUnique(differentTarget)
        #expect(acceptedDifferentTarget)
        let acceptedRevertedRetry = deduplicator.insertIfUnique(revertedRetry)
        #expect(acceptedRevertedRetry)
        let rejectedRepeatedID = deduplicator.insertIfUnique(original)
        #expect(!rejectedRepeatedID)
    }

    @Test func indexedFeedbackDeduplicationHandlesOutOfOrderEventsAndInclusiveWindow() {
        var later = event("later")
        later.occurredAt = now.addingTimeInterval(2)
        var earlierRetry = event("earlier")
        earlierRetry.candidateID = later.candidateID
        earlierRetry.occurredAt = now.addingTimeInterval(-1)

        var deduplicator = StylingFeedbackDeduplicator()
        let acceptedLater = deduplicator.insertIfUnique(later)
        #expect(acceptedLater)
        let rejectedEarlierRetry = deduplicator.insertIfUnique(earlierRetry)
        #expect(!rejectedEarlierRetry)

        let ledger = StylingFeedbackLedger(events: [later, earlierRetry])
        #expect(ledger.events.map(\.feedbackID) == ["later"])
    }

    @Test func duplicateFeedbackRetriesIncrementIgnoredEventCountExactlyOnce() {
        let original = event("retry-original")
        var sameCandidateRetry = event("retry-attempt")
        sameCandidateRetry.candidateID = original.candidateID
        sameCandidateRetry.occurredAt = original.occurredAt.addingTimeInterval(1)

        let retryResult = StylingFeedbackLearner.learn(
            events: [original, sameCandidateRetry],
            userID: "user-1", scene: "通勤", asOf: now
        )
        #expect(retryResult.records.count == 1)
        #expect(retryResult.ignoredEventCount == 1)

        let repeatedOriginalResult = StylingFeedbackLearner.learn(
            events: [original, original],
            userID: "user-1", scene: "通勤", asOf: now
        )
        #expect(repeatedOriginalResult.records.count == 1)
        #expect(repeatedOriginalResult.ignoredEventCount == 1)
    }

}


extension StylingFeedbackLearningTests {
    @Test func invalidDecayConfigurationsReturnNeutralZero() {
        let invalidHalfLives: [Double] = [0, -1, .nan, .infinity, -.infinity]
        for halfLife in invalidHalfLives {
            let configuration = StylingFeedbackLearningConfiguration(
                halfLifeDays: halfLife, maximumAgeDays: 365
            )
            #expect(configuration.decay(ageDays: 0) == 0)
        }

        let invalidMaximumAges: [Double] = [-1, .nan, .infinity, -.infinity]
        for maximumAge in invalidMaximumAges {
            let configuration = StylingFeedbackLearningConfiguration(
                halfLifeDays: 90, maximumAgeDays: maximumAge
            )
            #expect(configuration.decay(ageDays: 0) == 0)
        }
    }

    @Test func retentionBoundaryIsInclusiveAndBeyondOrFutureEventsAreIgnored() {
        let configuration = StylingFeedbackLearningConfiguration(
            halfLifeDays: 10, maximumAgeDays: 10, minimumEvidenceWeight: 0.05
        )
        #expect(configuration.decay(ageDays: 10) == 0.5)
        #expect(configuration.decay(ageDays: 10.nextUp) == 0)

        let atBoundary = event("at-boundary", ageDays: 10)
        let beyondBoundary = event("beyond-boundary", ageDays: 10.001)
        let future = event("future-boundary", ageDays: -1)
        let result = StylingFeedbackLearner.learn(
            events: [beyondBoundary, future, atBoundary],
            userID: "user-1", scene: "通勤", asOf: now, configuration: configuration
        )

        #expect(result.records.map(\.feedbackID) == ["at-boundary"])
        #expect(result.ignoredEventCount == 2)
        #expect(result.records.allSatisfy {
            $0.decay.isFinite && $0.effectiveSignal.isFinite && $0.confidence.isFinite
        })
        #expect(result.positiveStyles.values.allSatisfy { $0.isFinite })
        #expect(result.negativeStyles.values.allSatisfy { $0.isFinite })
        #expect(result.positiveColors.values.allSatisfy { $0.isFinite })
        #expect(result.negativeColors.values.allSatisfy { $0.isFinite })
        #expect(result.tasteCategories.values.allSatisfy { $0.values.allSatisfy { $0.isFinite } })
    }

    @Test func nonFiniteFeedbackConfidenceCannotCreateLearningRecords() {
        let invalidConfidences: [Double] = [.nan, .infinity, -.infinity]
        let events = invalidConfidences.enumerated().map { index, confidence in
            event("invalid-confidence-\(index)", confidence: confidence)
        }
        let result = StylingFeedbackLearner.learn(
            events: events, userID: "user-1", scene: "通勤", asOf: now
        )

        #expect(result.records.isEmpty)
        #expect(result.ignoredEventCount == invalidConfidences.count)
        #expect(result.positiveStyles.isEmpty)
        #expect(result.negativeStyles.isEmpty)
    }

    @Test func positiveAndNegativeFeedbackProjectToExistingSoftPreferenceFieldsWithoutHardening() {
        let positiveStyle = event("c14-style-positive", action: .liked)
        let negativeStyle = event(
            "c14-style-negative", action: .disliked,
            target: StylingFeedbackTarget(level: .style, identifier: "不羁")
        )
        let positiveColor = event(
            "c14-color-positive",
            target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color")
        )
        let negativeColor = event(
            "c14-color-negative", action: .disliked,
            target: StylingFeedbackTarget(level: .detail, identifier: "白", attribute: "color")
        )
        let texture = event(
            "c14-texture", target: StylingFeedbackTarget(level: .detail, identifier: "挺括", attribute: "texture")
        )
        let fit = event(
            "c14-fit", target: StylingFeedbackTarget(level: .detail, identifier: "宽松", attribute: "fit")
        )
        let material = event(
            "c14-material", target: StylingFeedbackTarget(level: .detail, identifier: "棉", attribute: "material")
        )
        let events = [positiveStyle, negativeStyle, positiveColor, negativeColor, texture, fit, material]
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: Profile(), feedbackEvents: events, feedbackUserID: "user-1",
            feedbackScene: "通勤", feedbackAsOf: now
        )

        #expect(preferences.styleTrackStyleWeights?["干练"]?.isFinite == true)
        #expect(preferences.dislikedStyleFamilies.contains("不羁"))
        #expect(preferences.styleTrackColorWeights?["黑"]?.isFinite == true)
        #expect(preferences.dislikedColors.contains("白"))
        #expect((preferences.styleTrackStyleWeights ?? [:]).values.allSatisfy { $0.isFinite })
        #expect((preferences.styleTrackColorWeights ?? [:]).values.allSatisfy { $0.isFinite })
        #expect(preferences.styleDNANever?.isEmpty != false)
        #expect(preferences.explicitlyAvoidedGarmentIDs.isEmpty)

        let learned = StylingFeedbackLearner.learn(
            events: events, userID: "user-1", scene: "通勤", asOf: now
        )
        #expect(learned.negativeStyles["不羁"] != nil)
        #expect(learned.negativeColors["白"] != nil)
        #expect(learned.tasteCategories["texture"]?["挺括"] != nil)
        #expect(learned.tasteCategories["fit"]?["宽松"] != nil)
        #expect(learned.tasteCategories["material"]?["棉"] != nil)
        #expect(learned.tasteCategories.values.allSatisfy {
            $0.values.allSatisfy { $0.isFinite }
        })
        #expect(learned.records.allSatisfy { $0.effectiveSignal.isFinite })
    }

}


extension StylingFeedbackLearningTests {
    @Test func minimumEvidenceWeightConfigurationsUseDefinedBoundaryAndFallback() {
        let values: [Double] = [0, 0.05, 1, 1.01, -0.01, .nan, .infinity, -.infinity]
        for (index, value) in values.enumerated() {
            let configuration = StylingFeedbackLearningConfiguration(
                halfLifeDays: 90, maximumAgeDays: 365, minimumEvidenceWeight: value
            )
            let result = StylingFeedbackLearner.learn(
                events: [event("minimum-weight-\(index)")],
                userID: "user-1", scene: "通勤", asOf: now, configuration: configuration
            )
            if value == 1.01 {
                #expect(result.records.isEmpty)
                #expect(result.ignoredEventCount == 1)
            } else {
                #expect(result.records.count == 1)
            }
        }
    }

    @Test func nonFiniteFeedbackDatesAreIgnoredBeforeSortingAndDoNotPolluteLearning() {
        let invalidDates: [Date] = [
            Date(timeIntervalSinceReferenceDate: .nan),
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: -.infinity)
        ]
        let invalid = invalidDates.enumerated().map { index, date -> StylingFeedbackEvent in
            var value = event("nonfinite-date-\(index)")
            value.occurredAt = date
            return value
        }
        let valid = event("valid-after-nonfinite-dates")
        let result = StylingFeedbackLearner.learn(
            events: invalid + [valid], userID: "user-1", scene: "通勤", asOf: now
        )
        #expect(result.records.map { $0.feedbackID } == [valid.feedbackID])
        #expect(result.ignoredEventCount == invalidDates.count)
    }

    @Test func deduplicatorRejectsNonFiniteDatesWithoutPoisoningLaterBinarySearches() {
        let invalidDates: [Date] = [
            Date(timeIntervalSinceReferenceDate: .nan),
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: -.infinity)
        ]
        for (index, date) in invalidDates.enumerated() {
            var deduplicator = StylingFeedbackDeduplicator()
            var invalid = event("invalid-index-\(index)")
            invalid.occurredAt = date
            let rejected = deduplicator.insertIfUnique(invalid)
            #expect(!rejected)
            let valid = event("valid-index-\(index)")
            var retry = event("valid-retry-\(index)")
            retry.candidateID = valid.candidateID
            retry.occurredAt = valid.occurredAt.addingTimeInterval(1)
            var outside = event("valid-outside-\(index)")
            outside.candidateID = valid.candidateID
            outside.occurredAt = valid.occurredAt.addingTimeInterval(3.001)
            let acceptedValid = deduplicator.insertIfUnique(valid)
            #expect(acceptedValid)
            let acceptedRetry = deduplicator.insertIfUnique(retry)
            #expect(!acceptedRetry)
            let acceptedOutside = deduplicator.insertIfUnique(outside)
            #expect(acceptedOutside)
        }
    }

    @Test func invalidDuplicateWindowsUseDefaultInclusiveThreeSecondWindow() {
        let invalidWindows: [Double] = [.nan, .infinity, -.infinity, -1]
        for (index, window) in invalidWindows.enumerated() {
            var deduplicator = StylingFeedbackDeduplicator()
            let first = event("window-first-\(index)")
            var retry = event("window-retry-\(index)")
            retry.candidateID = first.candidateID
            retry.occurredAt = first.occurredAt.addingTimeInterval(3)
            let acceptedFirst = deduplicator.insertIfUnique(first, within: window)
            #expect(acceptedFirst)
            let acceptedRetry = deduplicator.insertIfUnique(retry, within: window)
            #expect(!acceptedRetry)
        }
    }
}


extension StylingFeedbackLearningTests {
    @Test func mutatedOutOfRangeConfidenceCannotCreateLearningRecords() {
        let invalidConfidences: [Double] = [
            1.01, -0.01, .nan, .infinity, -.infinity
        ]
        let events = invalidConfidences.enumerated().map { index, confidence in
            var mutated = event("mutated-confidence-\(index)")
            mutated.confidence = confidence
            return mutated
        }

        let result = StylingFeedbackLearner.learn(
            events: events, userID: "user-1", scene: "通勤", asOf: now
        )

        #expect(result.records.isEmpty)
        #expect(result.ignoredEventCount == invalidConfidences.count)
        #expect(result.positiveStyles.isEmpty)
        #expect(result.negativeStyles.isEmpty)
    }
}


extension StylingFeedbackLearningTests {
    @Test func mutatedWhitespaceFeedbackTargetsDoNotCreatePreferenceKeys() {
        var emptyIdentifier = event("whitespace-empty-identifier")
        emptyIdentifier.target.identifier = ""

        var blankIdentifier = event("whitespace-blank-identifier")
        blankIdentifier.target.identifier = " \n\t "

        var blankAttribute = event(
            "whitespace-blank-attribute",
            target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color")
        )
        blankAttribute.target.attribute = " \n\t "

        let validStyle = event("valid-style", target: StylingFeedbackTarget(level: .style, identifier: " 干练 "))
        let validDetail = event(
            "valid-detail",
            target: StylingFeedbackTarget(level: .detail, identifier: " 黑 ", attribute: " COLOR ")
        )

        let result = StylingFeedbackLearner.learn(
            events: [emptyIdentifier, blankIdentifier, blankAttribute, validStyle, validDetail],
            userID: "user-1", scene: "通勤", asOf: now
        )

        #expect(result.positiveStyles == ["干练": 0.6])
        #expect(result.positiveColors == ["黑": 0.6])
        #expect(result.positiveStyles.keys.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        #expect(result.positiveColors.keys.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        #expect(result.records.count == 5)
    }

    @Test func nonFiniteAndNegativeFeedbackAgeDaysReturnNeutralZero() {
        let configuration = StylingFeedbackLearningConfiguration()
        let invalidAges: [Double] = [.nan, .infinity, -.infinity, -0.001]
        for age in invalidAges {
            #expect(configuration.decay(ageDays: age) == 0)
        }

        #expect(configuration.decay(ageDays: 0) == 1)
        #expect(configuration.decay(ageDays: 90) == 0.5)
        #expect(configuration.decay(ageDays: 365) > 0)
        #expect(configuration.decay(ageDays: 366) == 0)
    }
}

extension StylingFeedbackLearningTests {
    @Test func detailFeedbackAttributeAndIdentifierSeparatorsCannotCollide() {
        let colorWithSeparatorIdentifier = event("detail-color-separator", target: StylingFeedbackTarget(level: .detail, identifier: "fit|黑", attribute: "color"))
        let separatorAttribute = event("detail-attribute-separator", action: .disliked, target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color|fit"))
        let result = StylingFeedbackLearner.learn(events: [colorWithSeparatorIdentifier, separatorAttribute], userID: "user-1", scene: "通勤", asOf: now)
        let singleColor = StylingFeedbackLearner.learn(events: [colorWithSeparatorIdentifier], userID: "user-1", scene: "通勤", asOf: now)
        #expect(result.records.count == 2)
        #expect(result.positiveColors == singleColor.positiveColors)
        #expect(result.negativeColors == singleColor.negativeColors)
        #expect(result.positiveColors["fit|黑"] != nil)
        #expect(result.tasteCategories["color|fit"] == nil)
    }
}
