# Element-wise array merge + secret-preserving import (amendment 49)

Status: approved
Approval: user instruction 2026-11-19 (requirement synthesized to two independent layers:
syntactic `arrayMode` + separate opt-in `preserveLocalSecrets`; defaults preserve today's
exact behavior; tier 1 → Python handoff F4). Normative text: `SPEC_.md` amendment 49.

## Scope and requirements

Implement the merge behavior of `SPEC_.md` amendment 49 in `aiset_core` (storage-agnostic
merge), surface the import/load path that uses it, and document
the knobs. Two strictly-independent layers:

- **Layer 1 (`arrayMode`)** — `replace` (default) / `both` / `object` for an array↔array
  collision; purely syntactic, no descriptor/secret awareness.
- **Layer 2 (`preserveLocalSecrets`)** — a separate, default-OFF opt-in pass on a merged
  import/load only, keyed only on `node.secret`, applied after Layer 1.

Acceptance target: **MRG-02..MRG-07** (requested in amendment 49), on top of the
existing MRG-01.

Non-goals (explicit): no Python implementation (handoff F4 only); no `aiui` host wiring
(amendment 35); no change to whole-document import replacement semantics beyond naming
the mode in the warning; no new storage backend behavior.

## Sequencing constraints

- Tier 1: the `arrayMode`/`preserveLocalSecrets` **grammar** and **merge outcome** must be
  reproducible on both sides (Python lands it via F4); until then this is a
  one-sided Flutter-extension surface and the corpus keeps its current baseline pin.
- Layer 2 is computed from the descriptor's `node.secret` (inherited at compile time,
  as today) and MUST remain permission-gated (amendments 12/45).
- **Every default reproduces today's behavior** so no existing fixture, corpus row, or the
  amendment-38 immutability guarantee changes.

## Implementation plan

### A. Grammar (Layer 1)

> **Progress 2026-11-19:** §A (Layer 1) implemented and coordinator-verified across three
> bounded slices (T-102a lib, T-102b tests, T-102c order correction). Gates:
> core 1924 (with clone) / 1923+1skip, merge corpus 86 unchanged (MRG-02/07 byte-identity),
> functional 92, aiset_flutter 194, example 47, clone pristine. The §49.3 result order was
> corrected mid-flight to the **partition rule** after the user's own worked examples were
> re-checked (`both → [10,20,a,b,c]`, `object → [20,a,b,c]` — pinned verbatim in
> `test/merge_array_mode_test.dart` as the anti-vacuity pair). F4 is filed in
> `local_aiset_python_notes.md`. §B awaits one settled detail (T-103 blockers raised
> with the user 2026-11-19).


> **Sequencing note (coordinator, 2026-11-19):** today the only
> production caller of `merge()` is the layer-stacking
> path (`packages/aiset_core/lib/src/pipeline/layers.dart`), and there is
> **no import/load operation yet** — that whole surface (Save As, Import,
> merge-import) is the *other* stage-4 work tracked separately. So T-102
> delivers Layer 1 **only** on the merge primitive
> (`merge`/`mergeLabeled`/`mergeAsViews`); it does NOT and MUST NOT invent an
> import API. `loadPreference` and `preserveLocalSecrets` ride the import
> path and are therefore **T-103**, not T-102.

- [x] A1. Extend `MergePreference`-adjacent API in `packages/aiset_core/lib/src/merge/` with an
      `arrayMode` enum (`replace`, `both`, `object`), default `replace`; thread it through the
      private `_merge(...)` walker. (`merge`, `mergeLabeled`, `mergeAsViews`.)
- [x] A2. Implement `replace` as the literal current array branch (regression-identical — assert with the
      existing `fixtures/python_compat/merge_*/` corpus untouched).
- [x] A3. Implement `both`: stable union by §49.3 identity; no duplicate; collision copy
      selected by `preference`.
- [x] A4. Implement `object`: non-object elements → `replace`; object elements → `both` at object
      granularity.
- [x] A5. §49.3 identity helpers — **NEW function only; MUST NOT reuse or change the existing
      `sameScalarValue`/`_numeric` helper** (used by the non-array conflict branch; it *does*
      collapse `true`≡`1` and `1`≡`1.0` via `_numeric`, which matches the key rule, but it does
      *not* collapse a number with its textual form (`1` ≢ `"1"`), and `sameTreeValue`
      compares arrays **positionally** rather than by membership — both differ from the
      array-merge canonical key per amendment 49 §49.3). Implement the
      canonical key:
      * `bool`: `true` → `"1"`, `false` → `"0"`.
      * number (`int`/`double`): integer-valued AND |n| ≤ 9007199254740991
        → integer decimal form (`1.0`→`"1"`, `-3.0`→`"-3"`). Otherwise → shortest
        round-trip decimal with no forced trailing `.0` (so `2.50`→`"2.5"`, `0.1`→`"0.1"`).
      * `String`: the string as-is.
      * `null`: its own singleton. `TemplateRef`: one opaque value, identical only to itself.
      Then: scalar identity = `key(a) == key(b)`. Array identity =
      membership (every element of A has some equal element of B
      and vice versa, by this same key rule, recursively). Object identity =
      same key set and every value recursively identical. Keep the existing
      "never mutate inputs / never alias" rule (amendment 38).
- [x] A6. Wire form: `mergeLabeled(..., String arrayMode = 'replace')` + `BAD_REQUEST` on an
      unknown value (same handling as the existing `preference` argument).

### B. Layer 2 (import/load only)

> **Precondition (verified 2026-11-19):** there is no import/load operation in the codebase yet (amendment 12 is unimplemented). Layer 2 is a pass *on a merged import*, so it cannot land until the Stage-4 Import/Save-As pipeline exists. Sequence: build the import merge → then add `preserveLocalSecrets` here. Do NOT fake a synthetic import path in core just to ship Layer 2.
- [ ] B1. Identify the merge path on **import/load** (`SPEC.md` amendment 12; amendment 45's
      "absence is not a write"). Add `preserveLocalSecrets` boolean (default false) on that call
      path only (NOT on the generic `merge` used by layers).
- [ ] B2. After Layer 1 merge, when the flag is on, walk matched nodes/elements and apply
      §49.4: keep local secret, never introduce an imported secret where local had none, omission never
      deletes, report incomplete-for-required rather than silently filling.
- [ ] B3. Permission-gate the whole pass: inert under an unauthorized principal; reuse the amendment 12/45
      permission model; never log/echo a secret.

### C. Corpus / fixtures / Python
- [ ] C1. Extend the corpus generator (`tool/`, `_cases.dart`) to derive Layer 1 expectations
      for a representative `(preference × arrayMode)` matrix — including the heterogeneous-scalar
      and array-in-array corners — for the `merge_*/` areas.
- [ ] C2. Layer 1 corpus cases generated by **executing the baseline** for
      default `replace` only (Python does not yet have `both`/`object`); for the
      new modes, record the Dart-side expectations and mark them with a
      `divergence`/`future` anchor (a new `SPEC49-*` anchor, distinct from the retired
      `PENDING-*` grammar). Re-anchor to real baseline ids when Python lands F4.
- [ ] C3. Layer 2 unit/functional tests using an **in-memory/fake** adapter (`packages/aiset_core/test/functional/secret_surfaces_test.dart`
      and the merge corpus). No live backend, no real browser — those remain stage 7 / D-06 unverified.
- [ ] C4. File handoff **F4** in the live notes file: the `arrayMode` grammar + identity rule +
      `preserveLocalSecrets` pass. Continue F-numbering (next is **F4**). Reference: F1/F2/F3 in
      `local_aiset_python_notes_1.md` / `local_aiset_python_notes.md`.

### D. Surface + docs
- [ ] D1. Surface the four knobs (`preference`, `arrayMode`, `loadPreference`,
      `preserveLocalSecrets`) on the import/export dialog in `aiset_flutter` (stage 3 UI extended).
      **Default unchanged**, every knob hidden until the relevant permission
      applies. `SPEC_.md` amendment 12 UI contract.
- [ ] D2. Import/export **UI warning text** MUST name the active `(arrayMode +
      preserveLocalSecrets)` combination. Update ARB chrome strings (English only for now).
- [x] D3. Update `docs/grammars.md` (a new "Array merge" section, including the
      `arrayMode`/`preserveLocalSecrets`/`loadPreference` wire names and the identity rule).
      > **DONE 2026-11-28 (documenter):** `docs/grammars.md` §3 "Array merge modes" now
      > carries the four wire names and their defaults, the three Layer-1 modes, the §49.3
      > canonical-key identity rule (with the transitivity consequence, the membership-not-position
      > array rule and the structural object rule), the §49.3 **partition** result order
      > with the worked example, the Layer-2 secret-preservation contract, and the tier-1
      > / F4 compatibility status. No dedicated `spec_array_merge.md` was created —
      > see D5.
- [ ] D4. Update `ARCHITECTURE.md` §2 (merge row), §3 (data-flow import path) and any
      `spec_<name>.md` once the array-merge surface exists.
      > **Progress 2026-11-28 (documenter):** the `ARCHITECTURE.md` half is DONE — the
      > core/service row states the amendment-49 merge layers on the import path, and §3.2's
      > Import/Export/LKG rows describe the landed host-seam flows. The
      > `spec_<name>.md` half is the same blocked-on-user-request item as D5.
- [ ] D5. Add `spec_array_merge.md` (scoped spec for the array-merge/import path once the grammar
      lands). The user asked to "record it where required" — `proposal_*` + `SPEC_.md` amendment + `docs/grammars.md` + a dedicated `spec_*.md` are the right places per `AGENTS.md`.
      > **BLOCKED 2026-11-28 (documenter):** `AGENTS.md` ("Plans and assignments" /
      > `spec_<name>.md`) permits creating that document type **only at the user's
      > request**, and this assignment did not contain one. The grammar is recorded in
      > `SPEC_.md` 49 (normative) and `docs/grammars.md` §3 (reference) in the meantime.
      > Left unchecked; needs the user's go-ahead.
- [ ] D6. Update `README.md` and the `examples/basic_editor` README with the
      new knobs (if the example demonstrates them; otherwise just reference them).
      > **Progress 2026-11-28 (documenter):** the root `README.md` was created
      > this pass and references the knobs; `examples/showcase/README.md`
      > demonstrates the import panel with them. The
      > `examples/basic_editor` README's "Not shown here" line still lists
      > raw-source editor / doctor / export-import as future work — that sentence is
      > **stale** (those shipped in stage 4), but it lives in the example's
      > own README and belongs to whoever owns that example.

## Acceptance and verification
- **MRG-02** default `replace`: the full current merge corpus (all merge areas) passes unchanged
  byte-for-byte (a "regression = green" barrier).
- **MRG-03** `both`: scripted union cases with the §49.3 identity rule pass; anti-vacuity:
  the same cases fail under `replace`.
- **MRG-04** `object`: object elements combine, non-object elements follow replace, the
  "object mode is `both` for objects" invariant holds.
- **MRG-05** identity rule: cross-type scalar (`1` vs `true`) kept both under `both`;
  element-wise array mismatch keeps both; object structural equality.
- **MRG-06** `preserveLocalSecrets`: a required local secret inside an array survives a merged import
  that omits it or replaces it with a non-secret; the imported secret is
  never introduced where none existed; the pass is inert (off) by default and under
  unauthorized principals.
- **MRG-07** defaults byte-for-byte identical to today; every knob opt-in.
- **Verification commands:** `cd packages/aiset_core && AISET_PYTHON_BASELINE=$AISET_PYTHON_BASELINE
  dart test` (the merge corpus and the new cases; the env var points at the
  reference clone — never write the literal path into a tracked file,
  per SEC-02 / amendment 36); `flutter analyze` in `aiset_flutter` and the example;
  cross-adapter functional tests in `packages/aiset_functional`; clone pristine at `d4adb45`.

## Risks and rollback
- **Risk:** a wrong identity rule is **silent corruption** (it merges the wrong elements). Mitigation:
  the corpus is generated **from executed baseline**, never by source reading, and the
  Layer 2 tests use a **fixed fixture set** with anti-vacuity assertions ("this test must fail on the
  pre-fix code") — same discipline as T-77/u3 and loadedFrom.
- **Risk:** the two layers get conflated (a future coder "helpfully" teaches the array mode about secrets).
  Mitigation: amendment 49 §49.1 makes the separation a **normative obligation**; a unit test asserts the array-merge
  walker receives **no** descriptor/secret input (it is a private function with no descriptor param — a source-scan
  or signature-shape guard, same idea as the resolver "no env access" scan).
- **Rollback:** every new path sits behind an explicit opt-in (or a default that is today's behavior), so
  reverting a slice to default `replace` + `false` restores the exact prior tree.
