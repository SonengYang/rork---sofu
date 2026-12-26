import Foundation
import Testing
@testable import StylingCore

struct StylingHardConstraintConfirmationTests {
    @Test func unconfirmedStyleDNANeverAttributesDoNotTriggerHardConstraint() {
        let garment = StylingGarment(
            id: "uncertain-top",
            name: "普通上衣",
            role: .top,
            colorFamily: "红色",
            fit: "紧身",
            styleName: "紧身风格",
            legacyTags: ["紧身"],
            collar: "露肩",
            sleeve: "无袖",
            neckline: "露肩",
            fieldConfidence: [
                "fit": 0,
                "styleName": 0,
                "collar": 0,
                "sleeve": 0,
                "neckline": 0,
                "color": 0,
                "colorName": 0,
                "tags": 0
            ],
            fieldEvidence: [
                "fit": StylingAttributeEvidence(
                    attribute: "fit",
                    source: "ai_recognition",
                    confirmationState: "ai_unconfirmed",
                    confidence: 0,
                    originalItemID: "uncertain-top"
                ),
                "styleName": StylingAttributeEvidence(
                    attribute: "styleName",
                    source: "ai_recognition",
                    confirmationState: "ai_unconfirmed",
                    confidence: 0,
                    originalItemID: "uncertain-top"
                )
            ]
        )
        let candidate = StylingCandidate(garmentIDs: ["uncertain-top"], styleDirection: "日常")
        let preferences = StylingPreferenceProfile(
            styleDNANever: ["不穿紧身", "不穿露肩", "不穿无袖"]
        )

        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment],
            preferences: preferences,
            request: StylingRequest()
        )

        #expect(!findings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
    }

    @Test func manuallyConfirmedAndLegacyMetadataFreeFactsStillHonorStyleDNANever() {
        let manual = StylingGarment(
            id: "manual-top",
            name: "手动确认上衣",
            role: .top,
            fit: "紧身",
            fieldEvidence: [
                "fit": StylingAttributeEvidence(
                    attribute: "fit",
                    source: "manual",
                    confirmationState: "manually_confirmed",
                    confidence: 1,
                    originalItemID: "manual-top"
                )
            ]
        )
        let legacy = StylingGarment(id: "legacy-top", name: "旧版上衣", role: .top, fit: "紧身")
        let preferences = StylingPreferenceProfile(styleDNANever: ["不穿紧身"])

        for garment in [manual, legacy] {
            let findings = StylingHardConstraintChecker.inspect(
                StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常"),
                garments: [garment],
                preferences: preferences,
                request: StylingRequest()
            )
            #expect(findings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
        }
    }

    @Test func explicitGarmentExclusionRemainsHardConstraint() {
        let garment = StylingGarment(id: "explicitly-avoided", name: "上衣", role: .top)
        let findings = StylingHardConstraintChecker.inspect(
            StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常"),
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedGarmentIDs: [garment.id])
        )

        #expect(findings.contains { $0.code == "explicitly_excluded" && $0.severity == .hard })
    }

    @Test func unconfirmedComfortTemperatureDoesNotEmitSoftFindings() {
        let below = StylingGarment(
            id: "uncertain-min-temperature", name: "上衣", role: .top, minimumComfortTemperature: 10,
            fieldConfidence: ["minTemp": 0]
        )
        let above = StylingGarment(
            id: "uncertain-max-temperature", name: "外套", role: .outerwear, maximumComfortTemperature: 20,
            fieldEvidence: [
                "maxTemp": StylingAttributeEvidence(
                    attribute: "maxTemp", source: "ai_recognition", confirmationState: "ai_unconfirmed",
                    confidence: 0, originalItemID: "uncertain-max-temperature"
                )
            ]
        )
        let candidate = StylingCandidate(garmentIDs: [below.id, above.id], styleDirection: "日常")
        func inspect(at temperature: Double) -> [StylingConstraintFinding] {
            StylingHardConstraintChecker.inspect(
                candidate, garments: [below, above], preferences: StylingPreferenceProfile(),
                request: StylingRequest(lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: temperature)))
            )
        }
        let cold = inspect(at: 0)
        let hot = inspect(at: 30)
        #expect(!cold.contains { $0.code == "below_comfort_temperature" })
        #expect(!hot.contains { $0.code == "above_comfort_temperature" })
        #expect((cold + hot).allSatisfy { $0.severity != .hard })
    }

    @Test func legacyComfortTemperatureWithoutMetadataStillEmitsSoftFindings() {
        let below = StylingGarment(id: "legacy-min-temperature", name: "上衣", role: .top, minimumComfortTemperature: 10)
        let above = StylingGarment(id: "legacy-max-temperature", name: "外套", role: .outerwear, maximumComfortTemperature: 20)
        let candidate = StylingCandidate(garmentIDs: [below.id, above.id], styleDirection: "日常")
        func inspect(at temperature: Double) -> [StylingConstraintFinding] {
            StylingHardConstraintChecker.inspect(
                candidate, garments: [below, above], preferences: StylingPreferenceProfile(),
                request: StylingRequest(lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: temperature)))
            )
        }
        #expect(inspect(at: 0).contains { $0.code == "below_comfort_temperature" && $0.severity == .soft })
        #expect(inspect(at: 30).contains { $0.code == "above_comfort_temperature" && $0.severity == .soft })
    }
}


extension StylingHardConstraintConfirmationTests {
    @Test func duplicateGarmentIdentitiesAreQuarantinedForBothInputOrders() {
        let clean = StylingGarment(id: "clean-item", name: "正常上衣", role: .top)
        let conflicts: [[StylingGarment]] = [
            [
                StylingGarment(id: "conflict-item", name: "可用记录", role: .bottom, availability: .available),
                StylingGarment(id: "conflict-item", name: "脏衣记录", role: .bottom, availability: .dirty)
            ],
            [
                StylingGarment(id: "conflict-item", name: "拥有记录", role: .bottom, isOwned: true),
                StylingGarment(id: "conflict-item", name: "非拥有记录", role: .bottom, isOwned: false)
            ],
            [
                StylingGarment(id: "conflict-item", name: "静音记录", role: .bottom, isMutedByUser: true),
                StylingGarment(id: "conflict-item", name: "非静音记录", role: .bottom, isMutedByUser: false)
            ]
        ]

        for pair in conflicts {
            for orderedPair in [pair, Array(pair.reversed())] {
                let wardrobe = [clean] + orderedPair
                let originalWardrobe = wardrobe
                let candidate = StylingCandidate(
                    garmentIDs: ["clean-item", "conflict-item"],
                    styleDirection: "日常"
                )
                let findings = StylingHardConstraintChecker.inspect(
                    candidate, garments: wardrobe,
                    preferences: StylingPreferenceProfile(), request: StylingRequest()
                )
                let duplicate = findings.filter { $0.code == "duplicate_garment_identity" }
                #expect(duplicate.count == 1)
                #expect(duplicate.first?.severity == .hard)
                #expect(duplicate.first?.affectedGarmentIDs == ["conflict-item"])
                #expect(duplicate.first?.canBeResolvedByTransformation == false)
                #expect(!findings.contains {
                    ["unknown_garment", "not_owned_or_unavailable", "garment_unavailable", "muted_by_user"]
                        .contains($0.code) && $0.affectedGarmentIDs.contains("conflict-item")
                })
                #expect(!findings.contains { $0.affectedGarmentIDs.contains("clean-item") })

                let filtered = StylingCandidatePreFilter.eligibleCandidates(
                    [candidate], garments: wardrobe,
                    preferences: StylingPreferenceProfile(), request: StylingRequest()
                )
                #expect(filtered.isEmpty == findings.contains { $0.severity == .hard })
                #expect(wardrobe == originalWardrobe)
            }
        }
    }

    @Test func missingRequiredGarmentIDsRemainStableAcrossSetConstructionOrders() {
        let wardrobe = [
            StylingGarment(id: "owned-item", name: "已有上衣", role: .top)
        ]
        let look = StylingCandidate(garmentIDs: ["owned-item"], styleDirection: "日常")
        let requiredOrders = [
            ["missing-z", "missing-a", "missing-m"],
            ["missing-m", "missing-z", "missing-a"]
        ]

        var results: [[String]] = []
        for order in requiredOrders {
            let request = StylingRequest(preferredGarmentIDs: Set(order))
            let findings = StylingHardConstraintChecker.inspect(
                look, garments: wardrobe,
                preferences: StylingPreferenceProfile(), request: request
            )
            let missing = findings.first { $0.code == "required_garment_missing" }
            #expect(missing?.severity == .hard)
            #expect(missing?.affectedGarmentIDs == ["missing-a", "missing-m", "missing-z"])
            #expect(Set(missing?.affectedGarmentIDs ?? []) == request.preferredGarmentIDs.subtracting(look.garmentIDs))
            #expect(findings.contains { $0.severity == .hard })

            let eligible = StylingCandidatePreFilter.eligibleCandidates(
                [look], garments: wardrobe,
                preferences: StylingPreferenceProfile(), request: request
            )
            #expect(eligible.isEmpty)
            results.append(missing?.affectedGarmentIDs ?? [])
        }
        #expect(results.count == 2)
        #expect(results[0] == results[1])
    }
}
