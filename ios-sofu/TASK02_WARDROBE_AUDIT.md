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

## Detailed historical provenance audit (Task 02, item 1)

### What the existing records can prove

| Existing field | What it proves | What it does not prove |
|---|---|---|
| `source` | Coarse record origin. `addItem` writes `拍照识别` or `手动`; product-link wish records use the platform label. | It does not record which individual fields the user reviewed. |
| `attrsChecked` | A legacy, item-level marker described in the model as having supplemented fields from a photo. | It is not a per-field confirmation map and cannot prove that every attribute was checked. |
| `unconfirmedAttributes` | New optional field-level provenance, written from `GarmentGuess.uncertain`. | It is absent on historical records created before this change. |
| `fitFeedback` | User fit observation (small / fits / large). | It is not the garment's designed fit or silhouette. |
| `fit` / `fitExtreme` | Garment fit descriptor and special tight/oversize descriptor. | An unconfirmed AI fit must not be promoted to a body-fit observation. |
| `material` / `fabric` | Two existing material fields; `materialText` prefers `material`, then `fabric`. | Empty strings are not meaningful fabric evidence. |
| `length` / `legLength` / `coatLength` | General and role-specific length values. | A value from another garment role must not overwrite a role-specific value. |
| `slot` / `kind` / `tags.onepiece` | Existing category and subtype classification. | A pending category guess cannot be treated as confirmed. |

**Historical conclusion:** old records do not contain reliable per-field confirmation history. Neither `source` nor `attrsChecked` can reconstruct it. The implementation does not invent positive confidence or silently rewrite old records. Their existing values remain intact; where explicit unresolved provenance exists, the adapter suppresses that field from StylingCore. New recognition records now retain the unresolved field list.

## Entry-path audit (Task 02, item 2)

| Entry path | Existing route | Ownership/data handling |
|---|---|---|
| Single photo recognition | `AddItemSheet` → `GarmentRecognizer` → `Item(from:)` → `ItemReviewForm` → `SofuStore.addItemReturningId` | Writes into existing `state.items`; store sets `owned = true`; unresolved AI fields are persisted. |
| Manual single-item entry | Same add sheet with AI consent off / blank draft → review form → `addItem` | Writes into existing `state.items`; store sets `owned = true`; source is `手动`. No AI uncertainty is fabricated. |
| Batch photo entry | `BatchAddView` → same `GarmentRecognizer` and `AddItemSheet.item(from:)` → `BatchReviewSheet` using the shared `ItemReviewForm` → `addItemReturningId` | Same Item schema and ownership path as single photo entry; no batch-only wardrobe model. |
| Add-to-wishlist sheet | `AddItemSheet` wish mode → `SofuStore.addWish` | Same `state.items` collection; store sets `owned = false`. |
| Product-link wishlist | `PasteProductSheet` → `SofuStore.draft(from:)` → `addWish` | Same Item schema; wish remains excluded from owned candidate generation. |

No second wardrobe database or duplicate persistence model was introduced.

## Availability and ownership verification (Task 02, item 3)

- Legacy `Item.status` derives from existing flags with priority: stored → washing → dirty → clean.
- The adapter maps those four states to `GarmentAvailability`.
- The new candidate generator requires `isOwned`, confirmed category, available status, and no user mute; request-level and explicit taste exclusions remain hard filters.
- Wishlist items remain in the snapshot for auditing but are excluded from the candidate pool.
- Snapshot counts separately expose total, owned, wishlist, unavailable, muted, and eligible items.

Regression tests cover clean / dirty / washing / stored, wishlist, muted items, unresolved category, and candidate-ID resolution.

## Candidate ID round-trip (Task 02, item 4)

- Candidate `garmentIDs` retain the stable legacy `Item.id`. New wishlist records receive unique IDs at save time; no shared placeholder ID is persisted.
- `LegacyStylingShadowRunner.resolveItems(for:from:)` resolves only to original owned Item records; missing IDs and wishlist-only IDs return nil.
- A regression test covers a valid owned ID, a wishlist ID, and a missing ID.
- The shadow runner now checks every generated candidate against the original `input.items` and throws a diagnostic error if any ID cannot resolve to an owned source Item.
- This is an explicit resolution boundary, not a copied or persisted wardrobe representation.

## Confirmation interaction correction

The first pass cleared a field's unresolved marker when its edit sheet was opened, even if the user cancelled. This was corrected: the marker is now cleared only after an actual value selection or explicit commit. The existing-item editor also exposes unresolved fields and clears them only when the user explicitly confirms or edits the relevant attribute. Unresolved fit no longer leaks through `fitExtreme` into the normalized fit observation.

## Verification status as of this commit

- Implementation and mirrored validation tests are committed on `refactor/styling-core-phase5`.
- The last successful full validation was run `51026416678` at commit `8eb3463054ca5da68854b1e07661d198d0c00ff8`: 44 StylingCore tests passed, `xcodebuild build-for-testing` succeeded, and the Release build succeeded. This predates the latest confirmation-timing, fit-leakage, manual-edit, and candidate-ID runtime checks, so it does not validate those newest changes.
- The latest attempts after those changes, including the latest rerun, terminate before runner assignment (`runner_id = 0`, empty step list). No Swift test, iOS build, or Release build ran on the latest code.
- The current environment has no Xcode/iOS Simulator or attached iPhone. Real-device validation therefore remains outstanding.
- Do not mark Task 02 complete until the latest code passes CI (including iOS and Release build steps) and the user verifies the real iPhone wardrobe flow.

## Updated automated coverage and CI diagnosis (2026-12-22)

### Automated test coverage added (code committed; execution blocked)

The latest source adds app-target and portable validation tests for the requested flows:

| Required area | Automated coverage now present | Execution status |
|---|---|---|
| Single photo entry | App test decodes a real `GarmentGuess`, maps through `AddItemSheet.item(from:)`, saves through `SofuStore.addItemReturningId`, and checks source/ownership/uncertain fields. | Not executed on latest code |
| Batch photo entry | App test creates multiple drafts through the same mapper used by `BatchAddView`, saves both through the existing store, and checks unique persisted IDs. | Not executed on latest code |
| Manual entry | App test saves through `addItemReturningId(... recognized: false)` and checks `owned=true` and source `手动`. | Not executed on latest code |
| Wishlist isolation | App test saves two wishlist entries from the same draft ID, checks new unique IDs, `owned=false`, and separation in `store.owned` / `store.wishlist`. Validation test also checks snapshot candidate-pool exclusion. | Not executed on latest code |
| Clothing states | App test exercises the actual `Item.status` setter/getter for clean, dirty, washing, stored. Adapter/snapshot tests verify the corresponding candidate-pool filtering. | Not executed on latest code |
| Uncertain AI attribute | Adapter test verifies an unresolved field is withheld; a second test removes that field from unresolved provenance and confirms the existing item can enter generated candidates again. | Not executed on latest code |
| Candidate ID traceability | Tests verify owned IDs resolve to original `Item`, while wishlist and missing IDs fail; shadow runner also enforces this at runtime for every candidate. | Not executed on latest code |

These are committed test cases, not passing test results. No test is described as executed until a runner actually starts it and reports the result.

### GitHub Actions investigation

- Workflow ID `454757546` is reported by GitHub as **active**.
- The branch ref `refactor/styling-core-phase5` was confirmed to point at the latest code.
- Push events were confirmed: latest audited commit `2aba9e163d735580a2cb87944473100548b93a62` has run `51032139951`. The preceding code/test commit `5d6223c0dfeb9110d123d24695b678a164d8f019` also triggered run `51032034515`.
- The workflow was updated with a `workflow_dispatch` trigger, explicit read-only permissions, expanded pull-request path filters, runner diagnostics, and a split between portable Swift validation and the macOS iOS simulator test.
- The latest workflow requests both `ubuntu-latest` and `macos-15` runners. In run `51032139951`, both jobs terminate before runner allocation with `runner_id = 0`, blank runner names, empty step arrays, and no downloadable job logs. The latest attempt therefore did not run the Swift test suite, iOS simulator tests, or Release build.
- The same pre-allocation failure occurs on both OS labels. This rules out a typo unique to the `macos-15` label and demonstrates that the branch push and workflow trigger are working. It does **not** prove the exact account-side cause.
- The available GitHub connection cannot read repository Actions billing/hosted-runner usage settings or the internal runner-provisioning failure message. The most likely remaining causes are an account/repository hosted-runner billing or usage restriction, an Actions policy/runner-group restriction, or a GitHub-side runner provisioning incident. The evidence does not distinguish these.
- A manual rerun of the latest split workflow was also attempted; both jobs again failed before receiving a runner.

**Required external unblock:** in GitHub, check account **Settings → Billing & licensing → Usage** for Actions minutes/spending limits/payment holds, then repository **Settings → Actions → General** for Actions permissions and runner access. Because both Ubuntu and macOS fail before assignment, resolve the account/repository-level runner entitlement or provisioning issue before treating another code change as a CI fix.

### Real iPhone validation moved to Task 14

Per the latest instruction, no real iPhone validation is part of Task 02. It is explicitly deferred to **Task 14**. No device result is claimed.

### Task 02 gate

Task 02 remains **open**. The test coverage has been authored, and the CI trigger has been diagnosed, but the latest test suite, iOS simulator tests/build, and Release build have not executed. Do not start Task 03 until those latest-code checks genuinely run and pass. Real iPhone validation is a separate Task 14 gate.
