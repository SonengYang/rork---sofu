#if DEBUG
import Testing
@testable import StylingCore

struct StylingPreviewTests {
    @Test func rankedLooksKeepTheirOwnReasons() async throws {
        let garments = (0..<4).map { StylingGarment(id: "top-\($0)", name: "上衣", role: .top) }
            + [StylingGarment(id: "pants", name: "裤子", role: .bottom),
               StylingGarment(id: "shoe", name: "鞋", role: .shoes)]
        var result = try await StylingEngine().recommend(
            garments: garments, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "preview", requestedLookCount: 4))
        try #require(result.candidates.count == 4)
        for index in result.evaluations.indices {
            result.evaluations[index].revisionSuggestions = ["可选 · " + result.evaluations[index].candidateID]
        }
        result.evaluations.reverse()
        let preview = StylingPreviewResults.shadow(result)
        #expect(preview.looks.map(\.ids) == result.candidates.prefix(3).map(\.garmentIDs))
        for (look, candidate) in zip(preview.looks, result.candidates) {
            #expect(look.reasons.contains("可选 · " + candidate.id))
            #expect(look.reasons.count <= 2)
        }
    }

    @Test func unavailableLockShowsRealDiagnosticAndEmptyDiagnosticsHaveFallback() async throws {
        var result = try await StylingEngine().recommend(
            garments: [], preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "empty", preferredGarmentIDs: ["missing"]))
        let preview = StylingPreviewResults.shadow(result)
        #expect(preview.looks.isEmpty)
        #expect(preview.emptyMessage.contains("指定的单品"))
        result.diagnostics = []
        #expect(!StylingPreviewResults.shadow(result).emptyMessage.isEmpty)
    }
}
#endif
