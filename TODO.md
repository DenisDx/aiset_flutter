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
- [ ] **T-51** Decide the atomic-write temp-name symlink hazard (F-5-adjacent):
      `dart:io FileMode.write` follows a planted symlink at the predictable temp
      name; the seam now REFUSES the commit (O_NOFOLLOW at sync step)
      but prevention needs O_NOFOLLOW at create time — impossible in
      pure dart:io. Options: native plugin, accept-and-document (current
      posture), or unpredictable temp names (weak but zero-dep). User decision.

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
- [ ] **T-64 (R2-07, LOW)** `settings_load_lkg` / `settings_descriptor_raw` are declared but
      unenforced — bind them when those surfaces are built (stage 4 doctor/LKG UI; amendment 14 raw
      descriptor view). Add a line to the future-slice briefs.
- [x] **T-65 (docs nit)** `_authorized` doc names `authorizeSnapshot` (real name:
      `authorizeSnapshotFor`) and now also covers startedEmpty; `AisetBootstrapResult.session`/
      library step-3 wording predates the startedEmpty projection. One-line doc fixes.

## Stage 3 execution (proposal_stage3_editor_vertical_slice.md)
- [x] **T-70 / 3a** aiset_flutter skeleton + headless controller (22 tests).
- [x] **T-71 / 3b** default tree rendering + scalar edit path (widgets).
- [x] **T-72 / 3c** commands + structural basics UI (add/remove/rename/move, Apply/Revert, conflict).
- [ ] **T-77 (a11y polish)** Split the shared FocusNode in the structural
      mini-form (S3C-FOCUS-01); bundle with the 3e a11y/theme pass.
- [x] **T-73 / 3d** search/reveal/status panels UI.
- [x] **T-74a / 3e-i** l10n machinery (ARB, AppLocalizations); **[x] T-74b / 3e-ii** shells/theme shells + theme + l10n ARB scaffold (English only).
- [ ] **T-75 / 3f** examples/basic_editor (zero-override, real persistence, DEM-01).
- [ ] **T-76 / 3g** stage-3 verification: widget/integration tests, `flutter build web` +
      Playwright smoke of basic_editor (screenshot as the user's first look at the UI),
      emulator build if reliable; honest D-06 reporting.

## Reporting hygiene

- [ ] **T-20** Create `TEST.md` with the actual commands and the environment limits from
      `ARCHITECTURE.md` §5, when the first runnable tests exist. Every long or network-bound step is
      documented as a **policy** — stalled or transport-failed steps are restarted until they
      pass, genuine failures are not — with the note that each author may satisfy it with their
      own tooling. The helper used in this environment is `local_tools/run_retry.sh`, deliberately not part of
      the repository (`SPEC_.md` 37).
- [ ] **T-21** Keep `ARCHITECTURE.md` `Status: planned` markers honest: rewrite a section to
      implemented state only after its checks run.
