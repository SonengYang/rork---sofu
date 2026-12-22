# Task 02 — Real Wardrobe Data Audit

Branch: `refactor/styling-core-phase5`

## Scope and non-negotiable architecture

- `AppState.items: [Item]` remains the only persisted wardrobe collection.
- `Item.owned == true` means owned wardrobe inventory; `owned == false` means wishlist.
- No parallel wardrobe database, duplicate persistence model, or migration that copies wardrobe records is introduced.
- `StylingGarment` is a transient, read-only projection. The original `Item` remains the source of truth.
- The current user-facing recommendation path remains on the existing `FivePipeline` while the rebuilt engine is verified in shadow mode. This task does not silently replace the live recommender.

## Existing data path

1. Add flow writes owned items through `SofuStore.addItem` (`owned = true`).
2. Wish flow writes to the same `state.items` collection through `SofuStore.addWish` (`owned = false`).
3. Daily input is built from the same `state.items` in `SofuStore.fiveInput`.
4. `LegacyItemAdapter.snapshot` creates an ephemeral projection of those exact records.
5. `LegacyStylingShadowRunner` passes that projection to `StylingEngine.recommend`.
6. Candidate IDs continue to refer to legacy `Item.id`; UI/image details can be resolved from the existing store.

## Fields already projected into StylingCore

| Domain | Legacy source | Projection |
|---|---|---|
| Category | `slot`, `tags.onepiece` | `role` |
| Main/secondary color | `color`, `color2` | `colorHex`, `secondaryColorHex` |
| Color name/tone | `colorName`, `tone` | `colorFamily`, `colorTone` |
| Style cues | `style`, `styleName`, `kind`, `tags` | `styleCues`, `garmentKind`, `styleName`, `legacyTags` |
| Silhouette/fit | `silhouette`, `fit`, `fitFeedback`, `fitExtreme` | matching normalized fields |
| Length | `length`, `legLength`, `coatLength` | role-aware `length` plus original length fields |
| Material | `material`, `fabric`, `materialFeel` | `fabric`, `materialFeel` |
| Construction | collar, sleeve, sleeve type, neckline, thickness, waist rise, structure, sheen, knit, ripped | matching normalized fields |
| Accessories | jewelry subtype, metal, hat style, glasses style | matching normalized fields |
| Context | formality, warmth, min/max temperature, seasons, occasions | matching normalized fields |
| Availability | `status` (clean/dirty/washing/stored) | `availability` |
| Ownership/feedback | `owned`, `userDisliked` | `isOwned`, `isMutedByUser` |
| Personal taste | `taste` | `taste` |

## Fixes made in this first implementation slice

- Added an ephemeral `LegacyWardrobeSnapshot` with separate owned, wishlist, unavailable, muted and candidate-pool counts. It does not persist or duplicate wardrobe data.
- Corrected fit mapping: a missing ordinary fit is no longer filled from `fitExtreme`; the latter remains a separate field.
- Added role-aware length fallback for bottoms and outerwear without replacing a known role-specific value.
- Empty material strings now fall back to the existing fabric field; blank values remain nil.
- Added the snapshot to the existing debug-only shadow path. It reads the real daily `FiveInput.items`, logs counts/results, and does not change the user-facing outfit.
- Added regression tests for owned vs wishlist, clothing states, muted items, category, colors, material, silhouette, length, and unknown-value behavior.

## Metadata intentionally not copied into the scoring projection

Brand, size, purchase source, price, price tier, product URL, size advice, image references, added date, laundry timer and template-origin metadata remain on the original `Item`. They are not destroyed or migrated; the engine can resolve a selected item by its stable ID when presentation or purchase metadata is needed.

## Remaining audit item before Task 02 acceptance

The legacy recognition flow has an `uncertain` field list and the review UI displays unresolved AI guesses, but that provenance is not currently persisted on `Item`. The normalized model's `fieldConfidence` is consequently empty. This means the engine cannot yet distinguish every AI guess from a user-confirmed value after save. Do not fabricate confidence values or treat an unresolved guess as confirmed. The next implementation slice must carry unresolved-field provenance through the existing `Item` record and ensure uncertain category/color/material/fit/silhouette/length values do not influence candidate eligibility or scoring until confirmed.

## Acceptance status

Task 02 is in progress, not complete. The first adapter/snapshot slice passed all three CI stages (Swift tests, iOS build-for-testing, Release build) at commit \`5311ce6020e9c991233deeb609847d44997d8a46\`. The later provenance changes have new regression tests; the most recent Actions job ended before any runner step started (empty step list), so the post-change CI result is not yet verified. Real-device wardrobe verification also remains outstanding.
