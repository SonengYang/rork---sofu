#if DEBUG
/// Read-only display data. Keep candidate order and match reasons by ID, never by position.
struct StylingPreviewResults {
    struct Look {
        let ids: [String]
        let reasons: [String]
    }
    let looks: [Look]
    let emptyMessage: String

    static func shadow(_ result: StylingEngineResult) -> Self {
        let looks = result.candidates.prefix(3).map { candidate -> Look in
            let evaluation = result.evaluations.first { $0.candidateID == candidate.id }
            var reasons = evaluation?.findings.filter { $0.severity == .soft }.map(\.message) ?? []
            if let technique = evaluation?.revisionSuggestions.first(where: { $0.hasPrefix("可选") }) {
                reasons.append(technique)
            }
            if let harmony = evaluation?.dimensionScores.first(where: { $0.dimension == .visualHarmony }),
               !harmony.explanation.isEmpty {
                reasons.append(harmony.explanation)
            }
            if !candidate.explanation.isEmpty { reasons.append(candidate.explanation) }
            return Look(ids: candidate.garmentIDs, reasons: Array(reasons.prefix(2)))
        }
        return Self(looks: looks, emptyMessage: result.diagnostics.first(where: { !$0.isEmpty })
                    ?? "新引擎没有返回可展示的搭配。")
    }
}
#endif
