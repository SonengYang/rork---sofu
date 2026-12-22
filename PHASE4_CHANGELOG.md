# Sofu StylingCore Phase 4 — Integration correctness and repeatable validation

## What changed

### 1. User-locked items are now honored
- `preferredGarmentIDs` is treated as a required inclusion instruction, not a soft ranking preference.
- The generator constrains top/bottom/one-piece foundations and optional roles accordingly.
- If a required item is unavailable, excluded, muted, or absent, the engine returns no look rather than silently substituting another item.
- The engine returns a clear diagnostic for unavailable required items.

### 2. Same-day rejected outfits are now excluded
- Added `excludedOutfitSignatures` to `StylingRequest`.
- `LegacyStylingInputAdapter` maps `FiveInput.excluding` into sorted signatures.
- The generator skips those combinations before evaluation.
- The hard-constraint checker independently validates the exclusion.
- Recently worn outfits remain a ranking penalty, not a hard exclusion.

### 3. Legacy data mapping is more accurate
- `LegacyStylingShadowRunner` uses the explicitly passed `StyleTrack`, or falls back to `input.styleTrack` when omitted.
- `LegacyItemAdapter` maps explicit `fitExtreme = oversize/oversized` to `.tooLarge`.
- Generic `fit = loose` is deliberately not treated as user-confirmed oversize, avoiding a false inference.

### 4. Ranking has one canonical score source
- `StylingCandidateRanker` now uses `StylingEvaluation.weightedScore` as the base score.
- The ranker only applies recency and inter-recommendation diversity adjustments, avoiding a second score aggregation formula.

### 5. Backward-compatible request decoding
- `StylingRequest` tolerates older serialized payloads that do not contain `excludedOutfitSignatures` or newer optional request fields.

## Verification performed

A standalone Swift Package validation harness was built with Swift 6.2.1 on Linux. It compiles every file in `StylingCore` including the legacy adapters and shadow runner, using small compatibility stubs for the app's legacy model types. The app's `StylingCoreTests.swift` was ported into that harness, with integration tests for locked items and same-day rejection.

- `swift test`: 23 tests passed, 0 failed.
- `swift build -c release`: passed.
- Larger-wardrobe candidate-limit smoke test: passed.

## Important limitations

- This does not replace a full Xcode/iOS target build. `xcodebuild` is unavailable in the current environment.
- Legacy compatibility stubs validate the adapter contract and Swift compilation, but do not prove every app target setting or exact legacy model linkage. The Rork/Xcode integration build remains required.
- The new engine remains in shadow mode. `SofuStore.curateIfNeeded()` and the user-visible recommendation flow have not been switched.
- AI visual critique, image-based outfit review, and actual technique/accessory library migration are not part of this phase.
