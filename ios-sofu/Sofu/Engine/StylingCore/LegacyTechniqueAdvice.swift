import Foundation

/// Annotate ranked shadow results only. Technique matches never contribute to
/// eligibility, discovery scores, garment selection or the user's wear history.
enum LegacyTechniqueAdvice {
    static func annotate(_ result: inout StylingEngineResult, garments: [StylingGarment],
                         principles: [StylePrinciple]) {
        let monochrome = Set(principles.filter { $0.colorRelationships.contains("colorStrategy:monochrome") }.map(\.id))
        guard !monochrome.isEmpty,
              let technique = FlairTechniques.all.first(where: { $0.group == "质感" && $0.name == "同色异质" })
        else { return }

        let byID = Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for candidate in result.candidates where !monochrome.isDisjoint(with: candidate.principleIDs) {
            guard let index = result.evaluations.firstIndex(where: { $0.candidateID == candidate.id }),
                  result.evaluations[index].isEligible,
                  !result.evaluations[index].findings.contains(where: { $0.severity == .soft })
            else { continue }

            let items = candidate.garmentIDs.compactMap { byID[$0] }
            guard items.count == candidate.garmentIDs.count,
                  let top = items.first(where: { $0.role == .top }),
                  let bottom = items.first(where: { $0.role == .bottom }),
                  sameRecordedColor(top, bottom),
                  let upper = top.materialFeel, let lower = bottom.materialFeel,
                  Set([upper, lower]) == ["glossy", "matte"]
            else { continue }

            let gloss = upper == "glossy" ? "上衣" : "下装"
            let matte = upper == "matte" ? "上衣" : "下装"
            let advice = "可选 · \(technique.name)。上下装记录为同色，\(gloss)有光泽、\(matte)偏哑光。穿着舒适时，可以用这种质感差异增加层次。"
            if !result.evaluations[index].revisionSuggestions.contains(advice) {
                result.evaluations[index].revisionSuggestions.append(advice)
            }
        }
    }

    private static func sameRecordedColor(_ a: StylingGarment, _ b: StylingGarment) -> Bool {
        guard a.secondaryColorHex == nil, b.secondaryColorHex == nil,
              let hex = a.colorHex?.lowercased(), hex == b.colorHex?.lowercased(),
              hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy({ $0.isHexDigit }),
              let family = a.colorFamily?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              family == b.colorFamily?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !["", "未知", "不详", "unknown", "other", "其他"].contains(family)
        else { return false }
        return true
    }
}
