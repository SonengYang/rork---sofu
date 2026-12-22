# Task 01 — Existing Style Knowledge Audit

Branch: `refactor/styling-core-phase5`

## Scope and conclusion

This audit is about reusing Sofu's existing professional fashion knowledge, not creating a second knowledge base. Do not add a parallel `StyleBook2`, `StyleKnowledgeBase`, technique catalogue, or another critic prompt.

The canonical sources already in the app are:

| Existing source | Existing responsibility | Reuse decision |
|---|---|---|
| `StyleBook.rules` | Concise editorial handbook covering color, proportion/layering, materials, occasions, hair/makeup, accessories and gender-neutral styling | Reuse the existing text as editorial guidance; do not copy its rules into a second prose library. |
| `StyleKnowledge` | Detailed layering/taboo checks, color science, proportion, material, creative styling and integration principles | Reuse `all` for generation guidance and `criticChecks` for review guidance. These are canonical knowledge fragments, not independent runtime scoring rules. |
| `FlairTechniques.promptLines` | Concrete styling techniques and their expression | Reuse as the technique source; do not recreate a new technique list inside StylingCore. |
| `StyleCritic.review` | AI editorial review of candidate looks, including real-world wearability, specific styling highlights, layering order, reference translation and six-dimension evidence | Reuse as the optional final quality gate after deterministic candidate evaluation. Preserve its current consent boundary and fail-safe behavior. |
| `StyleComposer.compose` | AI candidate ideation prompt, using wardrobe, references, knowledge, techniques and personal taste | Do not create a second composer. Its current call chain is dormant (see call-graph finding); StylingCore remains the single candidate-generation path during this migration. |
| `StyleCurator.curate` | AI selection among already rule-ranked looks, with personal taste and StyleDNA context | This is a selector, not a professional knowledge base or a replacement for candidate generation. Do not duplicate it as another ranking engine. |
| `StyleProfileEngine` / `StyleDNA` / `TasteEngine` | User-specific identity, boundaries, learned taste and wardrobe behavior | These describe the person, not universal fashion knowledge. Keep them as personal inputs; do not fold them into the professional knowledge source. |

## Call-graph findings

- `StyleComposer.compose` is called by `composeRound`.
- `composeRound` is called by the private `composeLooks` method.
- In the current repository source, `composeLooks` has no call site. Consequently, the old Composer path is not part of the active daily recommendation chain.
- `StyleCritic.review` is called by `critique` in `SofuStore+V8.swift`; `critique` is called from `composeLooks`. That review path is therefore also dormant through the current call graph.
- `StyleCurator.curate` is called by `curatePick`; the current `curatePick` method has no call site in `SofuStore.swift`.
- `curateIfNeeded` currently runs the legacy `FivePipeline` and, with the user's curator consent, asks `AnchorReasoner` to write reasons. It does not call the dormant Composer/Critic chain.
- `StyleBook.season` is also used by the trend service. The handbook text `StyleBook.rules` is inserted into the Composer and Critic prompts; it is not currently a structured StylingCore scoring model.
- `StyleKnowledge.all` and `criticChecks` are composed from the same existing sections. The section overlap with `StyleBook.rules` is intentional editorial guidance, not a reason to copy either source into a new knowledge library.

## Knowledge overlap and ownership

| Topic | Canonical source to retain | Intended StylingCore use |
|---|---|---|
| Color theory and palette relationships | `StyleKnowledge.color` + `StyleBook.rules` | Deterministic color measurements remain in the evaluator; editorial rationale and final review reuse the existing text. |
| Silhouette and proportion | `StyleKnowledge.proportion` + `StyleBook.rules` | Use measured user proportions and actual garment attributes in the evaluator; never turn general heuristics into hard body-type templates. |
| Layering order and physical wearability | `StyleKnowledge.taboos` / `layering` | Keep hard physical constraints in code; reuse the text for the critic's explanation/reality check. |
| Material relationships | `StyleKnowledge.material` + `StyleBook.rules` | Score actual fabric/material/structure/sheen fields; reuse editorial examples in review. |
| Creative styling moves | `StyleKnowledge.creative` + `FlairTechniques.promptLines` | Reuse the technique source and apply only when garment facts and conditions support it. |
| Occasion and finishing | `StyleBook.rules`, existing `OccasionBook` and finishing modules | Reuse existing occasion and finishing logic; do not duplicate it in a new knowledge catalogue. |

## Integration rule for the next implementation

1. StylingCore remains the only new candidate-generation/evaluation/ranking pipeline.
2. The existing text knowledge is referenced directly by the existing `StyleCritic`; it is not copied into new Swift constants or a new JSON database.
3. A thin adapter may translate evaluated StylingCore candidates into `StyleCritic.Candidate` values. It must use actual garment names, colors, silhouettes, materials, layering facts, evaluation explanations and anchor IDs; never fabricate missing facts.
4. Invoke AI review only when the existing curator-consent condition is true. When consent is off, the AI call fails, or the critic returns malformed/incomplete verdicts, deterministic evaluation remains authoritative and the pipeline must not silently discard every look.
5. Do not revive `StyleComposer` as a parallel generator. Its knowledge fragments may be reused through the existing critic prompt, while candidate construction remains in StylingCore.
6. Keep the existing `StyleBook`, `StyleKnowledge`, `FlairTechniques`, `StyleProfileEngine`, `StyleDNA`, `TasteEngine`, `FivePipeline`, `SixScore`, `StyleComposer` and `StyleCritic` source files intact until the new flow has passed parity and regression tests.

## Acceptance checks for this audit item

- No duplicate knowledge database or duplicate prose rule library is introduced.
- The active call path for any reused knowledge/reviewer is demonstrated by a test or call-graph check.
- AI review is optional and consent-gated; deterministic results remain usable without AI.
- Each review note is traceable to the actual selected garments and the evaluator's evidence.
- Existing legacy recommendation behavior is not removed during the migration.
