import Foundation

/// Continuous, evidence-aware difference between two generated candidates.
/// Every score is in 0...1. A dimension with insufficient comparable evidence has
/// coverage 0 and contributes no artificial difference to the aggregate.
struct StylingDiversitySimilarity: Codable, Hashable, Sendable {
    var coreItemDifference: Double
    var styleDifference: Double
    var colorDifference: Double
    var silhouetteDifference: Double
    var materialDifference: Double
    var layeringDifference: Double
    var evidenceCoverage: Double
    var overallDifference: Double

    var hasComparableEvidence: Bool { evidenceCoverage > 0 }
}

enum StylingDiversitySimilarityCalculator {
    private struct WeightedDimension {
        var difference: Double
        var coverage: Double
    }

    private static let dimensionWeights: [(StylingDiversityDimension, Double)] = [
        (.coreGarments, 0.34),
        (.styleDirection, 0.20),
        (.color, 0.16),
        (.silhouette, 0.15),
        (.material, 0.10),
        (.layering, 0.05)
    ]

    /// Role importance is intentionally unequal: changing foundation garments or
    /// outfit structure matters more than swapping shoes or a small accessory.
    private static func roleWeight(_ role: StylingGarmentRole) -> Double {
        switch role {
        case .top, .bottom, .onePiece, .outerwear: 1.0
        case .shoes: 0.22
        case .bag: 0.16
        case .accessory: 0.08
        }
    }

    struct FeatureSnapshot: Sendable {
        let coreWeights: [String: Double]
        let styleValue: String?
        let styleConfidence: Double?
        let colorByRole: [StylingGarmentRole: [StylingDiversityEvidence]]
        let silhouetteByRole: [StylingGarmentRole: [StylingDiversityEvidence]]
        let materialByRole: [StylingGarmentRole: [StylingDiversityEvidence]]
        let layeringRoleCounts: [StylingGarmentRole: Int]
    }

    static func makeSnapshot(_ profile: StylingDiversityProfile) -> FeatureSnapshot {
        let style = groundedStyle(profile)
        return FeatureSnapshot(
            coreWeights: coreWeights(profile),
            styleValue: style?.value,
            styleConfidence: style?.confidence,
            colorByRole: groupedEvidenceByRole(profile, dimension: .color),
            silhouetteByRole: groupedEvidenceByRole(profile, dimension: .silhouette),
            materialByRole: groupedEvidenceByRole(profile, dimension: .material),
            layeringRoleCounts: roleCounts(profile)
        )
    }

    static func compare(
        _ lhs: StylingDiversityProfile,
        _ rhs: StylingDiversityProfile
    ) -> StylingDiversitySimilarity {
        compare(makeSnapshot(lhs), makeSnapshot(rhs))
    }

    static func compare(
        _ lhs: FeatureSnapshot,
        _ rhs: FeatureSnapshot
    ) -> StylingDiversitySimilarity {
        let dimensions: [StylingDiversityDimension: WeightedDimension] = [
            .coreGarments: compareCore(lhs.coreWeights, rhs.coreWeights),
            .styleDirection: compareStyle(
                lhs.styleValue, lhs.styleConfidence,
                rhs.styleValue, rhs.styleConfidence
            ),
            .color: compareAttributes(lhs.colorByRole, rhs.colorByRole, dimension: .color),
            .silhouette: compareAttributes(lhs.silhouetteByRole, rhs.silhouetteByRole, dimension: .silhouette),
            .material: compareAttributes(lhs.materialByRole, rhs.materialByRole, dimension: .material),
            .layering: compareLayering(lhs.layeringRoleCounts, rhs.layeringRoleCounts)
        ]

        let availableWeight = dimensionWeights.reduce(0.0) { partial, item in
            partial + (dimensions[item.0]?.coverage ?? 0) * item.1
        }
        let weightedDifference = dimensionWeights.reduce(0.0) { partial, item in
            partial + (dimensions[item.0]?.difference ?? 0) *
                (dimensions[item.0]?.coverage ?? 0) * item.1
        }
        let overall = availableWeight > 0 ? weightedDifference / availableWeight : 0
        let coverage = min(1, max(0, availableWeight))

        return StylingDiversitySimilarity(
            coreItemDifference: dimensions[.coreGarments]?.difference ?? 0,
            styleDifference: dimensions[.styleDirection]?.difference ?? 0,
            colorDifference: dimensions[.color]?.difference ?? 0,
            silhouetteDifference: dimensions[.silhouette]?.difference ?? 0,
            materialDifference: dimensions[.material]?.difference ?? 0,
            layeringDifference: dimensions[.layering]?.difference ?? 0,
            evidenceCoverage: coverage,
            overallDifference: min(1, max(0, overall))
        )
    }

    private static func compareCore(
        _ left: [String: Double],
        _ right: [String: Double]
    ) -> WeightedDimension {
        // A missing profile is not evidence that every garment differs.
        guard !left.isEmpty, !right.isEmpty else {
            return WeightedDimension(difference: 0, coverage: 0)
        }
        let union = Set(left.keys).union(right.keys).sorted()
        guard !union.isEmpty else { return WeightedDimension(difference: 0, coverage: 0) }
        let intersectionWeight = union.reduce(0.0) { total, id in
            total + min(left[id] ?? 0, right[id] ?? 0)
        }
        let unionWeight = union.reduce(0.0) { total, id in
            total + max(left[id] ?? 0, right[id] ?? 0)
        }
        guard unionWeight > 0 else { return WeightedDimension(difference: 0, coverage: 0) }
        return WeightedDimension(difference: 1 - intersectionWeight / unionWeight, coverage: 1)
    }

    private static func coreWeights(_ profile: StylingDiversityProfile) -> [String: Double] {
        let evidence = (profile.evidence ?? []).filter {
            $0.dimension == .coreGarments && $0.isGrounded &&
            $0.garmentID != nil && $0.garmentID == $0.originalItemID
        }
        var result: [String: Double] = [:]
        for item in evidence {
            guard let id = item.garmentID,
                  let role = StylingGarmentRole(rawValue: item.value) else { continue }
            result[id] = max(result[id] ?? 0, roleWeight(role))
        }
        return result
    }

    private static func compareStyle(
        _ leftValue: String?,
        _ leftConfidence: Double?,
        _ rightValue: String?,
        _ rightConfidence: Double?
    ) -> WeightedDimension {
        guard let leftValue, let leftConfidence,
              let rightValue, let rightConfidence else {
            return WeightedDimension(difference: 0, coverage: 0)
        }
        let difference: Double = normalized(leftValue) == normalized(rightValue) ? 0.0 : 1.0
        return WeightedDimension(
            difference: difference,
            coverage: min(leftConfidence, rightConfidence)
        )
    }

    private static func groundedStyle(_ profile: StylingDiversityProfile) -> (value: String, confidence: Double)? {
        guard let value = profile.styleDirection,
              let item = (profile.evidence ?? []).first(where: {
                  $0.dimension == .styleDirection && $0.value == value && $0.isGrounded &&
                  $0.garmentID != nil && $0.garmentID == $0.originalItemID
              }) else { return nil }
        return (value, item.confidence)
    }

    private static func compareAttributes(
        _ left: [StylingGarmentRole: [StylingDiversityEvidence]],
        _ right: [StylingGarmentRole: [StylingDiversityEvidence]],
        dimension: StylingDiversityDimension
    ) -> WeightedDimension {
        // Garments need not share IDs between candidates. Compare confirmed facts by
        // equivalent wardrobe role (top-to-top, bottom-to-bottom, etc.), not by identity.
        let commonRoles = Set(left.keys).intersection(right.keys).sorted { $0.rawValue < $1.rawValue }
        var total = 0.0
        var weight = 0.0

        for role in commonRoles {
            guard let leftFacts = left[role], let rightFacts = right[role],
                  !leftFacts.isEmpty, !rightFacts.isEmpty else { continue }
            let localDifference = attributeSetDifference(leftFacts, rightFacts, dimension: dimension)
            let confidence = min(
                leftFacts.map(\.confidence).max() ?? 0,
                rightFacts.map(\.confidence).max() ?? 0
            )
            let combinedWeight = confidence * roleWeight(role)
            guard combinedWeight > 0 else { continue }
            total += localDifference * combinedWeight
            weight += combinedWeight
        }

        guard weight > 0 else { return WeightedDimension(difference: 0, coverage: 0) }
        var difference = total / weight
        if dimension == .color,
           let relation = colorRelationshipDifference(left: left, right: right) {
            // Direct shade changes and palette contrast/relationship both matter.
            difference = difference * 0.65 + relation * 0.35
        }
        return WeightedDimension(difference: min(1, max(0, difference)), coverage: min(1, weight))
    }

    private static func colorRelationshipDifference(
        left: [StylingGarmentRole: [StylingDiversityEvidence]],
        right: [StylingGarmentRole: [StylingDiversityEvidence]]
    ) -> Double? {
        let roles = Array(Set(left.keys).intersection(right.keys)).sorted { $0.rawValue < $1.rawValue }
        guard roles.count >= 2 else { return nil }

        // Preserve every grounded color fact, including repeated colors on distinct garments.
        // Sorting by source identity and value makes pairwise relationship reduction deterministic.
        func colorsByRole(
            _ facts: [StylingGarmentRole: [StylingDiversityEvidence]]
        ) -> [StylingGarmentRole: [(garmentID: String, value: String)]] {
            var result: [StylingGarmentRole: [(garmentID: String, value: String)]] = [:]
            for role in roles {
                let colors = (facts[role] ?? []).compactMap { item -> (garmentID: String, value: String)? in
                    guard item.attribute == "color",
                          let garmentID = item.garmentID,
                          rgb(item.value) != nil else { return nil }
                    return (garmentID, item.value)
                }.sorted {
                    if $0.garmentID != $1.garmentID { return $0.garmentID < $1.garmentID }
                    return $0.value < $1.value
                }
                if !colors.isEmpty { result[role] = colors }
            }
            return result
        }

        let leftColors = colorsByRole(left)
        let rightColors = colorsByRole(right)
        let comparable = roles.filter {
            !(leftColors[$0] ?? []).isEmpty && !(rightColors[$0] ?? []).isEmpty
        }
        guard comparable.count >= 2 else { return nil }

        var differences: [Double] = []
        for first in 0..<(comparable.count - 1) {
            for second in (first + 1)..<comparable.count {
                guard let leftFirst = leftColors[comparable[first]],
                      let leftSecond = leftColors[comparable[second]],
                      let rightFirst = rightColors[comparable[first]],
                      let rightSecond = rightColors[comparable[second]] else { continue }
                let leftDistances = leftFirst.flatMap { a in
                    leftSecond.map { b in colorDistance(a.value, b.value) }
                }
                let rightDistances = rightFirst.flatMap { a in
                    rightSecond.map { b in colorDistance(a.value, b.value) }
                }
                guard !leftDistances.isEmpty, !rightDistances.isEmpty else { continue }
                let leftRelation = leftDistances.reduce(0, +) / Double(leftDistances.count)
                let rightRelation = rightDistances.reduce(0, +) / Double(rightDistances.count)
                differences.append(abs(leftRelation - rightRelation))
            }
        }
        guard !differences.isEmpty else { return nil }
        return differences.reduce(0, +) / Double(differences.count)
    }

    private static func groupedEvidenceByRole(
        _ profile: StylingDiversityProfile,
        dimension: StylingDiversityDimension
    ) -> [StylingGarmentRole: [StylingDiversityEvidence]] {
        let roleByID = resolvedLayeringRolesByGarmentID(profile)
        let facts = (profile.evidence ?? []).filter {
            $0.dimension == dimension && $0.isGrounded &&
            $0.garmentID != nil && $0.garmentID == $0.originalItemID
        }
        return Dictionary(grouping: facts.compactMap { item -> (StylingGarmentRole, StylingDiversityEvidence)? in
            guard let id = item.garmentID, let role = roleByID[id] else { return nil }
            return (role, item)
        }, by: \.0).mapValues { $0.map(\.1) }
    }

    private static func attributeSetDifference(
        _ lhs: [StylingDiversityEvidence],
        _ rhs: [StylingDiversityEvidence],
        dimension: StylingDiversityDimension
    ) -> Double {
        // Compare each attribute independently; one changed descriptor cannot be
        // counted repeatedly just because the item has several related evidence rows.
        let left = Dictionary(grouping: lhs, by: \.attribute)
        let right = Dictionary(grouping: rhs, by: \.attribute)
        let commonAttributes = Set(left.keys).intersection(right.keys).sorted()
        guard !commonAttributes.isEmpty else { return 0 }
        let differences = commonAttributes.map { attribute -> Double in
            let a = Set((left[attribute] ?? []).map { normalized($0.value) })
            let b = Set((right[attribute] ?? []).map { normalized($0.value) })
            if dimension == .color, attribute == "color" {
                return colorSetDifference(a, b)
            }
            return a == b ? 0 : 1
        }
        return differences.reduce(0, +) / Double(differences.count)
    }

    private static func colorSetDifference(_ lhs: Set<String>, _ rhs: Set<String>) -> Double {
        guard !lhs.isEmpty, !rhs.isEmpty else { return 0 }
        var best = 1.0
        for a in lhs {
            for b in rhs {
                best = min(best, colorDistance(a, b))
            }
        }
        return best
    }

    /// Approximate normalized RGB distance for hexadecimal colors. Small shade shifts
    /// remain small; large hue/value changes produce larger differences.
    private static func colorDistance(_ lhs: String, _ rhs: String) -> Double {
        guard let a = rgb(lhs), let b = rgb(rhs) else {
            return lhs == rhs ? 0 : 0.65
        }
        let dr = a.0 - b.0, dg = a.1 - b.1, db = a.2 - b.2
        return min(1, sqrt(dr * dr + dg * dg + db * db) / sqrt(3))
    }

    private static func rgb(_ value: String) -> (Double, Double, Double)? {
        var hex = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard hex.count == 6, let number = UInt32(hex, radix: 16) else { return nil }
        return (
            Double((number >> 16) & 0xFF) / 255,
            Double((number >> 8) & 0xFF) / 255,
            Double(number & 0xFF) / 255
        )
    }

    private static func compareLayering(
        _ left: [StylingGarmentRole: Int],
        _ right: [StylingGarmentRole: Int]
    ) -> WeightedDimension {
        guard !left.isEmpty, !right.isEmpty else {
            return WeightedDimension(difference: 0, coverage: 0)
        }
        let roles = Set(left.keys).union(right.keys).sorted { $0.rawValue < $1.rawValue }
        let total = roles.reduce(0.0) { sum, role in
            let a = Double(left[role] ?? 0)
            let b = Double(right[role] ?? 0)
            return sum + abs(a - b) * roleWeight(role)
        }
        let scale = roles.reduce(0.0) { $0 + max(Double(left[$1] ?? 0), Double(right[$1] ?? 0)) * roleWeight($1) }
        guard scale > 0 else { return WeightedDimension(difference: 0, coverage: 0) }
        return WeightedDimension(difference: min(1, total / scale), coverage: 1)
    }

    private static func roleCounts(_ profile: StylingDiversityProfile) -> [StylingGarmentRole: Int] {
        var result: [StylingGarmentRole: Int] = [:]
        for role in resolvedLayeringRolesByGarmentID(profile).values {
            result[role, default: 0] += 1
        }
        return result
    }

    /// Resolves each grounded source garment to its first valid layering role.
    /// Both grouped attribute evidence and role counts must share this identity contract.
    private static func resolvedLayeringRolesByGarmentID(
        _ profile: StylingDiversityProfile
    ) -> [String: StylingGarmentRole] {
        var result: [String: StylingGarmentRole] = [:]
        for item in profile.evidence ?? [] {
            guard item.dimension == .layering, item.isGrounded,
                  let id = item.garmentID, id == item.originalItemID,
                  result[id] == nil,
                  let role = StylingGarmentRole(rawValue: item.value) else { continue }
            result[id] = role
        }
        return result
    }

    private static func roleFor(
        id: String,
        lhs: StylingDiversityProfile,
        rhs: StylingDiversityProfile
    ) -> StylingGarmentRole? {
        for profile in [lhs, rhs] {
            if let record = (profile.evidence ?? []).first(where: {
                $0.dimension == .layering && $0.garmentID == id && $0.isGrounded
            }), let role = StylingGarmentRole(rawValue: record.value) {
                return role
            }
        }
        return nil
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
