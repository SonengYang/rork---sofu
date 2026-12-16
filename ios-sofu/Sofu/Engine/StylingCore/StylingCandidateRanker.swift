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
            let next = seen.contains(best.id)
                ? remaining.filter { fresh.contains($0.id) }.max(by: ranksLower) ?? best
                : best
            selected.append(next)
            // Let every eligible variant compete before reserving one slot per
            // clothing combination. Locked items are common to all eligible looks.
            // Full signatures still govern same-day exclusions and recent history.
            let chosen = Set(next.garmentIDs).subtracting(reusableGarmentIDs)
            remaining.removeAll { Set($0.garmentIDs).subtracting(reusableGarmentIDs) == chosen }
        }
        return selected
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
