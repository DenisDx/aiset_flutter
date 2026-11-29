# Stage 4 — service operations, raw source editor, doctor/LKG, Import/Save As

Status: in_progress
<!-- Progress 2026-11-28 (documenter): 4a-4d, 4e-core-*, 4e-ui*, 4f and 4g are
implemented and verified through the V1.0.0 reviewer/tester/uitester loop; 4h and
the formal close remain the coordinator's §2.1.E gate. The status moved
`approved` -> `in_progress` to record that verified progress only; it is NOT
`completed`, and closing it is not the documenter's authority. -->
Approval: user directives 2026-11-19 — «Выберите сами лучший план реализации
всех задач», «не останавливайтесь, доведите всё до конца», and
«запустите процесс выполнения задач и убедитесь что все работает».
Basis: `ROADMAP.md` §2 stage 4; requirements `SPEC.md` amendments 8, 10–14 and
`SPEC_.md` 45, 49; exit IDs OPS-01, SRC-01, SRC-02, DOC-01, LKG-01,
IO-01..IO-06, REV-01, APP-01, MRG-02..MRG-07.

> This is the umbrella that opens Stage 4. It does **not**
> start any code by itself; concrete work proceeds as bounded slices, one
> fresh session each (the project's repeated finding: oversized
> briefs kill subagent sessions).

## Scope and requirements

Turn the already-working core pipeline into the operational surface
the spec requires, in Flutter-native form. Building blocks
that already exist and are green (core 1924 / functional 92 / aiset_flutter 194)
are reused, never rewritten.

In scope (Stage 4):
- **Save As / Export / Import** operation (amendment 12; IO-01..IO-06).
  Import must run as a **merged** load through the amendment-49 Layer-1 `merge`
  with a `loadPreference`, then validate + diff + confirm before commit.
  Export honors amendment 45 (`export_secrets` omission).
- **Secret-preserving import pass** (amendment 49 Layer 2, `preserveLocalSecrets`,
  default off, permission-gated — MRG-06). Depends on the Import
  operation above.
- **Raw source editor** surface for the lossless source text (amendment 14; SRC-01, SRC-02)
  and the `settings_descriptor_raw` view (T-64).
- **Doctor** UI + the three repair classes (amendment 9; DOC-01), and
  **LKG** surfacing incl. `settings_load_lkg` binding (amendments 11, 14; LKG-01; T-64).
- **Subscriptions** / change-event UI affordances (amendment 8 events; REV-01), honoring the
  notify-gate invariant (T-61 / DECISION(notify-gate)) and the SEC-01 secret-path rules.
- **`showcase`** example app exercising the operational surface (amendment 27; APP-01).

Out of scope (later stages): localization of help/ARB into the other languages and the
in-app contextual mini-help polish (Stage 5); any AI surface (Stage 6);
remote tier-1 mutual-compatibility certification and the real-browser/multi-platform matrix
(Stage 7). MCP facade and the lifecycle-hook dispatcher stay deferred (amendment 33,
standing rule 5).

## Implementation plan (bounded sequential slices; fresh session each)

> Order is dependency-driven: the Import operation is the
> precondition that unlocks Layer 2 (T-103), so it goes first.

- [x] **4a. Import / Save-As core primitive (T-120). DONE + coordinator-verified 2026-11-19 (core 1940 green, +16 authored tests). `aiset_core` service method:
      given `(documentId, externalSourceText, principal, loadPreference, arrayMode)`
      → parse + version + descriptor + semantic validation (reuse `validateDocumentSource`),
      merge the external tree into the current stored tree via the amendment-49 Layer-1
      `merge`, produce a candidate + diff, and commit through the existing
      `applyOperations` write path (revision/CAS, atomic). Whole-document replacement stays
      a distinct, already-warned operation (amendment 12). Authored core/functional tests.
      Acceptance: IO-03, IO-04, IO-05; REV-01 (commit + revision) reused.
- [x] **4b. Export `export_secrets` omission (T-121, amendment 45). DONE + coordinator-verified 2026-11-19 (core 1958; read-only exportDocument; new settings_export_secret permission).** Export the saved or
      validated-candidate source; default `export_secrets=false` omits `secret` nodes and
      their subtrees so a merge-import cannot overwrite a local secret; the copy is labeled
      a **secret-stripped copy**; import of it must not read an omitted secret as a delete.
      The array-in-array hole (amendment 45's acknowledged limitation) is closed by 4c.
      Acceptance: SEC-03, IO-07, IO-02.
- [x] **4c. Secret-preserving import pass (T-103, amendment 49 Layer 2). DONE + coordinator-verified 2026-11-19 (core 1978; incl. s4c-fix closing the editSecret import gap, F-4C-01).** `preserveLocalSecrets`
      (default off) as a pass on the 4a merged import: existing local secret kept (overwrite and
      deletion both refused), a fresh imported secret (no local value) IS imported,
      omission never deletes; permission-gated (amendments 12/45); never logs/echoes a secret; the
      import UI warning names the active `(arrayMode, preserveLocalSecrets)` combination.
      Acceptance: MRG-06. Depends on 4a.
- [x] **4d. Raw source editor + raw-descriptor view (amendment 14). DONE + coordinator-verified 2026-11-20 (core 1983, aiset_flutter 212; new descriptorSourceOf API).** Surface the lossless
      source text for direct edit and the `settings_descriptor_raw` view; bind the
      `settings_descriptor_raw` permission (T-64 half). Acceptance: SRC-01, SRC-02.
- [ ] **4e-core — AisetService ops that amendment 14 lists as mandatory and DO NOT YET exist.**
      Verified by grep 2026-11-20: none of `getTree`, `validateOperations`,
      `loadLkg`, `doctor`, `rollback` are methods of `AisetService` today. The lower-level
      seams exist (bootstrap-time LKG fallback at `bootstrap/run.dart:480-540`; adapter-level
      `AisetBackupChain.loadLkg`; the `AisetPermission.loadLkg` constant is
      declared-but-unenforced — the **second half of T-64**, the first half (descriptorRaw) closed in
      4d). Each becomes its own bounded slice; they are sequenced by size & dependency:
      - [x] **4e-core-lkg DONE 2026-11-20 (s4e; core 2000; T-64 fully closed; SEC-01 projection enforced)** `AisetService.loadLkg(id,{principal})` — read-only explicit backup-chain
            view (the user-facing "show what's in the LKG right now" action, distinct from
            bootstrap's automatic fallback). Gates `AisetPermission.loadLkg`. Five outcome
            classes per amendment 11: `recovered` / `absent` / `unavailable` (caps.loadLkg=false
            — never a fake empty success) / `allBackupsInvalid` / `storageError`.
            NEVER writes to the authoritative source (LKG-01). No new `_commit` call site.
            Closes T-64 (`loadLkg` half); acceptance LKG-01.
      - [x] **4e-core-views DONE 2026-11-20** (validateOperations s4e-core-validate; getTree V1+V2a+V2b+V2c+V3; tree+doctor corpus 2094; core suite fully green at every step). `AisetService.getTree(id,{principal})` + `validateOperations`
            (amendment 14 mandatory list). `validateOperations` is `applyOperations(...,dryRun:true)`
            with the proper `validate` permission and the named surface — thin.
            `getTree` is the per-node capability report mirroring the baseline `tree.py`
            (462 LOC) observable surface. Tier 1 parity: extend the corpus with
            a `pipeline_views` area generated by **executing the baseline** (the
            area exists in `fixtures/python_compat/` — verify what it currently pins before adding).
      - [x] **4e-core-doctor + B6 corpus DONE 2026-11-20 (s4e-doctor-core; core 2068; 39 tests; zero new `_commit`, DOC-01 pre-gate + secret `fix:null` posture)** `AisetService.doctor(id,{principal, mode})` — the three repair classes
            + skipped reasons (amendment 9; DOC-01 "Doctor does not save a partially repaired invalid
            candidate"). Reuse `validateDocumentSource`, `applyOperations`, probes/observers
            (no new `_commit` site); the repair write goes through the existing single gate.
            Tier 1 parity: new `fixtures/python_compat/doctor/` area generated by executing `doctor.py`.
      - [ ] **4e-core-rollback** `AisetService.rollback(id,{principal, toRevision|toLkg})` —
            promote an LKG copy back to the authoritative source as an explicit operation
            with confirm. **Adds a third `_commit` call site**: this needs the coordinator's explicit
            approval before the slice is dispatched (the two-call-site invariant
            is load-bearing per memory/context.md).
- **§4e design: `getTree` + `doctor` (authored 2026-11-20); §4f UI design: section D below
  (authored 2026-11-22, session s4f-ui-design)** — DESIGN ONLY for the
  two remaining mandatory amendment-14 operations and for the Stage-4 panel surfaces; no code is written by these sections. It closes the "requires design-slice first" gate on 4e-core-views (getTree half) and supplies the contract 4e-core-doctor needs. Every quoted shape was
  **produced by executing the pristine baseline** `main` @ `d4adb45cff867811e69c7439f22a9df93b0d01a9`
  (the reference clone), not transcribed from prose: the probe calls and their verbatim outputs are the evidence index at the end. Governing rules held throughout: the shared `_governingNode` secret gate (SEC-01), the single write path (amendment 8), the two-`_commit`-site invariant (`memory/context.md` T-61), and amendment 38 (no filed Python defect is reproduced; a newly observed one is
  **proposed**, never silently fixed or silently copied).

  #### A. `AisetService.getTree`

  **A1 — Signature and result types.** The baseline entry
  (`service.tree` at `service.py:714` → `tree.build_tree` at `tree.py:59`) returns a fixed 9-key envelope; the exact executed top-level payload and its key order:

  ```python
  svc.tree("demo", principal=Principal.demo())            # document "demo" = examples/config.json5
  # ['document', 'path', 'view', 'revision', 'descriptor_revision',
  #  'invalid_on_disk', 'loaded_from', 'exists', 'node']
  ```

  Dart shape (contract additive, mirrors the `AisetValueResult` read-result idiom in `results.dart`):

  ```dart
  Future<AisetTreeView> getTree(
    String documentId, {
    String pointer = '',
    AisetTreeViewMode view = AisetTreeViewMode.source,
    required Principal principal,
    String? locale,
  });
  ```

  - `AisetTreeViewMode` — `enum { source('source'), effective('effective') }`; an unknown name is
    refused `BAD_REQUEST`, baseline-verified:
    `BadRequest(code='BAD_REQUEST', message="view must 'source' or 'effective'")`.
  - `AisetTreeView` — `document, path, mode, revision, descriptorRevision, invalidOnDisk,
    loadedFrom, root`. `loadedFrom`/`invalidOnDisk` carry the DECISION(loaded-from-precise-token) rule unchanged (the precise adapter token, never `StorageMode.label`).
  - `AisetTreeEntry` — immutable recursive value: `path`, `exists`, `accessDenied`,
    `origin` (`Map<String,Object?>`, from `Provenance.toMap()`), `kind` (`AisetTreeKind`), `capabilities` (`AisetNodeCapabilities`), `valueText` (`String?`, only in source mode), `effectiveValue` (`Object?`, only in effective mode), `comments` (`List<String>`, only when non-empty), `field` (`Map<String,Object?>?`, the descriptor `describe()` projection, pointer-addressed), `type` (`String`/`'undeclared'`), `apply` (`String?`), `matchedOption` (`int?`), `template` (`AisetTemplateInfo(name, defaultText)?`), `additionalChild` (`Map?`), `children`/`items` (`List<AisetTreeEntry>`).
  - `AisetTreeKind` — `enum { leaf, objectNode('object'), array, arrayItem('array_item'), dynamicKey('dynamic_key'), undeclared }`.
    The six baseline strings were all observed; the full set is `{leaf, object, array, array_item, dynamic_key, undeclared}` (`tree.py:435 _kind_of`).
  - A `source`-mode entry NEVER carries an `effectiveValue` field —
    executed: `/plain` in source view → keys `[path, exists, access_denied, origin, kind, capabilities, value_text, field, apply, type, children, items]`, no `effective` key. The Dart type models this as a sealed `AisetTreeValue` (`storedText(String?)` / `resolved(Object?)` / `denied`), so a view leak cannot happen at compile time.
  - **The envelope (A1) and the per-node fragment (A2) honor the
    baseline's DENY-not-redact rule differently** (below): a whole-tree snapshot must still render non-secret rows, so the secret position is DENIED per-fragment, never redacted whole-document.

  **Capability keys — VERBATIM from the executed baseline.** The
  always-present six, then three conditional keys, emitted in this fixed order (`tree.py:41 Capabilities.to_dict`); union across the 91-node demo tree, in first-seen order:

  ```
  ['edit', 'add', 'remove', 'reorder', 'add_child', 'remove_child', 'key_options', 'key_pattern', 'unsupported']
  ```

  Conditional keys appear ONLY when non-empty/non-null. Executed capability dicts (verbatim):

  ```
  /logging/levels   {"edit":true,"add":false,"remove":false,"reorder":false,"add_child":true,"remove_child":true,"key_options":["workers","http","webui"]}
  /logging/sinks    {"edit":true,"add":false,"remove":false,"reorder":false,"add_child":true,"remove_child":true,"key_pattern":"^[a-zA-Z][a-zA-Z0-9_]*$"}
  /resources/0      {"edit":true,"add":false,"remove":true,"reorder":true,"add_child":false,"remove_child":false}   # array_item: remove/reorder on the ITEM
  /credentials      (all-perms) {"edit":true,"add":false,"remove":false,"reorder":false,"add_child":true,"remove_child":false}
  /credentials      (no readSecret) {"edit":false,"add":false,"remove":false,"reorder":false,"add_child":false,"remove_child":false}
  /hk (hooks node) {"edit":false,...,"unsupported":"hooks"}   # whole subtree reports unsupported: "hooks"
  ```

  > **Note (2026-11-20, after A47–A50 filed):**
  the baseline capability values printed above for union
  `/shape/` add_child and for an array-container's
  own `remove` are NOT consistent with the baseline's own write path; that is
  the substance of upstream items **A48** and **A49**. Our `getTree` already
  derives those flags from the SAME `_authorizeAdd`/`_authorizeRemoval` seams
  `applyOperations` uses — i.e. the map IS the write path's answer, so the
  inconsistency cannot recur (test "the capability map is the write path's
  answer row-by-row"). The design's V3 corpus work must therefore
  register those rows as divergences (report: A48 / A49), and the
  `edit` rule for an absent read-only child follows
  baseline value now but is also filed as **A50** for a
  future correction of our own `edit` predicate when
  `edit` is also routed through a probe.
Dart: `AisetNodeCapabilities` serializes through one `toMap()`; `key_options`/`key_pattern`/`unsupported` are conditionally emitted exactly as the baseline does. The `unsupported` reason string is a bare `"hooks"` here; amendment 9 already covers hook-support reporting on validate/apply surfaces, so no new reason constant is introduced.

  **A2 — Permission mapping and the DENY-not-redact secret rule.**
  Exact Dart constants, mapping baseline `service.tree` (`service.py:729`) and `tree.py:147`:

  | Operation | Dart gate constant | Baseline spelling |
  |---|---|---|
  | view = `source` | `AisetPermission.readSource` = `'settings_read_source'` | `settings_read_source` (`service.py:729`) |
  | view = `effective` | `AisetPermission.readEffective` = `'settings_read_effective'` | `settings_read_effective` (`service.py:729`) |
  | secret fragment read | absence of `AisetPermission.readSecret` = `'settings_read_secret'` ⇒ per-fragment DENIAL | `can_read_secret=principal.has("settings_read_secret")` (`service.py:739`) |

  - The secret rule is **DENIED, not redacted, at fragment (node) scope** —
    the explicit baseline code comment: `# A fragment containing an inaccessible secret is denied, not redacted.` (`tree.py:148`). Executed (no-`readSecret` `reader`):
    `/credentials` entry → `access_denied=true`, `value_text=null`, `capabilities` all false; the whole subtree is denied because the compiler inherits `secret` into descendants (`_subtree_has_secret`, `tree.py:216`).
  - **This matches our own matrix discipline.** The
    `pipeline_views` case `view_get_secret_denied` pins `get`'s per-pointer
    **DENIAL** (`errorCode: SECRET_ACCESS_DENIED`), while
    `view_effective_secret_denied` (divergence A40) pins whole-snapshot
    **projection** for `load`; `getTree` takes the `get` posture per
    fragment, because a tree snapshot that DENIED the whole document would make the non-secret rows unrenderable. The normative carrier is SEC-01 ("unavailable … on every surface") plus the TESTGAP-1 **SEC-01 surface matrix** (`secret_surfaces_test.dart:998`), whose stated rule is that a new data-returning `AisetService` surface MUST be added as a new matrix row.
    **`getTree` is exactly such a new surface and must be registered there**
    (the fixture that makes the rule bite is `defaulted-secret` — a secret that arrives only as a resolved DEFAULT, i.e. the A2 leak shape below).
    **The reviewer's pre-flag stands for `getTree`: every new read surface MUST route
    through the shared secret gate.** `getTree` asks the SAME `_governingNode` (`service.dart:316`) that `_authorized`/`get`/the candidate projection ask (`getTree`, a service member, reaches it directly), and adds NO second authorization or redaction path.
  - `getTree` throws (does not return a refused result): unknown
    document id → `NOT_FOUND`; missing view permission → `FORBIDDEN` (via the same `_require` used by `descriptorSourceOf`/`loadLkg`); `readSecret` absence is the ONLY partial-DENIAL (per-fragment, not caller-level), mirroring `tree.py:147`.
  - `locale` is a **pass-through to the descriptor metadata layer**, NOT a re-implementation:
    the Dart core already resolves multilingual `description`/`title` (amendments 41/46, `descriptor/localized_text.dart`). `getTree` reuses that resolution and reports the six-state leaf contract (amendment 2) through the value types.
  - **CORRECTED secret rule (amendment 38; do NOT reproduce the baseline).**
    Executing the baseline shows the leak: a node carrying `default: "SUP3R-SECRET-DEFAULT"` and `secret: true`, read by a principal WITHOUT `readSecret`, yields:

    ```python
    {"path":"/tok", "access_denied":true, "value_text":null, "effective":null,
     "field":{"type":"string","description":"the secret token","required":false,"nullable":false,
              "default":"SUP3R-SECRET-DEFAULT","apply":"restart","secret":true,"read_only":false}, ...}
    # "SUP3R-SECRET-DEFAULT" present in serialized tree? True
    ```

    The baseline nulls `value_text`/`effective` but STILL ships the descriptor's `default` and `description` in `field` — the secret's declared DEFAULT VALUE and its (possibly sensitive) description LEAK on a node explicitly marked `access_denied`. This violates SEC-01 ("a secret subtree is unavailable without permissions on **every** surface") and the DENIAL intent in the baseline's own comment. **No existing filed item covers this exact surface**: `local_aiset_python_notes.md` A40 is the `load` snapshot and A41 is change-events; `tree.py` is not named. So `getTree` MUST: on a DENIED fragment (`accessDenied == true`), strip the secret-value-bearing members from the `field` projection — at minimum `default` and `enum`/`const` for a secret-governed node — while keeping structural metadata (the key's existence, `type`, `secret: true`, `apply`). Assert this FIRST (see C3). For upstream, see **ESCALATE-2** (a new SEC-01 note to file).
    **Honest boundary (what the strip is and is not).** The stripped
    members are descriptor declarations, and the descriptor is not itself secret (amendment 49 Q5): a principal holding `descriptorRaw` can read the same declarations through `descriptorSourceOf`, and our `get` reports default/flags metadata for non-secret pointers. The strip is therefore NOT a claim that a descriptor default is confidential — it is contract consistency: a fragment that reports `accessDenied: true` must not simultaneously report what the value at that position would be. The `field` projection stays pointer-addressed for a non-`readSecret` reader (which also settles the A27-in-tree origin question: the baseline's own tree reports `origin={kind:'default'}` + `default_applied=true` for an absent-with-default node — executed — so `getTree` matches that, which is also what our `views.dart` A27 note and the `defaulted-secret` matrix fixture already assume).

  **A3 — The duplication decision (`_TreeModel` vs. the core serializer).**
  Options: **(i)** keep flutter's `_TreeModel` walker (`bindings.dart:156`/`_buildTreeModel:227`) as-is and make `getTree` a NEW core serializer for the remote/editor consumers only (two walkers); **(ii)** same split plus an ARCHITECTURE note and a consolidation TODO; **(iii)** ONE shared core serializer that `_buildTreeModel` is later refactored onto.

  **Decision: (iii), but the consolidation is a SEPARATE follow-up slice AFTER `getTree`
  lands.** Costed honestly against the green suites (flutter **212**, core
  **2008**):
  - The join logic IS duplicated: the flutter walker joins
    stored/effective trees + descriptor into rows, exactly what `tree.py` does; two copies of the six-leaf-state / DENIAL / union / dynamic-key rules is the highest amendment-38 drift risk (C1).
  - But refactoring NOW would put the **flutter 212** suite at risk in the
    same slice as a brand-new core surface: `_buildTreeModel` is load-bearing for `editor_tree_rendering_test.dart`, `editor_row_alignment_test.dart`, `ui01_breakpoint_test.dart`, `editor_structural_commands_test.dart` and `editor_search_status_test.dart` (row order, depth indent, absent keys, mask placement), and the tree payload does NOT carry the rendering-specific bits (depth, row sequence, redaction-PLACEHOLDER rows, `showAbsent` — a flag the baseline `tree()` has no parameter for). So a shared serializer needs a small presentation-extension design of its own.
  - Order: **(a)** core `getTree` (own consumer per A5; own tests), then
    **(b)** a dedicated refactor slice routing flutter's model onto it, gated by the
    flutter 212 suite. Between (a) and (b) the project knowingly carries two walkers — record it (the slice-3a "no tree→pointer walker" note in `memory/context.md` is the same known gap `_buildTreeModel` worked around).

  **A4 — Corpus / tier-1 strategy.** Extend the **existing `pipeline_views` area** rather than creating
  a new top-level `tree` area:
  - Rationale: `fixtures/python_compat/pipeline_views/` already holds 12
    `kind: "pipeline_view"` cases pinned via `run_view_case` (`tool/python/corpus_driver.py:871`), and two of them ALREADY pin the secret rule on a sibling surface — `view_get_secret_denied` pins `get`'s DENIAL of a secret fragment (the exact precedent for A2), and `view_effective_secret_denied` pins A40's redaction. `getTree` is "view = whole-subtree snapshot for an editor" — the same conceptual area, so new `kind: "pipeline_view"` cases with `query.op: "tree"` belong in `pipeline_views`.
  - Required `tool/` additions: (1) a `tree` branch in `run_view_case`
    that calls `service.tree("cfg", pointer, view=…, principal=…, locale=…)` and serializes the payload **deterministically** — `json.dumps(..., sort_keys=True)` for the `field` metadata maps (their key order is insertion-dependent and is NOT the contract; see A6/C1), and ordered lists for `children`/`items` (their order IS the contract, executed: `{ middle: 2, zebra: 1 }` with declared `zebra, alpha, middle` → child sequence `['/middle'(exists), '/zebra'(exists), '/alpha'(exists=false)]`, i.e. file order then declared-absent in declaration order). (2) New tree cases in `tool/pipeline_cases.dart` and registration in `tool/corpus_cases.dart`. (3) The `compatAreas` list (`packages/aiset_core/test/corpus_expectations.dart:80`) is UNCHANGED (the area already exists); only the area's `BASELINE` count grows, which the integrity test (`compat_corpus_test.dart:71`) recomputes from the files.
  - **Expectations are DERIVED BY EXECUTION** (amendment 24,
    amendment 32 "code and tests beat prose"): run `dart run tool/generate_corpus.dart --baseline "$AISET_PYTHON_BASELINE"` (with `PYTHONDONTWRITEBYTECODE=1`, clone untouched) so the baseline itself produces the stored output; never hand-transcribe these fixtures. The generator's own sha256 changes (editing `tool/`), so the whole corpus is regenerated together.
  - **Divergence handling** (amendment 38): the corrected-secret-`field` case
    (A2, the `SUP3R-SECRET-DEFAULT` leak) is registered as a divergence: the case keeps the **baseline bytes as evidence** (the leaked `field.default`), carries a `divergence` block naming the report item, and the Dart `expected` asserts the CORRECTED output (stripped). This satisfies the `compat_corpus_test.dart:108` anchor grammar `^(?:[AF]\d+|PENDING-A\d+|SPEC5-FLUTTER-EXT|SPEC26-[A-Z]+)$` — use `PENDING-A<NN>` (the recognized placeholder for a defect not yet filed upstream) until the note is filed, then re-baseline to `A<NN>`. It is NEVER a skipped test.

  **A5 — Honest justification beyond the amendment-14 checkbox.** `getTree` is not a box-tick:
  its principal real consumer is the **remote `GET /tree` route** — verified at `httpd.py:209`:

  ```python
  if method == "GET" and route == "/tree":
      result = service.tree(_one(query,"document"), _one(query,"path") or "",
                                view=_one(query,"view") or "source", principal=principal,
                                locale=_one(query,"locale"))
      return _json(start_response, 200, {"ok": True, **result})
  ```

  Amendment 10 mandates that a `remote_api` `aiset_service` backend "provides aiset operations, **tree**, validation, revisions and apply". Honest current state (grep-verified): our `aiset_remote` does not call `/tree` today (its service-profile adapter covers load/save/revisions; the tree surface is not among the pinned endpoint set at `local_aiset_python_notes.md` L1124), so a `getTree` contract is the precondition for any client of that route, and Stage-7 remote certification cannot align the reply without one. Independently, amendment 15's mandatory generated-tree editor (UI-02) needs the per-node capability contract this operation defines, and tier-2 parity (amendment 32) lists the same logic ("tree") as Flutter-native-scope work. So the operation earns its place on three grounds (the real remote route, the amendment-15 editor tree, tier-2 same-logic), not only because amendment 14 lists the name.

  **A6 — Bounded slice breakdown and acceptance IDs.** `getTree` is one
  operation but the serializer + capability matrix + corpus are substantial, so it lands in three fresh sessions (the project's oversized-brief rule):
  - **Slice V1 — types + serializer (core).** `AisetTreeView`/
    `AisetTreeEntry`/`AisetNodeCapabilities`/enums, `getTree` gated through `_require` + the shared `_governingNode` secret DENIAL (incl. the A2 `field`-strip correction). Acceptance:
    **UI-02** (tree shape the editor needs) + **SEC-01** (DENIAL + corrected
    strip). No flutter change yet.
  - **Slice V2 — capability matrix + subtree-structure tests.**
    Pins the full capability-key behavior (6 + 3 conditional), the `hooks → unsupported` DENIAL, array item `remove`/`reorder`, the dynamic entry `remove`, and the denied-node-keeps-structural-fields-but-strips-secret-defaults case. Acceptance: **UI-02** (capabilities drive the editor's add/remove/reorder controls).
  - **Slice V3 — corpus extension.** `pipeline_views` tree cases + the A2 divergence;
    regeneration run; `compat_corpus_test`/`pipeline_corpus_test` integrity green. Acceptance: **DSC-01**/**RES-01** (the amendment-24 tier-1 areas: "source and effective trees"). **Proposed overlay ID** (NOT to be added to `SPEC_.md` by this design; for the consolidation owner): **TREE-01** — "getTree returns one authorized, revision-consistent subtree snapshot whose per-node capabilities match the executed baseline; a secret fragment is DENIED-not-redacted and leaks no secret descriptor metadata." This fills the amendment-14 gap where `getTree` currently has **no dedicated acceptance ID** (OPS-01 covers six staged write operations, UI-02 covers editor features, DOC-01 covers doctor).

  #### B. `AisetService.doctor`

  **B1 — Signature and result shape.** Baseline `service.doctor`
  (`service.py:435`) → `doctor.doctor` (`doctor.py:155`); the report is `DoctorReport.to_dict()` (`doctor.py:137`). Executed top-level keys and order, verbatim:

  ```python
  svc.doctor("demo", principal=Principal.demo()).to_dict()
  # ['ok', 'document', 'revision', 'descriptor_revision', 'valid', 'issues',
  #  'fixes', 'skipped', 'applied', 'new_revision']
  ```

  Dart:

  ```dart
  Future<AisetDoctorReport> doctor(
    String documentId, {
    required Principal principal,
    AisetDoctorFixRequest fix = const AisetDoctorFixRequest.none(),
    RevisionPair? expected,
  });
  ```

  - `AisetDoctorReport` — `document`, `revision`, `descriptorRevision`, `valid`,
    `issues: List<AisetDoctorIssue>`, `fixes: List<AisetDoctorFix>`, `skipped: List<AisetDoctorSkip>`, `applied`, `newRevision`. (The wire `ok: true` is the transport envelope's, not part of the Dart value; the transport codec in `aiset_remote` re-adds it.)
  - `AisetDoctorIssue` (`DoctorIssue.to_dict`, `doctor.py:67`) — keys `path, rule, message,
    severity, fix` always; conditionally `line`, `column`, `suggestion`, `fix_path` (only when `!= path`), `before`/`after` (only when `fix != null`), `resolved` (only when true). Executed example (mixed doc, `fix=false`):
    `{"path":"/http_port","rule":"maximum","message":"Must be at most 65535","severity":"error","fix":"clamp","before":70000,"after":65535}`.
  - `AisetDoctorFix` (`DoctorFix.to_dict`, `doctor.py:103`) — `path, action, rule, class, before,
    after` (`action` ∈ `set` | `drop`; the wire key is `class`, mapped to Dart `fixClass`). The internal `operation` dict is planning state and is NOT serialized (baseline drops it in `to_dict`).
  - `AisetDoctorSkip` (`DoctorSkipped.to_dict`) — `{path, reason}`.

  `fix` argument semantics (baseline `_normalise_classes`, `doctor.py:450`):

  ```python
  FIX_CLASSES   = ('clamp', 'coerce', 'drop_unknown')   # doctor.py:43
  SAFE_CLASSES  = ('clamp',)                          # doctor.py:45
  ```

  | `fix` value | Dart | classes applied |
  |---|---|---|
  | `False`/omitted (report-only default) | `AisetDoctorFixRequest.none()` | ∅ |
  | `True` (safe auto-repair) | `.safe()` | `{clamp}` |
  | `"coerce"` (str) | `.one(coerce)` | `{coerce}` |
  | `["clamp","drop_unknown"]` | `.classes({clamp, dropUnknown})` | those |
  | `["nope","clamp"]` | any unknown name | throws `BadRequest(code='BAD_REQUEST', "Unknown fix class(es): nope")` — a CALLER error thrown BEFORE any read, so it is NOT a `skipped` entry |

  **B2 — The three repair classes (exact baseline names) and mode.** `AisetDoctorFixClass {
  clamp('clamp'), coerce('coerce'), dropUnknown('drop_unknown') }`. Behavior, from the executed classifier (`doctor.py:327 _classify`) and `_plans` (`:384`):
  - `clamp` (SAFE) — rule `minimum`/`maximum`, value is a number → `set` to the bound.
    Executed: `/http_port 70000 → {"action":"set","rule":"maximum","class":"clamp","before":70000,"after":65535}`.
  - `coerce` — rule `type`, stored value a quoted string whose literal is unambiguous
    (`_coerce`, `doctor.py:513`; a `${` template or non-numeric/bool literal returns None) → `set`. Executed: `/admin_port "9000" → {"class":"coerce","before":"9000","after":9000}`; `/enabled "true" → {"before":"true","after":true}`. `int`/`number` go through Python `int()`/`float()` — **the A34 `float()`-collision risk is NOT reproduced**: Dart coerces through the canonical integer/BigInt lattice of `docs/grammars.md` §2 (amendment 38), so a `> 2^53` value is never silently equated.
  - `drop_unknown` — rule `undeclared_field` → `drop` of `fix_path ?? path`. Executed: `/stale_key
    → {"action":"drop","class":"drop_unknown","before":null,"after":null}`. A rename hint may attach as `suggestion` (executed): `"did you mean 'enabled'? (rename it instead of deleting)"`.
  - `union` rule → `drop_unknown` of the union's single undeclared key (executed: a
    `union` diagnostic whose message names an `undeclared_field` yields a plan). Everything else (`required`, `const`, `enum`, `pattern`, string length, secrets, read-only, unresolved templates) is **report-only** with `fix: null`.

  **B3 — HARD CONSTRAINT: doctor-apply writes go through `applyOperations`; ZERO new `_commit`
  call sites.** The state today has **exactly two** `_commit` call sites, both inside the single write gate: `applyOperations` at `service.dart:805` and `importDocument` at `service.dart:1230` (`_commit` itself is defined at `service.dart:1748`). This is load-bearing (`memory/context.md` T-61 / DECISION(notify-gate)) and 4e-core-rollback already flags that a THIRD site needs separate coordinator approval. **Doctor must NOT add one.** The mechanism (mirrored from the baseline, which itself does this): `service.doctor` PLANS operations and then commits by calling the existing `applyOperations(documentId, operations, expected: ..., principal: principal)` — exactly as the baseline does (`doctor.py:255 service.apply_operations(...)`), never by calling `_commit`/`_awaitWrite` directly. Read-only doctor runs (`fix` = ∅) invoke no write path at all (executed D1/D4: `file unchanged: True`).
  - **Batch ordering equivalence.** The baseline orders the repair batch so it is
    applicable (`_ordered_operations`, `doctor.py:424`): all `set` ops first (in plan order), then all `drop` ops sorted innermost-first and array-index-descending so an early removal cannot shift a later path (`_removal_key`, `:440`). Executed proof, mixed set+drop plan:

    ```
    ordered:  set /http_port, set /admin_port, drop /list/10, drop /list/0, drop /aaa/z
    removal_key /list/0 = (2, (-1, 0));  /list/10 = (2, (-1, 10))   # reverse-sort ⇒ 10 before 0
    ```

    `applyOperations` commits one batch atomically (amendment 8), so the Dart doctor must build the SAME ordered operation list and hand it to `applyOperations` unchanged (the operation kinds `set`/`drop` are already in `AisetOperationKind`).

  **B4 — Permissions.** Gate order (baseline `doctor.py:165` then `:209`):
  - **read**: `AisetPermission.readEffective` (`'settings_read_effective'`) is
    required for any call — executed (no perms): `Forbidden(code='FORBIDDEN', "Principal 'anon' lacks settings_read_effective")` raised before any read.
  - **write (apply only)**: a `fix` that yields a requested repair additionally
    requires `AisetPermission.write` (`'settings_write'`); missing → every requested path is SKIPPED with reason `forbidden: <message>` — executed (a read-only principal asking to repair): `skipped: [{"path":"/http_port","reason":"forbidden: Principal 'reader' lacks settings_write"}, {"path":"/stale_key","reason":"forbidden: Principal 'reader' lacks settings_write"}]`, `applied: false`, file unchanged.
  - **Secret posture**: cite the **s4c-fix import precedent** and adopt the SAME one —
    a repair whose operation touches a secret-governed position requires `editSecret`, enforced by the EXISTING per-operation authorization inside `applyOperations` (`authorization.dart`), NOT a new doctor gate. Executed baseline proof that the gate is the per-operation one, not `_blocked`:

    ```
    descriptor: /credentials{ api_key(secret), password(secret) }  +  undeclared /credentials/junk_key
    _blocked('/credentials/junk_key') = None        # NOT blocked: its own ancestors are non-secret
    demo (has edit_secret), fix=[drop_unknown] → fixes:[drop /credentials/junk_key], applied=true  (WRITES under the secret subtree)
    write-only (no read/edit secret)         → fixes:[], skipped:[{"path":"/credentials/junk_key",
                                                 "reason":"Path '/credentials' is a secret subtree"}], applied=false, file unchanged
    ```

    So an under-secret repair is attempted, and the write authorization (which maps to our `editSecret` gate) refuses it with the `SECRET_ACCESS_DENIED` message `Path '<parent>' is a secret subtree` (baseline `service.py:949`). Dart reaches the identical outcome through `buildCandidate`'s authorization + `subtreeHasSecret` (`authorization.dart:599`), because the doctor delegates the write to `applyOperations`.
  - **Unreadable-secret paths are SKIPPED, never guessed and never leaked.** A secret leaf or
    a node with a secret/read-only/const ancestor is classified `fix: null` (no class) by `_blocked` (`doctor.py:465`) — executed: `_blocked('/credentials/api_key') = "secret"`, `_blocked('/version') = "read-only"`, and `/credentials` itself is `"None"` (a non-secret container). The comment states the reason: a fix reports `before`/`after`, so a secret node would leak its value through the report even when the write is refused — so the doctor stops one level earlier (no class, no values). Executed leak-safety check: with `api_key: "8080"`, `8080` appears NOWHERE in the serialized report.
  - **`valid` semantics** (amendment-8-aligned): `valid` on the returned report = "the
    document is currently valid" (executed D6 → `valid: false`, D3 applied-success → `valid: true`). It is NOT `state is not None` (that baseline internal is always `True` when the file parses; irrelevant to the Dart contract).

  **B5 — DOC-01 composition with the amendment-8 atomic batch.** DOC-01 says "Doctor does not
    save a partially repaired invalid candidate". The composition: the doctor's repairs are ONE batch handed to `applyOperations`, which commits **all-or-nothing under one conditional write** (amendment 8), AND the doctor pre-checks that the whole requested batch makes the document **fully** valid before attempting the commit. Executed partial-repair proof (a clampable `/http_port` PLUS a report-only `/log_level` union violation):

    ```json
    {"applied": false, "new_revision": null, "valid": false,
     "fixes": [],
     "skipped": [{"path":"/http_port","reason":"the document would still be invalid: /log_level [union]"}]}
    ```

    with `FILE WRITTEN? False`. So the atomic batch (all-or-nothing) is COMPOSED with the doctor's all-repaired-or-nothing gate (don't attempt the batch unless it will fully validate), and **no partial save occurs in the baseline** — this is CONVERGENT, not a divergence. The one baseline internal behavior we deliberately DO NOT copy is the temporary `logging` level suppression around the write (baseline `doctor.py:248-263`) — that is a tier-3 logging detail with no product-semantics effect; the Dart doctor simply does not duplicate that log-suppression.

  **B6 — Corpus: the new `doctor` area, minimum viable slice 1.** A NEW top-level
    area `fixtures/python_compat/doctor/` is required (amendment 24 explicitly lists "doctor reports and repairs" as a checked area; none exists today — verified: `ls fixtures/python_compat/` has no `doctor`). This means: (1) a new `run_doctor_case(case)` runner in `tool/python/corpus_driver.py` registered in `RUNNERS` (`:1292`) under `kind: "doctor"`; (2) cases in a new `tool/doctor_cases.dart` added to `generatorFiles` (`generate_corpus.dart:53`) and `tool/corpus_cases.dart`; (3) `"doctor"` added to `compatAreas` (`corpus_expectations.dart:80`) — the integrity test then requires its `BASELINE` count (auto-produced on regeneration). Determinism rule for the runner: strip content-addressed `revision`/`new_revision`/`descriptor_revision` (`sha256:…`) tokens from the stored expectation (they pin nothing behavioral) and store the remaining payload with `sort_keys=True`. Minimum-viable scenario set for slice 1 — **each one justified by the exact baseline execution in this design** (so the expectation is derived-by-execution, not invented):
    1. `doctor_report_only` — mixed broken doc, `fix=false`: issues carry their
       `fix` class; `skipped` = two `class not requested: <c>`; `applied=false`; file unchanged (executed D1/D4).
    2. `doctor_safe_apply_ok` — only a clampable `maximum`, `fix=true`: `applied=true`,
       one fix, `new_revision` present, file changed, `/http_port → 65535` (executed D3).
    3. `doctor_partial_refuses` — clamp + report-only union: `applied=false`, skipped
       `the document would still be invalid: /log_level [union]`, **file unchanged** (executed D6 — this is the DOC-01 case).
    4. `doctor_forbidden_skip` — repairable doc, `fix` requested,
       read-only principal: skipped `forbidden: Principal 'reader' lacks settings_write` per path; file unchanged (executed D4).
    5. `doctor_secret_blocked` — secret leaf with a type error: `fix=null`
       (blocked), NO `before`/`after`, `applied=false`; a secret VALUE never appears in the report (executed D7/D7b).
    6. `doctor_secret_subtree_denied` — undeclared key under a secret-bearing object,
       no-`editSecret` writer: skipped `Path '/credentials' is a secret subtree`; file unchanged (executed C2).
    7. `doctor_rename_hint` — `enabld` typo → suggestion `did you mean 'enabled'? (rename it instead of
       deleting)` (executed D11).
    8. `doctor_parse_error` — unparseable doc: one `rule: "parse"` issue at `path: ""`,
       `applied=false`, file unchanged (executed D9).
    9. `doctor_coerce_ambiguous` — an int node holding the quoted string
       `"12a"` (does not convert): `rule: "type"`, `fix: null`, `fixes: []`, `applied=false`, file unchanged — executed on the demo descriptor:
       `admin_port: "12a"` → issue `{"path":"/admin_port","rule":"type","fix":null}`, fixes `[]` (the `_coerce` `int("12a")` → `ValueError` → `None` path, `doctor.py:526`).
  - Divergence: none expected for the base doctor set (the
    behavior is sound); if the corrected `float()`-coerce (A34) or a newly-observed defect changes an output, it is a registered `divergence` block with the anchor grammar above, asserting the corrected value.

  #### D. Stage-4 UI surfaces: Import / Export / Doctor / LKG panels

  **DESIGN ONLY** (authored 2026-11-22, session s4f-ui-design) — the panel contract the 4e-ui
  implementation slices build against. It resolves the open `C4` ESCALATE questions for the UI surface
  and fixes the component, state-machine, permission and error-handling rules for the five Stage-4
  surfaces (Import, Export, Doctor, LKG, Source). It writes no code and no widget tree. Every
  rule below is stated against the ALREADY-LANDED core contracts (`importDocument` §4a/4c,
  `exportDocument` §4b, `doctor` §B, `loadLkg` §4e-core-lkg, `getTree` §A, 4d's `loadSource`/
  `loadDescriptorSource`/`_SourcePanel`) — the panels add no core operation, no second
  authorization path, and no new `_commit` site.

  **Slice breakdown for dispatch** (one fresh session each, the project's bounded-brief rule):
  **[DONE 2026-11-22: UI-1, UI-2a]** shared panel scaffold + the `toolbar-operations` overflow control + ARB key skeleton + the
  re-pinned wrap assertions (UI-1); Doctor display panel (UI-2a, ARB 153). Remaining: **UI-2b**
  (fix checkboxes+Apply), UI-3..UI-5. **UI-1b** the capability-source migration (controller `can*` → the `getTree`
  map; see D6 ESCALATE-1 — it is §A3's already-scheduled consolidation step (b) and is gated by the
  existing flutter suite, not by a panel slice); **UI-2** Doctor panel (D3); **UI-3** Export flow
  (D2, the `AisetExportSink` seam); **UI-4** Import flow (D1, the `AisetImportSourceReader` seam — the largest
  slice, may split preview/commit); **UI-5** LKG panel (D4) INCLUDING the "use as Import source" wiring, which
  depends on UI-4. UI-1 must land before the panel slices; UI-1b is independent of the panels and
  follows §A3's order; the example/showcase (4g) wires the real host seams.
  > **[DONE 2026-11-28 (documenter), verified through the V1.0.0 loop]: UI-1b,
  > UI-2b, UI-3 (Export + sink seam), UI-4a (Import + reader seam), UI-5 (LKG panel + the
  > "use as Import source" hand-off) and UI-6/4g (`examples/showcase`) have all landed.
  > All four operations entries are now LIVE per §D0 (Import/Export gated on their
  > host seams being wired — disabled with the honest hint otherwise, verified
  > semantically in `basic_editor`; Doctor and LKG are unconditional — so the
  > UI-1-era "present but disabled" state is superseded). Finding T4-02
  > (the §D3 conflict rung being unreachable) is CLOSED 2026-11-29: the
  > delegated-write conflict detection shipped and the regression test
  > UI2b-05 pins the rung plus its recovery (see the 4e-ui progress note).
  > Current green counts: `aiset_flutter` 256, `basic_editor` 47, `showcase` 4.

  **D0 — Shared rules for all panels.** Inherited by D1–D5; a panel overrides them only where it says so.
  - **Placement and interaction model — inline, dialog-free.** Each operation gets one collapsible
    panel stacked in the editor body slot in `_SourcePanel`'s manner (a bounded, self-scrolling viewport between the
    toolbar and the tree, so amendment 16's fluid reflow holds on the 360 px and 1600 px breakpoints).
    All async user flows are therefore **state machines of an inline panel**, never modal
    dialogs: the current library code uses NO `showDialog`/`Navigator` route (grep-verified at design
    time) precisely so the bare-tree `ensureHostBasics` contract (no forced `MaterialApp`, amendment 16)
    holds; 4e-ui does not introduce the package's first overlay route. The Doctor report doubles as the
    diagnostics surface for the document (the existing diagnostics panel stays as-is; Doctor rows
    additionally link into the tree, D3).
  - **Trigger — one overflow command, `toolbar-operations`, last in the `Wrap` run.** The four document
    operations (Import JSON5, Export JSON5, Doctor, Last known good) live in a single overflow control
    AFTER `toolbar-source`; per-command enablement uses the controller's existing vocabulary
    (`canWrite`/`canValidate`, `principal.has(...)`) and is ADVISORY only — the service re-checks every call
    verbatim (HUI-09). Consequences the UI-1 slice MUST handle, not argue around: (a) the 4d rule
    "`toolbar-source` is listed LAST so earlier `Wrap` children keep their placement" is superseded — `toolbar-operations`
    becomes the last child; the pinned assertions in `editor_raw_source_test.dart` (the 360 px wrap sweep with Source open,
    the wide-surface single-line fit) and `ui01_breakpoint_test.dart` are re-pinned for the extra control;
    (b) the overflow mechanism is pinned by test to render under a BARE tree (no `MaterialApp` ancestor) — if the
    framework's anchored menu cannot satisfy that, the fallback is an inline expanded command list toggled by the
    same control (same keys, same semantics, no route); the contract fixes the
    BEHAVIOR (one reachable command per operation, each hint-bearing per amendment 40), not the widget class.
  - **Seams are optional parameters; no seam means a disabled command, never a fake.**
    `AisetEditor` (and through it the shells) gains optional host-injected seam parameters; the
    import/export flows bind them (D1/D2). With no reader/sink wired, the corresponding menu item renders DISABLED
    with a hint naming the missing host seam — an honest affordance, never a simulated picker, and never an
    in-library disk/browser-IO path (the library stays platform-neutral; the repository path-hygiene scans stay green).
  - **One generation guard per panel (the 4d pattern, generalized).** Each panel owns its fetch epoch: opening
    starts a fetch; closing DROPS the panel's buffers (a report, an imported source text, a recovered copy, an exported
    text are all document-derived — none may outlive the panel); a snapshot-revision change while the panel is open
    bumps the epoch, drops the buffers and refetches behind the guard, so a reply for an old revision never paints over a newer one (the exact
    `_sourceRequestId` rule of `_SourcePanel`). In-flight single commands are guarded the same way the toolbar guards
    Apply/Validate (`_busy` early-return), so a double tap cannot fire two reads.
  - **Thrown refusals are caught and rendered, never allowed to escape.** `getTree`, `doctor` and `loadLkg` THROW their caller
    errors (`NOT_FOUND`, `FORBIDDEN`, `REVISION_CONFLICT`, and `BAD_REQUEST` for an unknown fix class); `importDocument`/
    `exportDocument` answer with a result `failure`. Every panel call site wraps the call and maps the `AisetFailure` to its stable
    code + an ARB message (the amendment-26 code-keyed channel already used by the status line), plus the standard
    "Reload" nudge when the diagnosis may be stale. No panel may log or echo a value.
  - **ARB (amendment 40).** Every new label, hint, menu item, confirmation prompt, outcome line, skip reason and empty-state is a new
    ARB key — no user-facing literal in library code. Naming scheme: panel prefix + role, e.g. `actionImport`, `hintImport`, `actionExport`,
    `hintExport`, `actionDoctor`, `hintDoctor`, `actionLkg`, `hintLkg`, plus `import*`/`export*`/`doctor*`/`lkg*` message keys (e.g. `doctorClassClamp`,
    `lkgOutcomeAbsent`, `importStaleReview`, `exportSecretStrippedLabel`). The implementation slices add keys incrementally with their
    `@`-entries, re-run `flutter gen-l10n` (the generated `app_localizations*.dart` are TRACKED build input), and update the goldens
    (`test/test_utils/l10n_goldens.dart`) and the parity test title ("all N chrome resources …", N = 132 today) in the same change.
  - **Values-free reporting, mask-when-secret.** Panels render pointers, rules, counts, codes and revision tokens. Where the core
    itself carries a value (`AisetDoctorIssue.before`/`after` are typed `Object?` and DO carry the clamp/coerce endpoints for
    non-blocked positions — design B1/B2), the UI shows the value ONLY at a position the principal's authorized view already
    exposes, rendered with the existing amendment-44 mask + explicit reveal when the governing node is
    `secret` — exactly the `editor_rows.dart`/search-hit posture, and exactly what DOC-01's leak-safety execution proved the core guarantees (a secret's value appears
    NOWHERE in the report). No placeholder, redaction or re-encoding is ever produced by a panel (SEC-01 + the "no second redaction" rule).

  ##### D1. Import flow (core: `AisetService.importDocument`)

  **Scope for 4e-ui: MERGED import only.** `importDocument` (the amendment-49 merge path) is the landed
  core operation. Amendment 12's whole-document **replacement** import is explicitly NOT part of
  4e-ui: it would need the raw-candidate commit posture of `save`, is not what any landed slice ships, and the
  `AisetImportDiff.removed` list is already shaped for it when it is authorized later. The UI-4 contract
  below therefore has no replace/merge mode switch — the menu item imports the selected file
  AS A MERGE, and a note in the confirmation says so.

  **Source input seam.** The contract is an async **text reader**, not a file path
  (the library never touches disk; the host may answer from a file picker, a drag-and-drop buffer, a
  clipboard paste, or an HTTP download — all are `String` sources to the core). New typedef:

  - `AisetImportSourceReader = Future<AisetImportSourceResult?> Function()` — invoked by the "Import JSON5" command. `null` = the user
    cancelled (IO-06: nothing changes, no status error, no state touched). `AisetImportSourceResult` is a
    package-level value `{ text (String), displayName (String?) }`: `text` is the raw JSON5 source, `displayName` is the
    human label for the review panel (a file name the host chooses to share — OPTIONAL, and the UI shows the LABEL,
    never a path the library must not store or display). A host-side read failure returns a typed
    outcome the panel renders by code, same as the D0 refusal channel. The core's own size/encoding limits (the
    amendment-12 sequence's first two steps) are enforced at parse time by the pipeline (`Limits` profile, `PARSE_ERROR`/
    `BAD_REQUEST` answers); the UI adds NO second size rule — it surfaces whatever the pipeline reports.
  - The 4g showcase/example wires a real reader (a native file picker; a Web file-input download). Until a host wires
    one, the command is present but DISABLED with the seam hint (D0) — never hidden, so amendment 12's "mandatory in all three modes"
    stays visible on every supported surface.

  **State machine.** `closed → reading → reviewing → committing → finished` / `refused(code)`;
  all states are panel-local widget state (the D0 guard applies):
  1. `reading` — the seam is in flight; busy, re-entry blocked.
  2. `reviewing` — the panel holds the source text and runs the PREVIEW exactly as §4a's dry run defines it:
     `importDocument(documentId, text, principal: principal, preference, arrayMode, loadPreference,
     preserveLocalSecrets, dryRun: true)`. Gate: `validate` (the dry-run gate). The review shows, in this order:
     - the active flags: `preference` (`base`/`update`), `arrayMode` (`replace`/`both`/`object`), `loadPreference`
       (`loaded`/`existing`), `preserveLocalSecrets` (on/off), `displayName`;
      - the preview outcome: `validation` (valid + its issue list) and the `failure` of the stage that stopped —
        an invalid incoming source is a `VALIDATION_ERROR` answer with its issues (IO-03/IO-04; nothing was stored, say so),
        `NOT_FOUND`/`FORBIDDEN` are the caller refusals; `stored`/`write` are only ever true after `committing`;
     - **the diff preview**: `AisetImportDiff` lists the affected pointers with their added/changed/removed class — the landed diff
       walks the two trees to a bounded depth (today the core's `_importDiffDepth = 2` levels, root excluded), sorted and
       pointer-only by construction (§4a contract: "pointers only, never values"). The panel renders what it gives and does NOT
       claim per-pointer value views (there are none to give). Two honest affordances: (a) a "View merged result" section
       showing the returned `candidateText` — the SEC-01-projected candidate the core already computed — through the SAME read-only
       text body as the Source panel (D5), NOT an editor; (b) the existing search/tree
       stay pointed at the CURRENT snapshot until the commit lands — the preview never mutates the editor model.
     - **the confirmation** is explicit and per-run: an "Import" button enabled only when
       the preview produced a valid candidate AND the principal can COMMIT: `canWrite` (`settings_write`) for a
       non-secret import; additionally `settings_edit_secret` when the candidate WRITES a secret (the §4c-FIX `SECRET_ACCESS_DENIED` gate decides
       authoritatively — the UI pre-disables nothing on a guess, it shows the refusal honestly when the pipeline answers it);
       and `settings_read_secret` when `preserveLocalSecrets` is on (the §49.4 rule: preserving needs reading; a refusal here is
       FORBIDDEN and the panel NEVER downgrades the flag silently — "preservation is never silently downgraded to a plain merge"). The
       amendment-49 §49.4 UI OBLIGATION lands here: the confirmation text names the active
       `(arrayMode, preserveLocalSecrets)` combination verbatim ("a user must never be told a merged import preserved secrets when the flag was off").
  3. `committing` — the real call, the same argument set with `dryRun: false`. Gate: `write` + the secret gates above. CAS is the
     core's: the call commits through the single write path under the current revision pair; a
     `REVISION_CONFLICT` answer (the store moved between review and commit) is the amendment-12 STALE case: the
     panel shows `importStaleReview` ("the document changed while you reviewed — reread and review again, nothing was
     overwritten"), drops the commit offer, and offers "Reload & review again" (re-enter `reading` with the fresh snapshot; the source TEXT the user
     selected is kept in the panel buffer until the panel closes or a new pick replaces it). No automatic re-commit exists or is offered.
  4. `finished` — a stored import refreshes the editor: the panel calls the controller's `reload()` (the
     amendment-8 refresh affordance) and reports the application outcome from the import result's OWN
     `write.applicationState` (the `AisetWriteResult` the commit answered — an `apply_failed` there is shown by code per
     amendment 26: "stored + apply_failed" is reported honestly and never relabeled a cancelled import). On any answer the panel drops its source buffer (D0).
  - The post-commit `apply_failed` distinction (APP-01) is rendered exactly like the toolbar's apply-outcome chip: a stored-then-failed
    application is an ERROR-class status naming the code, while the document itself remains saved.
  - **Non-goals (explicit, so the implementer does not improvise):** no "Open as document"
    multi-document registration UI, no "Use as working file" source-switch UI (amendment 12's optional
    sub-actions; the source-switch flow is `SPEC.md` 11's connection-change protocol with its own confirm ladder, out of
    4e-ui scope), no automatic AI repair (amendment 12: forbidden to start; Stage 6), and no import into the draft (import is a
    whole-document COMMIT operation, never a staged batch).

  ##### D2. Export flow (core: `AisetService.exportDocument`)

  **Scope: the SAVED version only — export of the validated CANDIDATE is DEFERRED with the Save-As surface.**
  `exportDocument` is the landed, read-only, saved-source op (`SPEC_.md` 45; SEC-03, IO-01/02/07). Amendment 12's
  "with a pending draft the user chooses the saved version or the validated candidate" and its separate warned "Export draft"
  command are NOT shipped in UI-3: they need a candidate-carrying export contract that no landed slice defines
  (4b's decision, recorded then and binding now). The one thing UI-3 MUST NOT do is export
  `controller.lastValidation.candidateText` through `exportDocument` — that text is the write projection, is NOT secret-
  omission-spliced, and passing it out under the export label would silently violate the amendment-45 posture.
  When the draft is non-empty the panel shows a fixed note (`exportSavedVersionNote`): export always writes the saved version; the unsaved draft is
  not in the copy.

  **Sink seam.** Symmetric to D1: the library never opens a file or a browser download.

  - `AisetExportSink = Future<AisetSinkOutcome?> Function(AisetExportRequest request)` — the exact Dart names are the
    implementer's (public SDK review); the SHAPE is mandatory. `AisetExportRequest` is a small package-level value
    `{ text (String), suggestedName (String?), secretStripped (bool), verbatimWithSecrets (bool) }`; `suggestedName` is the
    display-only suggestion `<documentId>.json5` (NOT a host filesystem path the library stores or reads — the
    path-hygiene rule; the host may use or ignore the suggestion), and the two flags tell the host how to LABEL the copy it
    writes (amendment 45's label travels with the bytes). The sink performs the platform action (native save dialog / share
    sheet; Web browser download — amendment 12 names each mode's mechanism) and answers: `null` on user cancel (IO-06: not an
    error; no status line, no state change), or a typed `AisetSinkOutcome` success/failure the panel renders by code.
    A storage/quota error from the sink is an honest code-keyed failure; the source document is never touched by an export
    (IO-01: a successful export changes neither the revision nor the active settings — UI-3's test pins the editor revision before/after).
  - **Progress/busy**: while the sink is in flight the panel is busy (D0); re-entry blocked. A sink that
    hangs is the host's contract violation; the panel offers no cancel of its own (the core call already RETURNED the text before the
    sink ran — there is nothing in-flight in the pipeline to cancel).

  **Options panel and permission mapping (the confirmation ladder, in this order):**
  1. `exportSecrets` is **OFF by default** and the default flow needs only `settings_read_source` (the §4b gate). With
     OFF, the core performs the CST-deletion omission pass (design §4b: comments preserved, secret subtrees ABSENT — not placeholdered — so a
     later merged import cannot treat the omission as a delete).
  2. Turning `exportSecrets` **ON** is a two-permission act: `AisetPermission.exportSecret` (`settings_export_secret`) AND
     `settings_read_secret` (§4b; the control renders DISABLED-with-hint naming the missing permission when either is absent, and the
     core's `FORBIDDEN` refusal is still surfaced honestly if a hand-built call bypasses the UI). When ON, the export is the verbatim stored
     bytes — secret values included.
  3. **Confirmation for the ON direction is mandatory and separate** (amendment 12's secret policy +
     amendment 45): a checkbox-style confirm (`exportSecretConfirmCheck`) that must be ticked before the Export button enables,
     whose text states the risk in plain terms ("this copy contains the secret values in plain text"). The safe OFF direction needs no
     extra confirm beyond the Export button itself.
  4. **Labeling (amendment 45, both directions).** When the answer has `secretStripped: true`, the result status and the
     sink request record say **secret-stripped copy** (the ARB line `exportSecretStrippedLabel`); the label is derived from the core's
     `AisetExportResult.secretStripped` flag, never guessed by the UI. When `exportSecrets` is ON the copy is labeled as containing secrets (the mirror line).
  5. **The array caveat MUST be surfaced in the export UI text** (amendment 45's explicit "surfaced in the export UI warning text" obligation,
     repeated in §4b): the panel shows `exportArraySecretNote` — under `arrayMode = replace` (the merge default) a secret stored INSIDE
     an ARRAY is still overwritten by a later merged import, because omission cannot express "keep my array item"; the note names the §49
     `(both/object + preserveLocalSecrets)` direction as the way the limitation closes. The note is informational (present whenever the export
     dialog opens, in the help line, not an alarming banner) — the alarming confirm is reserved for item 3.
  - **Error handling.** `exportDocument` answers refusals as VALUES (`AisetExportResult.failure`; the §4b contract): `NOT_FOUND` (unregistered id),
    `FORBIDDEN` (missing `readSource`/`exportSecret`/`readSecret`), `SECRET_ACCESS_DENIED` (the WHOLE document is a secret and the safe direction has nothing to
    strip — the honest message is "the document's root is a secret; use the secret-export permission path or nothing can be exported", and the
    UI does NOT offer an empty file), and the parse/splice codes (`PARSE_ERROR`, `BAD_REQUEST`, `COMMENT_PRESERVATION_CONFLICT`) when the stored source
    cannot be re-spliced — "nothing is ever partially exported" is the core's guarantee; the panel just reports the code and exports nothing.

  ##### D3. Doctor panel (core: `AisetService.doctor`)

  The §4e design B section IS the core contract (report envelope, the three classes, the skip reasons, the B4 secret posture,
  B5's DOC-01 all-repaired-or-nothing gate); this D3 is the panel that displays it and the confirmation that drives
  the `fix` argument.

  **State machine.** `closed → diagnosing → report → applying → refreshed(code)`. The panel is read-mostly: opening
  runs the **report-only diagnosis** — `doctor(documentId, principal: principal)` with NO `fix` argument (the core default, design B1: `AisetDoctorFixRequest.none()`,
  zero writes, file byte-identical — the executed D1/D4 property the corpus pins). Gate: `settings_read_effective` (the core `_require`, design B4's read gate;
  a missing permission is the FORBIDDEN throw rendered per D0).

  **Report rendering.** Three sections, in this order:
  - **Status**: `valid` yes/no chip, `applied: false` line, the diagnosed `revision`/`descriptorRevision` pair (shown as tokens,
    values-free), and — when the stored source is not valid — the same loaded-from provenance line the document banner already shows (the
    `loadedFrom`/`invalidOnDisk` rules are the editor's existing ones; the Doctor panel does not re-derive them).
  - **Issues** (`AisetDoctorIssue` list, validator walk order — the panel keeps that order and does NOT re-sort): per row the severity chip
    (error/warning — the existing `severityError`/`severityWarning` vocabulary), the pointer path, the rule name, the message, the optional
    line/column, and the **fixability annotation**: `fix: clamp|coerce|drop_unknown` renders a class chip (the ARB names `doctorClassClamp`/`doctorClassCoerce`/
    `doctorClassDropUnknown`, carrying the baseline labels verbatim plus a human gloss); `fix: null` renders the neutral
    "report-only, no automatic fix" chip (`doctorFixNone`) — this is the amendment-13 "not fixed with invented values" family (`required`, `const`, `enum`,
    `pattern`, string length, unresolved templates, ambiguous unions, secrets/read-only/const-blocked positions). **A `resolved: true` row is
    shown as fixed** (the flag only appears on a post-apply report, D3 "refresh").
  - **Skips** (`AisetDoctorSkip` list, one per planned-repair-not-applied): the row shows the pointer + a reason chip **classified by pattern, rendered
    with the core's own verbatim reason string as the detail line** (never paraphrased away — the verbatim wording is the cross-surface contract §B fixes):
    `class not requested: <c>` → "not selected" (expected, benign — it is what the report-only run produces for every repairable issue);
    `forbidden: …` → "permission missing" (the §B4 no-`settings_write` posture; the detail carries the pipeline's own message, which is values-free);
    `the document would still be invalid: …` → the **DOC-01 banner**: "nothing was repaired because a full repair is not possible — fix the remaining
    report-only issues by hand" (the executed D6 case; the panel MUST NOT render this as a partial success);
    `Path '<p>' is a secret subtree` → "secret subtree" (the §B4 delegated-write posture, `SECRET_ACCESS_DENIED` wording); the blocked positions are already
    `fix: null` rows in the issues list, so the skip list never grows secret/read-only/const entries and NEVER shows a value for them (the leak-safety execution:
    the secret's bytes appear nowhere in the report).
  - **Rename hint**: an issue's `suggestion` field (the executed D11 shape `did you mean 'enabled'? (rename it instead of deleting)`) renders as the row's hint line
    (`doctorRenameHint`). It is INFORMATION ONLY — the doctor core has no rename repair class, the suggestion never becomes a staged
    operation, an auto-fix or a checkbox; acting on it is the user's manual rename in the tree (the existing structural rename).
  - **Reveal link**: every issue/skip row carries the path-reveal affordance (`hintIssueReveal` already exists for the diagnostics panel) — reuse the mechanism, not the
    panel's data source.

  **Fix selection and application (the panel's only write path).**
  - The controls: three class checkboxes (`clamp`, `coerce`, `drop_unknown`) + the baseline's own presets mapped to
    `AisetDoctorFixRequest`: a **"Safe repair"** action = `.safe()` = clamp only (the executed `SAFE_CLASSES`), an explicit
    class set = `.classes({…})`, a single class = `.one(…)`. **No class is applied without a user command** (amendment 13; the checkbox default state is ALL
    OFF and the report-only run never sends any fix argument).
  - **Per-item confirmation, exactly as the 4e-ui line in the plan says.** Applying is a two-step act: the user selects the
    class(es) AND the panel lists, for confirmation, the concrete repairs that selection plans — each planned fix row is the issue's
    own annotation (`clamp /http_port: 70000 → 65535`), i.e. the report data, before the user confirms — then a single
    "Apply N repairs" command. Because the core's `fix` argument selects CLASSES (the whole class plans at once, B1/B3), the per-item list is
    the confirmation VIEW, not a per-item wire protocol — and the panel says so honestly: un-checking one
    clampable row means un-checking the `clamp` class (the 4e-core contract has no finer knob; fabricating one UI-side would diverge from the
    executed parity corpus). The confirmation step re-shows the DOC-01 rule in one line ("if the document would still be invalid
    after these repairs, nothing is written") — the executed D6 behavior, so the user is never surprised by a zero-write answer.
  - The Apply control is enabled only when `canWrite` (`settings_write`; the §B4 gate — the read-only principal gets the report with the Apply
    disabled + hint, mirroring the toolbar's Apply posture). A repair touching a secret-governed position needs `settings_edit_secret` and the
    core's per-operation authorization already enforces it (§B4: the doctor adds NO second gate); the panel surfaces the resulting
    skip rows honestly.
  - **Apply mechanics**: `doctor(documentId, principal, fix: <selection>, expected: RevisionPair(source: report.revision,
    descriptor: report.descriptorRevision))` — the panel passes the pair the report NAMED (the diagnosis was made at that revision; a store that moved since then
    is the core's `REVISION_CONFLICT` throw, rendered per D0 with the "reread & re-diagnose" action). On `applied: true` +
    `newRevision`: the panel reports success with the new revision token and the editor REFRESHES through the controller's reload
    affordance so the tree, the status chips and any open Source panel all re-read the committed state (the D0 revision-change guard does the rest). On
    `applied: false` with the DOC-01 skip: the report refreshes IN PLACE (re-run the report-only diagnosis — nothing was written, so no tree reload is
    needed and none is fired).
  - **Batch semantics are the core's** (B3/B5): one `applyOperations` batch, all-or-nothing, the doctor's own full-validity pre-gate; the panel renders
    exactly one outcome, never a partial "some repairs applied" state, because the pipeline cannot produce one.

  ##### D4. LKG panel (core: `AisetService.loadLkg`)

  The §4e-core-lkg contract (`loadLkg`'s five honest outcomes, the READ-ONLY posture, the `_authorized` projection of the
  recovered snapshot) is landed; this D4 fixes what the panel shows per outcome and the restore decision.

  **Trigger/gate.** "Last known good" in the overflow menu; the panel opens with a call
  `loadLkg(documentId, principal: principal)` (gate `settings_load_lkg`; FORBIDDEN/NOT_FOUND throws rendered per D0). The command is
  **always available, run on demand** — it is a live query of the chain state, not a cached banner. The
  automatic bootstrap fallback (the host's startup recovery) is a different flow and is NOT what this panel
  represents; when the session itself STARTED from a fallback (the bootstrap's own report), the document banner's
  existing `loadedFrom: lkg` line is the evidence, and the panel's header repeats it so "you are currently on a recovered copy" is never
  only-in-a-log.

  **The five outcomes — display contract** (exhaustive over `AisetLoadLkgResult`; ARB lines
  `lkgOutcomeRecovered`, `lkgOutcomeAbsent`, `lkgOutcomeUnavailable`, `lkgOutcomeAllInvalid`, `lkgOutcomeStorageError`):
  - `recovered` — "a valid last-known-good copy is available": the `lkgRevision` token (a hash, values-free) and the
    presentation affordances (below). Honest framing line: the copy is what the chain holds NOW, validated against this document's
    current descriptor at read time (the §4e-core-lkg rule).
  - `absent` — "the chain has no backup slots yet" — the `detail` reason line. NOT the same text as allBackupsInvalid (the seam contract keeps the two
    classes apart; the panel keeps them apart too).
  - `unavailable` — "this storage backend does not support last-known-good" — the `detail` reason line, with the capability honesty rule
    visible to the user (SPEC 11: a missing capability is surfaced, never emulated; the adapter's declared `load_lkg` absence is the fact reported).
  - `allBackupsInvalid` — "backup slots exist but none of them validates" — the carried `failure` by code. The panel does NOT offer the invalid
    bytes for viewing or restoring in any form (they failed validation against the current descriptor — presenting them would invite
    the exact LKG-01 violation the core forbids).
  - `storageError` — "the chain could not be consulted" — the carried `failure` by code; the panel offers "Retry" (re-issue the read) and nothing else.
  In every non-recovered outcome the CURRENT document is untouched and the panel says so in one line
  (nothing a user can click in D4 writes — see the restore decision).

  **Restore decision: LKG is INFORMATION + a MERGE SOURCE; there is NO "Restore from LKG" (rollback) button in 4e-ui.**
  Promoting a recovered copy back to the authoritative source is `rollback(toLkg)` — the unlanded 4e-core-rollback slice whose third `_commit`
  site requires explicit user approval (`memory/context.md`, the §4e plan line). A 4e-ui button would therefore either call nothing
  (a fake affordance — forbidden) or invent a write path (a forbidden third commit site outside its approved slice). The decision, with its
  escape hatch recorded: **until rollback exists, LKG surfaces informationally; the ONLY acted path is feeding the recovered
  copy's text into the D1 merged-import review**, below. If rollback is later approved and lands, the UI-5 slice (or its successor) MAY add the
  button; its contract is fixed now so nothing re-litigates it: **double confirmation** (the amend-12 ladder: an explicit
  first-step warning naming that the CURRENT source will be replaced, and a second typed/checked confirm), a visible statement of
  what is being overwritten, and the revision-pair precondition the rollback core will itself require. Not shipped in 4e-ui; pinned for whoever lands
  rollback.
  - The sanctioned 4e-ui path: **"Use the recovered copy as Import source"** (`lkgUseAsImport`) — a panel button that hands the
    recovered copy's text to the D1 review flow (state `reviewing` with the LKG text as the source, `displayName` = "last-known-good <lkgRevision-short>"). This is
    DELIBERATELY not a restore: the copy goes through the user's full merged-import review — the same flags, the same diff preview, the same explicit
    confirmation, the same CAS commit as any import — so LKG cannot bypass the amendment-12 ladder by being dressed as a button. The
    recovered text is the caller's AUTHORIZED projection (SEC-01, R2-03's rule: `loadLkg` projects through the one `_authorized` filter), so feeding it
    to Import adds no second redaction and no unpermitted bytes — a no-`readSecret` principal's copy already lacks the secret subtrees, and the merged
    commit cannot write secrets that principal may not see (the §4c-FIX `editSecret` gate answers at commit time if the projection differs from what was assumed).
    A `recovered` copy with `rawSourceVisible == false` for this principal (the whole document is an inaccessible secret, or the
    source position is otherwise withheld) shows the summary WITHOUT the text affordances — the D5 "not available" posture, same rule.

  ##### D5. Source panel (the 4d `_SourcePanel` + the tree relationship; core: 4d `loadSource`/`loadDescriptorSource`, `AisetService.getTree`)

  **Decision: the 4d design's read-only full-source panel STAYS as the contract, with two amendments, and the "path picker" alternative
  is REJECTED.** The rejected option was a tree-driven source browser (pick a node → show only its source text slice). It
  fails three concrete checks: (1) the source panel's PURPOSE (amendment 14's lossless view, SRC-01's byte-preservation evidence surface) is the WHOLE-file
  shape — comments, layout, the exact bytes — and a per-node slice cannot be lossless (node text splices are not what preservation contracts compare); (2) the
  landed core answers exactly two whole-source texts (`loadSource`, `loadDescriptorSource` via `descriptorSourceOf`) and has NO per-pointer
  source-slice operation — a path picker would need a NEW core surface (and a new matrix row) for zero additional security or product value; (3) the
  editor ALREADY has a tree that navigates by node, and the 4d SEC-01 posture (one authorized string, shown whole or withheld whole) is simpler to audit than a
  per-node projection. The two amendments, both cheap and both requested by the panel family:
  1. **In-text search within the source body** — a filter line over the panel's own text buffer only (a client-side
    find-highlight, ARB `sourceFind*` keys). Rules: it operates ONLY on the already-authorized text the panel holds (it NEVER queries the
    core and can surface nothing the text lacks); the tree remains the structured navigation surface for path
    lookup (search → reveal already exists there; the source find is substring-over-text only, no regex, no "go to node"). A buffer drop on
    close/revision change (the D0 guard) drops the find state with it.
  2. **The 4e-ui Doctor/Import/LKG panels reuse the SAME read-only text body widget** for any candidate/copy preview (the
    D1 "View merged result", the D4 recovered copy) — one text-view primitive in the package, one audit surface (4d's
    `_RawTextBody` is that primitive; the slices wrap it, they do not fork it).
  - **`getTree` has NO panel of its own in 4e-ui** — the tree the user sees IS the tree surface (amendment 15's mandatory
    generated editor, already shipped on the flutter-side model); `getTree` is the CORE capability/shape contract whose UI consumption is the A3
    consolidation question, resolved in D6.
  - **Descriptor-raw gate (unchanged, restated for the record):** the Descriptor section renders ONLY when `loadDescriptorSource()` answered non-null, i.e. only
    for a principal holding `settings_descriptor_raw` (4d's `FORBIDDEN`-gated `descriptorSourceOf` + the controller's null-for-no-permission posture). A source the projection
    withholds (`rawSourceVisible == false`, no `readSource`) renders the existing "not available" note line — never a partial text, never a placeholder (4d's rule; D0 inherits it).

  ##### D6. Resolved product decisions

  This section resolves the four ESCALATE questions the V3/coder reports left for the UI, and the LKG-restore /
  source-navigation decisions assigned to this session. Each carries its consequence for the slices.

  - **ESCALATE-1 (getTree capability map vs. the controller's own affordances) — RESOLVED: `getTree` becomes the
    SINGLE capability source, and the migration is an explicit UI-1-adjacent step, not a silent byproduct.**
    (i) **Decision:** the standard editor's per-row affordances (add / remove / rename / move / the secret
    mask-reveal gate) are routed onto `getTree`'s per-node capability map + its `matchedOption`/denied rules; the controller's `canAdd`/`canRemove`/`canRename`/`canMove`/`canDrop`
    (`controller.dart` — the duplicate capability copy C4 flagged) are RETARGETED onto the map, not kept beside it. The reasons
    are the ones §A3 already argued for the core serializer (two copies of the same six rules is the highest drift risk), plus the
    concrete evidence that the copies ALREADY disagree: the F-V2B-1..7 rows (closed-object `remove_child`, array-item `add`/`remove`, the
    `dynamic_key` partition, `key_enum` absent keys, `matchedOption`, root `edit`). V2c closed exactly this class by deriving the map from the write-path seams — a SECOND,
    controller-local derivation of the same answers would re-open it the day the seams move again. ESCALATE-1's "this should be settled before slice V1's
    contract is frozen" is honored late rather than never: V1–V3 landed on the map's side of the boundary (the map IS the write path's answer, pinned by its own test row),
    so the UI-side choice is the remaining half, and it is made here.
    (ii) **Sequencing (so no slice is oversized or unsafe):** the migration is its own bounded slice
    (**UI-1b**, independent of the panel slices — it is §A3's consolidation step (b), which §A3
    already ordered AFTER core `getTree` lands, as it has), gated by the EXISTING flutter suite as its
    behavior-preservation harness — `editor_tree_rendering_test.dart`, `editor_row_alignment_test.dart`, `ui01_breakpoint_test.dart`,
    `editor_structural_commands_test.dart`, `editor_search_status_test.dart` (the §A3 list) plus the F-V2B pin rows — and it carries its own anti-vacuity pass (mutate the
    map → rows flip). During UI-1b the controller's `can*` methods KEEP their signatures (public API stability; the host
    integration contract of amendment 16 does not change) — their BODIES become map lookups on the current `getTree` snapshot the controller holds alongside the
    existing snapshot state. (iii) **Cost of the alternative, recorded:** keeping the controller's copy would preserve the F-V2B finding class
    (seven rows of capability-vs-write disagreement were found in the copies) alive
    across two walkers, directly contradicting A3's dedup rationale which §A already adopted as the core-side decision.
    (iv) **Dependency note:** the F-V2B-4 `dynamic_key` partition finding (entry-vs-container label) is a MAP-VOCABULARY question, not a
    yes/no-migration question; it stays flagged to the coordinator for the lib side, and UI-1b consumes whichever label partition the
    map carries (a row's affordances come from the node the row renders, at whichever label that node carries — the decision does not block the migration).
  - **Union `kind` (the coordinator brief's "ESCALATE-1 / F-V3-3" question — in the records it is F-V3-4/F-V2C-3:
    Dart labels a union position `kind: object`, the baseline labels it `leaf` overridden to the MATCHED alternative's type) —
    RESOLVED for 4e-ui: DEFER the kind-label migration; the UI consumes the CURRENT map shape.** The panel/tree contract
    identifies a union by `type == 'union'` + the populated `matchedOption` + the matched alternative's `children` — which the
    landed V2c map already answers — and NOT by the `kind` label. Introducing a seventh `AisetTreeKind` value or copying the baseline's
    rematch label is a LIB change (the F-V2C3 note: label and shape must move together, or a union matching an array alternative would answer
    `array` with no `items`), it would re-baseline corpus rows, and it changes nothing the UI can or cannot do today.
    The stale `get_tree.dart` comment that points the migration at "V3" (which landed without it — F-V3-4's own report) is a lib follow-up for the
    coordinator's queue, not a 4e-ui dependency. So for 4e-ui: unions render as object-shaped container rows with the union
    `type` chip; no UI behavior waits on the kind projection.
  - **ESCALATE-2 (SEC-01 source-text nulling: ours nulls ALL source for a no-`readSecret` reader where the baseline nulls only denied nodes) —
    RESOLVED: keep our conservative behavior for 4e-ui, and FILE A51 upstream.** (i) The behavior stays: `rawSourceVisible == false` ⇒ the whole-source surfaces (D5 panel, D1 candidate view,
    D4 recovered-copy text) answer "not available", and `getTree` keeps its per-fragment DENIAL + the A2/A47 strip rule — exactly the dual posture §A2 justified (a whole-document string cannot be partially nulled without inventing a second redactor; a fragment tree CAN deny per node). (ii) The
    F-V3-2 asymmetry (a no-`readSecret` reader cannot get an editable generated view from raw source under our rule) is a REAL behavioral divergence
    from the baseline on a NEW surface family, and under the standing rule (user 2026-11-10: reproduce the functionality, never the bugs; every baseline defect is filed) it goes
    upstream as the next free ID: **A51**. (iii) Scope honesty: filing/editing `local_aiset_python_notes.md` is OUT of this design session's write scope (notes = correspondence to another team, and per the shared-context open thread the coordinator should not add to that batch without the user's nod — the same
    gate A47–A50 needed and received). The ACTION recorded for the caller: request authorization to file A51 (the F-V3-2 asymmetry, tree/source family — with
    its two-sided reproducible snippet per the live-notes rule), and until it is filed, any V3-adjacent corpus row that depends on the nulling shape carries
    the `PENDING-A51` anchor grammar (§A4/A6 already establish the grammar). (iv) Nothing in the D1–D5 panels changes with or without A51 — the panels consume the authorized answers as
    landed; A51's outcome would change LIB behavior, not this contract.
  - **Doctor fix-UX (the B6-line design question) — RESOLVED by the D3 contract:** class checkboxes + the baseline's own
    presets; per-item CONFIRMATION LIST built from the report's planned-fix annotations (the report data), the APPLY itself at the core's class granularity;
    the rename hint rendered as information only, never a repair action; the forbidden skips rendered as "permission missing" with the core's verbatim
    reason; the secret-subtree denials rendered as the two existing structural shapes (a `fix: null` issue row; a "secret subtree" skip row), with NO value ever shown for a
    blocked position (the executed leak-safety property is inherited by construction: the panel renders report members, and the report has no members to leak).
  - **LKG decision — RESOLVED by D4:** information + "use as Import source" through the full amendment-12 review ladder; NO rollback/restore button while `rollback` is
    unapproved/unlanded; the double-confirm contract for the future button is fixed in D4 so its slice inherits the UX instead of inventing it.
  - **Source panel decision — RESOLVED by D5:** keep the full read-only source (the 4d contract, unbroken) with an in-panel substring find; the path-picker alternative is
    rejected with its three stated reasons; `getTree` has no separate panel (the editor tree IS the tree surface, already shipped).
  - **ESCALATE-3 (the amendment-14 mandatory list) — no UI consequence:** `validateValue`/`validateDocument`/`get` exist as service
    methods (the design §C4 verification), and 4e-ui's panels call only the operations their contracts above name. The coordinator's 4h gate check of the full
    mandatory list is unchanged and unaffected by this section.
  - **Invariant audit for D (§C1 extended):** zero new `_commit` sites (Import commits through `importDocument`'s EXISTING second site; Doctor through `doctor`'s delegated
    `applyOperations`; Export/LKG/Source read-only; the future rollback button's site is §4e-core-rollback's, not D's); zero new authorization/redaction paths (every panel consumes the
    core's already-projected answers; the find/filter is client-side text over authorized content); the notify-gate/ChangeNotifier model untouched (panels are listeners like the editor
    already is); `aiset_flutter` stays Flutter-only-over-core and the path-hygiene scans keep passing because seams answer TEXT, never paths the library stores.

  #### C. Shared constraints and risks

  - **C1 — Invariant audit.** No new `_commit` call site — `doctor` commits through
    `applyOperations` (B3), `getTree`/report-only doctor never write. No second authorization/redaction path — `getTree`'s per-fragment DENIAL reuses the shared `_governingNode` gate (`service.dart:316`) and doctor's secret posture reuses `applyOperations`/`authorization.dart`; neither converts `authorizeSnapshotFor` into a method/barrel export. Notify-after-gate (T-61) untouched because the doctor uses the existing single write path. Amendment-38 purity — the A2 secret-`field` leak and the A34 float-coercion risk are CORRECTED, never copied.
  - **C2 — Dependency direction (ARCHITECTURE.md §2).** The serializer/doctor logic lives
    in `aiset_core` (pure Dart, `json5` + `descriptor` + `resolver` + `pipeline`) and MUST NOT import Flutter; `flutter analyze`/`dart analyze` for core stay clean.
  - **C3 — Top-3 concrete failure modes.** (1) **getTree redacts instead of denying a secret fragment,
    or leaks the secret's `field.default`/`description`** — diverges from the `tree.py:148` DENIAL intent, from the `view_get_secret_denied` precedent + the TESTGAP-1 SEC-01 surface-matrix rule (a new data-returning surface = a new row), AND from SEC-01; write the denial+strip test FIRST (executed leak above). (2) **Doctor adds a third `_commit` site** (calling `_commit`/`_awaitWrite` directly instead of `applyOperations`) — silently breaks the two-site invariant; the doctor must reuse `applyOperations` exactly as the baseline reuses `service.apply_operations` (`doctor.py:255`). (3) **Doctor saves a partially repaired invalid candidate** (e.g. it applies the safe `clamp` while a report-only error remains) — breaks DOC-01; the executed D6 case (file unchanged) must be reproduced and pinned.
  - **C4 — Genuinely open product questions (ESCALATE for the coordinator/user):**
    - **ESCALATE-1 — getTree capability source.** The baseline computes per-node
      capabilities in tree.py (add/remove/reorder/child rules, executed in A1/A2). Flutter decides affordances in its OWN controller methods (`AisetEditorController.canAdd`/`canRemove` at `controller.dart:784`/`:804`) — a capability-logic copy already lives there. **Decision needed:** does 4e-ui migrate to the capability map from `getTree` (single source, supports A3(iii)), or keep the controller's own computation (a SECOND place the same rules live)? The second weakens A3's dedup rationale; this should be settled before slice V1's contract is frozen.
    - **ESCALATE-2 — New SEC-01 note to file upstream.** A2 shows the baseline's
      DENIAL surface (`tree.py`, and the sibling `descriptor(view='authorized')`, which is the same `Node.describe()` projection) leaks the secret node's descriptor `default` (+ `description`) even on an `access_denied` node — executed on both surfaces (`SUP3R-SECRET-DEFAULT` present: True). No existing note covers this LEAK CLASS: A40 = the `load` value snapshot, A41 = change events, A27 = `tree`'s **provenance** mismatch only (the `field.default` disclosure is a different defect on the same file). **Recommend filing it as a new A-item in the live `local_aiset_python_notes.md`** and pinning our correction under `PENDING-A<NN>` until filed. This design does NOT edit that notes file or `SPEC_.md` (out of write scope).
    - **ESCALATE-3 — Amendment-14 UI-layer operations.** Amendment 14's mandatory list also names
      `validateValue`, `validateDocument`, and `get` — `get` and `validateValue`/`validateDocument` already EXIST as service methods (verified: `service.dart:386`/`:877`/`:929`). This is fine for this design (getTree/doctor only) but the coordinator should confirm the amendment-14 list is otherwise satisfied so the Stage-4 gate (4h) does not discover a missed mandatory op.

  #### Evidence index — python commands executed and their key outputs

  All probes ran against the pristine clone (verified `git -C the reference clone status --porcelain` empty) with `PYTHONDONTWRITEBYTECODE=1 the reference clone/.venv/bin/python <probe>`, `sys.path.insert(0, "the reference clone/src")`, over throwaway `tempfile.TemporaryDirectory()` fixtures. Scripts and captured outputs: `/tmp/dev-probe/s4design/probe_tree*.py`, `probe_doctor.py`, `out/{tree,tree2,tree3,doctor}.txt`. The baseline `Service.register` signature is `register(document_id, path, descriptor_source, *, resolver=...)`; `Resolver(overrides={}, dotenv={}, environ={})` (never the process env) so outputs are machine-independent. Key commands:

  - `svc.tree("demo", principal=...)` → payload key order (A1), capability-key union
    `['edit','add','remove','reorder','add_child','remove_child','key_options','key_pattern','unsupported']` (and `…,'unsupported'` when hooks present), 91-node tree, node-entry key order, effective-view `origin` values (`{kind:'file'}`, `{kind:'default'}`, `{kind:'absent'}`, `{kind:'environment', variable:…, source:'inline_default'}`) — `out/tree.txt`.
  - `svc.tree(...)` with a `reader` (no `readSecret`) → `/credentials` `access_denied=true`,
    `value_text=null`, capabilities all false; and the secret-`field` LEAK probe → `SUP3R-SECRET-DEFAULT present in serialized tree? True` (A2 CORRECTED) — `out/tree.txt`, inline probe.
  - `svc.tree(view='bogus')` → `BadRequest code='BAD_REQUEST' msg="view must 'source' or 'effective'"`;
    `svc.tree('/no_such_node')` → `NotFound code='NOT_FOUND' msg="Path '/no_such_node' is not declared by the descriptor"`; no-perm → `Forbidden ... lacks settings_read_source` — `out/tree.txt`.
  - `svc.doctor("demo", principal=..., fix=False/True/'clamp'/[...])` → full report shapes (B1),
    the three class names + `SAFE_CLASSES=('clamp',)` (B2), skipped reason strings verbatim (`class not requested: clamp|drop_unknown`, `forbidden: Principal 'reader' lacks settings_write`, `the document would still be invalid: /log_level [union]`, `Path '/credentials' is a secret subtree`), DOC-01 `FILE WRITTEN? False` (B5), `_blocked` classes `secret|read-only|const` (B4) — `out/doctor.txt`.
  - `svc.doctor(fix=['nope','clamp'])` → `BadRequest code='BAD_REQUEST' msg='Unknown fix class(es): nope'`;
    `expected_revision='sha256:stale'` → `RevisionConflict code='REVISION_CONFLICT'`; no-perms → `Forbidden ... lacks settings_read_effective` (the read gate fires first) — `out/doctor.txt`.
  - `doctor._ordered_operations([...mixed set/drop plans...])` → `set /http_port, set /admin_port,
    drop /list/10, drop /list/0, drop /aaa/z`; `_removal_key('/list/10')=(2,(-1,10))`, `/list/0=(2,(-1,0))` (the batch-ordering equivalence pinned) — `out/doctor.txt` + B3 inline run.
  - `doctor._blocked(svc, reg, '/credentials/api_key')='secret'`, `'/version'='read-only'`,
    `'/credentials'=None`, `'/credentials/junk_key'=None` — establishes the secret-ancestor classification boundary (B4).
  - **`tree.py:147` line-content discrepancy (honesty note).** The brief cites the DENIAL rule at
    `tree.py:147`; the rule's `if` IS at `tree.py:147` but the explanatory comment `# A fragment containing an inaccessible secret is denied, not redacted.` is on the FOLLOWING line `tree.py:148`. Cited here as `tree.py:147-148` to avoid a misleading single-line reference.

- **Deferred from this design (not dropped):**
  - **`AisetTreeView` is a natural shared return for the `settings_get_tree`
    AI tool** — `SPEC.md:654` lists `settings_get_tree` in the minimum AI tool set (amendment 21). Wiring `getTree` into the AI tool loop is a Stage-6 concern (out of Stage-4 scope) and is recorded here so the future slice does not invent a second tree shape.
  - The two `_commit`-site audit note: `importDocument` was ADDED as the second site in
    s4a (`memory/context.md` 2026-11-19) — this design confirms `doctor` stays at two, and only 4e-core-rollback may move to three (with explicit approval).

- [ ] **4e-ui** Doctor + LKG surface in the editor: a panel listing the three repair classes +
      skipped reasons with per-item confirmation, and a "Load LKG" action gated by `settings_load_lkg`
      (the recovered copy is **presented**, not silently promoted). ARB chrome strings. Acceptance:
      DOC-01, LKG-01. Depends on 4e-core-lkg + 4e-core-doctor.
  > **Progress 2026-11-28 (documenter, V1.0.0 doc pass):** the 4e-ui slice family HAS
  > landed and is verified on the current tree — UI-1/1b (scaffold + capability-map
  > consolidation), UI-2a/2b (Doctor report + the three class checkboxes with the
  > per-item planned-repair confirmation list, i.e. §D3 as designed), UI-3 (Export +
  > sink seam), UI-4a (Import + reader seam), UI-5 (LKG panel + Import hand-off).
  > Box left UNCHECKED pending only the §2.1.E gate.
  > Finding **T4-02** (the §D3 `REVISION_CONFLICT` "reload & re-diagnose" rung being
  > unreachable in both real multi-writer shapes) is **CLOSED 2026-11-29**:
  > the CODE half shipped (`aiset_editor.dart` — `kDoctorConflictSkipReason`
  > names the core's delegated-write conflict reason verbatim, `_doctorApply` detects it in
  > the skip rows and sets the conflict outcome, and the `doctor-reload-reread` control
  > re-reads the authoritative base before re-diagnosing), and the TEST half is the shipped
  > `editor_ui2b_doctor_conflict_test.dart` (**UI2b-05**: two `AisetService` runtimes
  > over one memory store, the external commit landing between the diagnosis and the
  > delegated apply, pinning both the rung render and the Validity flip after
  > recovery; anti-vacuity verified — the single-line detection mutation `&& false` drove
  > the test RED with the exact T4-02 symptom, restored byte-exact sha256
  > 8dd80bf6…, coordinator 2026-11-29T08:4xZ). The earlier "accepted for V1.0.0 as a
  > known gap" state is superseded. Suite with the new test:
  > `aiset_flutter` **256** green, `basic_editor` **47**, `showcase` **4**
  > (re-run by the documenter on 2026-11-29). The dated 255-count
  > records in the 4f note and the 4h note's quoted 2026-11-28 matrix
  > are history and stay as written.
  > (Also: the "Load LKG action" wording in the line is superseded by the §D4 rule that
  > LKG has NO restore action; the panel implements §D4, reviewed and accepted.)
- [x] **4f. Subscriptions / change-event affordances (amendment 8).** Live update of the open
      editor from change events; SEC-01 secret-path suppression and the accepted mixed-batch
      pointer disclosure (T2C-SECR-02) must hold. Acceptance: REV-01.
      > **DONE 2026-11-28, verified through the full V1.0.0 loop.** Implemented in
      > `AisetEditorController` (one `SubscriptionHandle` for the controller lifetime, root-pointer
      > watch set, service-side per-principal secret filter as the ONLY gate — HUI-09);
      > the dirty-draft isolation + `REVISION_CONFLICT` path is pinned (4f-01), disposal by
      > `dispose()` (4f-02), SEC-01 mixed-batch suppression (4f-03), and the T4-01 panel
      > re-preview on a live base move (4f-04). Reviewer anti-vacuity: mutations M-a (dirty-guard
      > removal) and M-b (core-filter bypass) both drove the tests RED; M-c (dispose-cancel
      > removal) stayed green by the documented defense-in-depth of the `_disposed` guard.
      > Tester: the T4-01 CRITICAL (a stale Import review could commit over a moved base)
      > found, fixed, re-tested (4f-04 + UI4a-05 regression pair). UITester
      > (conditional pass): all four panels, §D0 gating, dark mode, console clean at
      > 375/768/1920, no off-screen widgets; residuals UIT-CONTRAST-01 / UIT-FONT-01 / UIT-TOUCH-01 all
  > triaged as accepted non-blocking. Suite: `aiset_flutter` **256** green (255 plus the
  > T4-02 regression test UI2b-05, 2026-11-29), `basic_editor`
  > **47**, `showcase` **4**, core **2094** with the baseline. The refresh deferral is a
      > `Future.microtask`, deliberately NOT a `Timer` (an untracked zero-duration Timer survived disposal and
      > broke the `!timersPending` widget-test invariant for two controllers over one service).
- [x] **4g. `showcase` example (amendment 27).** A second example app exercising the
      operational surface (Import/Export with the flags, Doctor, LKG, subscriptions),
      README + tests. Acceptance: APP-01.
      > **DONE 2026-11-28 (narrow scope per the user's 2026-11-27 decision), verified
      > through the loop.** `examples/showcase/`: embeds `AisetEditor` DIRECTLY under a
      > host `MaterialApp` (the shells do not thread the seams), wires the REAL
      > `AisetImportSourceReader` (shipped `assets/import_sample.json5`) and `AisetExportSink`
      > (file natively, a dedicated localStorage key on web), the LKG seam ONLY where the
      > adapter declares the chain (`AisetNativeFileStorage.loadLkg`; web honestly reports
      > `unavailable`), two controllers over one service for the live path, and a throwing
      > `onApplication` sentinel so the APP-01 pair is real. Tests 4g-01..4g-04 green;
      > `flutter build web` (release) success; `examples/showcase/README.md` documents the seams,
      > the runtime tiers, the reset path, and the multi-service export-freshness
      > limitation (T4-03's resolution). The broader SPEC 24a "declarative scenario harness +
      > registry" remains an explicit post-V1.0.0 track.
- [ ] **4h. Stage-4 gate.** Full re-run by the coordinator (all six packages + the
      two examples + analyze + hygiene scans + clone pristine), Playwright + Android
      smoke of the new surfaces (D-06 honesty: only Web + Android are verified),
      and a stage-4 exit report.
      > **Progress 2026-11-28 (documenter):** the coordinator ran the full stage-4 exit
      > gate at 2026-11-27T23:5xZ (all seven packages + both examples + analyze + hygiene +
      > clone pristine + `_commit`=3 + ARB parity 228), and re-ran the whole matrix
      > after the T4-01/T4-04 fixes at 2026-11-28T03:0xZ (the 255/47/4/2094/92/109/50/92/73
      > counts, independently re-verified by the documenter on 2026-11-28). The Playwright web smoke of
      > the new surfaces ran (uitester, conditional pass). Box left UNCHECKED because the
      > recorded evidence does not include the **Android emulator smoke of
      > the NEW surfaces on the current tree** (the stage-3/T-92 Android checks predate 4f/4g; no
      > `showcase` APK run is on record), and because the formal stage-4 exit report lands with the
      > §2.1.E V1.0.0 readiness report. Close this box at that gate.


## Acceptance and verification

Observable exit = the Stage-4 ID set green: OPS-01, SRC-01, SRC-02, DOC-01, LKG-01,
IO-01..IO-06, REV-01, APP-01, MRG-02..MRG-06 (MRG-07 already held by the untouched
merge corpus). Each slice lands with authored tests and must keep the existing suites green
(core 1924, functional 92, aiset_flutter 194, examples). Import/Export correctness is
asserted against the executed baseline for the shared (`replace`) path and against authored
expectations for the one-sided `both`/`object`/secret paths (parity corpus re-baselines only after
Python lands F4). Platform claims limited to Web + Android per D-06.

## Notes for execution

- **Do not fabricate** an import path inside core just to ship Layer 2 early; 4a must be the
  real amendment-12 Import operation, and 4c only then attaches to it.
- Layer-1 array-merge and the canonical-key identity are already shipped and pinned
  (`test/merge_array_mode_test.dart`, 17 tests; result order = the §49.3 **partition** rule chosen as the quality option under the user's explicit delegation). Reuse `merge`/`mergeLabeled`/`mergeAsViews` with `arrayMode`; do not reintroduce the pre-partition ordering.
- Keep `layers.dart` (plugin layer stacking) on `replace` — layering must not union arrays.
- Respect the standing invariants: the single write path through `applyOperations`,
  the notify-gate ordering (T-61), the SEC-01 governing-node authorization gate
  (do not convert `authorizeSnapshotFor` into a public method), and the repository-neutrality / local-path hygiene scans.
- Carry the known non-blocking residuals when convenient: T-111 stale comments
  (`editor_structural_commands_test.dart` S3C-FOCUS-01 comment now false since T-77), T-110 a11y leaf-label nit.
- Prerequisite for healthy long sessions: **opencode must be restarted** so the lowered compaction threshold
  (700k / 70%) actually loads; until then keep sessions small.
