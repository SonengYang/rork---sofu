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

struct StylingFeedbackLearningRecord: Codable, Hashable, Sendable {
    let feedbackID: String
    let candidateID: String
    let outfitSignature: String
    let garmentIDs: [String]
    let target: StylingFeedbackTarget
    let scene: String
    let occurredAt: Date
    let confidence: Double
    let preferenceSignal: Double
    let decay: Double
    let effectiveSignal: Double
}

/// Recomputed projection into existing StyleTrack/TasteProfile vocabulary, not a parallel profile.
struct StylingFeedbackLearningResult: Codable, Hashable, Sendable {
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
                feedbackID: event.feedbackID, candidateID: event.candidateID,
                outfitSignature: event.outfitSignature, garmentIDs: event.garmentIDs,
                target: event.target, scene: event.context.occasion,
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

/// A bounded, source-attributed contribution to one existing evaluation dimension.
/// It is never a constraint finding and cannot change candidate eligibility.
struct StylingFeedbackEvaluationEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var feedbackIDs: [String]
    var target: StylingFeedbackTarget
    var dimension: StylingScoreDimension
    var scene: String
    var occurredAt: Date
    var confidence: Double
    var scoreDelta: Double
    var explanation: String
}

extension StylingFeedbackLearner {
    /// Projects only feedback that is demonstrably relevant to this exact candidate,
    /// its selected garments, or its current scene. Weighted means prevent event count
    /// from becoming preference magnitude; conflicting evidence naturally approaches zero.
    static func evaluationEvidence(
        from result: StylingFeedbackLearningResult?,
        candidate: StylingCandidate,
        garments: [StylingGarment],
        scene: String
    ) -> [StylingFeedbackEvaluationEvidence] {
        guard let result, !scene.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let selectedIDs = Set(candidate.garmentIDs)
        let selected = garments.filter { selectedIDs.contains($0.id) }
        let matched = result.records.compactMap { record -> (StylingFeedbackLearningRecord, StylingScoreDimension)? in
            guard record.scene == scene, record.confidence > 0,
                  record.effectiveSignal.isFinite else { return nil }
            switch record.target.level {
            case .style:
                guard let key = record.target.identifier,
                      normalizedFeedback(key) == normalizedFeedback(candidate.styleDirection) else { return nil }
                return (record, .personalStyle)
            case .garment:
                guard let id = record.target.identifier, selectedIDs.contains(id),
                      record.garmentIDs.contains(id) else { return nil }
                return (record, .personalStyle)
            case .outfit:
                guard record.outfitSignature == candidate.signature ||
                      record.candidateID == candidate.id else { return nil }
                return (record, .personalStyle)
            case .scene:
                guard let key = record.target.identifier,
                      normalizedFeedback(key) == normalizedFeedback(scene) else { return nil }
                return (record, .occasionFit)
            case .detail:
                guard let key = record.target.identifier,
                      let attribute = record.target.attribute?.lowercased(),
                      selected.contains(where: { feedbackAttributeMatches($0, attribute: attribute, value: key) }) else { return nil }
                let dimension: StylingScoreDimension
                switch attribute {
                case "color", "colorfamily": dimension = .visualHarmony
                case "fit", "silhouette", "proportion": dimension = .proportion
                case "material", "texture", "fabric": dimension = .materialHarmony
                default: return nil
                }
                return (record, dimension)
            }
        }
        let grouped = Dictionary(grouping: matched, by: { $0.1 })
        return grouped.keys.sorted(by: { $0.rawValue < $1.rawValue }).compactMap { dimension in
            guard let items = grouped[dimension], !items.isEmpty else { return nil }
            let totalWeight = items.reduce(0.0) { $0 + $1.0.decay * $1.0.confidence }
            guard totalWeight > 0 else { return nil }
            let mean = items.reduce(0.0) { $0 + $1.0.effectiveSignal * $1.0.confidence } / totalWeight
            guard mean.isFinite, abs(mean) >= 0.05 else { return nil }
            let delta = min(1.5, max(-1.5, mean * 1.5))
            let newest = items.map { $0.0.occurredAt }.max() ?? .distantPast
            let confidence = min(1, max(0, items.map { $0.0.confidence * $0.0.decay }.reduce(0, +) / Double(items.count)))
            let targets = Array(Set(items.map { $0.0.target })).sorted {
                ($0.level.rawValue + ($0.identifier ?? "") + ($0.attribute ?? "")) <
                ($1.level.rawValue + ($1.identifier ?? "") + ($1.attribute ?? ""))
            }
            guard let target = targets.first else { return nil }
            let ids = items.map { $0.0.feedbackID }.sorted()
            return StylingFeedbackEvaluationEvidence(
                id: "feedback-\(dimension.rawValue)-" + ids.joined(separator: "-"),
                feedbackIDs: ids, target: target, dimension: dimension, scene: scene,
                occurredAt: newest, confidence: confidence, scoreDelta: delta,
                explanation: "用户反馈作为独立软证据参与\(dimension.rawValue)评价（\(ids.count)条有效、去重且经时间衰减的记录）；不覆盖规则或硬约束。"
            )
        }
    }
}

private func normalizedFeedback(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

private func feedbackAttributeMatches(_ garment: StylingGarment, attribute: String, value: String) -> Bool {
    let field: String
    let observed: String?
    switch attribute {
    case "color", "colorfamily": field = "colorFamily"; observed = garment.colorFamily
    case "fit": field = "fit"; observed = garment.fit
    case "silhouette", "proportion": field = "silhouette"; observed = garment.silhouette
    case "material", "fabric": field = "fabric"; observed = garment.fabric
    case "texture": field = "materialFeel"; observed = garment.materialFeel
    default: return false
    }
    guard let observed, normalizedFeedback(observed) == normalizedFeedback(value) else { return false }
    if let evidence = garment.fieldEvidence?[field] {
        guard evidence.confidence > 0, evidence.confirmationState != "ai_unconfirmed" else { return false }
    } else if let confidence = garment.fieldConfidence[field], confidence <= 0 {
        return false
    }
    return true
}
