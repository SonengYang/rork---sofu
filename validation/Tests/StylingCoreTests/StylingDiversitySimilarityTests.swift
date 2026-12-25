import Foundation
import Testing
@testable import StylingCore

struct StylingDiversitySimilarityTests {
    private func evidence(
        _ dimension: StylingDiversityDimension,
        _ value: String,
        id: String,
        attribute: String,
        confidence: Double = 1
    ) -> StylingDiversityEvidence {
        StylingDiversityEvidence(
            id: "\(dimension.rawValue):\(id):\(attribute):\(value)",
            dimension: dimension,
            value: value,
            garmentID: id,
            attribute: attribute,
            source: "manual",
            confirmationState: "manually_confirmed",
            confidence: confidence,
            originalItemID: id
        )
    }

    private func profile(
        ids: [(String, StylingGarmentRole)],
        style: String? = nil,
        colors: [(String, String, String)] = [],
        silhouettes: [(String, String)] = [],
        materials: [(String, String)] = [],
        includeStyleEvidence: Bool = true
    ) -> StylingDiversityProfile {
        var rows: [StylingDiversityEvidence] = []
        for (id, role) in ids {
            rows.append(evidence(.coreGarments, role.rawValue, id: id, attribute: "identity"))
            rows.append(evidence(.layering, role.rawValue, id: id, attribute: "role"))
        }
        if let style, includeStyleEvidence, let item = ids.first(where: { [.top, .bottom, .onePiece, .outerwear].contains($0.1) }) {
            rows.append(evidence(.styleDirection, style, id: item.0, attribute: "style"))
        }
        for (id, attribute, value) in colors {
            rows.append(evidence(.color, value, id: id, attribute: attribute))
        }
        for (id, value) in silhouettes {
            rows.append(evidence(.silhouette, value, id: id, attribute: "silhouette"))
        }
        for (id, value) in materials {
            rows.append(evidence(.material, value, id: id, attribute: "fabric"))
        }
        return StylingDiversityProfile(
            coreGarmentIDs: Set(ids.map(\.0)),
            silhouette: "",
            palette: "",
            materials: "",
            layering: "",
            styleDirection: style,
            evidence: rows
        )
    }

    @Test func identicalCandidatesHaveZeroDifference() {
        let candidate = profile(
            ids: [("top", .top), ("bottom", .bottom), ("shoes", .shoes)],
            style: "极简",
            colors: [("top", "color", "#FFFFFF"), ("bottom", "color", "#222222")],
            silhouettes: [("top", "relaxed"), ("bottom", "straight")],
            materials: [("top", "cotton"), ("bottom", "denim")]
        )
        let result = StylingDiversitySimilarityCalculator.compare(candidate, candidate)
        #expect(result.overallDifference == 0)
        #expect(result.evidenceCoverage > 0)
        #expect(result.hasComparableEvidence)
    }

    @Test func foundationGarmentChangesMatterMoreThanShoeChanges() {
        let base = profile(ids: [("top", .top), ("bottom", .bottom), ("shoes-a", .shoes)])
        let changedShoe = profile(ids: [("top", .top), ("bottom", .bottom), ("shoes-b", .shoes)])
        let changedTopAndBottom = profile(ids: [("top-b", .top), ("bottom-b", .bottom), ("shoes-a", .shoes)])
        let shoeDifference = StylingDiversitySimilarityCalculator.compare(base, changedShoe).coreItemDifference
        let foundationDifference = StylingDiversitySimilarityCalculator.compare(base, changedTopAndBottom).coreItemDifference
        #expect(foundationDifference > shoeDifference)
    }

    @Test func smallColorShiftIsSmallerThanDifferentPalette() {
        let white = profile(ids: [("top", .top)], colors: [("top", "color", "#FFFFFF")])
        let nearWhite = profile(ids: [("top", .top)], colors: [("top", "color", "#F5F5F5")])
        let black = profile(ids: [("top", .top)], colors: [("top", "color", "#000000")])
        let small = StylingDiversitySimilarityCalculator.compare(white, nearWhite).colorDifference
        let large = StylingDiversitySimilarityCalculator.compare(white, black).colorDifference
        #expect(small > 0)
        #expect(small < large)
    }

    @Test func paletteRelationshipChangesAreMeasuredAcrossEquivalentRolesEvenWithDifferentItems() {
        let first = profile(
            ids: [("white-top", .top), ("black-bottom", .bottom)],
            colors: [("white-top", "color", "#FFFFFF"), ("black-bottom", "color", "#000000")]
        )
        let second = profile(
            ids: [("cream-top", .top), ("grey-bottom", .bottom)],
            colors: [("cream-top", "color", "#F5F5F5"), ("grey-bottom", "color", "#EEEEEE")]
        )
        let result = StylingDiversitySimilarityCalculator.compare(first, second)
        #expect(result.colorDifference > 0)
        #expect(result.evidenceCoverage > 0)
    }

    @Test func unknownOrUnmatchedEvidenceDoesNotCreateArtificialDifference() {
        let unknown = StylingDiversityProfile(
            coreGarmentIDs: [],
            silhouette: "",
            palette: "",
            materials: "",
            layering: "",
            styleDirection: "unverified",
            evidence: nil
        )
        let known = profile(
            ids: [("top", .top)],
            style: "极简",
            colors: [("top", "color", "#FFFFFF")]
        )
        let result = StylingDiversitySimilarityCalculator.compare(unknown, known)
        #expect(result.overallDifference == 0)
        #expect(result.evidenceCoverage == 0)
        #expect(!result.hasComparableEvidence)
    }

    @Test func styleDifferenceRequiresGroundedStyleEvidence() {
        let one = profile(ids: [("top", .top)], style: "极简")
        let two = profile(ids: [("top", .top)], style: "街头")
        let unsupported = profile(ids: [("top", .top)], style: "街头", includeStyleEvidence: false)
        #expect(StylingDiversitySimilarityCalculator.compare(one, two).styleDifference == 1)
        #expect(StylingDiversitySimilarityCalculator.compare(one, unsupported).styleDifference == 0)
    }

    @Test func colorAndMaterialDifferencesAreEvidenceBoundToSameGarment() {
        let first = profile(
            ids: [("top", .top)],
            colors: [("top", "color", "#FFFFFF")],
            materials: [("top", "cotton")]
        )
        let wrongIdentity = StylingDiversityProfile(
            coreGarmentIDs: ["top"],
            silhouette: "",
            palette: "",
            materials: "",
            layering: "",
            evidence: [
                evidence(.coreGarments, "top", id: "top", attribute: "identity"),
                evidence(.layering, "top", id: "top", attribute: "role"),
                StylingDiversityEvidence(
                    id: "bad",
                    dimension: .color,
                    value: "#000000",
                    garmentID: "top",
                    attribute: "color",
                    source: "manual",
                    confirmationState: "manually_confirmed",
                    confidence: 1,
                    originalItemID: "different-item"
                )
            ]
        )
        let result = StylingDiversitySimilarityCalculator.compare(first, wrongIdentity)
        #expect(result.colorDifference == 0)
        #expect(result.materialDifference == 0)
    }

    @Test func duplicateLayeringGarmentIDsAreGroupedWithoutRuntimeTrap() {
        let duplicate = StylingDiversityProfile(
            coreGarmentIDs: ["shared-top"],
            silhouette: "",
            palette: "",
            materials: "",
            layering: "",
            evidence: [
                evidence(.coreGarments, "top", id: "shared-top", attribute: "identity"),
                evidence(.layering, "top", id: "shared-top", attribute: "role"),
                evidence(.layering, "bottom", id: "shared-top", attribute: "role"),
                evidence(.color, "#FFFFFF", id: "shared-top", attribute: "color")
            ]
        )
        let reference = profile(
            ids: [("reference-top", .top)],
            colors: [("reference-top", "color", "#FFFFFF")]
        )

        let result = StylingDiversitySimilarityCalculator.compare(duplicate, reference)
        #expect(result.overallDifference.isFinite)
        #expect(result.evidenceCoverage.isFinite)
        #expect(result.hasComparableEvidence)
        #expect(result.layeringDifference == 0)
        let duplicateSnapshot = StylingDiversitySimilarityCalculator.makeSnapshot(duplicate)
        #expect(duplicateSnapshot.layeringRoleCounts == [.top: 1])
    }

    @Test func crossCandidateComparisonIsSymmetricAndEvidenceOrderIndependent() {
        let first = profile(
            ids: [("a-top", .top), ("a-bottom", .bottom), ("a-shoes", .shoes)],
            style: "极简",
            colors: [("a-top", "color", "#FFFFFF")],
            silhouettes: [("a-top", "relaxed")],
            materials: [("a-bottom", "denim")]
        )
        let second = profile(
            ids: [("b-top", .top), ("b-outer", .outerwear), ("b-bag", .bag)],
            style: "街头",
            colors: [("b-top", "color", "#222222")]
        )

        let forward = StylingDiversitySimilarityCalculator.compare(first, second)
        let reverse = StylingDiversitySimilarityCalculator.compare(second, first)
        #expect(forward.overallDifference == reverse.overallDifference)
        #expect(forward.coreItemDifference == reverse.coreItemDifference)
        #expect(forward.silhouetteDifference == reverse.silhouetteDifference)
        #expect(forward.colorDifference == reverse.colorDifference)
        #expect(forward.materialDifference == reverse.materialDifference)
        #expect(forward.layeringDifference == reverse.layeringDifference)
        #expect(forward.styleDifference == reverse.styleDifference)
        #expect(forward.evidenceCoverage == reverse.evidenceCoverage)

        var reorderedFirst = first
        reorderedFirst.evidence = first.evidence?.reversed().map { $0 }
        var reorderedSecond = second
        reorderedSecond.evidence = second.evidence?.reversed().map { $0 }
        let reordered = StylingDiversitySimilarityCalculator.compare(reorderedFirst, reorderedSecond)
        #expect(reordered.overallDifference == forward.overallDifference)
        #expect(reordered.coreItemDifference == forward.coreItemDifference)
        #expect(reordered.silhouetteDifference == forward.silhouetteDifference)
        #expect(reordered.colorDifference == forward.colorDifference)
        #expect(reordered.materialDifference == forward.materialDifference)
        #expect(reordered.layeringDifference == forward.layeringDifference)
        #expect(reordered.styleDifference == forward.styleDifference)
        #expect(reordered.evidenceCoverage == forward.evidenceCoverage)

        let noEvidence = StylingDiversityProfile(
            coreGarmentIDs: [], silhouette: "", palette: "", materials: "",
            layering: "", styleDirection: "未验证", evidence: nil
        )
        let noCommonEvidence = StylingDiversitySimilarityCalculator.compare(noEvidence, first)
        #expect(noCommonEvidence.evidenceCoverage == 0)
        #expect([
            noCommonEvidence.overallDifference, noCommonEvidence.coreItemDifference,
            noCommonEvidence.silhouetteDifference, noCommonEvidence.colorDifference,
            noCommonEvidence.materialDifference, noCommonEvidence.layeringDifference,
            noCommonEvidence.styleDifference, noCommonEvidence.evidenceCoverage
        ].allSatisfy { $0.isFinite && (0...1).contains($0) })
        #expect(noCommonEvidence.silhouetteDifference == 0)
        #expect(noCommonEvidence.colorDifference == 0)
        #expect(noCommonEvidence.materialDifference == 0)
    }

}


extension StylingDiversitySimilarityTests {
    @Test func coreAndAttributeReductionsAreStableAcrossMultipleInsertionOrders() {
        let roles: [StylingGarmentRole] = [.top, .bottom, .shoes]
        let allIDs = (0..<60).map { String(format: "garment-%02d", $0) }
        let leftIDs = Array(allIDs[0..<40])
        let rightIDs = Array(allIDs[20..<60])
        let leftRoles = leftIDs.enumerated().map { ($0.element, roles[$0.offset % roles.count]) }
        let rightRoles = rightIDs.enumerated().map { ($0.element, roles[($0.offset + 1) % roles.count]) }

        func make(_ ids: [(String, StylingGarmentRole)], reverse: Bool) -> StylingDiversityProfile {
            let tops = ids.filter { $0.1 == .top }.map { $0.0 }
            let bottoms = ids.filter { $0.1 == .bottom }.map { $0.0 }
            var colors: [(String, String, String)] = []
            var silhouettes: [(String, String)] = []
            var materials: [(String, String)] = []
            for (index, id) in tops.enumerated() {
                colors.append((id, "color", index.isMultiple(of: 2) ? "#FFFFFF" : "#F0F0F0"))
                colors.append((id, "tone", index.isMultiple(of: 2) ? "light" : "soft"))
                colors.append((id, "undertone", index.isMultiple(of: 3) ? "warm" : "cool"))
                silhouettes.append((id, index.isMultiple(of: 2) ? "relaxed" : "straight"))
            }
            for (index, id) in bottoms.enumerated() {
                materials.append((id, index.isMultiple(of: 2) ? "denim" : "cotton"))
            }
            var result = profile(ids: ids, style: "日常", colors: colors, silhouettes: silhouettes, materials: materials)
            if reverse { result.evidence = result.evidence?.reversed().map { $0 } }
            return result
        }

        let left = make(leftRoles, reverse: false)
        let right = make(rightRoles, reverse: false)
        let reorderedLeft = make(leftRoles, reverse: true)
        let reorderedRight = make(rightRoles, reverse: true)
        let expected = StylingDiversitySimilarityCalculator.compare(left, right)
        let reversed = StylingDiversitySimilarityCalculator.compare(reorderedLeft, reorderedRight)
        #expect(reversed.coreItemDifference == expected.coreItemDifference)
        #expect(reversed.styleDifference == expected.styleDifference)
        #expect(reversed.colorDifference == expected.colorDifference)
        #expect(reversed.silhouetteDifference == expected.silhouetteDifference)
        #expect(reversed.materialDifference == expected.materialDifference)
        #expect(reversed.layeringDifference == expected.layeringDifference)
        #expect(reversed.evidenceCoverage == expected.evidenceCoverage)
        #expect(reversed.overallDifference == expected.overallDifference)
    }

    @Test func multipleColorsPerRoleRemainEvidenceAndAreStableAcrossPermutations() {
        let left = profile(
            ids: [("left-top-a", .top), ("left-top-b", .top), ("left-bottom-a", .bottom), ("left-bottom-b", .bottom)],
            colors: [
                ("left-top-a", "color", "#FFFFFF"), ("left-top-b", "color", "#222222"),
                ("left-bottom-a", "color", "#EEEEEE"), ("left-bottom-b", "color", "#111111")
            ]
        )
        let right = profile(
            ids: [("right-top-a", .top), ("right-top-b", .top), ("right-bottom-a", .bottom), ("right-bottom-b", .bottom)],
            colors: [
                ("right-top-a", "color", "#F8F8F8"), ("right-top-b", "color", "#333333"),
                ("right-bottom-a", "color", "#DDDDDD"), ("right-bottom-b", "color", "#444444")
            ]
        )
        let expected = StylingDiversitySimilarityCalculator.compare(left, right)
        var reversedLeft = left
        reversedLeft.evidence = left.evidence?.reversed().map { $0 }
        var reversedRight = right
        reversedRight.evidence = right.evidence?.reversed().map { $0 }
        let reversed = StylingDiversitySimilarityCalculator.compare(reversedLeft, reversedRight)
        #expect(reversed.colorDifference == expected.colorDifference)
        #expect(reversed.overallDifference == expected.overallDifference)
        #expect(reversed.evidenceCoverage == expected.evidenceCoverage)
        #expect(expected.colorDifference.isFinite)
    }

}
