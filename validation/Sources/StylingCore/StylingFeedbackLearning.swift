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

    private struct DetailKey: Hashable, Comparable {
        let attribute: String
        let identifier: String

        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.attribute != rhs.attribute { return lhs.attribute < rhs.attribute }
            return lhs.identifier < rhs.identifier
        }
    }

    private struct DetailSample {
        let key: DetailKey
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
        var normalizedConfiguration = configuration
        if !normalizedConfiguration.minimumEvidenceWeight.isFinite || normalizedConfiguration.minimumEvidenceWeight < 0 {
            normalizedConfiguration.minimumEvidenceWeight = 0.05
        }
        if !normalizedConfiguration.duplicateWindow.isFinite || normalizedConfiguration.duplicateWindow < 0 {
            normalizedConfiguration.duplicateWindow = 3
        }
        let finiteEvents = events.filter { event in
            let isFinite = event.occurredAt.timeIntervalSinceReferenceDate.isFinite
            if !isFinite { result.ignoredEventCount += 1 }
            return isFinite
        }
        guard !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let scene, !scene.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            result.ignoredEventCount = events.count
            return result
        }

        let sorted = finiteEvents.sorted {
            if $0.occurredAt != $1.occurredAt { return $0.occurredAt < $1.occurredAt }
            return $0.feedbackID < $1.feedbackID
        }
        var deduplicator = StylingFeedbackDeduplicator()
        for event in sorted {
            guard event.hasValidIdentity, event.userID == userID, !event.isReverted,
                  event.context.occasion == scene, event.isEligibleForPreferenceLearning,
                  event.confidence.isFinite, (0...1).contains(event.confidence),
                  event.occurredAt <= asOf else {
                result.ignoredEventCount += 1
                continue
            }
            let ageDays = asOf.timeIntervalSince(event.occurredAt) / 86_400
            let decay = normalizedConfiguration.decay(ageDays: ageDays)
            guard decay >= normalizedConfiguration.minimumEvidenceWeight else {
                result.ignoredEventCount += 1
                continue
            }
            guard deduplicator.insertIfUnique(event, within: normalizedConfiguration.duplicateWindow) else {
                result.ignoredEventCount += 1
                continue
            }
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
                  let identifier = record.target.identifier else { return nil }
            let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return nil }
            return Sample(key: key, signal: record.preferenceSignal, decay: record.decay)
        }
        let detailSamples = result.records.compactMap { record -> DetailSample? in
            guard record.target.level == .detail,
                  let identifier = record.target.identifier,
                  let rawAttribute = record.target.attribute else { return nil }
            let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            let attribute = rawAttribute.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, !attribute.isEmpty else { return nil }
            return DetailSample(key: DetailKey(attribute: attribute, identifier: key), signal: record.preferenceSignal, decay: record.decay)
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

        func aggregateDetails(_ samples: [DetailSample]) -> [DetailKey: Double] {
            let grouped = Dictionary(grouping: samples, by: \.key)
            var values: [DetailKey: Double] = [:]
            for key in grouped.keys.sorted() {
                guard let group = grouped[key], !group.isEmpty else { continue }
                let denominator = group.reduce(0.0) { $0 + $1.decay }
                guard denominator > 0 else { continue }
                values[key] = zip(group, group.map(\.decay))
                    .reduce(0.0) { $0 + $1.0.signal * $1.1 } / denominator
            }
            return values
        }
        let styles = aggregate(styleSamples)
        result.positiveStyles = styles.filter { $0.value >= 0.2 }
        result.negativeStyles = styles.filter { $0.value <= -0.2 }.mapValues { abs($0) }
        let details = aggregateDetails(detailSamples)
        let colors = Dictionary(uniqueKeysWithValues: details.filter { $0.key.attribute == "color" }.map { ($0.key.identifier, $0.value) })
        result.positiveColors = colors.filter { $0.value >= 0.2 }
        result.negativeColors = colors.filter { $0.value <= -0.2 }.mapValues { abs($0) }
        for category in ["texture", "fit", "material"] {
            let values = Dictionary(uniqueKeysWithValues: details.filter { $0.key.attribute == category }.map { ($0.key.identifier, $0.value) })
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

private struct StylingFeedbackEvaluationGroupKey: Hashable {
    let dimension: StylingScoreDimension
    let level: StylingFeedbackTargetLevel
    let identifier: String?
    let attribute: String?

    init(dimension: StylingScoreDimension, target: StylingFeedbackTarget) {
        self.dimension = dimension
        self.level = target.level
        self.identifier = target.identifier
        self.attribute = target.attribute
    }

    func precedes(_ other: Self) -> Bool {
        if dimension.rawValue != other.dimension.rawValue {
            return dimension.rawValue < other.dimension.rawValue
        }
        if level.rawValue != other.level.rawValue {
            return level.rawValue < other.level.rawValue
        }
        if identifier != other.identifier {
            return Self.optionalStringPrecedes(identifier, other.identifier)
        }
        if attribute != other.attribute {
            return Self.optionalStringPrecedes(attribute, other.attribute)
        }
        return false
    }

    private static func optionalStringPrecedes(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil), (.some, nil):
            return false
        case (nil, .some):
            return true
        case let (.some(left), .some(right)):
            return left < right
        }
    }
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
            guard record.scene == scene,
                  record.confidence > 0, record.confidence.isFinite, record.confidence <= 1,
                  record.decay.isFinite, (0...1).contains(record.decay), record.decay > 0,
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
                guard record.candidateID == candidate.id,
                      record.outfitSignature == candidate.signature,
                      Set(record.garmentIDs).count == record.garmentIDs.count,
                      Set(record.garmentIDs) == selectedIDs else { return nil }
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
        let orderedMatched = matched.sorted { lhs, rhs in
            if lhs.0.feedbackID != rhs.0.feedbackID {
                return lhs.0.feedbackID < rhs.0.feedbackID
            }
            let lhsKey = StylingFeedbackEvaluationGroupKey(dimension: lhs.1, target: lhs.0.target)
            let rhsKey = StylingFeedbackEvaluationGroupKey(dimension: rhs.1, target: rhs.0.target)
            return lhsKey.precedes(rhsKey)
        }
        let grouped = Dictionary(grouping: orderedMatched, by: { entry in
            StylingFeedbackEvaluationGroupKey(dimension: entry.1, target: entry.0.target)
        })
        let groupKeys = grouped.keys.sorted { $0.precedes($1) }
        var evidence: [StylingFeedbackEvaluationEvidence] = []

        for groupKey in groupKeys {
            guard let items = grouped[groupKey], let firstItem = items.first else { continue }
            let dimension = firstItem.1
            let target = firstItem.0.target

            var totalWeight = 0.0
            var weightedSignal = 0.0
            var confidenceTotal = 0.0
            var newest = Date.distantPast
            var feedbackIDs: [String] = []

            for (record, _) in items {
                let weight = record.decay * record.confidence
                totalWeight += weight
                weightedSignal += record.effectiveSignal * record.confidence
                confidenceTotal += weight
                if record.occurredAt > newest { newest = record.occurredAt }
                feedbackIDs.append(record.feedbackID)
            }

            guard totalWeight > 0 else { continue }
            let mean = weightedSignal / totalWeight
            guard mean.isFinite, abs(mean) >= 0.05 else { continue }

            let delta = min(1.5, max(-1.5, mean * 1.5))
            let confidence = min(1, max(0, confidenceTotal / Double(items.count)))
            let ids = feedbackIDs.sorted()

            let item = StylingFeedbackEvaluationEvidence(
                id: Self.stableEvidenceID(dimension: dimension, target: target, feedbackIDs: ids),
                feedbackIDs: ids,
                target: target,
                dimension: dimension,
                scene: scene,
                occurredAt: newest,
                confidence: confidence,
                scoreDelta: delta,
                explanation: "用户反馈作为独立软证据参与\(dimension.rawValue)评价（\(ids.count)条有效、去重且经时间衰减的记录）；不覆盖规则或硬约束。"
            )
            evidence.append(item)
        }

        return evidence
    }
    private static func stableEvidenceID(dimension: StylingScoreDimension, target: StylingFeedbackTarget, feedbackIDs: [String]) -> String {
        func component(_ value: String?) -> String { guard let value else { return "N" }; return "S\(value.utf8.count):\(value)" }
        let fields = [component(dimension.rawValue), component(target.level.rawValue), component(target.identifier), component(target.attribute), "C\(feedbackIDs.count)"] + feedbackIDs.sorted().map(component)
        return "feedback-v2-" + fields.joined()
    }
}

private func normalizedFeedback(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

private func feedbackAttributeMatches(_ garment: StylingGarment, attribute: String, value: String) -> Bool {
    let observed: String?
    switch attribute {
    case "color", "colorfamily": observed = garment.colorFamily
    case "fit": observed = garment.fit
    case "silhouette", "proportion": observed = garment.silhouette
    case "material", "fabric": observed = garment.fabric
    case "texture": observed = garment.materialFeel
    default: return false
    }
    guard let observed, normalizedFeedback(observed) == normalizedFeedback(value) else { return false }
    switch attribute {
    case "color", "colorfamily":
        return StylingAttributeConfirmation.isConfirmed("color", aliases: ["colorName", "colorFamily"], for: garment)
    case "fit":
        return StylingAttributeConfirmation.isConfirmed("fit", for: garment)
    case "silhouette", "proportion":
        return StylingAttributeConfirmation.isConfirmed("silhouette", for: garment)
    case "material", "fabric":
        return StylingAttributeConfirmation.isConfirmed("fabric", for: garment)
    case "texture":
        return StylingAttributeConfirmation.isConfirmed("materialFeel", for: garment)
    default:
        return false
    }
}
