import Foundation

/// Centralized decay and retention policy for feedback-derived soft preferences.
struct StylingFeedbackLearningConfiguration: Equatable, Sendable {
    var halfLifeDays: Double = 90
    var maximumAgeDays: Double = 365
    var duplicateWindow: TimeInterval = 3
    var minimumEvidenceWeight: Double = 0.05

    func decay(ageDays: Double) -> Double {
        guard ageDays.isFinite, ageDays >= 0, halfLifeDays.isFinite, halfLifeDays > 0,
              maximumAgeDays.isFinite, maximumAgeDays >= 0, ageDays <= maximumAgeDays else { return 0 }
        return pow(0.5, ageDays / halfLifeDays)
    }
}

struct StylingFeedbackLearningRecord: Equatable, Sendable {
    let feedbackID: String
    let target: StylingFeedbackTarget
    let scene: String
    let occurredAt: Date
    let confidence: Double
    let preferenceSignal: Double
    let decay: Double
    let effectiveSignal: Double
}

/// Recomputed projection into existing StyleTrack/TasteProfile vocabulary, not a parallel profile.
struct StylingFeedbackLearningResult: Equatable, Sendable {
    var positiveStyles: [String: Double] = [:]
    var negativeStyles: [String: Double] = [:]
    var positiveColors: [String: Double] = [:]
    var negativeColors: [String: Double] = [:]
    var tasteCategories: [String: [String: Double]] = [:]
    var records: [StylingFeedbackLearningRecord] = []
    var ignoredEventCount: Int = 0
}

enum StylingFeedbackLearner {
    private struct Sample {
        let key: String
        let signal: Double
        let decay: Double
    }

    static func learn(
        events: [StylingFeedbackEvent],
        userID: String,
        scene: String?,
        asOf: Date,
        configuration: StylingFeedbackLearningConfiguration = StylingFeedbackLearningConfiguration()
    ) -> StylingFeedbackLearningResult {
        var result = StylingFeedbackLearningResult()
        guard !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let scene, !scene.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            result.ignoredEventCount = events.count
            return result
        }

        let sorted = events.sorted {
            if $0.occurredAt != $1.occurredAt { return $0.occurredAt < $1.occurredAt }
            return $0.feedbackID < $1.feedbackID
        }
        var accepted: [StylingFeedbackEvent] = []
        for event in sorted {
            guard event.hasValidIdentity, event.userID == userID, !event.isReverted,
                  event.context.occasion == scene, event.isEligibleForPreferenceLearning,
                  event.occurredAt <= asOf else {
                result.ignoredEventCount += 1
                continue
            }
            let ageDays = asOf.timeIntervalSince(event.occurredAt) / 86_400
            let decay = configuration.decay(ageDays: ageDays)
            guard decay >= configuration.minimumEvidenceWeight else {
                result.ignoredEventCount += 1
                continue
            }
            guard !accepted.contains(where: {
                $0.feedbackID == event.feedbackID ||
                $0.isRepeatedSubmission(of: event, within: configuration.duplicateWindow)
            }) else {
                result.ignoredEventCount += 1
                continue
            }
            accepted.append(event)
            guard let signal = event.interpretation.preferenceSignal, signal.isFinite, signal != 0 else {
                result.ignoredEventCount += 1
                continue
            }
            result.records.append(StylingFeedbackLearningRecord(
                feedbackID: event.feedbackID, target: event.target, scene: event.context.occasion,
                occurredAt: event.occurredAt, confidence: event.confidence, preferenceSignal: signal,
                decay: decay, effectiveSignal: signal * decay
            ))
        }

        let styleSamples = result.records.compactMap { record -> Sample? in
            guard record.target.level == .style,
                  let key = record.target.identifier, !key.isEmpty else { return nil }
            return Sample(key: key, signal: record.preferenceSignal, decay: record.decay)
        }
        let detailSamples = result.records.compactMap { record -> Sample? in
            guard record.target.level == .detail,
                  let key = record.target.identifier, !key.isEmpty,
                  let attribute = record.target.attribute?.lowercased() else { return nil }
            return Sample(key: attribute + "|" + key, signal: record.preferenceSignal, decay: record.decay)
        }

        func aggregate(_ samples: [Sample]) -> [String: Double] {
            let grouped = Dictionary(grouping: samples, by: \.key)
            var values: [String: Double] = [:]
            for key in grouped.keys.sorted() {
                guard let group = grouped[key], !group.isEmpty else { continue }
                let denominator = group.reduce(0.0) { $0 + $1.decay }
                guard denominator > 0 else { continue }
                // Weighted mean prevents event count from becoming preference magnitude.
                values[key] = zip(group, group.map(\.decay))
                    .reduce(0.0) { $0 + $1.0.signal * $1.1 } / denominator
            }
            return values
        }

        let styles = aggregate(styleSamples)
        result.positiveStyles = styles.filter { $0.value >= 0.2 }
        result.negativeStyles = styles.filter { $0.value <= -0.2 }.mapValues { abs($0) }
        let colors = aggregate(detailSamples.filter { $0.key.hasPrefix("color|") })
            .mapKeys { String($0.dropFirst("color|".count)) }
        result.positiveColors = colors.filter { $0.value >= 0.2 }
        result.negativeColors = colors.filter { $0.value <= -0.2 }.mapValues { abs($0) }
        for category in ["texture", "fit", "material"] {
            let values = aggregate(detailSamples.filter { $0.key.hasPrefix(category + "|") })
                .mapKeys { String($0.dropFirst((category + "|").count)) }
            if !values.isEmpty { result.tasteCategories[category] = values }
        }
        return result
    }
}

private extension Dictionary where Key == String, Value == Double {
    func mapKeys(_ transform: (String) -> String) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: map { (transform($0.key), $0.value) })
    }
}
