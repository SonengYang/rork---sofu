import Foundation

/// Runs the existing deterministic styling engine once per travel day, then
/// aggregates its already-ranked results into a deduplicated packing list.
struct TravelPackingPlanner: Sendable {
    var engine: StylingEngine

    init(engine: StylingEngine = StylingEngine()) {
        self.engine = engine
    }

    static func reasonEvidenceApplies(_ reason: StylingReasonEvidence, to garmentID: String) -> Bool {
        if let evidenceGarmentIDs = reason.evidenceGarmentIDs {
            return evidenceGarmentIDs.contains(garmentID)
        }
        return reason.supportingGarmentIDs.contains(garmentID)
    }

    private struct AccumulatedItem {
        var garment: StylingGarment
        var primaryDays: Set<Int> = []
        var alternativeDays: Set<Int> = []
        var evidenceReferences: [String: TravelPackingEvidenceReference] = [:]
    }

    func plan(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile? = nil,
        principles: [StylePrinciple] = [],
        request: TravelPackingRequest,
        accessoryAssessments: [AccessoryInventoryAssessment] = []
    ) async throws -> TravelPackingResult {
        try validate(request)
        let orderedDays = request.dailyPlans.sorted { $0.dayNumber < $1.dayNumber }

        var garmentsByID: [String: StylingGarment] = [:]
        for garment in garments {
            guard garmentsByID[garment.id] == nil else {
                throw TravelPackingPlannerError.duplicateGarmentID(garment.id)
            }
            garmentsByID[garment.id] = garment
        }

        var dayResults: [TravelPackingDayResult] = []
        dayResults.reserveCapacity(request.tripDays)
        var accumulated: [String: AccumulatedItem] = [:]

        for day in orderedDays {
            var dailyRequest = request.requestTemplate
            dailyRequest.requestID = "\(request.requestTemplate.requestID)-travel-day-\(day.dayNumber)"
            dailyRequest.requestedLookCount = request.requestedLookCountPerDay
            dailyRequest.lifestyle.weather = day.weather
            dailyRequest.lifestyle.occasion = day.occasion?.category.map {
                $0 == .unknown ? "unknown" : $0.rawValue
            } ?? "unknown"
            if let venueCategory = day.venue?.category, venueCategory != .unknown {
                dailyRequest.lifestyle.venue = venueCategory.rawValue
            } else {
                dailyRequest.lifestyle.venue = nil
            }
            dailyRequest.lifestyle.commuteMode = day.travel?.commuteMode ?? .unknown
            dailyRequest.lifestyle.activityLevel = day.travel?.activityLevel ?? .unknown
            dailyRequest.lifestyle.expectedOutdoorExposureMinutes = day.travel?.expectedOutdoorExposureMinutes

            let scene = StylingSceneEnvironment(
                occasion: day.occasion ?? StylingOccasionContext(name: "unknown", category: .unknown),
                destination: request.destination,
                venue: day.venue,
                // Keep this nil so the engine consumes supplied StylingWeather
                // through its existing legacy-compatible weather path.
                weather: nil,
                season: day.season ?? StylingSeasonContext(),
                travel: day.travel ?? StylingTravelContext()
            )
            dailyRequest.sceneEnvironment = scene

            let engineResult = try await engine.recommend(
                garments: garments,
                preferences: preferences,
                body: body,
                request: dailyRequest,
                principles: principles
            )

            let candidates = engineResult.candidates
            let primary = candidates.first
            let reasons = engineResult.recommendationReasons ?? [:]
            let dayResult = TravelPackingDayResult(
                dayNumber: day.dayNumber,
                primaryCandidateID: primary?.id,
                alternativeCandidateIDs: Array(candidates.dropFirst()).map(\.id),
                candidateIDsInRankOrder: candidates.map(\.id),
                evaluations: engineResult.evaluations,
                recommendationReasons: reasons,
                primaryMissingRoles: primary?.missingRoles ?? []
            )
            dayResults.append(dayResult)

            for (index, candidate) in candidates.enumerated() {
                let isPrimary = index == 0
                for garmentID in candidate.garmentIDs {
                    guard let garment = garmentsByID[garmentID] else {
                        throw TravelPackingPlannerError.candidateReferencesUnknownGarment(garmentID)
                    }
                    var entry = accumulated[garmentID] ?? AccumulatedItem(garment: garment)
                    if isPrimary {
                        entry.primaryDays.insert(day.dayNumber)
                    } else {
                        entry.alternativeDays.insert(day.dayNumber)
                    }
                    let garmentReasons = (reasons[candidate.id] ?? []).filter {
                        Self.reasonEvidenceApplies($0, to: garmentID)
                    }
                    let sourceIDs = Array(Set(garmentReasons.flatMap { $0.sourceEvidenceIDs ?? [] })).sorted()
                    entry.evidenceReferences[candidate.id] = TravelPackingEvidenceReference(
                        candidateID: candidate.id,
                        evaluationCandidateID: candidate.id,
                        reasonSourceEvidenceIDs: sourceIDs
                    )
                    accumulated[garmentID] = entry
                }
            }
        }

        let items = accumulated.values.map { entry -> TravelPackingItem in
            let primaryDays = entry.primaryDays.sorted()
            let alternativeDays = entry.alternativeDays.sorted()
            return TravelPackingItem(
                garmentID: entry.garment.id,
                role: entry.garment.role,
                requirement: primaryDays.isEmpty ? .optional : .required,
                plannedDays: Array(entry.primaryDays.union(entry.alternativeDays)).sorted(),
                primaryDays: primaryDays,
                alternativeDays: alternativeDays,
                evidenceReferences: entry.evidenceReferences.values.sorted {
                    $0.candidateID < $1.candidateID
                }
            )
        }.sorted {
            if $0.role.rawValue != $1.role.rawValue {
                return $0.role.rawValue < $1.role.rawValue
            }
            return $0.garmentID < $1.garmentID
        }

        let groups = Dictionary(grouping: items, by: \.role)
            .keys.sorted { $0.rawValue < $1.rawValue }
            .map { role in
                TravelPackingGroup(role: role, items: items.filter { $0.role == role })
            }

        let missingHints = makeMissingHints(days: dayResults, accessoryAssessments: accessoryAssessments)
        return TravelPackingResult(
            requestID: request.requestTemplate.requestID,
            tripDays: request.tripDays,
            groups: groups,
            days: dayResults,
            missingHints: missingHints
        )
    }

    private func validate(_ request: TravelPackingRequest) throws {
        guard (1...14).contains(request.tripDays) else {
            throw TravelPackingPlannerError.invalidTripDuration(request.tripDays)
        }
        guard request.dailyPlans.count == request.tripDays else {
            throw TravelPackingPlannerError.dailyPlanCountMismatch(
                expected: request.tripDays,
                actual: request.dailyPlans.count
            )
        }
        var seenDays = Set<Int>()
        for day in request.dailyPlans {
            guard (1...request.tripDays).contains(day.dayNumber) else {
                throw TravelPackingPlannerError.invalidDayNumber(day.dayNumber)
            }
            guard seenDays.insert(day.dayNumber).inserted else {
                throw TravelPackingPlannerError.duplicateDayNumber(day.dayNumber)
            }
        }
    }

    private func makeMissingHints(
        days: [TravelPackingDayResult],
        accessoryAssessments: [AccessoryInventoryAssessment]
    ) -> [TravelPackingMissingHint] {
        var roleDays: [StylingGarmentRole: Set<Int>] = [:]
        var roleCandidates: [StylingGarmentRole: Set<String>] = [:]
        for day in days {
            guard let candidateID = day.primaryCandidateID else { continue }
            for role in day.primaryMissingRoles {
                roleDays[role, default: []].insert(day.dayNumber)
                roleCandidates[role, default: []].insert(candidateID)
            }
        }

        var hints = roleDays.keys.sorted { $0.rawValue < $1.rawValue }.map { role in
            let dayNumbers = (roleDays[role] ?? []).sorted()
            let candidateIDs = (roleCandidates[role] ?? []).sorted()
            let dayLabel = dayNumbers.map(String.init).joined(separator: "、")
            return TravelPackingMissingHint(
                id: "missing-role-\(role.rawValue)",
                role: role,
                suggestedType: nil,
                certainty: .confirmed,
                dayNumbers: dayNumbers,
                sourceCandidateIDs: candidateIDs,
                sourceEvidenceIDs: [],
                message: "第\(dayLabel)天的首选搭配标记缺少\(roleDisplayName(role))；这是搭配结构提示，不是强制穿法。"
            )
        }

        for assessment in accessoryAssessments.sorted(by: { $0.ruleID < $1.ruleID }) {
            guard assessment.state == .missing || assessment.state == .unknown else { continue }
            let classifiedKind = AccessoryInventoryClassifier.kind(forSuggestedType: assessment.suggestedType)
            let verifiedMissing = assessment.state == .missing
                && assessment.coverage.isVerifiedComplete
                && assessment.matchedKind != nil
                && classifiedKind == assessment.matchedKind
                && assessment.matchedGarmentIDs.isEmpty
                && assessment.ambiguousGarmentIDs.isEmpty
            let certainty: TravelPackingMissingCertainty = verifiedMissing ? .confirmed : .unknown
            let evidenceIDs = (
                ["accessory-rule:\(assessment.ruleID)"]
                    + assessment.coverage.evidence.compactMap(\.id).map { "accessory-coverage:\($0)" }
            ).sorted()
            hints.append(TravelPackingMissingHint(
                id: "accessory-\(assessment.ruleID)",
                role: .accessory,
                suggestedType: assessment.suggestedType,
                certainty: certainty,
                dayNumbers: [],
                sourceCandidateIDs: [],
                sourceEvidenceIDs: evidenceIDs,
                message: verifiedMissing
                    ? "已核实的配饰库存中未找到：\(assessment.suggestedType)。"
                    : "配饰库存覆盖尚未核实，暂不能判断是否缺少：\(assessment.suggestedType)。"
            ))
        }
        return hints.sorted {
            if $0.role?.rawValue != $1.role?.rawValue {
                return ($0.role?.rawValue ?? "") < ($1.role?.rawValue ?? "")
            }
            return $0.id < $1.id
        }
    }

    private func roleDisplayName(_ role: StylingGarmentRole) -> String {
        switch role {
        case .top: return "上衣"
        case .bottom: return "下装"
        case .onePiece: return "连衣/连体单品"
        case .outerwear: return "外套"
        case .shoes: return "鞋履"
        case .bag: return "包"
        case .accessory: return "配饰"
        }
    }
}
