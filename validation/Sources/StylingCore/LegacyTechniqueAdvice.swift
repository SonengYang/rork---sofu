import Foundation

/// Annotate ranked shadow results only. Technique matches never contribute to
/// eligibility, discovery scores, garment selection or the user's wear history.
enum LegacyTechniqueAdvice {
    static func annotate(_ result: inout StylingEngineResult, garments: [StylingGarment],
                         principles: [StylePrinciple]) {
        // Transfer the color relationship without assigning the anchor's family
        // or claiming that the candidate used its recipe.
        let monochrome = principles.contains { $0.colorRelationships.contains("colorStrategy:monochrome") }
        let texture = FlairTechniques.all.first { $0.group == "质感" && $0.name == "同色异质" }
        // Share the recorded proportion across families. Do not copy the
        // anchor's slot recipe, style label or free-form text after the comma.
        let looseOverStraight = principles.contains { principle in
            principle.silhouetteRelationships.contains { relationship in
                relationship.prefix { $0 != "," && $0 != "，" } == "fitType:上宽松+下直筒"
            }
        }
        guard looseOverStraight || monochrome else { return }

        let byID = Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for candidate in result.candidates {
            guard let index = result.evaluations.firstIndex(where: { $0.candidateID == candidate.id }),
                  result.evaluations[index].isEligible,
                  !result.evaluations[index].findings.contains(where: { $0.severity == .soft })
            else { continue }

            let items = candidate.garmentIDs.compactMap { byID[$0] }
            guard items.count == candidate.garmentIDs.count,
                  let top = items.first(where: { $0.role == .top }),
                  let bottom = items.first(where: { $0.role == .bottom })
            else { continue }

            var suggestions = result.evaluations[index].revisionSuggestions
            if monochrome, let technique = texture,
               sameRecordedColor(top, bottom),
               let upper = top.materialFeel, let lower = bottom.materialFeel,
               Set([upper, lower]) == ["glossy", "matte"] {
                let gloss = upper == "glossy" ? "上衣" : "下装"
                let matte = upper == "matte" ? "上衣" : "下装"
                let advice = "可选 · \(technique.name)。上下装记录为同色，\(gloss)有光泽、\(matte)偏哑光。穿着舒适时，可以用这种质感差异增加层次。"
                if !suggestions.contains(advice) { suggestions.append(advice) }
            }
            // Match the editor’s resolved cut, independent of size feedback.
            let cut = top.recordedFitTag ?? styleFitTag(top.fit, extreme: nil)
            if looseOverStraight, cut == "微宽松" || cut == "Oversize", bottom.silhouette == "straight" {
                let advice = "可选 · 上宽松、下直筒。活动舒适的话，可以让宽松上衣自然垂落，用直筒下装的线条收住轮廓。"
                if !suggestions.contains(advice) { suggestions.append(advice) }
            }
            result.evaluations[index].revisionSuggestions = suggestions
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
