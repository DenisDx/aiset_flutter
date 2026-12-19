# TODO.md — aiset-flutter

Near-term actionable tasks only. Detailed plans stay in `SPEC.md` (requirements), `ROADMAP.md`
(stages, open decisions D-01..D-09) and future `proposal_*.md` files. Adding an entry here is a record, not
authorization to execute it.

Blocked until the user answers `ROADMAP.md` §4, except the tasks marked **unblocked**.

---

## Now

- [ ] **T-01 (unblocked)** Close open decisions D-01..D-09 with the user. Authority: `ROADMAP.md` §4.
- [x] **T-02** Repository: `git init` done by the **user** on 2026-11-10; `.gitignore` created and verified
      with `git check-ignore`. Agents commit, push and configure nothing (ROADMAP §1 rule 7).
- [ ] **T-03 (unblocked)** Review pass over `SPEC.md` by the user; on approval it is consolidated into
      `SPEC.md` externally. Until then no requirement here is frozen.
- [ ] **T-04 (unblocked)** Create the persistent reference clone outside the repository, located through the
      git-ignored `.env` key `AISET_PYTHON_BASELINE` (D-02 resolved),
      re-fetch it before each corpus generation, and record the commit SHA used in `fixtures/BASELINE` and
      `ARCHITECTURE.md` §6. The path is supplied through `.env` (`AISET_PYTHON_BASELINE`), not hardcoded.
- [x] **T-05** Specification draft deleted 2026-11-10 on the user's instruction, after `SPEC.md` was
      consolidated. It was git-ignored, so no history rewrite was needed; a grep confirmed no document
      references it as a source.
- [x] **T-06** Root `LICENSE` written 2026-11-10: canonical MIT text, notice `Copyright (c) 2026 DenisDx`,
      body verified identical to the SPDX MIT license text. **Remaining:** copy the same `LICENSE` into each
      package under `packages/` and each example as they are scaffolded, and set `license:` in
      every `pubspec.yaml` (`SPEC.md` 34).
- [ ] **T-07** Add the attribution notice with the MIT text beside any verbatim upstream material in
      `fixtures/python_compat/` (`SPEC.md` 34).

## Stage 1 prerequisites

- [ ] **T-10** Scaffold `packages/aiset_core` as a pure Dart package and prove `dart test` runs with no
      Flutter dependency (acceptance LIB-03).
- [ ] **T-11** Write the corpus generator in `tool/`: derive expectations by **executing** the Python
      baseline (it imports with zero runtime dependencies) and running its 406 tests — never by
      transcribing Python prose documents (`S:32`). Cover parser, descriptor, resolver, pointer, operation,
      merge, doctor and error-code behavior into `fixtures/python_compat/`. Inputs and expected outputs only;
      no internal Python structures are captured.
- [ ] **T-12** Re-express the `tests/fixtures/preservation.py` corpus as Dart-side fixture data in
      `fixtures/preservation/`, unchanged in meaning: comment ownership, CRLF, BOM, no-final-newline,
      Unicode. Data and expected bytes only — no Python code or test-runner is carried over (`S:30`).
- [ ] **T-13** JSON5 CST prototype with dual UTF-8 byte and UTF-16 offset model; prove byte-identical
      round-trip of every preservation fixture before any editing operation is added.
- [ ] **T-14** Decide and document the regex dialect subset and the bounded-int range policy
      (`SPEC.md` amendments 25, 26) — implementation choice, not a requirement change.
- [ ] **T-15** Build the bidirectional descriptor compatibility harness for TPL-01: Python-accepted
      descriptors load in Dart with the same meaning, and Dart descriptors using only shared
      grammar load in Python (`S:32` tier 1).
- [ ] **T-16** Re-fetch the baseline before each corpus generation and record the commit SHA used alongside
      the fixtures; a tier 1 change upstream is an explicit re-baseline event (`S:32`).
- [ ] **T-17** Add the leak check to the test suite: scan tracked content for private-range address
      literals, host names, key and token shapes and local absolute paths, and fail on a hit (`S:36`,
      SEC-02). The manual equivalent was run on 2026-11-10 and reported zero hits.
- [ ] **T-18** Extend that same scan to neutrality. Scope is **executable** content only:
      `pubspec.yaml`, build and test scripts, sources, fixtures and any command line a user is told to
      run. A hit on `AGENTS.md`, `memory/`, `.opencode/` or `local_tools/` there is a
      violation (`SPEC_.md` 37, LIB-04). Prose in `ROADMAP.md`, `TODO.md`, `DOCUMENTS.md` and
      `ARCHITECTURE.md` MAY name those paths — it does so precisely to state the exclusion policy, and
      naming a path is not depending on it. Verify the property for real by building and testing a
      clone with those paths absent.

## Stage 6 (AI)

- [ ] **T-22** Implement the assistant connection entry point in the Flutter layer so that one library call
      attaches a provider and the ready UI surfaces the assistant (S:31, AI-05). The example configures
      only provider, options and credentials.
- [ ] **T-23** Prove absence behavior: build and test the standard editor with no AI layer installed and
      with the layer installed but not connected — no affordance, no dead control, no error (AI-06, LIB-02).
- [ ] **T-24** Opt-in AI suite reads its endpoint from the git-ignored `.env` (keys listed in
      `.env.example`), skips with an explicit reason when the file is absent instead of failing or hanging,
      and sends no `Authorization` header when no key is configured (`S:36`, AI-01).

## Stage 1 — complete

- [x] **T-30** Stage 1 delivered and coordinator-verified: `aiset_core` scaffold, lossless JSON5 CST
      with dual offsets, 29 preservation fixtures, 271-case corpus generated by executing the baseline,
      `apply_*` splices with a re-parse postcondition, hygiene scans, `docs/grammars.md`.
      `dart analyze` clean; `dart test` 467 passed with the baseline, 466 passed and 1 skipped without it.

## Documentation and localization (user instruction 2026-11-11)

- [ ] **T-31** Hand `docs/overview.md`, `docs/build-from-source.md` and `docs/integration.md` to the
      **documenter** (`SPEC_.md` 39). Scope, audience and the prerequisites split are stated there; the
      documenter owns the files and other agents report problems in them.
- [ ] **T-32** ARB resources for `aiset_flutter`: English primary, plus Chinese (Simplified),
      Cantonese and Russian (`SPEC_.md` 40). Remove every literal user-facing string from code
      (HLP-02).
- [ ] **T-33** Hint on every interactive control: long-press on touch, hover on pointer, published to
      accessibility; no control whose only meaning is a hint (LOC-02).
- [ ] **T-34** Locale selection and fallback: host parameter, then platform, then English, with a reported
      fallback rather than a silent one (LOC-03).
- [ ] **T-35** Two-form `description` and `title` resolution with the precedence of `SPEC_.md` 41,
      the default-language requirement, comments as default-language-only text, and the host translator hook
      (DSC-02, DSC-03, LOC-04).
- [ ] **T-36** Legacy export flattens a multilingual description to its default-language string (DSC-03).
- [ ] **T-38** When the Python side implements F1: re-fetch the baseline, regenerate the corpus, and add
      object-form `description` and `title` cases from the shared test matrix in
      `local_aiset_python_notes_1.md` F1 so cross-implementation readability is proven, not assumed.
- [x] **T-37a** First batch delivered 2026-11-11: defects A1–A21 and design note F1, each
      reproduced against `cbb74c7`, frozen as `local_aiset_python_notes_1.md`.
- [ ] **T-37** Keep the live `local_aiset_python_notes.md` current: append a reproducible entry for every
      new baseline defect or request, numbering from A22 and F2 (`SPEC_.md` 38).

## Follow-ups from 2C (coordinator queue)

- [ ] **T-40** Tighten the divergence-staleness guard in `compat_corpus_test.dart`: a corrected
      expectation that is a strict subset of the evidence keys passes the current
      non-null `describeMismatch` check even when it equals the baseline output. The regeneration
      replay loop is what actually protects us. Decide between symmetric comparison and key-set
      equality; resolver corrections legitimately subset `effective`/`provenance`, so a
      naive tightening breaks other areas.
- [ ] **T-42** Pin the Q1 decision (user, 2026-11-13 — keep baseline behavior: defaults are NOT
      materialized under a union-typed node): add resolver-area corpus cases generated by
      **executing the baseline** — union-node default with a missing stored value; an object-alternative
      with child defaults receiving an empty stored object; a scalar union with a stored value.
      First step of the 2E kickoff session; implementation must not change.
- [ ] **T-41** At the next upstream update: re-run the A22–A35 reproduction snippets, close
      whatever the Python team fixes, and re-baseline (divergence blocks collapse only
      when the executed baseline agrees).

## UI requirements from the 2026-11-13 decisions

- [ ] **T-43** Search over `title`, `description`, key/path and stored value text, per
      `SPEC_.md` 42: current-locale text MUST match, default-language text SHOULD, all
      languages MAY if not complex. Lands with the stage 3/4 editor work.
- [ ] **T-44** Contextual mini-help (screens, sections, primary actions, error classes) from
      ARB only, English base with explicit English fallback (`SPEC_.md` 42). Stage 5 with
      T-32..T-34.

## Stage 5+ requirements from 2026-11-13 (recorded, not yet built)

- [ ] **T-45** Mask `secret: true` fields in the generated UI by default (fixed-length
      mask, no length leak); explicit reveal honoring `settings_read_secret`;
      masking on every display surface (field, values-as-text, search results, diff,
      preview) but never in the stored source (`SPEC_.md` 44, SEC-03).
- [ ] **T-46** Export flag `export_secrets` (default `false`) that **omits** secret nodes and
      their subtrees entirely so a merge-import cannot erase local secrets;
      `true` still needs the amendment-12 secret-export permission; the export is
      labeled secret-stripped; import MUST NOT read an omitted secret as a delete
      (`SPEC_.md` 45, IO-07). The array-inside-secret limitation (amendment 7 replaces arrays)
      MUST appear in the export warning text.

## Follow-ups from the durability slice (2026-11-13)

- [ ] **T-50** Extend the durability seam to `.back` rotation and the
      conflicted-copy write in `aiset_storage_io` (F-4 from the slice report;
      TODO(durability) markers sit at native_file_storage.dart:965/:1018).
- [x] **T-51 DECIDED 2026-11-19** (user: «Принять и задокументировать» = accept and document).
      Resolution: **accept-and-document posture kept**. The seam
      REFUSES the commit at O_NOFOLLOW at sync step (existing safety
      net); the residual risk window is small (the attacker must already have write
      access to the temp-file path) and is now documented in
      `README.md` security notes + `commands.md` (see T-51doc task below).
      Native plugin and unpredictable temp names are explicitly NOT implemented at this
      stage: the cost (a new dependency for a security edge case, or a regression in
      cleanup robustness) is higher than the marginal benefit over the
      refusal net. **Re-open condition**: if a real deployment is reported where
      the existing O_NOFOLLOW-at-sync is insufficient and the temp-name attack is
      feasible, re-examine with the plugin path.

## Test-infrastructure defect (found by coordinator 2026-11-13)

- [x] **T-52** `packages/aiset_core/test/repository_hygiene_test.dart:309` —
      `const Set<String> _ignoredRootFiles = {'AGENTS' 'S.md'}` is missing a comma,
      so Dart string-adjacency collapses it to one element `AGENTSS.md` and the set matches
      NOTHING (verified by an out-of-tree `dart run`: elements `[AGENTSS.md]`,
      `contains("AGENTS.md")` is false). Latent, not live: AGENTS.md is git-ignored so
      `isIgnored()` already excludes it via `.gitignore`, and the scanner currently passes
      (4 green). But the comment ("composed from two literals so the scanner does
      not contain the path it forbids") states an INTENT that is not achieved, and a
      future scanner relying on this set would silently over/under-exclude. Fix: make the
      exclusion actually mean `AGENTS.md` (keep the split-literal trick,
      e.g. join the two parts, or exclude by the `'A'+'GENTS.md'` runtime-composed
      string) and add a tiny assertion that the set contains the
      intended root file name. Coder task (coordinator does not edit test files).
      FIXED 2026-11-14 (s2f-land-aggregator): set is now `{'AGENTS' '.md'}`
      + a pinning test group. Correction to the premise above: the defect WAS live —
      `isIgnored` never reads `.gitignore` (it is a hand-mirror), so with the collapsed
      set the scan really did open `AGENTS.md` (probe: `isIgnored("AGENTS.md") ==
      false`; the file appeared in the scanned set); it stayed green only
      because the workflow file happens to carry no needle.

## Cross-adapter functional placement (decision 2026-11-13)

- [x] **T-53** Land tester slice-B deliverables from /tmp/dev-probe/deliverables into
      a NEW dev-only aggregator package `packages/aiset_functional`
      (dev-deps: all five packages; no lib/; README states purpose).
      Architecture ruling (coordinator): the amendment-1 invariant forbids ADAPTER→
      upward/peer deps in DISTRIBUTED code; a test-only aggregator
      depending downward on everything ships to no one and violates nothing. Also fix
      **T-52** in the same session (two-line scanner fix + pinning assertion).
      DONE 2026-11-14 (s2f-land-aggregator): the five delivered
      files plus the four byte-copied `test_utils` fakes
      landed in `packages/aiset_functional/test/functional/`;
      24/24 green with `AISET_PYTHON_BASELINE` unset. The
      only live machine path was the race-worker
      spawn constant — now resolved relative to the package
      root. TEST.md §3/§6/§7 updated.

## Stage-2 reviewer follow-ups (r2-stage2-review; blockers R2-01/02/03 FIXED 2026-11-14)

- [x] **T-60 (R2-04, MEDIUM)** `_requiredPolicy` (service.dart ~:1204) skips
      undeclared paths (`node == null → continue`), so a MIXED batch
      (undeclared drop + declared `live` set) reports `applied` — the A39 defect survives
      in mixed batches; amendment 8 says undeclared means `restart`.
      Fix + corpus case `op_batch_mixed_undeclared_and_live` via tool/ + regeneration.
- [x] **T-61 (R2-05, HIGH-priority follow-up)** `_notify` + after-save observers run
      INSIDE the write gate (service.dart ~:1150 within `_awaitWrite`) while docs claim
      "after the lock and the commit"; a reentrant listener deadlocks (callbackTimeout:null) or
      stalls 30s (default). Move notification delivery after gate release
      (still before the caller's Future completes), reconcile the two doc comments,
      add reentrancy + ordering tests. Stage-3 editor is this defect's first customer.
- [x] **T-62 (R2-06, MEDIUM)** uncertain commit: service neither re-reads nor invalidates
      `_states` (refusal text promises "the document state is re-read"); stale cached
      snapshot + pre-write revision token reported. Invalidate-or-reload on uncertain AND on
      under-lock recheck conflict; test "after uncertain, load() never re-serves the pre-write view".
- [x] **T-63 (R2-08, MEDIUM)** `startedEmpty` placeholder snapshot carries
      `invalidOnDisk: true` (+ required-field issues) — conflates amendment-11's
      absent with invalid AT SNAPSHOT LEVEL (outcome labels are correct; stage-3 editor branches
      on invalidOnDisk). Build placeholder validity-gate-off, `loadedFrom:'empty'`,
      `invalidOnDisk:false`; add snapshot-level assertions to existing startedEmpty tests.
- [x] **T-64 CLOSED 2026-11-20 (R2-07; descriptorRaw via s4d `descriptorSourceOf`; loadLkg via s4e `AisetService.loadLkg`)** `settings_descriptor_raw` is bound by `AisetService.descriptorSourceOf(id,{principal})` (SRC-01/SRC-02 accepted); `settings_load_lkg` is bound by `AisetService.loadLkg(id,{principal})` (LKG-01 accepted, 17 tests, SEC-01 projection).
- [x] **T-65 (docs nit)** `_authorized` doc names `authorizeSnapshot` (real name:
      `authorizeSnapshotFor`) and now also covers startedEmpty; `AisetBootstrapResult.session`/
      library step-3 wording predates the startedEmpty projection. One-line doc fixes.

## Stage 3 execution (proposal_stage3_editor_vertical_slice.md)
- [x] **T-70 / 3a** aiset_flutter skeleton + headless controller (22 tests).
- [x] **T-71 / 3b** default tree rendering + scalar edit path (widgets).
- [x] **T-72 / 3c** commands + structural basics UI (add/remove/rename/move, Apply/Revert, conflict).
- [x] **T-77 (a11y polish)** FIXED 2026-11-19 (u3-a11y-fix). `_InlineStructuralFormState`
      now owns `_keyFocus` and `_valueFocus` separately (anti-vacuity proven: the new
      test FAILS red against the shared-node code, passes green after the split). amend-40 field
      accessible names added via the library's existing search-field pattern
      (`Semantics(label: chrome.hintFormKey/hintFormValue, child: ...)`). aiset_flutter 184→**188**
      (4 new tests in `editor_structural_form_a11y_test.dart`).
      Out-of-scope by-product flagged for follow-up: the stale comment at
      `editor_structural_commands_test.dart:194-199` (describes the pre-fix shared-node
      workaround) is now wrong; comment-only fix, no test re-pin needed.
      accessible names on the inline fields (A11Y-INLINE-FIELD-UNNAMED-PROXY).
      mini-form (S3C-FOCUS-01); bundle with the 3e a11y/theme pass.
- [x] **T-73 / 3d** search/reveal/status panels UI.
- [x] **T-74a / 3e-i** l10n machinery (ARB, AppLocalizations); **[x] T-74b / 3e-ii** shells/theme shells + theme + l10n ARB scaffold (English only).
- [x] **T-75 / 3f** examples/basic_editor (zero-override, real persistence, DEM-01).
- [x] **T-76 / 3g** stage-3 verification RUN 2026-11-19 (all gates executed by
      coordinator after subagent returns): aiset_flutter 184, example 47, core 1907
      with clone / 1903+1skip without, functional 92; analyze clean; clone pristine;
      `flutter build web` + `flutter build apk` OK; Playwright web smoke = 0 console errors,
      light/dark + secret-mask + persistence verified (qa_evidence/t92_web_*_snapshot.txt);
      Android light/dark via adb + uiautomator (qa_evidence/t92_android_*.png).
      D-06 honesty: verified = Web and Android only (no Chrome, no desktop/iOS toolchains here).
      Three residual items remain OPEN before the proposal can be marked completed:
      (a) UI-01 formal narrow-vs-wide breakpoint widget tests (widgets are fluid, the manual
      sweep passed but no automated 2-width assertion exists); (b) T-77 FocusNode split a11y
      polish; (c) full uitester *accessibility* deep-pass. See
      `proposal_stage3_editor_vertical_slice.md` 2026-11-19 entry.

## Stage 4 — kickoff (structural operations, raw source editor, doctor, LKG,
subscriptions, Save As and Import, **array merge + secret-preserving import**)
Exit condition per `ROADMAP.md` §2: OPS-01, SRC-01, SRC-02,
DOC-01, LKG-01, IO-01..IO-06, REV-01, APP-01, **MRG-02..MRG-07**.
Normative text for the new work: `SPEC_.md` amendment 49 (two layers: syntactic
`arrayMode` + separate opt-in `preserveLocalSecrets`). Detailed plan:
`proposal_array_merge.md`.
- [~] **T-100 IN PROGRESS 2026-11-20** Open `proposal_stage4_*` umbrella for stage 4 (OPS, SRC,
      DOC, LKG, IO, REV, APP, MRG). Slices 4a (import), 4b (export_secrets),
      4c+4c-fix (preserveLocalSecrets + editSecret gate), 4d (raw source view +
      descriptorSourceOf), 4e-core-lkg (loadLkg), 4e-core-validate (validateOperations) landed
      and verified. Pending: 4e-core-views (getTree only),
      4e-core-doctor, 4e-core-rollback (needs coordinator approval to add
      a 3rd _commit site), 4e-ui, 4f-4h.
- [ ] **T-101** Bind `settings_load_lkg` / `settings_descriptor_raw` when
      their surfaces land (was T-64; remains tied to stage-4 surfaces).
- [x] **T-102 / T-102a/b/c** Implement amendment 49 Layer 1 (array mode `replace`/`both`/`object`)
      in `packages/aiset_core/lib/src/merge/`. See `proposal_array_merge.md` §A1-A6.
      Defaults preserve today's behavior byte-for-byte (MRG-02, MRG-07).
- [x] **T-103 DONE 2026-11-19 (s4c + s4c-fix; core 1978)** Implement amendment 49 Layer 2 (`preserveLocalSecrets`) on the merged
      import path (NOT the generic merge). See `proposal_array_merge.md` §B1-B3.
      Permission-gated, default OFF (MRG-06). **BLOCKED 2026-11-19 (verified):** there is no
      import/Save-As **merge operation** in the codebase — amendment 12 (Save As, Export,
      Import) is still unimplemented; `validateDocumentSource` is preview-only and
      `_layeredMerge` is a different path (plugin layer stacking). Layer 2 is defined as a pass
      *on a merged import*, so it has nothing to attach to until the Stage-4 Import pipeline lands.
      Do NOT fabricate a synthetic import path in `aiset_core` just to ship Layer 2 early.
      **Sequenced into Stage 4 (new):**
      - [x] **T-120 DONE 2026-11-19 (s4a)** Implement the Import / Save-As pipeline (amendment 12; IO-01..IO-07):
            load an external source, validate (parse/version/descriptor/semantic — the
            `validateDocumentSource` primitive already exists), diff + confirm, and merge
            into the current stored tree through the amendment-49 Layer-1 `merge` with a
            `loadPreference`. Whole-document replacement stays a distinct, already-warned
            operation (amendment 12).
      - [x] **T-121 DONE 2026-11-19 (s4b)** Implement export `export_secrets` omission (amendment 45; SEC-03/IO-07):
            default off omits secret nodes + subtrees so a merge-import cannot overwrite a
            local secret; label "secret-stripped copy". The array-in-array limitation (amendment 45)
            is now CLOSED by amendment 49 `preserveLocalSecrets` once T-103 runs on top of T-120.
      Then T-103 (Layer 2 `preserveLocalSecrets`) bolts onto T-120's import merge.
- [ ] **T-104 STILL OPEN** Extend the corpus generator + fixtures with the array-mode matrix
      and the secret-preserving-import cases. See `proposal_array_merge.md` §C1-C2.
      NOTE: s4e-V3 landed the getTree+doctor corpus (new area `doctor/`,
      `pipeline_views` grew 12→25, generator sha updated to `fbc0d4d9…`).
      T-104 is specifically the array-merge mode matrix (Layer 1
      corpus for `both`/`object`/`object` divergence vs baseline), not the tree/doctor
      areas. Separate slice, still open.
- [ ] **T-105** Deliver handoff **F4** (array-mode grammar + identity rule +
      secret-preservation pass) to the Python team in
      `local_aiset_python_notes.md`. See `proposal_array_merge.md` §C4. Tier-1: this closes
      the cross-impl mutual-compatibility gap the moment Python lands.
- [ ] **T-106** Surface the four knobs (`preference`, `arrayMode`, `loadPreference`,
      `preserveLocalSecrets`) on the import/export dialog in
      `aiset_flutter` (stage 3 UI extended), and ensure the
      UI warning text names the active combination.
      See `proposal_array_merge.md` §D1-D2. Defaults hidden until the relevant permission applies.
- [ ] **T-107** Update `docs/grammars.md` with an "Array merge" section (grammar,
      identity rule, wire names). Create `spec_array_merge.md` scoped spec
      per `AGENTS.md`. See `proposal_array_merge.md` §D3-D5.
- [ ] **T-108** T-51 doc follow-up: add a paragraph to `README.md`
      "Security notes" and to `commands.md` recording the
      atomic-write temp-name hazard and the documented accept-and-
      document posture + re-open condition. (Pure-doc session; small.)

## Stage 3 residuals (post-close, non-blocking)
- [ ] **T-110** A11Y-LEAF-ICON-DUP-LABEL (low, nit): leaf "add"/"reveal" icon
      button's accessible name is the visible token ("add\nadd") instead of
      the wrapper's descriptive label. Decide in the next a11y polish whether
      to hoist the descriptive name onto the actionable node.
- [ ] **T-111** Stale comments left after T-77/u3-a11y-fix:
      `editor_structural_commands_test.dart:194-199` describes the pre-fix
      shared-FocusNode workaround as live; `editor_search_status_test.dart:693` carries a
      "KNOWN LIB BUG S3D-LASTAPPLY-01" comment but the bug IS FIXED (test green).
      Both are comment-only edits; bundle with the next time those files are touched.

## Reporting hygiene

- [~] **T-20** `TEST.md` exists, maintained by the tester agent (owned by tester, not
      coordinator); §1..§9 cover prerequisites, every unit suite, functional
      scenarios, hygiene, corpus, static analysis and env limits. §8
      was updated 2026-11-19 to reflect the ALIGN-01/02 closure (the pre-fix
      text said 'they do not' — now corrected). No blockers here.
- [~] **T-21** `ARCHITECTURE.md` partially refreshed 2026-11-19 (flutter/controller and
      flutter/presentation rows now carry accurate Status + PLANNED-API caveats for
      `AisetSubformSession`/`AisetBoundField`/`AisetGeneratedSubform`). Section §4 "Runtime object model
      (entry points)" still lists those planned classes WITHOUT an inline caveat, and the §2 table's
      `aiset_ai`/`aiset_mcp` rows describe planned surface. A dedicated
      documenter session is the right follow-up before stage-4 kicks off.
      **See T-116 for the ui-r2 series additions (the same §2 row, one batch).**

## Amendment-47 visual style + UI QA (2026-16)
- [x] **T-80 / S4a** token parser (AisetStyleTokens/aisetThemeFromTokens).
- [x] **T-81 / S4b** parser contract tests (+20).
- [x] **T-82 / S4c** default-palette redesign + WCAG contrast pins (AA).
- [x] **T-83 / S4d** example style file + settings `theme` section + round trip.
- [x] **T-84 / S4e-1** Android: flutter create --platforms=android, build apk, install+launch on emulator-5554, screenshot (adb exec-out screencap). D-06: Android IS in the verified set.
- [x] **T-85 / S4e-2 COMPLETE 2026-11-19.** uitester (bounded t92-web-minimal + u3-a11y-deeppass)
      (bounded t92-web-minimal) confirmed on the served web build: light/dark
      repaint correct, `appearance` toggle tracks the mode in the semantics label, day/night
      PERSISTS across reload (localStorage), secret row renders a FIXED-LENGTH
      4-dot mask over an 18-char token (no length leak) toggling to the readable value on REVEAL and
      back on HIDE. Android (coordinator-run, same day): light + dark + secret mask +
      persistence all verified. One LOW finding routed to coder and FIXED +
      coordinator-verified: LOADED-FROM-LABEL-DRIFT (status chip `web_local_storage` on boot
      vs `local` after Apply — service.dart post-commit rebuild used the coarse
      `mode.label`; now uses the precise token, DECISION(loaded-from-precise-token), pinned by
      `packages/aiset_core/test/functional/loaded_from_stability_test.dart`).
      A11Y deep-pass also RUN (u3-a11y-deeppass): label coverage 114/114 non-empty
      names; secret masked; 0 console errors. The one real a11y defect (T-77 shared
      FocusNode) was CONFIRMED by source and FIXED + pinned by 4 a11y widget tests.
- [ ] **T-86** docs/integration.md token-file format + the no-default precedence note (amendment 39/47; documenter) — after QA settles the look.

## Amendment-47 is only HALF-realized (discovered on the Android/web screenshots 2026-16)
The declarative token layer (S4a parser, S4c AA default TOKENS, S4d example
reads the settings theme section) is implemented and unit-tested, but the default
UI does not PAINT the theme: both web and Android render the tree as
large RED MONOSPACE text with YELLOW UNDERLINES (not the intended purple accent
from the seed). This is the user's original "no design" complaint, STILL OPEN.
- [x] **T-89 / S4f-read** INVESTIGATE (read-only) — DONE (reviewer session): root cause = MaterialApp installs Flutter's private `_errorTextStyle` as the tree DefaultTextStyle; the widgets' primary text deliberately sets no color and inherits it (theme IS applied+readable, widgets ignore it for text; revealHighlight correctly scoped, not the leak). Fix map produced. Superseded direction per user: **amendment 48** (Flutter-typical theming) replaces the hand-paint-every-Text plan:
      render red/monospace/yellow-underline on every platform; trace the
      DefaultTextStyle chain from AisetSettingsApp → MaterialApp → each Text/
      EditableText; find every row that does NOT explicitly take
      theme.colors.fieldText / theme.typography; explain whether revealHighlight (0x80D97C06)
      is leaking onto all rows (yellow underline/highlight) and where the red+monospace
      comes from; confirm whether theme.colors.accent and backgroundColor are in
      the RESOLVED theme but simply unused by widgets. Output: a precise fix
      map (file:line + what style to apply) — NO code changes.
- [x] **T-90 / S4f-fix** DONE (barrier `theme_painted_text_test.dart` 11/11; aiset_flutter 137/0; analyze clean; example 15/15).
      Landed: every editor `Text` names a shape WITH an explicit size and a role color
      (primary=fieldText / secondary / error); a non-merge ambient `DefaultTextStyle` is installed over
      the editor subtree AND the page header (robust under ANY host, incl. bare);
      `_kTitle` given size 16; accent painted at 3 sites (expand glyph, reveal/hide label,
      diagnostics REVEAL chip) — never body text. revealHighlight logic untouched (correctly scoped).
      **DEFERRED to T-91 (honest):** amendment 48.1's *host-ThemeData-is-the-source*
      half — `AisetTheme.toColorScheme()`/`toTextTheme()` projection + widgets reading
      `Theme.of(context).colorScheme`/`textTheme` — is NOT yet done; widgets still read the private
      `AisetTheme` token layer, so a host passing its own brand `ThemeData` is currently IGNORED by editor
      text. That capability ("привести дизайн к единому с проектом виду") is built AND demonstrated+
      tested in T-91 (the demo IS the host), not built twice here. T-91 MUST close it.
- [ ] **T-87 / S4g** fix the SEC-02 hygiene scanner to skip Flutter-generated platform
      boilerplate (android/gradlew `media/`, gradlew.bat, gradle-wrapper.*, local.properties)
      so a tracked android/ folder no longer turns core `dart test` red with a false positive.
- [x] **T-88 / S4h** README basic_editor: document the Android runtime-dir caveat (build/run
      with --dart-define=AISET_RUNTIME_DIR=<app files dir>) + the amendment-47
      partial-status note; amend proposal_stage3 slice notes with amendment-47 being HALF done.

## Amendment-48 track (Flutter-typical theming, day/night, demo as a full host)
### T-91 decomposition (ruling R7 after T-91b's honest escalation)
- [x] **T-91a** pure projections toColorScheme()/toTextTheme() (16 tests; done via s4g-t91a).
- [x] **T-91b** blocked-and-resolved: agent escalated 3 falsified premises instead of
      breaking the gate (correct call); coordinator RULINGS R1-R7 recorded in
      memory/history 2026-11-16T17:05Z.
- [x] **T-91c1** toThemeData() + real AA defaultDark + shell synthesis (168/0; no existing test edited).
- [x] **T-91c2** widget resolver: DONE (s4j-t91c2 verified: aiset_flutter 178/0, core 1903~1, example 15/15 unedited; painted host-propagation tests delivered INSIDE c2, so c3 reduces to leftovers folded into T-91d/T-92). standard roles from Theme.of(context).colorScheme
      (onSurface/onSurfaceVariant/error/primary-accent), AisetTheme keeps aiset-only semantics +
      shape-only typography; ensureHostBasics injects a fallback Theme when absent
      (precedent: the S4f DefaultTextStyle injection; amendment-16-safe: scoped to the
      editor subtree, host ancestors win).
- [x] **T-91c3** absorbed into c2 (group 3 painted host tests + equality pins). Remaining extras (Scaffold interplay, host-scheme REVEAL chip) folded into T-91d.
- [x] **T-91d1** example installs `_theme.toThemeData()` (painted scheme ==
      resolved tokens, negative control pinned; example gate 16).
      **COORDINATOR DESIGN DECISION (user mandate 'as you think right'):**
      for d2 the example becomes a real HOST shell (its own MaterialApp +
      Scaffold + AppBar with the day/night toggle + embedded AisetSettingsPage). The library
      stays slot-free (a full slots system is stage 5 / amendment 17); the zero-override
      one-liner (AisetSettingsApp) remains the documented minimal path in the README.
      Platform rule per amendment 48.2: on non-Web platforms follow system brightness;
      on Web an explicit toggle (defaulting to light since 'system' is
      meaningless for the QA gate). Platform detection is constructor-injected for testability.
- [x] **T-91d2a** host shell + `appearance` section + day/night toggle + persistence:
      DONE + coordinator-verified (example 30/0; own MaterialApp+AppBar,
      AisetSettingsPage embedded, AisetSettingsApp no longer used; toggle persists
      via real applyOperations round trip proven 3 ways).
- [x] **T-91d2c** RICH DEMO CONFIG: DONE + coordinator-verified (example 30→43, analyze clean, siblings untouched; every missing family present; six leaf states seeded + pinned distinct). extend assets (descriptor+seed) so EVERY
      family/case appears (union children_options, dynamic object
      additional_children/key_pattern/key_enum, required, nullable, explicit-null leaf,
      deeper nesting) + a coverage test that the editor renders each.
      Do NOT shift values existing tests pin (#7A3FA0 accent, volume 3, mode system, etc.).
- [x] **T-91d2d** path_provider Android writable runtime-dir default (example-only): DONE 2026-11-19 (s4r-pathprovider) + coordinator-verified on emulator-5554 WITHOUT --dart-define — logcat prints `[path_provider documents directory] -> /data/user/0/.../app_flutter/aiset_runtime` and the seed settings.json5 lands there. Three-tier order: AISET_RUNTIME_DIR define > path_provider documents dir > CWD fallback. openRuntimeSource() now Future; connectRuntimeSource takes FutureOr. Example gate 43→47. Library ban intact (grep path_provider packages/ = only the shells_test:343 import-ban check). Evidence: qa_evidence/android_after_d2d_no_define.png.
- [x] **T-91d2b** README basic_editor: Visual style + day/night + Android story + the minimal
      AisetSettingsApp one-liner (folds T-88). LAST, after the demo content settles. `appearance` settings section (mode system|light|dark +
      base colors + font size + density), day/night with platform rules (system default; web
      toggle button), persist via Apply round trip, path_provider default runtime dir
      (example only), richer config (a dozen+ fields per user), README updates (folds T-88).
- [x] **T-92 gate RUN 2026-11-19.** Canonical `flutter run -d web-server --web-hostname
      0.0.0.0 --web-port $WEB_CONTAINER_PORT` boots and serves in ~20s AND Playwright
      renders + enables semantics fine (the older memory note "flutter run --debug web
      FAILS under Playwright" was WRONG — that was for `-d chrome`, not `-d web-server`.
      CORRECTED in context.md). Web visual smoke via uitester (bounded) + Android visual via
      adb by the coordinator: PASS on light/dark/persist/secret-mask/reveal/hide. One low finding
      LOADED-FROM-LABEL-DRIFT was routed to coder, FIXED, coordinator-verified (unit tests
      1904→1907 green; Android APK rebuilt and re-screenshotted, no regression).
      STILL OPEN for a fully-closed T-92: (a) a formal uitester accessibility deep-pass — the
      brief explicitly scoped that OUT (T-77 remains for the a11y fix slice); (b) UI-01
      narrow-vs-wide breakpoint widget tests (fluid layout passes the manual sweep, no
      automated assertion).
- [ ] **T-91 / S4g** demo app: seed ColorScheme Material 3 base, AppBar, proper spacing; settings document extended with an `appearance` section (mode:system|light|dark, seed color, font size, density) and many more fields for amendment-48 (a dozen or more: all families, placeholders, secret, read-only/const, union, nested); day/night: system default on Android/iOS; a header icon toggles themeMode on Web; themeMode + colors persisted to settings via Apply (round trip). path_provider fix in the example only (library ban stands, shells_test.dart:333). README documents both (T-88).
- [x] **T-92 / S4h** superseded by the T-92 line above — same scope, the
      gate ran on 2026-11-19 with the same residuals listed there.
- [ ] **T-112** aiset_flutter defect reports 1+2 queue (user 2026-12-06/07; cite as `report1/AISET-N`/`report2/AISET-N` — numbers collide with proposal_1.md's AISET-1..7):
      **COMMITTED by the user as `7b66ee0` (2026-12-08)** — ui-1 + ui-1-fixes + P0-2a + P0-2b
      (reserve model, overflow guard, band coverage, fallback order, search-field
      focus/Tab/semantics, technical-details into pinned chrome). Verified before the commit:
      `flutter test -j2` +450, analyze 26 deprecated/0 err/0 warn, examples +47/+9,
      core gate stale 117 with 0 non-corpus + cured 14 mapped. Note: the whole
      pinned-chrome feature and its four test files are UNCOMMITTED working-tree work —
      `85a4ead` still has the pre-ui-1 `SingleChildScrollView` layout, so this lands as
      new behavior, not a modification of shipped code.
      report2/AISET-9 **RESOLVED** (closing the CORRECTION NOTE below): the pointer tap already
      focused the field in-harness, so the report's symptom is the field being scrolled away
      (report1/AISET-1's second half), now pinned. The real defect was semantic — the
      field's node reported `isEnabled=false` because `EditableText` publishes
      `enabled: _hasInputConnection`, which never becomes true without a live input client;
      fixed with the field's own `Semantics(enabled: true, textField: true)` ancestor, and
      measured to leak nothing outward (in the same tree `toolbar-apply` and row toggles still
      report `enabled=false`). Tab is pinned twice: the `FocusNode.nextFocus()` walk in a
      bare tree, and a real `Tab` key event reaching the field under a `MaterialApp` host.
      ui-2 merged layout round: report1/AISET-2 (fixed 260 px name column) + report2/AISET-10 (shared value column across depths) + report2/AISET-11 (compact-width form inset, separator inset);
      ui-3 view-commands round: report1/AISET-3 (`showAbsent` toggle — controller/model exist, no UI) + report2/AISET-6 (Expand all / Collapse all toolbar buttons; ARB 239→241 legit move — UI1-ARB-01 + TEST.md count; host strip in aiui removable after; must not widen expansion vs absent-read_only create semantics — SPEC_.md D-5);
      ui-4 report2/AISET-8 chip touch targets ≥44×44 (hit-rect test, not painted-rect);
      ui-5 report2/AISET-7 read-only cell selection (per-cell, NOT a global SelectionArea — would swallow inline-editor drags and defeat masked secrets); overlaps T-77 a11y hit-zone debt.
      Earlier in this cycle AISET-9 was recorded as `UNRESOLVED-VERIFIED`
      (the inert-field claim could not be settled statically) and an even earlier
      draft wrongly called it a verified non-issue — that retraction stands as a
      process note. The ui-1-fixes arbiter test settled it; see
      the RESOLVED entry above and memory/history.md 2026-12-07/08.
- [ ] **T-113** Horizontal RenderFlex overflow class in `aiset_flutter` (found while
      making the ui-1 acceptance grid exception-free; ALL THREE are
      pre-`85a4ead`, verified by re-running the probe against the pre-round lib,
      so none is a ui-1 regression; reviewer sweep captured each site's `file:line`
      over 90 configurations):
      - `lib/src/widgets/aiset_editor.dart:3423` Doctor repair-action Row
        (keys `doctor-safe-repair`, `doctor-apply`): 332 px at 360/1.0×, up to
        2306 px; overflows at 360 for every text scalar and at 840/1280 from 2× up,
        whenever a Doctor report is open.
      - `lib/src/widgets/aiset_editor.dart:3564` Doctor class Row: 16–412 px at ≤240 width, ≥2×.
      - `lib/src/widgets/editor_toolbar.dart:933` `_DraftRow` Row: 80–140 px at ≤240 width, 4×.
      Fix is the same one-line `Row`→`Wrap` treatment already applied to the
      `_SearchResults` header, the `_DraftPanel` header and the masked-secret value row in
      ui-1-fixes — but it needs a scope decision first, and the new pinned-chrome
      band deliberately caps and self-scrolls, so a band-internal horizontal
      overflow is outside what the reserve model claims. Not covered by the ui-1 grid:
      that grid never opens Doctor.
- [ ] **T-117 (small, any future seam touch)** The focus hand-back the library relies on for §20 is
      **verified but only partly pinned**. The keyboard cases
      `chrome_presentation_seam_test.dart` KB-05/06/07 assert
      `FocusManager.instance.primaryFocus == opener` after dismissal, and my own mutation
      of the dismiss path turned them RED — the property is real.
      What is NOT pinned is the seam's **explicit** restore: `_AisetChromeScope._restoreFocus`
      (`chrome_presentation.dart`, capture at `:991`, restore at `:1020-1030`) is dead weight in every
      tested scenario — nulling the capture left all three cases GREEN, because the framework
      restores focus to the previously-focused node by itself when the focused node leaves the tree.
      Its doc claims it is load-bearing for one case: a host-dialog close that rebuilds the toolbar while the
      surface's out-transition runs, where the opener's node is disposed and `_live()` must decline to focus it.
      Decide in that round: **(a)** add a targeted test that disposes the opener during the transition and
      asserts no throw and a sane focus state (this also covers the `addPostFrameCallback`
      re-check, currently unpinned too), or **(b)** drop the explicit restore and let the framework own it,
      keeping only the `_live()` guard. Either is fine; leaving it as apparently-tested-but-not is not.
      Evidence: coordinator mutation run 2026-12-10 (M4/M4b survived;
      M1-no-focus, M2-enter-dead, M3-escape-dead, M5-name-key-dropped all KILLED).
- [ ] **T-116 (documenter, ONE batch, only after ui-r2c closes on a green tree)**
      The ui-r2 series changed documented architecture, and `ARCHITECTURE.md`/`docs/integration.md`
      still describe the pre-r2 shape. Do this as a single pass, never mid-series — the target moves
      until the seam's keyboard work lands. Items, each verified against the code as of 2026-12-10:
      * `ARCHITECTURE.md` §2, the `flutter / presentation` row: remove the `toolbar-document`
        overflow sentence. ui-r2b retired `toolbar-document` AND `toolbar-operations`; the command run is
        now SIX equal-width controls — `Validate · Apply changes (N) · Discard · Reload · Details · Tools…` — and
        `Tools…` opens the five entries through the §2 seam. Keep the `toolbar-source` /
        `toolbar-reload` key claims accurate (Reload is a primary button, Source is a menu entry).
      * same row: remove the `_SectionHeading` / `section-heading:<path>` claim (deleted in ui-r1d — a
        top-level container's OWN row is the header, `Semantics(header: true, excludeSemantics: true)` on
        `row-title:<path>`). `docs/integration.md` (~:439-442) still describes it too.
      * same row: the sentence "every tap affordance (`_TapArea`, `_FlatButton`,
        `_ToolbarButton`) is a stateful focusable control … and a disabled command is not a tab stop" is
        now a **requirement**, not a fact — the chrome seam's own controls were not focusable at all
        (finding UIR2B-M1). Restate it once ui-r2b-c lands, naming the seam's controls explicitly.
      * ADD the §2 adaptive presentation seam as a component: `lib/src/widgets/chrome_presentation.dart`
        (`AisetChrome.presentPanel`/`presentMenu`, `AisetOverlayHost`, the three runtime paths
        `hostDialog`/`overlayFloat`/`inline`, the `chrome-*` key table, and the rule that it is public by
        location but deliberately NOT exported from `lib/aiset_flutter.dart` — the same posture as
        `aiset_host_basics.dart`).
      * `ARCHITECTURE.md` §6 / `docs/integration.md`: the §17/§48.1 posture — a host `ColorScheme`/`TextTheme`
        is picked up for standard elements **for free**, and `AisetTheme.fromColorScheme`/`fromThemeData`
        build the library theme FROM a host theme (the exact inverse of `toColorScheme()` for the mapped
        roles). State the narrowing honestly: a host Material theme governs color and typography,
        NOT the library's own transient-surface elevation/shape/inset (`SPEC_.md` provisional entry).
      * `TEST.md`: counts are stale (it says `aiset_flutter +407`); it must list the suites this series
        added — `editor_row_layout_ui2_test.dart`, `editor_row_hit_targets_test.dart`,
        `chrome_presentation_seam_test.dart`, `editor_toolbar_tools_menu_test.dart` — and record the ARB
        parity count at **241**, naming `UI1-ARB-01/02` as its pin.
      * Note in the integration doc that a menu's entries exist ONLY while it is open (a floating surface,
        torn down on dismissal): a host that expected the old inline `Column` reads that as a bug otherwise.
      Authority: documentation of already-verified behavior. The documenter owns `docs/**`, `TEST.md` and,
      per T-21, `ARCHITECTURE.md`; the coordinator holds `SPEC_.md`, `proposal_*.md`, `TODO.md`, `memory/**`.
- [x] **T-114 CLOSED (p0-3a, user commit `e07cdca`, coordinator-verified incl. my own MUT-RETIRED: disabling the spelling branch reddens exactly the 6 kind-aware pins, restore byte-identical; my runs +2210 ~1 -117 / +2210 -118 / +705 -42, analyze 0, values.dart byte-unchanged). NOTE: coder finding P03A-F1 (doc contradiction on an array-vs-scalar asymmetry) is REFUTED by my probe at e07cdca: `merge([1],true,base)=[1]` and `merge(1,[true],base)=1` — the branch resolves by preference, no contradiction, no follow-up. Implement the ratified C3 numeric-spelling parity (user decision 2026-12-08,
      option A "adopt Python parity"). Requirement text:
      `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine semantics", C3 bullet
      (state there: confirmed requirement, not yet implemented).
      Change: `packages/aiset_core/lib/src/merge/base_update.dart` `valuesDiffer` must stop
      treating a pair that differs only in numeric spelling (`1` vs `1.0`) as one value, so
      `merge(1, 1.0, preference: update)` returns the `double` (Python `0.1.1` `_merge` has no
      equality test in its leaf branch). Keep the relaxation LOCAL to the merge conflict branch:
      `sameScalarValue`/`sameTreeValue` (changed-paths, import diff, secret identity, `SPEC.md` §49.3
      array identity) stay untouched — that boundary is itself a ratified constraint.
      Retarget the unit pins that recorded the retired reading
      (`test/functional/merge_scalar_conflict_test.dart`, `test/merge_array_mode_test.dart`) and say
      explicitly in the report that this is a ratified adoption, not a test rewritten
      to hide a defect. Scheduled inside **P0-3**.
      Verification note: the compatibility corpus cannot guard this rule
      (`describeMismatch` compares leaves with Dart `==`), so unit tests are the only pin; a
      representation-aware corpus comparator would be separate work if the user ever wants it.
- [x] **T-115 (CLOSED 2026-12-16: P0 complete)** closed by the coordinator at
      user commit `67bd3f6 "undergoing proposal1"` after my own runs: core analyze 0,
      `dart test` +2385 ~1 (0 failures), oracle-ON +2386 with 0 "bytes differ",
      functional +764. Full cluster-by-cluster ledger:
      `proposal_aiset_flutter_update1.md` "P0 ledger". One deviation from the
      tranche plan below, deliberate and measured: P0-c refreshed the
      `fixtures/BASELINE` anchor only — `fixtures/preservation/manifest.json` is a
      generator INPUT (`tool/generate_corpus.dart` `_preservationCases` reads it, nothing
      writes it; its `cbb74c7` is provenance, and the 29 identity fixtures were
      re-verified by the oracle-ON run instead). The p0-3e6 tail is DONE and verified:
      the `PENDING-A52` behavioral group (A52-1..3, proven RED by a rung
      mutation, restored byte-exact) + the corrected `authorization.dart`
      attributions (A52/A53 cited; the D-5/D-6 mis-attribution and the "D-5 group pins"
      claim removed). My re-runs at that revision: analyze 0,
      `dart test` **+2388 ~1**, oracle-ON **+2389** with 0 "bytes differ",
      `test/functional` **+767**, hygiene **+8**. Awaiting the user's commit.
- **T-115 (history, final tranche)** 2026-12-14: user approved the fixture re-pin ("Да, делайте"); p0-2c (union `nullable`) + p0-3a (T-114 C3 spelling) COMMITTED (`1b10cd3`, `e07cdca`), p0-3b (C6 grammar) delivered+coordinator-verified in the working tree; **p0-3c + P0-c dispatched as one tranche** (stale-divergence closure incl. A40-as-converged, oracle-ON corpus re-pin, BOTH anchors refreshed, target: core GREEN 0 failures)., per the user's decision 2026-12-08
      ("finish the UI reports first, then core"): **ui-3** (report1/AISET-3 `showAbsent` UI +
      report2/AISET-6 expand-all/collapse-all, ARB 239→241) → **ui-4** (report2/AISET-8 chips
      ≥44×44 hit-rect) → **ui-5** (report2/AISET-7 per-cell selection, not a global `SelectionArea`)
      → then core: **p0-2c** (union's own `nullable`, variant A) → **P0-3** (C6 JSON5 grammar +
      `docs/grammars.md` + divergence-block closure sweep + T-114) → **P0-c** (corpus re-pin with the
      oracle ON, refresh BOTH anchors `fixtures/BASELINE` and `fixtures/preservation/manifest.json`,
      docs pass). Commit cadence: one commit per round (user, 2026-12-08).
      Heavy core suites and the flutter suite must never run concurrently on this box (CPU
      contention produces phantom failures) — the order above is also a serialization constraint.

## ui-r2c residuals (2026-12-11)
- [ ] **T-118 (RULED 2026-12-18: option (c); precondition HALF-UNMET — see below)**
      Chosen reading recorded in `SPEC_.md` BEFORE code (the ui-r3 precedent): a
      FOCUSABLE `EditableText` whose hint is its accessible name satisfies §40 for inputs, so
      NO hover/long-press tip is added to these fields. Measured at
      ruling time (coordinator, `2049947`): `_InlineStructuralForm._field`
      **already** meets it (`editor_rows.dart:2841` `Semantics(label: hint)`,
      search-field pattern); `_InlineScalarEditor` does **NOT** — its hint is a
      sibling `Text` keyed `editor-hint:` (`:2378-2382`) and its `EditableText`
      (`:2394`) has no label wrapper; no test pins that field's accessible name
      (`grep` in `test/` = 0). REMAINING WORK: label the scalar field with its hint
      (`ExcludeSemantics` on the visible sibling so it is not announced twice) and pin
      BOTH fields' accessible names. Original finding text follows.
      The two inline text-INPUT sites
      (`_InlineScalarEditor`'s `EditableText`, `editor_rows.dart:~1786`; the `_field` helper of
      `_InlineStructuralForm`, `~:2296`, hints `hintFormKey`/`hintFormValue`) publish their hints to
      semantics but are NOT hover/long-press tip-wired (finding UIR2C-F1; `grep
      "AisetChromeTip.attach("` = 12 sites, neither field among them). Options, none pre-committed:
      **(a)** hover-only tip for text inputs (no long-press, so caret/selection drag is untouched);
      **(b)** full tip + a selection-safety test (long-press during drag must not fire the tip nor eat the drag);
      **(c)** rule that a FOCUSABLE `EditableText` whose hint is its accessible name already satisfies §40
      for inputs — this reading needs a `SPEC_.md` entry BEFORE code, like ui-r3's.
      The coder refused to choose silently because a long-press tip competes with
      text selection on the very field — the "gestures must not regress" hazard. Reproduce the current state:
      `flutter test -j1 test/editor_chrome_tooltip_test.dart` (51) + the 12 attach sites in `lib/src/widgets/`.
- [ ] **T-119 (doc nit, any future lib touch)** Delete the now-FALSE `TODO(l10n-hints)` doc block at
      `lib/src/widgets/editor_toolbar.dart:51-60` (ui-r2c shipped exactly what it promises) and update the
      barrel prose at `lib/aiset_flutter.dart` ~:105-115 that still describes the tooltip as a deferred
      stage-5 slice. The counterpart marker in `editor_rows.dart` was already replaced during ui-r2c
      (see its :1526 line). Finding UIR2C-F2.
- [ ] **T-120 (coordinator, quiet moment)** Reconcile the stale Stage-1 checkboxes:
      **T-10..T-18** are still `- [ ]` while **T-30** records Stage 1 as delivered and
      coordinator-verified (core scaffold, JSON5 CST with byte-identical round-trip, 29 preservation
      fixtures, 271-case corpus generated by executing the baseline, hygiene scans, `docs/grammars.md`).
      Go through T-10/T-11/T-12/T-13/T-14/T-17/T-18 one by one and close those the T-30 evidence
      actually covers, leaving open only what genuinely was not done (candidates: T-15 TPL-01
      bidirectional harness — status unclear; T-16 overlaps the still-open T-04). Do NOT bulk-close
      without re-reading each entry against the artifacts.
- [ ] **T-121 (seam round, user-priority decision)** Two open `chrome_presentation.dart`
      defects found while consuming the seam in ui-r4b (full evidence in
      `proposal_ui_update1.md` §15 ui-r4b ledger):
      **(a) UIR4B-F1 root cause (fixed owner-side for now):** `_AisetChromeMount` reuses its
      state when two presentations swap slots in one `setState` (positional list +
      same runtime type), and `_mountRoute()` re-arms `_notified` after the slot change, so the
      OUTGOING route's completion fires the INCOMING request's `onClose`. Owner-side
      `KeyedSubtree('presentation:<cmd>')` guards today's mount sites; the seam should derive
      slot identity from the request `keyName` (or never re-arm across a slot change). Any future
      same-frame panel swap hits this again.
      **(b) UIR4B-F2 (open):** on the host-dialog path, a body that settles asynchronously
      triggers `_scheduleRefresh`, after which the surface loses the keyboard — `nextFocus()`
      walks content behind the LIVE modal barrier (§20 modality boundary). The wall's traversal
      logic is intact; autofocus is what the refresh drops. Fix = re-assert autofocus after
      refresh, or preserve focus across `AisetChromePage.refresh()`.
      Both need a seam round: re-open the delivered 56 tests with new cases; R4B-HANDOFF-01/02
      and R4B-FLOAT-04 already pin the current boundary and must survive.
- [ ] **T-122 (browser-runtime verification, needs user authorization for a
      web-server + Playwright session)** ui-r4a's web default Export/Import is
      **type-checked** (`dart compile js --platform-binaries=…` with two wrong-arity
      negative controls) and its **decision logic is VM-proven** through the injectable
      `AisetWebIoChannel`, but the REAL browser behavior is unverified offline
      (finding UIR4A-F1 residual + UIR4A-F2): a download actually landing with the
      suggested name; a picker round trip incl. `displayName`; the non-universal
      `HTMLInputElement.oncancel` dismissal path (today: worst case a busy panel, never a wrong
      outcome — `TODO(web-io-picker-dismissal)` in `web_io_html.dart`). Recipe: serve a
      tiny example host WITHOUT seams (`flutter run -d web-server
      --web-hostname 0.0.0.0 --web-port "$WEB_CONTAINER_PORT"`), drive Export/Import via
      Playwright MCP. Also the ONE VM-invisible precedence flip (UIR4A-F1): `flag ? default :
      host` on the browser side can only be guarded by this session.
- [ ] **T-123 (lib doc fix, next `aiset_editor.dart` touch)** `UI3-F3`:
      the reserve-table comment at `packages/aiset_flutter/lib/src/widgets/aiset_editor.dart`
      (~:265-277) still claims the tightest worst-state reserve headroom is **56 px**,
      "more than" the 16 px caption line, and that the rungs are therefore
      "proven by these numbers to bound the new chrome". After ui-3 the measured value
      (formula **X = rung_px + 16·s − worst**) is **11.083 px at 500×1.0**, i.e. **below** the
      margin it claims to exceed, and 2 of 63 cells now exceed the rung alone (4.92 / 0.74 px).
      Restate on the FINAL grid (`/tmp/dev-probe/ui3-reserve-FINAL.txt`), keep the
      verified facts (0 new overflow cells; the 6 remaining are the
      T-113 class; `b` identical in 63/63 because the predicate never reads measured
      chrome), and drop the "proven to bound" wording it can no longer support.
- [ ] **T-124 (design decision before adding chrome)** `UI3-F4`: ui-3's 44 px
      quick-command line consumed the reserve slack. X-min is 11.08 px (was 56.08);
      **one more always-pinned row of the same size makes X negative in 6 of 63 cells**
      (worst ≈ −33 px at 500×1.0), whose consequence is **not** overflow but
      `_aisetUsePinnedChrome` **stopping the pin** on those desktop surfaces — losing AISET-1's
      pinned chrome and the b-stability property. Options: (a) put future chrome inside the
      **capped self-scrolling band** (no reserve cost); (b) re-measure `_kAisetChromeReserveRungs`
      (costs fallbacks in the compact cells); (c) keep the always-pinned
      row count frozen at what ui-3 shipped. **The 44 px hit floor is not a
      tradeable option** — it is §40 amendment condition 3, pinned by mutation MUT-i.
- [ ] **T-125 (dispatched as round `ui-6`)** Two user-reported presentation defects,
      measured and root-caused by the coordinator 2026-12-12 on `aa47b6c`;
      full spec in `proposal_ui_update1.md` §15 (ui-6 entry).
      **D1** the §40 help bubble is permanently painted at the theatre's top-left
      `(8, 8)`: `OverlayEntry.builder`'s own `BuildContext` has no `RenderObject`
      (probe `K0 entryCtx render=Null`), so `_laidOutBox` returns null and
      `_anchorRect` always takes the `Rect.fromLTWH(0, 0, …)` fallback. Verified
      route: `OverlayState.context` → `_RenderTheater` with `globalTopLeft=(0,0)`
      (`K3`). **No existing tooltip case compares the bubble rect with the
      anchor rect** — the 51 green cases never witnessed placement.
      **D2** the row affordance chips are always a separate trailing band
      (492 px void, 71 px row for 16 px of text); §4's ruling is narrowed by the
      user to inline-first, own line only when they do not fit. Must keep
      the value-column x, the 44 px hit floor, the full-bleed highlight and
      the semantic name census.
- [ ] **T-126 (round `ui-6b`, after the user commits ui-6)** Reviewer
      findings on ui-6 — CODE HAS NO DEFECT, this is test/doc
      hardening + the UI6-04 product call (full disposition in
      `proposal_ui_update1.md` §15, "ui-6 REVIEW RESULT"):
      * **[DONE ui-6b T1 @493e08a, coord-verified: my own globalToLocal
        mutation now dies ONLY on HLP-16h, 150 px = stage inset]
        UI6-01:** coordinate-space blind spot — removing
        `stage.globalToLocal(...)` in `_anchorRect` leaves the suite GREEN
        (coordinator mutation M-A: 62/62) because every case pumps a theatre at
        `topLeft=(0,0)`. Add a non-origin-stage case (inset theatre / host
        `Navigator`) or assert `stage.topLeft == Offset.zero` as a visible
        precondition. Reviewer's N1/S2 probes are drop-in.
      * **[DONE ui-6b T1 @493e08a/8010468, comments-only delta proven by
        my classifier; mechanism corrected in FIVE places,
        one-frame limit labelled "ASSERTED, NOT RE-MEASURED"]
        UI6-08:** rewrite the two `chrome_tooltip.dart` doc comments (~:104-121,
        ~:698-708) — they assert my false "no RenderObject" mechanism; the
        real one is `hasSize=false` on the entry's own `LayoutBuilder` box
        (corrected in `memory/context.md` item 32).
      * **[DONE ui-6b T2 @8010468: HLP-16i via held-hover + `collapseAll()`;
        branch counter 0->1 (16i drives it, 16f reaches 0); my own M-C kill
        = only 16i red. GATE: keep the explicit pump() sampling —
        pumpAndSettle would silently un-pin the branch (UI6B-F5)]
        UI6-02:** pin "no anchor → no bubble" via the PRODUCTION route
        (hover a row affordance, collapse its container holding the pointer;
        assert `chrome-tip findsNothing`). Today the branch is unreachable
        in tests: M-B `throw` and M-C retired-fallback both 62/62 green.
      * **[T3 dispatched] UI6-03:** `contentParts`/ALIGN-01 must measure the OUTER painted box
        of metadata parts (a `chip-pending` makes the law read
        11 px instead of the 6 px token: 6 + chipPadding 5 − baseline 1).
      * **[DONE ui-6b T2 @8010468: CHIP-07 pins the norm; my own M-E kill
        = ALIGN-01+CHIP-01+CHIP-07 red / ui01 stays 7/7; M-D = ui01 red + CHIP-07
        cluster-less boundary red — guarded both directions]**
      * **UI6-04: USER RULLED 2026-12-13 — OPTION (a).** The centred
        reading of a cluster-bearing row is the NORM: pin "name column
        centred on the 44 px band, title/value may differ vertically on
        cluster rows; cluster-less rows keep the ui01 one-centre-line
        property" (`_aisetFirstLineCross` stays; option (b) rejected).
      * **[T3 dispatched] UI6-05/06/07:** bound the FIRST LINE not the row block; exercise `_y`'s
        ABOVE-only + neither-side branches (tally today: 0 above-only, 0 neither)
        and the both-fit tie; pin the census as `containsAll(expected)` +
        `census.length == tipTriggers(tester)` (floor `>=6` vs a measured 30).
      * **UI6-08 residual:** no case with a cluster row's help OPEN
        (D1×D2), and no cluster sweep below 240 px (HLP-13 reaches 180 px).
- [ ] **Standing gate (new, from the reviewer incident):** whoever runs
      last before a commit must check
      `git status --porcelain -- packages/aiset_flutter/lib/l10n` = empty.
      Tracked `app_localizations*.dart` were found deleted once during ui-6 review
      (restored byte-identical with bare `flutter gen-l10n`). Concurrent
      `flutter test` from a COPY of the package is not fully isolated, because
      gen-l10n writes a tracked repo file.

## Compatibility spine P1-P3 (2026-12-16)
- [ ] **T-127 (batch in review)** P1 (source seam) committed in `298bb30`
      after its own review cycle; P2 (opaque bytes, D-A/B/C design) and
      P3 (sensitive-source `REDACTED`-key rung, scope measured-down) implemented on
      top, uncommitted. Authoritative status/ledger/numbers:
      `proposal_aiset_flutter_update1.md` ("P1 result + coordinator rulings",
      "P2 design" + "Design FROZEN by measurement", "P3 design (draft)" + "P3 measurement
      FROZEN", batch-gate checkpoint). Remaining in-batch steps: p23-reviewer
      disposition → tester → one documenter pass for P1+P2+P3 (README/ARCHITECTURE
      §3.3+§4/TEST.md +2495~1/+2496/+874/+111 io + coverage rows) → user commit
      (MUST include the 2 dirty P2 files + `git add` the 2 untracked test files).
      **T-128 (APPROVED 2026-12-18, in progress)**: P6 split into the draft
      `proposal_aiset_p6_vault.md` with measured premises (NO Python implementation of
      `aiset_vault_v1`/`TokenRemoteAdapter` exists — the oracle cannot watch this phase) and
      five user decision points D1–D5 (crypto dep, verification method, key interface,
      partial-save contract, sequencing vs the UI queue). BT-04/BT-08 were routed here as
      vault-design inputs. **D1–D5 RULED by the user 2026-12-18**
      (`pointycastle` approved; verification = standard vectors with the honest
      "documented envelope shape, not reference byte-parity" claim; raw key callback;
      `retrySafe` partial-save contract; four work streams in ONE batch with a SINGLE
      combined verification). Order: P6a → P6b → P6c → T-118 precondition code
      → docs → T-122 browser pass.
      Also ruled the same day: the 3 `SPEC_.md` PROVISIONAL entries are
      RATIFIED; T-118 = option (c); T-124 = option (a); F-2 = option (a); ui-r1a-T
      stays DEFERRED; T-122 browser verification AUTHORIZED; the two
      `docs/overview.md` stale lines are to be FIXED.
