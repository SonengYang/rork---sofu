#!/usr/bin/env bash
# Run in separate Swift processes so randomized dictionary order is exercised.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/Probe.swift" <<'SWIFT'
@main
struct Probe {
    static func main() async throws {
        let items = [
            StylingGarment(id: "shirt", name: "衬衫", role: .top, formality: 3),
            StylingGarment(id: "tee", name: "短袖", role: .top, formality: 1),
            StylingGarment(id: "bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "shoe", name: "鞋", role: .shoes)
        ]
        for recent: Set<String> in [[], ["bottom|shirt|shoe"]] {
            let result = try await StylingEngine().recommend(
                garments: items, preferences: StylingPreferenceProfile(),
                request: StylingRequest(requestID: "repeat-accounting", lifestyle: .init(occasion: "通勤"),
                                        recentOutfitSignatures: recent, requestedLookCount: 2))
            precondition(result.candidates.count == 2 && result.evaluations.count == 2)
            for (look, score) in zip(result.candidates, result.evaluations) {
                precondition(look.id == score.candidateID)
                print(look.id, look.signature, score.weightedScore.bitPattern,
                      score.dimensionScores.first { $0.dimension == .diversity }?.explanation ?? "")
            }
        }
    }
}
SWIFT
swiftc -parse-as-library Sources/StylingCore/*.swift "$work/Probe.swift" -o "$work/probe"
"$work/probe" > "$work/reference"
for ((run=2; run<=12; run++)); do
    "$work/probe" > "$work/result"
    diff -u "$work/reference" "$work/result"
done
echo "Identical ordered IDs, signatures, score bits and repeat explanations across 12 processes."
