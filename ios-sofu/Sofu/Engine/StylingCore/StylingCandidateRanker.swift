import Foundation

/// One definition of a known clothing change for search and ranking.
struct StylingClothingIdentity {
    let rolesByID: [String: StylingGarmentRole]

    // Keep locked clothing in the identity. Unknown or incomplete outfits give
    // no evidence about which clothing the user has already seen today.
    func clothing(_ ids: [String]) -> Set<String>? {
        let roles = ids.compactMap { rolesByID[$0] }
        guard roles.count == ids.count, roles.contains(.onePiece) ||
              (roles.contains(.top) && roles.contains(.bottom)) else { return nil }
        return Set(ids.filter { ![.shoes, .bag, .accessory].contains(rolesByID[$0]) })
    }

    func skipped(in request: StylingRequest) -> Set<Set<String>> {
        Set(request.excludedOutfitSignatures.compactMap {
            clothing($0.components(separatedBy: "|"))
        })
    }
}

/// Greedy multi-objective ranking with an explicit diversity penalty.
/// It avoids returning near-identical looks as the three daily recommendations.
struct StylingCandidateRanker: StylingCandidateRanking {
    var overlapPenalty: Double = 0.22
    var reusableGarmentIDs: Set<String> = []

    var garmentsByID: [String: StylingGarment] = [:]
    var rolesByID: [String: StylingGarmentRole] = [:]

    func rank(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest
    ) -> [StylingCandidate] {
        let evaluationByID = Dictionary(evaluations.map { ($0.candidateID, $0) }, uniquingKeysWith: { first, _ in first })
        let eligible = candidates.filter {
            guard let evaluation = evaluationByID[$0.id] else { return false }
            return evaluation.isEligible && !request.excludedOutfitSignatures.contains($0.signature)
        }
        let identity = StylingClothingIdentity(rolesByID: rolesByID)
        let skipped = identity.skipped(in: request)
        var seen = Set<String>()
        var fresh = Set<String>()
        if !skipped.isEmpty {
            for candidate in eligible {
                guard let body = identity.clothing(candidate.garmentIDs) else { continue }
                if skipped.contains(body) {
                    seen.insert(candidate.id)
                } else if evaluationByID[candidate.id]?.findings.contains(where: { $0.severity == .soft }) == false {
                    fresh.insert(candidate.id)
                }
            }
        }
        var remaining = eligible
        var selected: [StylingCandidate] = []

        while !remaining.isEmpty && selected.count < request.requestedLookCount {
            func ranksLower(_ lhs: StylingCandidate, _ rhs: StylingCandidate) -> Bool {
                let leftScore = adjustedScore(
                    lhs, selected: selected, evaluationByID: evaluationByID
                )
                let rightScore = adjustedScore(
                    rhs, selected: selected, evaluationByID: evaluationByID
                )
                if leftScore == rightScore {
                    // Stable tie-breaking makes identical inputs produce identical
                    // recommendation order across runs and devices.
                    return lhs.id > rhs.id
                }
                return leftScore < rightScore
            }
            guard let best = remaining.max(by: ranksLower) else { break }
            // Only displace a known repeat with a known, wearable alternative.
            // Leave scores intact and retain variants when alternatives run out.
            let preferred = seen.contains(best.id)
                ? remaining.filter { fresh.contains($0.id) }.max(by: ranksLower) ?? best
                : best
            // Resolve only the first exact tie after the skip policy. Keep the
            // comparator transitive and all later diversity calculations intact.
            let next = selected.isEmpty
                ? coldLayer(for: preferred, among: remaining, evaluations: evaluationByID,
                            seen: seen, request: request) ?? preferred
                : preferred
            selected.append(next)
            // Let every eligible variant compete before reserving one slot per
            // clothing combination. Locked items are common to all eligible looks.
            // Full signatures still govern same-day exclusions and recent history.
            let chosen = Set(next.garmentIDs).subtracting(reusableGarmentIDs)
            remaining.removeAll { Set($0.garmentIDs).subtracting(reusableGarmentIDs) == chosen }
        }
        return selected
    }

    private func coldLayer(
        for base: StylingCandidate, among candidates: [StylingCandidate],
        evaluations: [String: StylingEvaluation], seen: Set<String>, request: StylingRequest
    ) -> StylingCandidate? {
        guard let temperature = request.lifestyle.weather.feelsLikeCelsius,
              let score = evaluations[base.id],
              !base.garmentIDs.contains(where: { garmentsByID[$0]?.role == .outerwear }),
              score.findings.contains(where: { finding in
                  finding.code == "below_comfort_temperature" && finding.affectedGarmentIDs.contains {
                      garmentsByID[$0]?.role == .top || garmentsByID[$0]?.role == .onePiece
                  }
              }) else { return nil }

        let ids = Set(base.garmentIDs)
        return candidates.lazy.filter { look in
            guard look.garmentIDs.count == ids.count + 1,
                  look.styleDirection == base.styleDirection, look.expression == base.expression,
                  !seen.contains(look.id), let other = evaluations[look.id],
                  other.weightedScore == score.weightedScore, other.findings == score.findings,
                  ids.isSubset(of: look.garmentIDs),
                  let extra = look.garmentIDs.first(where: { !ids.contains($0) }),
                  let coat = garmentsByID[extra], coat.role == .outerwear,
                  // Recorded levels 4 and 5 are warm and very warm (Warmth.isThick).
                  let warmth = coat.warmthLevel, warmth >= 4,
                  let low = coat.minimumComfortTemperature,
                  let high = coat.maximumComfortTemperature else { return false }
            return Double(low) <= temperature && temperature <= Double(high)
        }.min { $0.id < $1.id }
    }

    private func adjustedScore(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate],
        evaluationByID: [String: StylingEvaluation]
    ) -> Double {
        guard let evaluation = evaluationByID[candidate.id] else { return -.infinity }
        // Recent outfits already affect the diversity dimension. Only compare
        // against looks selected within this batch here.
        let base = evaluation.weightedScore
        let similarityPenalty = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }
            .max().map { $0 * overlapPenalty * 100 } ?? 0
        let sameDirectionPenalty = selected.contains { normalized($0.styleDirection) == normalized(candidate.styleDirection) } ? 4.0 : 0.0
        return base - similarityPenalty - sameDirectionPenalty
    }

    private func overlapRatio(_ lhs: [String], _ rhs: [String]) -> Double {
        let a = Set(lhs).subtracting(reusableGarmentIDs)
        let b = Set(rhs).subtracting(reusableGarmentIDs)
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(max(1, a.union(b).count))
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
