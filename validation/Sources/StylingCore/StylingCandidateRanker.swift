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
    // Diagnostic comparisons can retain individual inventory variants. The
    // user-facing planner selects distinct outfits before the result limit.
    var distinctOutfits = false
    var muggyAdjustments: [String: Double] = [:]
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
        var eligible = candidates.filter {
            guard let evaluation = evaluationByID[$0.id] else { return false }
            return evaluation.isEligible && !request.excludedOutfitSignatures.contains($0.signature)
        }
        // Resolve mobility before deciding whether a fresh foundation can
        // displace the last practical variant of a skipped outfit.
        // Don't fill an extra slot with a known riding limitation. Keep the
        // evaluated fallback when every viable outfit has the limitation.
        if distinctOutfits {
            let unrestricted = eligible.filter { candidate in
                evaluationByID[candidate.id]?.dimensionScores.contains {
                    // Reserve this fallback gate for dragging hems. A heel
                    // affects the weighted score, never removes a different outfit.
                    $0.dimension == .practicality &&
                        $0.score <= StylingRuleEvaluator.practicalityBaseline - StylingRuleEvaluator.draggingHemPenalty
                } != true
            }
            if !unrestricted.isEmpty { eligible = unrestricted }
        }
        let identity = StylingClothingIdentity(rolesByID: rolesByID)
        let skipped = identity.skipped(in: request)
        var seen = Set<String>()
        var fresh = Set<String>()
        var materialVariants = Set<String>()
        let priorClothing = distinctOutfits && !garmentsByID.isEmpty ? skipped.map { Array($0) } : []
        if !skipped.isEmpty {
            for candidate in eligible {
                guard let body = identity.clothing(candidate.garmentIDs) else { continue }
                let change = skipped.contains(body) ? Difference.none : difference(from: priorClothing, to: candidate.garmentIDs)
                if change == .none {
                    seen.insert(candidate.id)
                    continue
                }
                // A different fabric is a usable fallback, never an exclusion.
                if change == .materialOnly { materialVariants.insert(candidate.id) }
                if evaluationByID[candidate.id]?.findings.contains(where: { $0.severity == .soft }) == false {
                    fresh.insert(candidate.id)
                }
            }
        }
        // Keep the existing fallback if there is no wearable alternative.
        // Once there is one, don't refill the slate with variants of a skipped outfit.
        var remaining = distinctOutfits && !fresh.isEmpty ? eligible.filter { !seen.contains($0.id) } : eligible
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
                    if !muggyAdjustments.isEmpty {
                        let left = lhs.garmentIDs.reduce(0.0) { $0 + (muggyAdjustments[$1] ?? 0) }
                        let right = rhs.garmentIDs.reduce(0.0) { $0 + (muggyAdjustments[$1] ?? 0) }
                        if left != right { return left > right }
                    }
                    // Never move a flagged alternative ahead of a wearable swap for novelty.
                    if !priorClothing.isEmpty && fresh.contains(lhs.id) != fresh.contains(rhs.id) {
                        return fresh.contains(rhs.id)
                    }
                    // At equal quality and comfort, show a new cut, color or layer
                    // before another fabric variant of a skipped or selected look.
                    if materialVariants.contains(lhs.id) != materialVariants.contains(rhs.id) {
                        return materialVariants.contains(lhs.id)
                    }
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
            remaining.removeAll { candidate in
                if Set(candidate.garmentIDs).subtracting(reusableGarmentIDs) == chosen { return true }
                guard distinctOutfits, !garmentsByID.isEmpty else { return false }
                switch difference(next.garmentIDs, candidate.garmentIDs) {
                case .none: return true
                case .materialOnly: materialVariants.insert(candidate.id)
                case .other: break
                }
                return false
            }
        }
        return selected
    }

    enum Difference { case none, materialOnly, other }

    // Exact or indistinguishable foundations take precedence over fabric
    // variants, regardless of the order of this request's skipped signatures.
    func difference(from skipped: [[String]], to ids: [String]) -> Difference {
        var closest = Difference.other
        for prior in skipped {
            switch difference(prior, ids, requireSimilarShape: true) {
            case .none: return .none
            case .materialOnly: closest = .materialOnly
            case .other: break
            }
        }
        return closest
    }

    private func difference(_ lhs: [String], _ rhs: [String], requireSimilarShape: Bool = false) -> Difference {
        let a = lhs.compactMap { garmentsByID[$0] }
        let b = rhs.compactMap { garmentsByID[$0] }
        func known(_ value: String?) -> String? {
            guard let key = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !["", "unknown", "none", "未知", "不确定"].contains(key) else { return nil }
            return key
        }
        func changed(_ x: String?, _ y: String?) -> Bool {
            guard let x = known(x), let y = known(y) else { return false }
            return x != y
        }
        let topCount = a.filter { $0.role == .top }.count
        guard topCount == b.filter({ $0.role == .top }).count else { return .other }
        var materialChanged = false
        var shapeUnconfirmed = false
        // IDs are sorted for signatures, not for wear order. Compare both recorded
        // layers separately, but keep a lone knit comparable to any other single top.
        for (role, middle) in [(StylingGarmentRole.top, false), (.top, true), (.bottom, false),
                               (.onePiece, false), (.outerwear, false)] {
            if middle && topCount < 2 { continue }
            func matchesLayer(_ item: StylingGarment) -> Bool {
                guard item.role == role else { return false }
                return role != .top || topCount < 2 || (item.legacyTags?.contains("中间层") == true) == middle
            }
            let left = a.first(where: matchesLayer), right = b.first(where: matchesLayer)
            if (left == nil) != (right == nil) { return .other }
            guard let x = left, let y = right, x.id != y.id else { continue }
            // The editor stores Oversize as loose + oversize. Older records may
            // only have the extreme. Compare the same cut used by style scoring.
            let cutChanged: Bool
            if let l = x.recordedFitTag, let r = y.recordedFitTag {
                cutChanged = changed(l, r)
            } else {
                cutChanged = changed(x.fit, y.fit)
            }
            if changed(x.silhouette, y.silhouette) || cutChanged
                || changed(x.length, y.length) { return .other }
            // A skipped look is not evidence against a different garment with
            // unknown cut or color. Only qualify documented near-matches.
            if requireSimilarShape {
                func matches(_ a: String?, _ b: String?) -> Bool {
                    guard let value = known(a) else { return false }
                    return value == known(b)
                }
                let sameShape = matches(x.silhouette, y.silhouette)
                    || matches(x.recordedFitTag ?? x.fit, y.recordedFitTag ?? y.fit)
                if !sameShape || !matches(x.colorFamily, y.colorFamily) {
                    shapeUnconfirmed = true
                }
            }
            if changed(x.materialFeel, y.materialFeel)
                || changed(x.materialStructureGroup, y.materialStructureGroup)
                || changed(x.fabric, y.fabric) { materialChanged = true }
            if changed(x.colorFamily, y.colorFamily) {
                guard let l = known(x.colorHex), let r = known(y.colorHex) else { return .other }
                if l.drop(while: { $0 == "#" }) != r.drop(while: { $0 == "#" }) { return .other }
            }
        }
        if !materialChanged { return .none }
        return shapeUnconfirmed ? .other : .materialOnly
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
                  styleLabelKey(look.styleDirection) == styleLabelKey(base.styleDirection), look.expression == base.expression,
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
        // Once physical differences are required, don't give a weaker look
        // another advantage merely for different IDs or a different label.
        if distinctOutfits { return base }
        let similarityPenalty = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }
            .max().map { $0 * overlapPenalty * 100 } ?? 0
        let sameDirectionPenalty = selected.contains { styleLabelKey($0.styleDirection) == styleLabelKey(candidate.styleDirection) } ? 4.0 : 0.0
        return base - similarityPenalty - sameDirectionPenalty
    }

    private func overlapRatio(_ lhs: [String], _ rhs: [String]) -> Double {
        let a = Set(lhs).subtracting(reusableGarmentIDs)
        let b = Set(rhs).subtracting(reusableGarmentIDs)
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(max(1, a.union(b).count))
    }
}
