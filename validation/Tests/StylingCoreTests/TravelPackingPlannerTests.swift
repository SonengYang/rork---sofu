import Foundation
import Testing
@testable import StylingCore

struct TravelPackingPlannerTests {
    private struct FixedCandidateGenerator: StylingCandidateGenerating {
        var candidates: [StylingCandidate]

        func generate(
            garments: [StylingGarment],
            preferences: StylingPreferenceProfile,
            body: BodyProportionProfile?,
            request: StylingRequest,
            principles: [StylePrinciple]
        ) async throws -> [StylingCandidate] {
            candidates
        }
    }

    private struct FixedCandidateRanker: StylingCandidateRanking {
        var orderedIDs: [String]

        func rank(
            _ candidates: [StylingCandidate],
            evaluations: [StylingEvaluation],
            request: StylingRequest,
            weights: StylingWeights
        ) -> [StylingCandidate] {
            let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return orderedIDs.compactMap { byID[$0] }
        }
    }

    private func day(
        _ number: Int,
        occasion: StylingOccasionContext? = nil,
        weather: StylingWeather = StylingWeather(),
        travel: StylingTravelContext? = nil
    ) -> TravelPackingDayInput {
        TravelPackingDayInput(dayNumber: number, occasion: occasion, weather: weather, travel: travel)
    }

    private func basicWardrobe() -> [StylingGarment] {
        [
            StylingGarment(id: "top-a", name: "上衣A", role: .top, formality: 2, minimumComfortTemperature: 5),
            StylingGarment(id: "bottom-a", name: "下装A", role: .bottom, formality: 2),
            StylingGarment(id: "shoes-a", name: "鞋履A", role: .shoes, formality: 2)
        ]
    }

    private func request(
        days: Int,
        plans: [TravelPackingDayInput],
        requestID: String = "travel-test",
        lookCount: Int = 3
    ) -> TravelPackingRequest {
        TravelPackingRequest(
            tripDays: days,
            dailyPlans: plans,
            requestTemplate: StylingRequest(requestID: requestID),
            requestedLookCountPerDay: lookCount
        )
    }

    private func fixedEngine() -> StylingEngine {
        let candidates = [
            StylingCandidate(id: "primary-look", garmentIDs: ["top-a", "bottom-a", "shoes-a"], styleDirection: "日常"),
            StylingCandidate(id: "alternative-look", garmentIDs: ["top-b", "bottom-a", "shoes-a"], styleDirection: "通勤")
        ]
        return StylingEngine(
            generator: FixedCandidateGenerator(candidates: candidates),
            ranker: FixedCandidateRanker(orderedIDs: ["primary-look", "alternative-look"])
        )
    }

    private func allItems(_ result: TravelPackingResult) -> [TravelPackingItem] {
        result.groups.flatMap(\.items)
    }

    @Test func decodingClampsRequestedLookCountPerDayToOneThroughFive() throws {
        let baseRequest = request(days: 1, plans: [day(1)])
        let encoded = try JSONEncoder().encode(baseRequest)
        let original = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]

        var belowRange = original
        belowRange["requestedLookCountPerDay"] = -4
        let belowData = try JSONSerialization.data(withJSONObject: belowRange)
        let below = try JSONDecoder().decode(TravelPackingRequest.self, from: belowData)
        #expect(below.requestedLookCountPerDay == 1)

        var aboveRange = original
        aboveRange["requestedLookCountPerDay"] = 99
        let aboveData = try JSONSerialization.data(withJSONObject: aboveRange)
        let above = try JSONDecoder().decode(TravelPackingRequest.self, from: aboveData)
        #expect(above.requestedLookCountPerDay == 5)
    }

    @Test func rejectsTripDurationOutsideOneToFourteenDays() async {
        for days in [0, -1, 15] {
            do {
                _ = try await TravelPackingPlanner().plan(
                    garments: basicWardrobe(),
                    preferences: StylingPreferenceProfile(),
                    request: request(days: days, plans: [])
                )
                Issue.record("Expected invalid trip duration to be rejected: \(days)")
            } catch let error as TravelPackingPlannerError {
                #expect(error == .invalidTripDuration(days))
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }

    @Test func requiresExactlyOneDailyPlanForEveryTripDay() async {
        do {
            _ = try await TravelPackingPlanner().plan(
                garments: basicWardrobe(),
                preferences: StylingPreferenceProfile(),
                request: request(days: 2, plans: [day(1)])
            )
            Issue.record("Expected daily plan count mismatch")
        } catch let error as TravelPackingPlannerError {
            #expect(error == .dailyPlanCountMismatch(expected: 2, actual: 1))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func rejectsOutOfRangeAndDuplicateDayNumbers() async {
        do {
            _ = try await TravelPackingPlanner().plan(
                garments: basicWardrobe(),
                preferences: StylingPreferenceProfile(),
                request: request(days: 1, plans: [day(2)])
            )
            Issue.record("Expected invalid day number")
        } catch let error as TravelPackingPlannerError {
            #expect(error == .invalidDayNumber(2))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try await TravelPackingPlanner().plan(
                garments: basicWardrobe(),
                preferences: StylingPreferenceProfile(),
                request: request(days: 2, plans: [day(1), day(1)])
            )
            Issue.record("Expected duplicate day number")
        } catch let error as TravelPackingPlannerError {
            #expect(error == .duplicateDayNumber(1))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func reusesGarmentsAcrossDaysWithoutDuplicatePackingEntries() async throws {
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 3, plans: [day(3), day(1), day(2)], lookCount: 1)
        )
        let items = allItems(result)
        #expect(result.days.map(\.dayNumber) == [1, 2, 3])
        #expect(Set(items.map(\.garmentID)).count == items.count)
        #expect(items.map(\.garmentID).sorted() == ["bottom-a", "shoes-a", "top-a"])
        #expect(items.allSatisfy { $0.plannedDays == [1, 2, 3] })
        #expect(items.allSatisfy { $0.requirement == .required })
    }

    @Test func primaryCandidateItemsAreRequiredAndAlternativeOnlyItemsAreOptional() async throws {
        let wardrobe = basicWardrobe() + [
            StylingGarment(id: "top-b", name: "上衣A", role: .top, formality: 3)
        ]
        let result = try await TravelPackingPlanner(engine: fixedEngine()).plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)])
        )
        let items = allItems(result)
        let requiredIDs = Set(items.filter { $0.requirement == .required }.map(\.garmentID))
        let optionalIDs = Set(items.filter { $0.requirement == .optional }.map(\.garmentID))
        #expect(requiredIDs == ["top-a", "bottom-a", "shoes-a"])
        #expect(optionalIDs == ["top-b"])
        #expect(items.first { $0.garmentID == "top-b" }?.alternativeDays == [1])
        #expect(items.filter { $0.garmentID == "top-a" || $0.garmentID == "top-b" }.count == 2)
        #expect(items.first { $0.garmentID == "top-a" }?.requirement == .required)
    }

    @Test func garmentUsedByPrimaryAndAlternativeAcrossDaysIsRequiredAndDeduplicated() async throws {
        let wardrobe = basicWardrobe() + [
            StylingGarment(id: "top-b", name: "上衣B", role: .top, formality: 3)
        ]
        let result = try await TravelPackingPlanner(engine: fixedEngine()).plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            request: request(days: 2, plans: [day(1), day(2)])
        )
        let items = allItems(result)
        let sharedBottom = items.first { $0.garmentID == "bottom-a" }
        let optionalTop = items.first { $0.garmentID == "top-b" }
        #expect(sharedBottom?.requirement == .required)
        #expect(sharedBottom?.primaryDays == [1, 2])
        #expect(sharedBottom?.alternativeDays == [1, 2])
        #expect(optionalTop?.requirement == .optional)
        #expect(optionalTop?.plannedDays == [1, 2])
        #expect(items.filter { $0.garmentID == "bottom-a" }.count == 1)
    }

    @Test func groupsAndItemsHaveStableCategoryThenGarmentIDOrder() async throws {
        let wardrobe = basicWardrobe() + [
            StylingGarment(id: "top-z", name: "同名", role: .top),
            StylingGarment(id: "top-a2", name: "同名", role: .top)
        ]
        let result = try await TravelPackingPlanner().plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)], lookCount: 5)
        )
        let items = allItems(result)
        #expect(result.groups.map { $0.role.rawValue } == result.groups.map { $0.role.rawValue }.sorted())
        for group in result.groups {
            #expect(group.items.map(\.garmentID) == group.items.map(\.garmentID).sorted())
        }
        #expect(Set(items.map(\.garmentID)).count == items.count)
    }

    @Test func weatherChangesExistingEvaluationWithoutCreatingHardExclusions() async throws {
        let cold = day(1, weather: StylingWeather(feelsLikeCelsius: -5))
        let mild = day(2, weather: StylingWeather(feelsLikeCelsius: 20))
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 2, plans: [cold, mild], lookCount: 1)
        )
        let coldScore = result.days[0].evaluations.first?.dimensionScores.first { $0.dimension == .lifestyleFit }?.score
        let mildScore = result.days[1].evaluations.first?.dimensionScores.first { $0.dimension == .lifestyleFit }?.score
        #expect(coldScore != nil)
        #expect(mildScore != nil)
        #expect(coldScore! < mildScore!)
        #expect(result.days.allSatisfy { $0.evaluations.allSatisfy { !$0.hasHardViolation } })
    }

    @Test func explicitOccasionCategoryChangesSoftEvaluationWithoutParsingDisplayText() async throws {
        let everyday = day(1, occasion: StylingOccasionContext(name: "任意自由文本", category: .everyday))
        let formal = day(2, occasion: StylingOccasionContext(name: "另一段自由文本", category: .businessFormal))
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 2, plans: [everyday, formal], lookCount: 1)
        )
        let everydayScore = result.days[0].evaluations.first?.dimensionScores.first { $0.dimension == .occasionFit }?.score
        let formalScore = result.days[1].evaluations.first?.dimensionScores.first { $0.dimension == .occasionFit }?.score
        #expect(everydayScore != nil)
        #expect(formalScore != nil)
        #expect(everydayScore != formalScore)
        #expect(result.days.allSatisfy { $0.evaluations.allSatisfy { !$0.hasHardViolation } })
    }

    @Test func missingOccasionAndTravelRemainUnknownAndNeutral() async throws {
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)])
        )
        let occasionScore = result.days[0].evaluations.first?.dimensionScores.first { $0.dimension == .occasionFit }
        let practicalityScore = result.days[0].evaluations.first?.dimensionScores.first { $0.dimension == .practicality }
        #expect(occasionScore?.score == 75)
        #expect(occasionScore?.confidence == 0.25)
        #expect(practicalityScore?.confidence == 0.35)
    }

    @Test func missingRolesComeOnlyFromPrimaryCandidateAndRemainAdvisory() async throws {
        let wardrobe = basicWardrobe().filter { $0.role != .shoes }
        let result = try await TravelPackingPlanner().plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)], lookCount: 3)
        )
        #expect(result.missingHints.contains { $0.role == .shoes && $0.certainty == .confirmed })
        #expect(result.missingHints.allSatisfy { $0.sourceCandidateIDs == (result.days[0].primaryCandidateID.map { [$0] } ?? []) })
        #expect(result.days[0].evaluations.allSatisfy { !$0.hasHardViolation })
    }

    @Test func emptyWardrobeProducesEmptyPackingListWithoutInventingMissingRoles() async throws {
        let result = try await TravelPackingPlanner().plan(
            garments: [],
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)])
        )
        #expect(result.groups.isEmpty)
        #expect(result.days.count == 1)
        #expect(result.days[0].primaryCandidateID == nil)
        #expect(result.missingHints.isEmpty)
    }

    @Test func excludesUnownedUnavailableMutedAndExplicitlyExcludedGarments() async throws {
        let wardrobe = [
            StylingGarment(id: "top-owned", name: "排除上衣", role: .top),
            StylingGarment(id: "top-valid", name: "可用上衣", role: .top),
            StylingGarment(id: "bottom-owned", name: "可用下装", role: .bottom),
            StylingGarment(id: "shoes-wishlist", name: "心愿鞋", role: .shoes, isOwned: false, isWishlistEntry: true),
            StylingGarment(id: "shoes-dirty", name: "脏鞋", role: .shoes, availability: .dirty),
            StylingGarment(id: "shoes-washing", name: "洗护鞋", role: .shoes, availability: .washing),
            StylingGarment(id: "shoes-stored", name: "收纳鞋", role: .shoes, availability: .stored),
            StylingGarment(id: "shoes-muted", name: "静音鞋", role: .shoes, isMutedByUser: true)
        ]
        var template = StylingRequest(requestID: "filter-test")
        template.excludedGarmentIDs = ["top-owned"]
        let result = try await TravelPackingPlanner().plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            request: TravelPackingRequest(
                tripDays: 1,
                dailyPlans: [day(1)],
                requestTemplate: template,
                requestedLookCountPerDay: 5
            )
        )
        #expect(allItems(result).contains { $0.garmentID == "top-valid" })
        #expect(allItems(result).allSatisfy {
            !["shoes-wishlist", "shoes-dirty", "shoes-washing", "shoes-stored", "shoes-muted", "top-owned"].contains($0.garmentID)
        })
    }

    @Test func explicitAvoidanceRemainsAnExistingHardBoundary() async throws {
        let preferences = StylingPreferenceProfile(explicitlyAvoidedGarmentIDs: ["top-a"])
        let wardrobe = basicWardrobe() + [StylingGarment(id: "top-b", name: "备用上衣", role: .top)]
        let result = try await TravelPackingPlanner().plan(
            garments: wardrobe,
            preferences: preferences,
            request: TravelPackingRequest(tripDays: 1, dailyPlans: [day(1)])
        )
        #expect(allItems(result).contains { $0.garmentID == "top-b" })
        #expect(allItems(result).allSatisfy { $0.garmentID != "top-a" })
    }

    @Test func preferredStyleRemainsSoftAndDoesNotRemoveEligibleCandidates() async throws {
        let result = try await TravelPackingPlanner(engine: fixedEngine()).plan(
            garments: basicWardrobe() + [StylingGarment(id: "top-b", name: "上衣B", role: .top)],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["通勤"]),
            request: request(days: 1, plans: [day(1)])
        )
        #expect(result.days[0].candidateIDsInRankOrder == ["primary-look", "alternative-look"])
        #expect(result.days[0].evaluations.allSatisfy { !$0.hasHardViolation })
    }

    @Test func missingWeatherDoesNotInferGarmentTemperatureSuitability() async throws {
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1, weather: StylingWeather())], lookCount: 1)
        )
        let score = result.days[0].evaluations.first?.dimensionScores.first { $0.dimension == .lifestyleFit }
        #expect(score?.score == 88)
        #expect(result.days[0].evaluations.first?.findings.allSatisfy { $0.severity != .hard } == true)
    }

    @Test func itemEvidenceReferencesOriginalCandidateAndReasonSources() async throws {
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)])
        )
        let candidateIDs = Set(result.days[0].candidateIDsInRankOrder)
        #expect(allItems(result).allSatisfy { item in
            item.evidenceReferences.allSatisfy {
                candidateIDs.contains($0.candidateID) && $0.candidateID == $0.evaluationCandidateID
            }
        })
        #expect(result.days[0].recommendationReasons.keys.allSatisfy { candidateIDs.contains($0) })
    }

    @Test func duplicateGarmentIdentityIsRejectedInsteadOfMergedByName() async {
        let wardrobe = [
            StylingGarment(id: "same-id", name: "上衣A", role: .top),
            StylingGarment(id: "same-id", name: "上衣B", role: .top),
            StylingGarment(id: "bottom", name: "下装", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        do {
            _ = try await TravelPackingPlanner().plan(
                garments: wardrobe,
                preferences: StylingPreferenceProfile(),
                request: request(days: 1, plans: [day(1)])
            )
            Issue.record("Expected duplicate source identity to be rejected")
        } catch let error as TravelPackingPlannerError {
            #expect(error == .duplicateGarmentID("same-id"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func fourteenDayTripProducesFourteenOrderedDayResults() async throws {
        let plans = (1...14).reversed().map { day($0) }
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 14, plans: plans, lookCount: 1)
        )
        #expect(result.days.map(\.dayNumber) == Array(1...14))
        #expect(allItems(result).allSatisfy { $0.plannedDays == Array(1...14) })
    }

    @Test func accessoryUnknownCoverageNeverClaimsMissing() async throws {
        let assessment = AccessoryInventoryAssessment(
            ruleID: "travel-scarf",
            suggestedType: "围巾",
            matchedKind: .scarf,
            state: .unknown,
            triggerCondition: ["season": "winter"],
            ruleProvenance: KnowledgeProvenance(source: "synthetic-test", reference: "fixture://travel-scarf"),
            coverage: AccessoryInventoryCoverage(state: .unknown, scope: "旅行配饰", evidence: [])
        )
        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)]),
            accessoryAssessments: [assessment]
        )
        let hint = result.missingHints.first { $0.id == "accessory-travel-scarf" }
        #expect(hint?.certainty == .unknown)
        #expect(hint?.message.contains("暂不能判断是否缺少") == true)
    }

    @Test func accessoryMissingCertaintyRejectsAmbiguousGarments() async throws {
        let assessment = AccessoryInventoryAssessment(
            ruleID: "travel-scarf",
            suggestedType: "围巾",
            matchedKind: .scarf,
            state: .missing,
            matchedGarmentIDs: [],
            ambiguousGarmentIDs: ["ambiguous-scarf"],
            triggerCondition: ["season": "winter"],
            ruleProvenance: KnowledgeProvenance(source: "synthetic-test"),
            coverage: AccessoryInventoryCoverage(
                state: .complete,
                scope: "旅行配饰",
                evidence: [
                    AccessoryInventoryCoverageEvidence(
                        source: "synthetic-user-confirmation",
                        statement: "已逐项核对配饰库存。",
                        confirmationState: "manually_confirmed",
                        id: "coverage-ambiguous-scarf"
                    )
                ]
            )
        )

        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)]),
            accessoryAssessments: [assessment]
        )

        let hint = result.missingHints.first { $0.id == "accessory-travel-scarf" }
        #expect(hint?.certainty == .unknown)
        #expect(hint?.message.contains("暂不能判断是否缺少") == true)
    }

    @Test func accessoryMissingCertaintyRequiresUniqueStableCoverageIDs() async throws {
        let invalidCoverages = [
            AccessoryInventoryCoverage(state: .complete, scope: "旅行配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对。", confirmationState: "manually_confirmed")
            ]),
            AccessoryInventoryCoverage(state: .complete, scope: "旅行配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对。", confirmationState: "manually_confirmed", id: " \t ")
            ]),
            AccessoryInventoryCoverage(state: .complete, scope: "旅行配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对区域一。", confirmationState: "manually_confirmed", id: "same"),
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对区域二。", confirmationState: "manually_confirmed", id: " same ")
            ])
        ]
        for coverage in invalidCoverages {
            let assessment = AccessoryInventoryAssessment(
                ruleID: "travel-scarf", suggestedType: "围巾", matchedKind: .scarf,
                state: .missing, triggerCondition: ["season": "winter"],
                ruleProvenance: KnowledgeProvenance(source: "synthetic-test"), coverage: coverage
            )
            let result = try await TravelPackingPlanner().plan(
                garments: basicWardrobe(), preferences: StylingPreferenceProfile(),
                request: request(days: 1, plans: [day(1)]), accessoryAssessments: [assessment]
            )
            let hint = result.missingHints.first { $0.id == "accessory-travel-scarf" }
            #expect(hint?.certainty == .unknown)
            #expect(hint?.message.contains("暂不能判断是否缺少") == true)
        }
        let cleanAssessment = AccessoryInventoryAssessment(
            ruleID: "travel-scarf", suggestedType: "围巾", matchedKind: .scarf,
            state: .missing, triggerCondition: ["season": "winter"],
            ruleProvenance: KnowledgeProvenance(source: "synthetic-test"),
            coverage: AccessoryInventoryCoverage(state: .complete, scope: "旅行配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对。", confirmationState: "manually_confirmed", id: "coverage-1")
            ])
        )
        let cleanResult = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(), preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)]), accessoryAssessments: [cleanAssessment]
        )
        #expect(cleanResult.missingHints.first { $0.id == "accessory-travel-scarf" }?.certainty == .confirmed)
    }

    @Test func travelAndAccessoryModelsRoundTripNestedCodableAndRejectUnknownEnums() throws {
        let day = TravelPackingDayInput(
            dayNumber: 2,
            occasion: StylingOccasionContext(name: "商务会面"),
            weather: StylingWeather()
        )
        let request = TravelPackingRequest(
            tripDays: 1,
            dailyPlans: [day],
            requestTemplate: StylingRequest(requestID: "codable-round-trip"),
            requestedLookCountPerDay: 4
        )
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let decodedRequest = try decoder.decode(TravelPackingRequest.self, from: encoder.encode(request))
        #expect(decodedRequest == request)

        let coverage = AccessoryInventoryCoverage(
            state: .complete,
            scope: "旅行配饰",
            evidence: [
                AccessoryInventoryCoverageEvidence(
                    source: "user", statement: "已核对", confirmationState: "manually_confirmed",
                    garmentIDs: ["scarf-1"], id: "coverage-1"
                )
            ]
        )
        let assessment = AccessoryInventoryAssessment(
            ruleID: "travel-scarf", suggestedType: "围巾", matchedKind: .scarf,
            state: .missing, triggerCondition: ["season": "winter"],
            ruleProvenance: KnowledgeProvenance(source: "test"), coverage: coverage
        )
        #expect(try decoder.decode(
            AccessoryInventoryAssessment.self, from: encoder.encode(assessment)
        ) == assessment)

        let inventoryEvidence = AccessoryInventoryEvidence(
            id: "accessory-inventory:travel-scarf:v1:inventoryAbsent",
            ruleID: "travel-scarf", dataVersion: "v1",
            ruleProvenance: KnowledgeProvenance(source: "test"),
            triggerCondition: ["season": "winter"], suggestedType: "围巾",
            matchedKind: .scarf, matchedGarmentIDs: ["scarf-1"],
            coverageReferences: [
                AccessoryInventoryCoverageReference(
                    coverageEvidenceID: "coverage-1", source: "user",
                    confirmationState: "manually_confirmed", statement: "已核对", scope: "旅行配饰"
                )
            ],
            assessmentState: .missing, evidenceKind: .inventoryAbsent
        )
        #expect(try decoder.decode(
            AccessoryInventoryEvidence.self, from: encoder.encode(inventoryEvidence)
        ) == inventoryEvidence)

        #expect(throws: DecodingError.self) {
            try decoder.decode(TravelPackingRequirement.self, from: Data("\"invalid\"".utf8))
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(TravelPackingMissingCertainty.self, from: Data("\"invalid\"".utf8))
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(AccessoryInventoryState.self, from: Data("\"invalid\"".utf8))
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(AccessoryInventoryCoverageState.self, from: Data("\"invalid\"".utf8))
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(AccessoryInventoryEvidenceKind.self, from: Data("\"invalid\"".utf8))
        }
    }

}


extension TravelPackingPlannerTests {
    @Test func accessoryMissingCertaintyRequiresMatchedKindAndNoMatchedGarments() async throws {
        let coverage = AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
            AccessoryInventoryCoverageEvidence(
                source: "synthetic-user-confirmation",
                statement: "已逐项核对配饰库存。",
                confirmationState: "manually_confirmed",
                id: "coverage-valid-1"
            )
        ])
        let invalidAssessments = [
            AccessoryInventoryAssessment(
                ruleID: "missing-kind", suggestedType: "围巾", matchedKind: nil,
                state: .missing, triggerCondition: [:],
                ruleProvenance: KnowledgeProvenance(source: "synthetic-test"),
                coverage: coverage
            ),
            AccessoryInventoryAssessment(
                ruleID: "mismatched-kind", suggestedType: "围巾", matchedKind: .belt,
                state: .missing, triggerCondition: [:],
                ruleProvenance: KnowledgeProvenance(source: "synthetic-test"),
                coverage: coverage
            ),
            AccessoryInventoryAssessment(
                ruleID: "matched-garment-present", suggestedType: "围巾", matchedKind: .scarf,
                state: .missing, matchedGarmentIDs: ["scarf-item"],
                triggerCondition: [:],
                ruleProvenance: KnowledgeProvenance(source: "synthetic-test"),
                coverage: coverage
            )
        ]

        let result = try await TravelPackingPlanner().plan(
            garments: basicWardrobe(),
            preferences: StylingPreferenceProfile(),
            request: request(days: 1, plans: [day(1)]),
            accessoryAssessments: invalidAssessments
        )
        #expect(result.missingHints.count == 3)
        #expect(result.missingHints.allSatisfy { $0.certainty == .unknown })
        #expect(result.missingHints.allSatisfy { $0.message.contains("暂不能判断是否缺少") })
    }
}

extension TravelPackingPlannerTests {
    @Test func directInitializationClampsRequestedLookCountPerDayToOneThroughFive() {
        for (input, expected) in [(0, 1), (1, 1), (5, 5), (6, 5)] {
            let request = TravelPackingRequest(
                tripDays: 1, dailyPlans: [day(1)], requestedLookCountPerDay: input
            )
            #expect(request.requestedLookCountPerDay == expected)
            #expect((1...5).contains(request.requestedLookCountPerDay))
        }
    }

    @Test func decodingDefaultsAndPreservesExplicitRequestedLookCountPerDayBounds() throws {
        let base = request(days: 1, plans: [day(1)])
        let encoded = try JSONEncoder().encode(base)
        let original = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        var missing = original
        missing.removeValue(forKey: "requestedLookCountPerDay")
        let defaulted = try JSONDecoder().decode(
            TravelPackingRequest.self,
            from: JSONSerialization.data(withJSONObject: missing)
        )
        #expect(defaulted.requestedLookCountPerDay == 3)

        for expected in [1, 5] {
            var explicit = original
            explicit["requestedLookCountPerDay"] = expected
            let decoded = try JSONDecoder().decode(
                TravelPackingRequest.self,
                from: JSONSerialization.data(withJSONObject: explicit)
            )
            let initialized = TravelPackingRequest(
                tripDays: 1, dailyPlans: [day(1)], requestedLookCountPerDay: expected
            )
            #expect(decoded.requestedLookCountPerDay == expected)
            #expect(decoded.requestedLookCountPerDay == initialized.requestedLookCountPerDay)
            #expect((1...5).contains(decoded.requestedLookCountPerDay))
        }
    }
}


extension TravelPackingPlannerTests {
    @Test func itemEvidenceReferencesOnlyGarmentsUsedByReasonEvidence() async throws {
        let candidate = StylingCandidate(
            id: "evidence-scope-look", garmentIDs: ["top-a", "bottom-a", "shoes-a"], styleDirection: "日常"
        )
        let engine = StylingEngine(
            generator: FixedCandidateGenerator(candidates: [candidate]),
            ranker: FixedCandidateRanker(orderedIDs: [candidate.id])
        )
        let wardrobe = [
            StylingGarment(id: "top-a", name: "短上衣", role: .top, fit: "regular", length: "cropped"),
            StylingGarment(id: "bottom-a", name: "高腰裤", role: .bottom, fit: "wide", waistRise: "high"),
            StylingGarment(id: "shoes-a", name: "鞋履", role: .shoes)
        ]
        let result = try await TravelPackingPlanner(engine: engine).plan(
            garments: wardrobe,
            preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 0.68, preferredEmphasis: ["腰线"], confidence: 0.86),
            request: request(days: 1, plans: [day(1)], lookCount: 1)
        )
        let reasons = try #require(result.days.first?.recommendationReasons[candidate.id])
        let fitReason = try #require(reasons.first { $0.reasonKind == .personalFit })
        let fitEvidenceID = try #require(fitReason.sourceEvidenceIDs?.first)
        #expect(Set(fitReason.evidenceGarmentIDs ?? []) == Set(["top-a", "bottom-a"]))

        let items = Dictionary(uniqueKeysWithValues: allItems(result).map { ($0.garmentID, $0) })
        #expect(items["top-a"]?.evidenceReferences.first?.reasonSourceEvidenceIDs.contains(fitEvidenceID) == true)
        #expect(items["bottom-a"]?.evidenceReferences.first?.reasonSourceEvidenceIDs.contains(fitEvidenceID) == true)
        #expect(items["shoes-a"]?.evidenceReferences.first?.reasonSourceEvidenceIDs.contains(fitEvidenceID) == false)

        var legacyReason = fitReason
        legacyReason.evidenceGarmentIDs = nil
        #expect(TravelPackingPlanner.reasonEvidenceApplies(legacyReason, to: "shoes-a"))
        #expect(!TravelPackingPlanner.reasonEvidenceApplies(legacyReason, to: "not-in-outfit"))
    }
}
