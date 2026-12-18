# TEST.md

How to build, run and verify the tests of `aiset-flutter`.

This document describes the checks that exist today and what they cover. It
deliberately contains no execution results: those are recorded in project
history. The normative requirements behind what is tested
are `SPEC.md` (amendment 25 is the test matrix); the former `SPEC_.md`
overlay was consolidated into it by the user, and the overlay file now holds the later
approved amendments pending the next consolidation — the two import-policy amendments and
the UI-chrome / theming amendments of `proposal_ui_update1.md` (three of them marked
**PROVISIONAL**, i.e. not yet ratified by the user). The stage plans are in
`proposal_stage2_core_pipeline.md`,
`proposal_stage3_editor_vertical_slice.md`, `proposal_stage4_service_operations.md`
and `proposal_array_merge.md`.

## 1. Prerequisites

* **Dart / Flutter SDK 3.13 or newer.** Verified with Flutter 3.47.9
  stable / Dart 3.13.7. `dart` is on the path below as `/opt/flutter/bin/dart`
  where the SDK lives outside `PATH`.
* **`aiset_core` and every storage/transport package are pure Dart**
  (`SPEC.md` acceptance ID LIB-03): none has a Flutter dependency, so no
  `flutter` command is needed and `dart test` is enough. This is enforced
  behaviorally by `packages/aiset_core/test/package_rules_test.dart`.
  `aiset_core` itself has no dependencies at all; the adapter packages depend on
  `aiset_core` by path, and the one external pub dependency in the tree is
  `package:web` (the browser bindings of `aiset_storage_web`, and of the optional
  web default Export sink / Import reader in `aiset_flutter`). Test-only
  dependencies are `test` and `lints`.
* **Dependencies.** In each package: `dart pub get` — `flutter pub get` in
  `packages/aiset_flutter` and in both examples (once per checkout, and again after a
  `pubspec.yaml` change).
* **No configuration is required to run any test.** No network, no
  browser, no emulator, no environment variable.
* **`.env` keys are optional and are never required by a test.** They exist
  for development-time services only (see `.env.example`):
  * `AISET_PYTHON_BASELINE` — the path of the Python reference clone.
    The path is passed to the tools that need it **through the
    environment at run time**; it is never hardcoded in a tracked
    file (`SPEC.md` amendment 36), and no tracked file may contain the value
    (both the hygiene scan and `corpus_generator_test.dart`
    "no corpus or tool file names a local path" check the
    variable's live value against the tree). Exactly one test
    consults the variable — the corpus regeneration guard, which skips
    with an explicit reason when it is unset, so a clone without
    Python still runs the whole suite green with one skip. The
    variable also names the reference clone to two development tools,
    `tool/generate_corpus.dart` and the leak scan.
  * `AISET_AI_BASE_URL`, `AISET_AI_MODEL`, `AISET_AI_API_KEY` — reserved for the
    later AI stage; no current test reads them.
  `.env` is machine data and is git-ignored; the tracked template is
  `.env.example`.
* **Python is needed only to REGENERATE the compatibility corpus**, never to run
  any test (see §5). The corpus is versioned repository data:
  a fresh clone passes its whole suite with no Python installed at all.

## 2. Unit suites

Run from the package directory. Every package is a separate pub package with
its own `pubspec.yaml`.

```bash
cd packages/aiset_core &&      dart test      # core: parser, descriptor, resolver,
                                               # validator, merge, pipeline, bootstrap
cd packages/aiset_storage_io &&  dart test    # native-file adapter
cd packages/aiset_storage_web && dart test    # localStorage / IndexedDB adapters
cd packages/aiset_storage_host && dart test   # host-bridge adapter
cd packages/aiset_remote &&      dart test    # aiset_service / document_api profiles
cd packages/aiset_flutter &&     flutter test # the headless controller + widget layers
cd examples/basic_editor &&      flutter test # the quick-start host
cd examples/showcase &&          flutter test # the operational-surface host
```

`aiset_flutter`, `examples/basic_editor` and `examples/showcase` are widget-test
suites and run with `flutter test`; every package above them is pure Dart
and runs with `dart test`. The `aiset_storage_io` multi-process CAS tests
**must** run under `dart test`: under `flutter test` the VM-service banner
pollutes the worker's stdout and those cases false-fail.

The expected green count of each suite (the `aiset_core`, `test/functional`
and `aiset_storage_io` rows are the coordinator's measurements at `298bb30` + the
batch P1+P2+P3 working tree; the four untouched sibling dart rows were last run
at the batch gate on the same tree, before the final p23-fix round, which
changed only `aiset_core` library and test files; the oracle row is annotated as a
prediction, and the three `flutter test` rows are explained under the table; the
`aiset_core` two-row split is the baseline-oracle skip):

| Suite | Command | Expected |
|---|---|---|
| `packages/aiset_core` | `dart test`, baseline unset | `+2523 ~1` — GREEN (the `~1` is the sanctioned no-clone skip) |
| `packages/aiset_core` | `AISET_PYTHON_BASELINE=… dart test` | `+2524` — GREEN; measured by the coordinator at the batch revision. Includes the byte-for-byte corpus-generator guard with the ORACLE ON (0 "bytes differ", 0 `[E]`). No fixture moved in the batch, so the corpus data is unchanged |
| `packages/aiset_core/test/functional` | `dart test test/functional` | `+902` — GREEN |
| `packages/aiset_functional` | `dart test` | `+92` |
| `packages/aiset_storage_io` | `dart test` | `+113` |
| `packages/aiset_storage_web` | `dart test` | `+73` |
| `packages/aiset_storage_host` | `dart test` | `+50` |
| `packages/aiset_remote` | `dart test` | `+141` |
| `packages/aiset_flutter` | `flutter test` | `+725` — GREEN, re-measured by the coordinator after `ui-5` (was `+720`; `UI5SEL-01..05` added) |
| `examples/basic_editor` | `flutter test` | `+47` |
| `examples/showcase` | `flutter test` | `+9` |

A run is green only at these counts with zero failures and no
unexplained skip. A count that moved because a test was added is fine and belongs in
this table; a count that moved because a test was weakened, skipped or deleted is a
finding. The three `flutter test` rows are the figures measured when
the last flutter round closed: the whole batch touched no file under
`packages/aiset_flutter` or `examples/`, so they hold by byte-identity
(`git diff 8f7b139 -- packages/aiset_flutter examples` is empty) rather than by a
fresh run.

**`aiset_core` is GREEN after the P0-c re-pin (2026-12-14, user-approved).** The
  corpus expectations under `fixtures/python_compat/`, the `fixtures/BASELINE` record
  (`d4adb45`→`294f3db`), and the `tool/*_cases.dart` catalog were regenerated by
  `tool/generate_corpus.dart` with the ORACLE CHECK ON; the earlier "stale baseline / 117
  corpus replays / 24 differing paths" block is retired because the data now tracks the
  clone the engine was aligned to. Two rules stay permanently in force:
  (a) `fixtures/` is regenerated ONLY by that tool with the oracle ON
  — never by hand, never to hide a defect, and `--skip-oracle-check` is forbidden for a
  real baseline; (b) a run is green only at the table counts **and** with
  `corpus_generator_test.dart`'s "regenerating the corpus reproduces the committed fixtures
  byte-for-byte" case PASSING with `AISET_PYTHON_BASELINE` set. A corpus-file
  difference, a corpus-parity failure, or ANY core failure now (the suites report
  0) is a regression and a finding. Genuine cross-engine divergences that
  remain are registered as explicit `divergence` cases with
  `baselineEvidence` (e.g. the union drift-drop, the `key_pattern` prefix
  history, the truncated-input tier-3 note), not as silent red.

Single file or single case:

```bash
cd packages/aiset_core
dart test test/compat_corpus_test.dart
dart test test/compat_corpus_test.dart --name "operations produce the expected source text"
```

`aiset_storage_web` runs on the VM against the fakes in
`packages/aiset_storage_web/test/test_utils/` (`FakeLocalStorageBackend`,
`FakeIndexedDbBackend`) over the same production adapter classes; see §9.

### What the `aiset_core` suites cover

| Area | File(s) |
|---|---|
| JSON5 parse acceptance/rejection, values, round-trip | `compat_corpus_test.dart`, `lossless_test.dart`, `values_test.dart`, `round_trip_test.dart` |
| JSON5 grammar frontier after C6 (trivia before `:`/`,` accepted; a missing `,` rejected with a positioned message), the comment-ownership slots, and the D5 splice characterization | `json5_grammar_c6_test.dart` (38) |
| JSON5 error and acceptance detail (duplicate keys incl. cross-quoting, trailing content, template operators/names, non-finite and unsupported literals, escapes, unterminated constructs, positioned truncated rejection, astral-safe positions, origin labels) | `errors_test.dart` (19) |
| Offsets (UTF-8 bytes vs UTF-16 code units), dual positions | `offsets_test.dart` |
| Comment ownership model | `comment_ownership_test.dart` |
| Mutation postconditions of the source engine | `mutation_postcondition_test.dart` |
| Descriptor grammar, compile diagnostics, revisions, localized text | `descriptor_compile_test.dart`, `descriptor_corpus_test.dart`, `descriptor_revision_test.dart`, `descriptor_text_test.dart`, `descriptor_text_key_tags_test.dart` |
| Resolver, layers, provenance, six leaf states | `resolver_test.dart`, `resolver_corpus_test.dart` |
| Value validator and resource-limit profile | `validator_corpus_test.dart` |
| Merge base/update, input immutability, and the amendment-49 array modes with the §49.3 identity and partition order | `merge_corpus_test.dart`, `merge_array_mode_test.dart` |
| Write pipeline: revisions/CAS, batches, dry run, rejections, views, callbacks, subscriptions | `pipeline_corpus_test.dart`, `storage_port_test.dart` |
| Bootstrap source decision, seed/LKG | `bootstrap_test.dart`, `bootstrap_seed_lkg_test.dart`, `bootstrap_integration_test.dart` |
| Repository hygiene (SEC-02 local-data scan, LIB-04 author neutrality), package rules | `repository_hygiene_test.dart`, `package_rules_test.dart` |
| Corpus regeneration guard | `corpus_generator_test.dart` (skips without `AISET_PYTHON_BASELINE`) |

### What the adapter packages cover

| Package | Area | File(s) |
|---|---|---|
| `aiset_storage_io` | atomic replace, cross-process compare-and-swap, lock timeout/contention, `.back` backup chain, last-known-good recovery, corrupt-document handling, durability ordering at each commit point, capability honesty, byte round-trip, two-writer race | `compare_and_swap_test.dart`, `lock_contention_test.dart`, `backup_chain_test.dart`, `corrupt_document_test.dart`, `durability_seam_test.dart`, `capabilities_test.dart`, `round_trip_test.dart`, `pipeline_integration_test.dart`, `race_worker.dart` (helper) |
| `aiset_storage_web` | localStorage/IndexedDB adapters over fakes: persistence across adapter re-instantiation, CAS, absent-vs-corrupt, quota and availability, anti-inflation of declared guarantees, byte round-trip | `persistence_test.dart`, `compare_and_swap_test.dart`, `absent_vs_corrupt_test.dart`, `quota_and_availability_test.dart`, `anti_inflation_test.dart`, `capabilities_test.dart`, `round_trip_test.dart`, `pipeline_integration_test.dart` |
| `aiset_storage_io` | opaque bytes through the byte port (batch P2, 21 cases): non-UTF-8 round-trip byte-for-byte, a `revisionConflict` CAS preserving the prior bytes, an over-limit `readBytes` / CAS / create refused (`PAYLOAD_TOO_LARGE` on the read, `AisetCommitStatus.rejected` on the writes), no codec on the opaque path, the capability flags (`supportsOpaque: true`, `validationAuthority` unchanged from the text adapter's `none`), the service-over-a-real-file path | `opaque_native_test.dart` |
| `aiset_storage_host` | host-bridge reads/writes, create-if-absent through the host callback, host failure mapping | `host_bridge_test.dart`, `host_create_test.dart` |
| `aiset_remote` | the `aiset_service` and `document_api` profiles: envelope codec, operation planning, revision handling, remote pipeline integration, and the per-request response byte budget enforced while the body is streamed (`proposal_1.md` item 4) | `envelope_codec_test.dart`, `operations_planner_test.dart`, `service_profile_test.dart`, `document_profile_test.dart`, `pipeline_integration_test.dart`, `transport_response_limit_test.dart` |

### What the `aiset_flutter` suites cover

| Area | File(s) |
|---|---|
| Headless controller: the draft, epochs and validation stamping; conflicts and permission queries; the raw-source surfaces; search and reveal; the UI-1b `getTree` capability map and its compiled-descriptor fallback. The `proposal_1.md` item-2 batch boundary: Apply retires only the **submitted** batch (by operation occurrence, with multiplicity), so an edit staged while a write is in flight survives, and an uncertain or refused write retires nothing | `controller_draft_test.dart`, `controller_conflict_permissions_test.dart`, `controller_raw_source_test.dart`, `controller_search_reveal_test.dart`, `controller_ui1b_capability_map_test.dart`, `controller_apply_retire_test.dart`, `controller_apply_retire_multiplicity_test.dart` |
| The tree rendering, the six leaf states, indicator chips, the absent-keys view, row alignment, structural commands and their form accessibility, the UI-01 breakpoint behavior, and the `UI5SEL-` per-cell selection family (mouse selection of a read-only cell equals the cell text and reaches a real `Clipboard.setData`; a partial drag selects a strict non-empty prefix; a reverse drag selects the same text; the selectable cells add NO focus stop to the chrome-only `nextFocus()` walk, with a non-vacuity floor; a touch vertical drag still scrolls and selects nothing; the controls sharing a cell still activate; the wrapped/not-wrapped boundary; and a masked line selects only the mask) | `editor_tree_rendering_test.dart`, `editor_row_alignment_test.dart`, `editor_structural_commands_test.dart`, `editor_structural_form_a11y_test.dart`, `ui01_breakpoint_test.dart` |
| The shipped form layout (`proposal_1.md` visual rows 2a/2b): the tree centered under the form width cap, one section header per top-level container in document order — since `proposal_ui_update1.md` §5 that header IS the container's own row title (`row-title:<path>`, `Semantics(header: true)`, painted exactly once), never a separate heading widget, so the suites also prove the retired `section-heading:` key matches nothing — the two-column name/value alignment at wide widths with the content-aware fallback at narrow ones, and the cap boundary itself | `editor_form_layout_test.dart`, `editor_form_layout_tb_test.dart` |
| The technical-details disclosure: the single labeled toggle (a control of the toolbar command run since §7, not a row of the tree body), the collapsed default that hides only the raw key and the type chip, the rule that a security / read-only / required / const / pending / invalid indicator is never hidden, and that opening details resets neither the draft nor the focus | `editor_details_disclosure_test.dart` |
| Closed-set bool and enum presentation (visual row 1a): the labeled chip switch/selector, the hidden raw input for a closed set only, and the edge shapes — an explicit-null leaf, a read-only or const row that opens nothing, numeric enum chips, a union alternative that resolves to a bool/enum | `editor_row_bool_enum_visual_test.dart`, `editor_row_bool_enum_edge_tb_test.dart`, `editor_row_union_enum_tb_test.dart` |
| The keyboard path and the theme/focus contracts of every tap affordance (visual rows 1b/2b): ENTER/SPACE activation of a chip, the disclosure and a toolbar command, tab traversal across row boundaries, the focus ring painted from the host accent, role resolution in light/dark and at 2× text scale | `editor_row_keyboard_test.dart`, `editor_row_focus_theme_test.dart`, `editor_toolbar_keyboard_tb_test.dart` |
| The pinned-chrome geometry of AISET-1 and the UI-1 contract grid: the command run and the search field pinned above a self-scrolling tree, the chrome reserve ladder over the whole 63-cell rung × text-scalar grid (no clipped `RenderFlex`, no rung moving un-measured; the open `Tools…` menu asserted to move the form's and the tree's tops by zero), the disclosure-pinned-before-the-field law, the search field's accessible name and traversal position | `editor_pinned_chrome_ui1_test.dart`, `editor_chrome_reserve_ui1_test.dart`, `editor_chrome_contract_ui1_test.dart`, `editor_search_accessibility_ui1_test.dart` |
| The ui-2 row grid and the hit-target law: the ONE content-sized shared name column, the value/metadata group starting at one depth-independent x, the wide/compact gate reading the same measured cell, and the ≥44×44 minimum HIT box for every affordance chip — including the anti-tautology case (HT-03) that taps the transparent CORNER, which a grown box with `deferToChild` hits would pass | `editor_row_layout_ui2_test.dart`, `editor_row_hit_targets_test.dart`, and the alignment/cluster laws in `editor_row_alignment_test.dart` |
| The adaptive presentation seam (`proposal_ui_update1.md` §2): the three runtime paths and the `modeOf` probe (its detection is by the `MaterialLocalizations` delegate TYPE, and the false-positive case is a lookalike delegate), the declarative mount, the `chrome-*` key table, the scrim/barrier dismissal routes, the geometry pass-through of the `AisetOverlayHost` theatre, and the ui-r2b-c keyboard wall — focus enters on open, the enabled rows are the only traversal stops, ENTER/SPACE activate, `Escape` dismisses, focus returns to the opener, and the ring moves no measured pixel | `chrome_presentation_seam_test.dart` |
| The §7 `Tools…` menu as the toolbar's ONE overflow: the six equal-width primary controls in order with the two retired keys absent, their shared measured width, the compact-width wrap with the right bias and no overflow, the open menu pushing nothing down, emphasis carried by colour at one identical width, the nine entries with their §D0 labels/hints/enablement, `Reload` NOT among them, and a menu row addressed by its STABLE `:name:` key | `editor_toolbar_tools_menu_test.dart`, and (in `editor_toolbar_keyboard_tb_test.dart`) the mounted-chrome census proving exactly one surface and none stale after each dismissal path |
| The four §15 view commands and the two quick buttons: `expandAll` / `collapseAll` / `showAbsent` / `valuesAsText` reached from the menu and always enabled (a pure view command has no permission to gate), `showAbsent` and `valuesAsText` actually changing what the tree paints, the `⊞` / `⊟` duplicates driving the SAME controller call, the §40 quick-button conditions (the glyph is the only visible content, one ARB resource serving menu hint + semantics label + tooltip, the 44 px hit floor), the text census that reads `TextSpan` rather than `Text.data`, and the no-Overlay bare-host shape | `editor_ui3_view_commands_test.dart` |
| The §40 help bubble (ui-r2c + ui-6/D1): hover-and-dwell and long-press show the SAME string the control publishes to semantics and that the ARB golden records, a null tip leaves the child UNWRAPPED, one bubble per pointer on nested affordances, a disabled control keeps `enabled: false` AND its help, opening a bubble moves no rect in the tree, the bare host with no theatre installs nothing and throws nothing, every dismissal route, and the placement law (`HLP-16…`: the bubble sits at the control it describes, on an INSET stage as well as at the origin, and NO bubble at all when the anchor is gone) | `editor_chrome_tooltip_test.dart` |
| The three operation panels as seam-presented BODIES (ui-r4b, ruling `UIR4-F1`): the inline path byte-identical to the pre-seam panel (same `panel-title` / `panel-close`, the body keeps its own key), the floating paths presenting the same body on a route or in the theatre, a phase change surviving the presentation frames, and the §D4 LKG→Import hand-off in one frame not dismissing the surface it just opened (the `KeyedSubtree('presentation:…')` guard) | `editor_r4b_seam_panels_test.dart` |
| The web default Export sink / Import reader (ui-r4a): the VM stub's contract, the decision logic over an injectable channel (`WEB_IO_UNAVAILABLE`, `WEB_DOWNLOAD_FAILED_<type>`, the `null`-picker IO-06 cancel, verbatim text + the file's own name, a read failure that PROPAGATES as a refusal), and the engagement rule — a host seam always wins, a VM with no seam stays the disabled §D0 entry, and the §D4 LKG hand-off beats an engaged reader. The `package:web` layer itself is proven by `dart compile js` of `packages/aiset_flutter/web/compile_smoke.dart`, NOT by a VM test | `editor_r4a_web_io_test.dart` |
| Search and status chrome, including the withheld-secret-root posture | `editor_search_status_test.dart` |
| The scaffold and the operations menu: the §D0 enablement rule (no seam ⇒ a disabled entry with the honest hint), the entry order, the resource/goldens parity gate (**UI1-ARB-01/02**, the 261-key pin), and the toolbar emphasis of `proposal_1.md` visual row 1b — `Apply changes (N)` as the one PRIMARY action (the `(N)` count is data appended to the chrome label), `Discard` SECONDARY, everything else NEUTRAL — now restated for §7's ONE `Tools…` overflow: `Source` is a menu entry under its unchanged `toolbar-source` key and `Reload` is a primary control of the run (`toolbar-reload`); the retired `toolbar-document` / `toolbar-operations` buttons are asserted ABSENT | `editor_ui1_scaffold_test.dart` |
| The four document-operation panels: Doctor report and repair (UI-2a/2b) including the §D3 delegated-write `REVISION_CONFLICT` rung and its "Reload & re-diagnose" recovery (UI2b-05, finding T4-02), Export with its secret ladder and sink outcomes (UI-3), Import with its dry-run review, merge flags, stale-review rung and validation-issue rendering (UI-4a), Last-known-good with its five distinct outcomes and the Import hand-off (UI-5) | `editor_ui2a_doctor_test.dart`, `editor_ui2b_doctor_test.dart`, `editor_ui2b_doctor_conflict_test.dart`, `editor_ui3_export_test.dart`, `editor_ui4a_import_test.dart`, `editor_ui5_lkg_test.dart` |
| The Import review's shipped order and its review-token replay (`proposal_1.md` item 1 + visual row 3b): source → the explicit "Merge into the saved document" action indicator → what changes → what happens to local secrets → the merge flags next to their labels → the raw candidate collapsed behind **Show details** → the active `(arrayMode, preserveLocalSecrets)` recap → commit; and the commit passing the settled preview's `AisetImportReview` back so a base move cannot be silently committed | `editor_ui4a_import_review_order_test.dart`, `editor_ui4a_import_review_binding_test.dart`, `editor_import_and_details_tb_test.dart` |
| The 4f live subscription: the dirty-editor isolation, the handle disposal, the SEC-01 mixed-batch suppression, and the T4-01 panel re-preview on a base move | `editor_ui4f_subscriptions_test.dart` |
| The raw-source view: the source and descriptor buffers, the withheld-source posture for a principal without `read_source`, the `⧉` copy affordance on the two large raw bodies (`copy-source-body`, `copy-descriptor-body`, with its ≥44 hit box proven by a CORNER tap and its absence asserted on the withheld panel), and the ui-r3 editable raw source — `source-edit` on the SAME panel, the §8 dirty-draft guard, `Validate` as a real dry run that holds the `AisetImportReview` token, `Save` replaying THAT token through `importDocument(mode: ImportMode.replaceDocument)` (a base move is `REVISION_CONFLICT`, a refused save keeps the buffer, Cancel restores the read view) | `editor_raw_source_test.dart` |
| Localization: the chrome resources, the injected scope and the locale handling | `l10n_app_localizations_test.dart` |
| The shells and their dependency limits, and the theme/style layers (token parsing, the Material projection, the resolver, painted text, host propagation) | `shells_test.dart`, `shell_theme_test.dart`, `style_tokens_test.dart`, `theme_aiset_test.dart`, `theme_painted_text_test.dart`, `theme_projection_test.dart`, `theme_resolver_test.dart` |

**The suites `proposal_ui_update1.md` added, and their isolated counts.**
A new agent looking for the coverage of one round should start here; each
count is one `flutter test -j1 test/<file>.dart` run at this revision, and the
loop-generated matrices mean a file's `testWidgets` declarations can be fewer than
the cases it executes:
`chrome_presentation_seam_test.dart` 56, `editor_chrome_tooltip_test.dart` 72,
`editor_toolbar_tools_menu_test.dart` 19, `editor_ui3_view_commands_test.dart` 27,
`editor_r4b_seam_panels_test.dart` 18, `editor_r4a_web_io_test.dart` 18,
`editor_row_layout_ui2_test.dart` 9, `editor_row_hit_targets_test.dart` 3.
`editor_row_alignment_test.dart` (30) and `editor_raw_source_test.dart` (20) are older
files the same series extended, and the pre-existing suites that assert on
chrome (`editor_ui1_scaffold_test.dart` 18, `editor_chrome_contract_ui1_test.dart` 11,
`editor_chrome_reserve_ui1_test.dart` 4, `editor_pinned_chrome_ui1_test.dart` 19,
`editor_search_accessibility_ui1_test.dart` 9, `editor_toolbar_keyboard_tb_test.dart` 14,
`editor_details_disclosure_test.dart` 23, `ui01_breakpoint_test.dart` 7)
were re-pinned by it, so their counts belong to this series too.

### What the example suites cover

| Suite | Area | File(s) |
|---|---|---|
| `examples/basic_editor` | the quick-start host end to end: the real bootstrap over the platform seam, the demo config as a feature gallery, the style-precedence and D5 dark-variant rules, the day/night toggle's real write round trip including the conflict path and the 4f live adoption, and the three-tier runtime-directory resolution | `smoke_test.dart`, `web_demo_test.dart`, `demo_config_coverage_test.dart`, `style_integration_test.dart`, `appearance_test.dart`, `runtime_source_resolution_test.dart` |
| `examples/showcase` | the operational surface through the **real** host seams: the boot over `AisetMemoryStorage`, the Import reader → preview → commit round trip that lands the sample's marker in the working store, the Export sink, and the honest APP-01 pair (a stored commit whose `onApplication` step threw reports **both** halves, and a clean commit still works afterwards). The `Demo tools` grouping of visual row 3a — the heading, the equal-emphasis demo buttons, and the implementation notes kept out of the operational surface | `smoke_test.dart` (4g-01…4g-04), `demo_tools_layout_tb_test.dart` |

### Invariant gates

Two invariants are gates on every stage, and each is checked differently.
Report the actual outcome; never record an unchecked one as passing.

* **The write-path commit-site count — a MANUAL review gate, not a test.**
  `grep -c '_commit(' packages/aiset_core/lib/src/pipeline/service.dart` must answer
  **3**: the definition plus exactly two call sites, `applyOperations` and
  `importDocument`. The count is load-bearing because it is what keeps the
  single revision-checked write gate the only door: a fourth site means a new
  write path that bypassed review, and the deferred `4e-core-rollback`
  slice is precisely a proposed third call site that needs explicit approval.
  No test asserts this today, so a run of `dart test` is not evidence for it.
  A proposed automated guard is tracked in `TODO.md` (T-40/T-41 class).
  **The count does not cover the opaque byte port.** `writeOpaque` reaches
  `AisetOpaqueStorage.compareAndSwapBytes` on the adapter directly and adds no `_commit(`
  site — by design, since A-P6 forbids the pipeline from touching the body — so the grep
  stays at 3 after phase P2 while `AisetService` gained a second write method. Reviewing a
  new write route therefore means checking the shared gates
  (`ARCHITECTURE.md` §3.3 items 1, 7 and 9), not only this count.
* **The chrome-resource parity — an automated gate: the ARB file, the generated
  getters and the golden table must be the SAME 261 keys.** Run
  `cd packages/aiset_flutter && flutter test test/editor_ui1_scaffold_test.dart`
  (test **UI1-ARB-01** derives all three sets from the files themselves and
  asserts the count and the set equality; **UI1-ARB-02** additionally
  requires every operation-panel key to carry its `@`-description).
  The current pinned count is **261** — the pin lives in
  `UI1-ARB-01`'s own name, reason string and three `expect`s, so
  that is the file to update together with this table when the number
  legitimately moves. Because `flutter test` does **not**
  invoke `flutter gen-l10n`, the generated `app_localizations*.dart` files are
  tracked build input: after editing any `.arb`, run `flutter gen-l10n`
  first, then this gate, and update the count here and in the
  `UI1-ARB-01` reason string when the number legitimately moves.
* **The `gen-l10n` hazard on every `aiset_flutter` run.** A
  `flutter test` invocation transiently DELETES the tracked
  `lib/l10n/app_localizations.dart` and `app_localizations_en.dart`
  (the generator owns them), so a run interrupted at the wrong
  frame leaves the tree dirty in a way that looks like lost work. After ANY
  flutter test, check `git status --porcelain -- packages/aiset_flutter/lib/l10n`
  and, if the two files are missing, restore with a bare
  `flutter gen-l10n` — **never** `git checkout`, which would also discard the
  legitimate `.arb` edits that live in the same directory.
* **The analyze budget is a gate too.**
  `cd packages/aiset_flutter && dart analyze` must answer **26**
  issues, every one of them `deprecated_member_use` (zero errors, zero
  warnings). The census at this revision is 4 in `lib/src/` (one per
  `package:flutter/material.dart` import), 2 in the generated
  `lib/l10n/app_localizations.dart` (`GlobalMaterialLocalizations` /
  `GlobalCupertinoLocalizations`), and 20 across `test/`
  (`shells_test.dart` contributes two). Adding such an import — a new test
  for a `ColorScheme`, a `ThemeData`, an `Icons.*` symbol — makes
  27 and reads as a lint regression, so EXTEND an existing
  material-importing test file instead; `// ignore_for_file`
  is not an option because it hides the budget itself.

## 3. Functional tests

End-to-end scenarios that drive a whole user-visible flow through the
public API rather than one engine at a time. They must pass
with no environment configuration at all.

```bash
cd packages/aiset_core
dart test test/functional

cd packages/aiset_functional
dart test test/functional     # cross-adapter suite; passes with
                              # AISET_PYTHON_BASELINE unset
```

| Area | File |
|---|---|
| Source preservation through the real service pipeline: acceptance half (exact committed bytes, re-parse, comment survival at pinned UTF-8 byte offsets with pinned ownership) and rejection half (documented stable code plus byte-identical storage) | `packages/aiset_core/test/functional/preservation_pipeline_test.dart`, scenarios in `preservation_scenarios.dart`, expectations in `preservation_pins.dart` |
| CAS integrity across every adapter: two writers, one document, the loser class decided by each adapter's declared capabilities (memory, native file incl. a real two-process race, both Web fakes, the host bridge, both remote profiles) | `packages/aiset_functional/test/functional/cas_across_adapters_test.dart`, helpers in `cas_support.dart` and `cas_host_fakes.dart` |
| Capability honesty: the whole declared capability matrix (every flag and note verbatim), the localStorage single-writer gate, the lying-host pass-through, the `advertisedCapabilities` lower-but-never-raise rule | `packages/aiset_functional/test/functional/capabilities_honesty_test.dart` |
| Durability ordering as the service pipeline experiences it: syncFile → rename → syncDirectory around the pipeline's candidate, the refused-sync shapes, the default seam on the host | `packages/aiset_functional/test/functional/durability_order_test.dart` |
| Bootstrap decision order over the REAL adapters: 53 matrix cells (7 adapters × the amendment-11 read classes) with exact port call counts and resulting bytes, the A45 honest first-run refusal, unavailable-never-seeds including a lying host, LKG consulted only where declared, and the revision-per-backend model | `packages/aiset_functional/test/functional/bootstrap_decision_test.dart` |
| SEC-01 secret surfaces through `AisetService`: the secret shapes (top level, in an object, in an array of objects, under a union, on an array ITEM node, declared on the ROOT, and reachable only as a resolved DEFAULT) × four principals, over load/`get`/events/write refusals/merge, the `candidateText` result surface, `confirmApplied`, and the bootstrap `loaded`/`recoveredFromLkg`/`startedEmpty` reports enumerated by the TESTGAP-1 surface matrix | `packages/aiset_core/test/functional/secret_surfaces_test.dart` |
| Stage-4 core operations: the Import primitive (merge commit, the `loadPreference` direction, IO-03/IO-04/REV-01), the Export primitive (secret omission default, CST deletion not re-encode, the separate export-secret permission), the Layer-2 `preserveLocalSecrets` pass (the OFF twin of every ON case), `doctor` (report-only writes nothing, the safe class set, a full three-class commit), `loadLkg` (the five outcome classes stay distinct, read-only), `getTree` (the tree shape, the two-permission view gate, the corrected secret rule), `descriptorSourceOf` (the raw-descriptor view and the `settings_descriptor_raw` binding), `validateOperations`, the eighteen-code reachability table, and the whole-document corpus sweep | `packages/aiset_core/test/functional/import_merge_test.dart`, `export_secret_omission_test.dart`, `preserve_secrets_import_test.dart`, `doctor_test.dart`, `load_lkg_test.dart`, `get_tree_test.dart`, `descriptor_source_test.dart`, `validate_operations_test.dart`, `error_codes_table_test.dart`, `corpus_sweep_test.dart` |
| The notify-gate and post-write state invariants: delivery to subscriptions and post-commit observers runs AFTER the write gate is released (T-61/R2-05), and an uncertain or stale write re-reads and reports what the store actually holds rather than the cached snapshot (T-62/R2-06) | `packages/aiset_core/test/functional/notification_ordering_test.dart`, `pipeline_state_refresh_test.dart` |
| The snapshot `loadedFrom` token stays the adapter's precise token and stable across the boot read, a post-commit rebuild, an adopted re-read and a later reload | `packages/aiset_core/test/functional/loaded_from_stability_test.dart` |
| `proposal_1.md` item 1, the reviewed-candidate binding: the `AisetImportReview` token a dry run answers with (reviewed revision pair, incoming digest, candidate digest, option set) drives the confirmed conditional write, so a base move between preview and commit answers `REVISION_CONFLICT` and writes nothing; plus `SPEC.md` §12 whole-document `ImportMode.replaceDocument` next to the shipped `ImportMode.merge` — incoming comments/CRLF kept verbatim, an omitted key removed, merge options not consulted | `packages/aiset_core/test/functional/import_review_binding_test.dart` |
| The §12 `read_only` import gate (finding R-P1-01): a `read_only` node cannot be overwritten by a merge or a replacement, and cannot be dropped by a replacement that omits it; the refusal is `FORBIDDEN` with a pointer-only detail (SEC-01) | `packages/aiset_core/test/functional/import_read_only_gate_test.dart` |
| The §12 `const` import gate (finding F-A2-04): a `const`-declared key omitted by a replacement is refused rather than silently deleted, while a replacement that keeps the declared value commits, and a merge is untouched by the gate (amendment 45 retains what is omitted) | `packages/aiset_core/test/functional/import_const_gate_test.dart` |
| Host pre-commit probe parity for a replacement (finding R-P1-02): `importDocument` in `replaceDocument` mode runs the same `_runProbes` rung as `applyOperations`, and a vetoing probe refuses the write before the commit site | `packages/aiset_core/test/functional/import_probe_parity_test.dart` |
| The adversarial shapes of the two boundaries above: the `read_only` ARRAY branch (omission as deletion, positional rather than multiset equality, an item-level declaration caught only by index descent), value- versus source-text equality, the `secret`/`read_only` gate precedence, and the CONTENT of the probe parity contract — the exact `changedPaths` a probe sees versus what the commit reports, the immutability of the trees handed to a host callback, and each probe-failure shape | `packages/aiset_core/test/functional/import_read_only_and_probe_adversarial_test.dart` |
| `proposal_2.md`, the host-parameterized import policies: default-parameter compatibility (a call passing neither policy behaves as before), `unknownNodes: drop` (the CST splice of a replacement, the both-sides filter of a merge, the `read_only`/`secret` guard on a stored-side removal, the changed-paths inclusion) and `unknownNodes: keep`, `fillMissing` from the host map and from the declared `default` (the both-sides scope of a merge) with the creation-only refusal, the boundary refusals (`FORBIDDEN`, `SECRET_ACCESS_DENIED`) and the malformed-pointer and missing-parent refusals, the review binding through `AisetImportReview.policyDigest`, and the pointer-only reporting of the four result lists (SEC-01) | `packages/aiset_core/test/functional/import_policies_test.dart` |
| Audit-sink isolation (item 3): a host `audit` sink that throws after the CAS has landed still yields `stored: true` with the correct revision and application state, one write and one subscriber notification, and subscription delivery continues; a genuine pre-commit refusal stays a refusal | `packages/aiset_core/test/functional/audit_sink_isolation_test.dart` |
| The `AuditSinkFailureListener` diagnostic that closes item 3's second half: the host hook receives the event **name** and the exception, never the payload, is not routed back to the failing sink, and a throwing listener itself cannot break the write result | `packages/aiset_core/test/functional/audit_sink_failure_diagnostic_test.dart` |
| The A-P1 source-only seam (batch P1, 29 cases): the anti-drift cross-check that `editSource` agrees with `AisetService.applyOperations(dryRun: true)` on `candidateText`, the issue set and the refusal code across a representative batch matrix; that the seam path reaches no storage and works with nothing registered; the parse shape (`editSource` throws `Json5ParseException`, `validateSource` reports one `parse` issue and never throws) and the documented `validateSource` / `editSource` asymmetry; per-parameter threading of every composition input (`layers`, `typedefSources`, `fragments`, `resolver`, the caller's `Limits`, `documentId`); the seam's own `validate` gate and the un-projected-output posture | `packages/aiset_core/test/functional/source_seam_test.dart` |
| The A-P6 opaque document over the memory port and the service routes (batch P2, 59 cases): byte-exact create/read/CAS and the `revisionConflict` path; the size limit enforced by the store itself (`Limits.maxFileSize` has no reader in `aiset_core`, so an opaque memory store must check it); every parse-implying surface refusing an opaque registration with `UNSUPPORTED_CAPABILITY` — the `_reload` family plus the explicit `descriptorSourceOf` / `subscribe` / `loadLkg` gates AND the three engine doors (`buildCandidate`, `_resolveAndValidate`, `validateResolved`) that refuse before any parse, via one shared private `_refuseOpaqueRegistration` — each with the assertion that the port was NOT touched on refusal; honesty flags (`supportsOpaque: true` on the opaque stores, `false` on text stores, `validationAuthority` unchanged rather than used as the discriminator); the `readSource` / `write` permission gates; the text path staying unchanged; a caller mutating its own `Uint8List` MID-COMMIT (via the durability seam) cannot desynchronise the committed revision from the file (the BT-03 close) | `packages/aiset_core/test/functional/opaque_document_test.dart` |
| The D4 redaction-marker gate on the write routes (batch P3, 47 cases): `set` / `add` / `rename` refusing a created `REDACTED` key, including the nested keys inside a submitted container; the import merge and replace routes (the R5-01 close: the same question asked of the final candidate, refused as `FORBIDDEN` with a pointer-only detail rather than an `operation` veto); an already-existing marker key staying repairable (set-on-existing, an identity rename, `remove`); the marker as a VALUE storing normally and the near-spellings (`redacted`, `Redacted`, `REDACTED_`) staying user data (the gate asks the exact key name only); the precedence rule that the marker never outranks a `FORBIDDEN` / `SECRET_ACCESS_DENIED` answer; the template-fallback-in-key-position case pinned as a grammar-nonexistent shape (to prevent a future re-introduction); the `getTree` capability probe answering what the write answers; the BT-06/BT-07 coverage close (a `move` carrying a marker key, the seam route for a declared marker child, the import gate precedence trio, a `replaceDocument` that DROPS a marker row, and a marker key inside a NEW array item), each with its `ZZZ` differential control | `packages/aiset_core/test/functional/redaction_marker_p3_test.dart` |

After the P0-c re-pin (§2) and the compatibility-spine batch (P1+P2+P3,
`proposal_aiset_flutter_update1.md`) the `aiset_core` suites are GREEN: `dart test
test/functional` ends `+902` (0 failures), the full `dart test` ends `+2523 ~1`
with the baseline unset (the `~1` is the sanctioned skip of the generator's
byte-for-byte case when `AISET_PYTHON_BASELINE` is not configured); with it set
the run ends `+2524` with 0 failures and 0 "bytes differ" — measured by the
coordinator at this batch revision, and the corpus data itself is unchanged by the
batch (no fixture moved).
`aiset_functional` ends `+92` (hermetic, replays no baseline). Every other
package, both examples and the whole `aiset_flutter` suite are green at the §2
counts. The compatibility-spine batch itself touched only `aiset_core` and
`aiset_storage_io`: during that round no file under `packages/aiset_flutter` or
`examples/` changed, so its `aiset_flutter` count and 26-issue
`deprecated_member_use` analyze budget held by byte-identity (`git diff
8f7b139 -- packages/aiset_flutter examples` was empty then), which is how the earlier
phases closed the question without running a forbidden concurrent `flutter test`.
`ui-5` then landed on the flutter side and re-measured it: the suite is `+725`, both
examples are unchanged at `+47` and `+9`, analyze is still **26 issues /
0 errors / 0 warnings**, and the ARB = getters = goldens parity gate `UI1-ARB-01` stays
green at **261** — `ui-5` added no user-facing string and no
`package:flutter/material.dart` import (its one new import is the
two-symbol `rendering.dart` scope described in `ARCHITECTURE.md`).

The functional directory is described in
`packages/aiset_core/test/functional/README.md`. The cross-adapter suite
lives in the dev-only aggregator package `packages/aiset_functional` (no
`lib/`, `publish_to: none`, every package dependency is a dev-dependency; see
`TODO.md` T-53); like every functional test above it must pass with no
environment at all — in particular with `AISET_PYTHON_BASELINE` unset, since
none of these scenarios touches the Python baseline.

## 4. Hygiene tests

These are ordinary unit tests, and they are the checks that a fresh clone
is clean and buildable by someone who is not the original author.

```bash
cd packages/aiset_core
dart test test/repository_hygiene_test.dart   # SEC-02, LIB-04
dart test test/package_rules_test.dart        # LIB-03, fixture inventory
```

Both walk the directory tree rather than asking git, so they work
in a checkout with no `.git`. `repository_hygiene_test.dart`
fails on a private-range address literal, a local
endpoint host, a machine-specific absolute path, or a key/token shape anywhere in
tracked content (prose included), and fails when executable content references
one author's agent tooling. It also compares tracked content against the
machine-identifying values in the **process environment**, so running it with
`AISET_PYTHON_BASELINE` set additionally proves no tracked file contains the
reference-clone path.

## 5. Compatibility corpus: running vs regenerating

**Running** the corpus tests needs nothing but the repository: the
generated fixtures under `fixtures/python_compat/` and the
`fixtures/BASELINE` record are versioned data.

**Regenerating** them executes the Python behavioral baseline (SPEC.md
amendment 24) and therefore needs the reference clone. From the **repository
root**:

```bash
AISET_PYTHON_BASELINE=<path-to-the-aiset-python-clone> \
  dart run tool/generate_corpus.dart
```

That full form runs the baseline's own test suite first and refuses to
generate from an unhealthy oracle. Do **not** pass
`--skip-oracle-check` for a real re-baseline; it exists for bisecting the
generator itself.

```
--baseline <path>    reference clone root (default $AISET_PYTHON_BASELINE)
--python <exe>       interpreter (default <baseline>/.venv/bin/python, else python3)
--out <dir>          output root (default <repo>/fixtures)
--skip-oracle-check  do not run the baseline test suite before generating
--help               show this text
```

Exit codes: `0` success, `64` usage error, `70` generation failure,
`75` the oracle is unhealthy (its own suite is not green).

Generation is deterministic: the same baseline commit and the same generator
sources produce byte-identical fixtures, and no timestamp or machine path is
written into any tracked file. `corpus_generator_test.dart`
asserts exactly that — it regenerates into a scratch directory and fails if
anything in `fixtures/` would change. Editing anything
under `tool/` changes the recorded generator hash and forces a regeneration
commit.

Where the baseline is **wrong**, the case keeps the baseline bytes as
`baselineEvidence`, carries a `divergence` block naming the item reported to
the Python team, and asserts the corrected expectation — never a skip
(`SPEC_.md` amendment 38). `compat_corpus_test.dart` checks that structure.

Running the reference clone must leave it pristine: set
`PYTHONDONTWRITEBYTECODE=1` and use `pytest -p no:cacheprovider`, and check
`git status --porcelain` inside the clone afterwards.

## 6. Static analysis

Every package, from its own directory:

```bash
cd packages/aiset_core &&        dart analyze
cd packages/aiset_storage_io &&  dart analyze
cd packages/aiset_storage_web && dart analyze
cd packages/aiset_storage_host && dart analyze
cd packages/aiset_remote &&     dart analyze
cd packages/aiset_functional &&  dart analyze
cd packages/aiset_flutter &&     flutter analyze
cd examples/basic_editor &&      flutter analyze
cd examples/showcase &&          flutter analyze
```

All packages share `analysis_options.yaml`: `package:lints/recommended`
plus `strict-casts`, `strict-inference`, `strict-raw-types`,
`public_member_api_docs`, `always_declare_return_types`, `prefer_final_locals`,
`avoid_redundant_argument_values`, `unnecessary_parenthesis`. A clean run means
zero issues, not zero errors.

**Formatting.** The tree is hand-formatted at roughly 100
columns. A bare `dart format` uses the 80-column default and reflows large
parts of the tree; do **not** run it on existing files. Format only a file
you are creating, and only with the repository's effective width, or
leave the formatting to your editor.

## 7. Functional areas: status and remaining gaps

The functional suite grew through stages 2, 3 and 4. The
areas below mirror the stage priorities in `proposal_stage2_core_pipeline.md` and
`proposal_stage4_service_operations.md`, and the matrix in `SPEC.md`
amendment 25. **Covered** means the scenario is in a shipped,
running test; **Planned** means it is not.

**Cross-adapter semantics — what is shared and what is per-adapter.**
The `AisetStorage` port fixes the vocabulary (`AisetCommitStatus`
committed / revisionConflict / rejected / uncertain / alreadyExists) and the
capability table fixes what each adapter may promise, so a handful of
invariants are the same claim over every backend: a two-writer
race has exactly one winner; the loser is refused with the class its
adapter *declares* (a real `REVISION_CONFLICT` where `conditionalWrite` is
true, `UNSUPPORTED_CAPABILITY` from the pipeline's single-writer gate where it
is false); a loser never silently rewrites the winner's bytes; the
committed revision matches that adapter's storage model; and the post-race
state re-parses. What is *not* shared — and must be pinned per adapter,
never assumed from a single in-memory model — is **where** the guarantee comes
from and **how far it reaches**: the native file checks the revision
under a cross-process sidecar lock but explicitly does **not** exclude two
isolates of one process; the browser localStorage adapter runs
the check-then-write in a single synchronous JS turn but declares
`conditionalWrite: false` because nothing coordinates two tabs;
the IndexedDB adapter orders it inside one readwrite transaction
the platform serializes per origin, so it honestly claims both flags;
and the two remote profiles defer the whole atomicity to the server (an HTTP
`If-Match`/`If-None-Match` at the origin, or the Python service's own
under-lock disk re-compare). The revision *token* itself is not
portable: native/IndexedDB/localStorage hash the source bytes/text, the
`document_api` profile hashes the stored bytes (ETag), the
`aiset_service` profile returns the server's hash over the on-disk bytes, and a
`host_api` host may mint opaque tokens the bridge forwards verbatim —
so "committed revision == sha256 over stored bytes" holds for the local and
`document_api` models and is **explicitly not claimed** for an opaque-token
host. These scenarios are the substance of the three stage-2
functional files below; they are authored, validated and
now **placed** in the dev-only aggregator `packages/aiset_functional`
(run commands in §3), so they are recorded here as covered.

* **Covered** — CAS integrity across every adapter: two writers, one
  document, one winner and one `REVISION_CONFLICT`, verified against
  each adapter's declared guarantees rather than against a
  shared in-memory assumption (`aiset_storage_io`,
  `aiset_storage_web`, `aiset_storage_host`, `aiset_remote`).
  Acceptance ID STO-01, REV-01. The full set of per-adapter
  invariants is the paragraph above; the test
  (`packages/aiset_functional/test/functional/cas_across_adapters_test.dart`,
  14 cases) and the capability-matrix test (next item, 5 cases) each
  drive all four adapters plus memory in **one file**, which no single
  adapter package can host: every adapter package depends only
  on `aiset_core`, and `aiset_core` depends on nothing, so no
  single package's dependency closure ever sees two adapters.
  FINDING-B1 is **RESOLVED**: the coordinator chose the dev-only
  aggregator package (`TODO.md` T-53), whose
  cross-package edges are dev-dependencies only and which ships
  nothing. The suite runs with
  `cd packages/aiset_functional && dart test test/functional`
  (92 cases across the four files in that directory as of this
  writing; the functional aggregator's own count, not a per-file one).
* **Covered** — bootstrap decision order over the REAL adapters, not
  only over a scripted store: the 53-cell matrix (memory,
  native file, both Web fakes, the host bridge, both remote profiles ×
  present-valid / present-invalid / absent / corrupt / unavailable /
  forbidden) asserts the documented `AisetBootstrapOutcome`
  and read class, the stable code, the exact note list, the exact port call
  counts (`read`, `createIfAbsent`; `compareAndSwap` is zero in every
  cell) and the bytes the backend is left holding; plus the A45 honest
  first-run refusal (`aiset_service` classifies an absent document as
  UNAVAILABLE and sends nothing beyond the one load; a host without
  an atomic create lands on `firstRunBlocked` with the out-of-band
  guidance), the "unavailable is never absent" battery including a
  host that reports failure while it really holds a document, the
  LKG seam consulted only where the adapter declares `loadLkg` (with a real
  `.back` chain on the file adapter), and the per-backend revision model
  (byte/text digest, envelope-internal token, opaque host token).
  Acceptance IDs STO-05, STO-06, LKG-01.
  `packages/aiset_functional/test/functional/bootstrap_decision_test.dart`
  (68 cases):
  `cd packages/aiset_functional && dart test test/functional/bootstrap_decision_test.dart`.
* **Covered** —
  capabilities honesty: no adapter may claim a guarantee its backend
  does not provide, and the pipeline refuses to write through an adapter that
  declares no conditional write unless the host explicitly accepted the limited
  single-writer mode. Acceptance ID STO-04. Same single-file,
  all-adapter shape as the item above, so it lives in the same aggregator:
  `packages/aiset_functional/test/functional/capabilities_honesty_test.dart`
  (5 cases, validated; the FINDING-B1 blocker applies and is resolved the
  same way).
* **Covered**
  — durability ordering: what survives a crash at each point of a
  commit, and what the `.back` chain contains afterwards. Acceptance IDs STO-02, STO-03.
  This scenario needs only `aiset_core` + `aiset_storage_io`, so the
  originally requested path was
  `packages/aiset_storage_io/test/functional/durability_order_test.dart`.
  FINDING-B2 is **RESOLVED**: the coordinator moved the
  validated file into place (the tester's edit-permission problem
  is an open operator-side configuration matter, tracked in the
  coordinator notes, not a code issue), and chose the
  dev-only aggregator (`TODO.md` T-53) as its home so the
  stage-2 functional family stays in one runnable place:
  `packages/aiset_functional/test/functional/durability_order_test.dart`
  (5 cases, validated; run with `cd packages/aiset_functional &&
  dart test test/functional`).
* **Covered** — eighteen-code reachability table: every `AisetErrorCode.all`
  code reached through a public surface with the baseline
  code→HTTP-status table pinned statically from one executed
  `errors.py` read (committed test needs no Python); anti-vacuity
  asserts count==18 and set closure.
  `packages/aiset_core/test/functional/error_codes_table_test.dart`.
* **Covered** — whole-document corpus sweep: all 135 `operations` fixtures
  plus pipeline_operations/pipeline_rejections (79) replayed through a fresh
  full `AisetService`, and `parse_accept` (58) read back through the
  service; service-level deviations are a registered exception table (candidate
  bytes still asserted equal to baseline), so a NEW unregistered refusal fails the
  sweep. `packages/aiset_core/test/functional/corpus_sweep_test.dart`.
* **Covered** — secret surfaces through
  `AisetService`: the secret shapes (top-level, inside an object, inside an
  array of objects, under a union alternative, on an array ITEM node, and on
  the ROOT itself) ×
  four principals (demo, no
  `settings_read_secret`, no `settings_edit_secret`, no `settings_write`) over
  the load views, `get`, subscriptions, write refusals, the merge
  guarantee of `SPEC_.md` amendment 45, the `candidateText` result surface,
  `confirmApplied`, the bootstrap `loaded`/`recoveredFromLkg`/`startedEmpty`
  reports, and the diagnostic/audit reason
  channel. Each no-leak assertion scans the serialized surface for the full
  marker and for its prefixes. Acceptance ID SEC-01.
  `packages/aiset_core/test/functional/secret_surfaces_test.dart`
  (33 cases, all green):
  `cd packages/aiset_core && dart test test/functional/secret_surfaces_test.dart`.

  **Findings R2-01, R2-02, R2-03 (HIGH, SEC-01) — RESOLVED.** Three more
  instances of the same class: a data-returning surface that bypassed
  the authorization gate. (1) `confirmApplied` performed no permission check
  and returned the raw internal snapshot; it now requires
  `settings_write` (amendment 8 gives the confirmation to the host that
  wrote) and returns the same projection `load` answers,
  while the active-tree and cached-state bookkeeping still runs on the
  full snapshot. (2) A descriptor whose ROOT node itself is
  `secret: true` (legal grammar; the baseline accepts it) leaked the whole
  value through `load`/`reread` while `get('')` refused and
  `candidateText` withheld — three surfaces, three answers. The gate is now
  at the top of the projection, asks the same `_governingNode` the member,
  item and candidate branches ask, and answers a secret root with the fully
  withheld snapshot (absent trees, no provenance, one `secret_redacted`
  at the root pointer, `rawSourceVisible` false). (3) The bootstrap's
  `recoveredFromLkg` snapshot was built by `buildSnapshot` directly and
  reported unprojected; it is now projected through the service's one gate,
  matching the `loaded` path. Prevention: the file's TESTGAP-1 group enumerates
  every data-returning service and bootstrap surface × the secret
  shapes × {no `settings_read_secret`, no permissions} and marker-scans every
  cell; the matrix was verified RED on the pre-fix code (the
  `confirmApplied`, `load`/`reread`, `bootstrap.loaded` and
  `bootstrap.recoveredFromLkg` cells for the affected fixtures) and
  GREEN after the fixes.

  **Finding T2C-SECR-01 (HIGH, SEC-01) — RESOLVED.** It had two parts, both
  now fixed and pinned. (1) `AisetWriteResult.candidateText` and
  `AisetValidationResult.candidateText` used to return the COMPLETE stored
  source — every declared secret verbatim — to a principal with no
  `settings_read_secret`, on the dry run, on a successful
  write and on a `VALIDATION_ERROR` refusal, while the parallel surface
  `AisetSnapshot.sourceText` throws `SECRET_ACCESS_DENIED` for that principal
  over exactly those bytes; the result surfaces now report a projection with
  the inaccessible secret subtrees dropped. (2) The value-view filter
  missed a secret declared on an ARRAY ITEM node
  (`list: { type: "array", children: { type: "string", secret: true } }`):
  the snapshot carried the item verbatim, left `rawSourceVisible`
  true and emitted no `secret_redacted`, while `get('/list/0') refused the
  same pointer. Both surfaces now resolve the governing node through one
  shared accessor, so they cannot drift again.

  **Finding T2C-SECR-02 (LOW, pinned as implemented behavior)** — an
  event delivered to a subscriber watching only an open path still
  lists the secret PATH in `changedPaths`, while a catch-all subscriber is
  suppressed entirely. What is disclosed is a pointer, not a value, and the same
  pointers are already disclosed by the `secret_redacted` snapshot report, so
  amendment 9's "MUST NOT leak a secret subtree through events"
  is not contradicted; the suppression/delivery asymmetry is left for a
  coordinator decision.

  **Coverage that stage 4 added** — the surfaces that were
  absent when this section was first written now exist and are
  covered: `exportDocument` / `importDocument` (including the amendment-45
  secret-omission path and the Layer-2 preservation pass), `getTree`,
  `doctor`, `loadLkg`, `descriptorSourceOf`, `validateOperations`, plus the
  editor-side search, tree rendering and the secret-masking
  UI. The whole-document sweep replays the corpus areas through the
  service. The functional and UI files that hold this
  coverage are named in §2, §3 and the stage-4 proposal.
* **Planned** — localized descriptor text: wrapper form, tag grammar and RFC-4647
  truncation lookup, resolution order, the stable translation key, and the reported
  fallback. Acceptance IDs DSC-02, DSC-03, LOC-02..04.
  Scope note: the descriptor-layer half already has authored unit
  coverage (`packages/aiset_core/test/descriptor_text_test.dart`,
  `descriptor_text_key_tags_test.dart`); what is still owed is the
  service-level functional story, including the host-translator
  override and the *reported* fallback.
* **Planned** — baseline differential sweep against a **live** reference run.
  Scope note: the hermetic form landed — every corpus area is replayed as a
  whole-document scenario through the service against the
  **committed** expectations (`corpus_sweep_test.dart`, §3), which is the
  gate a fresh clone runs. What remains is only the
  comparison against a freshly executed baseline, and that is a
  development-time tool (`tool/generate_corpus.dart`, §5) rather than a test:
  it must stay separable from the hermetic suites and does not belong in
  `aiset_functional`, which is hermetic by contract.
* **Covered** — the eighteen-code reachability table (see the item above):
  every code in `AisetErrorCode.all` is reached through a public surface, and the
  baseline code→HTTP-status table is pinned from one recorded `errors.py`
  read, so the earlier "the codes exist only in the remote codec" gap is closed.
* **Planned** — two-process / two-context races beyond the file adapter.
  `aiset_storage_io` already proves this for the native
  file: `compare_and_swap_test.dart` spawns
  `packages/aiset_storage_io/test/race_worker.dart` as a **real second OS
  process** against one document file (CAS race, create race, torn-write
  watcher, foreign lock holder), because the lock and the compare-and-swap
  have to hold between independent programs. What remains **planned** is the
  equivalent cross-context proof for the Web adapters
  (two tabs / two isolates) and for the remote backends, which is exactly
  where `SPEC.md` amendment 8 forbids an adapter from
  selling an in-isolate mutex as concurrency support.

## 8. Manual UI QA

Manual visual, layout, accessibility and console sweep of the two examples.
Evidence artifacts go to `qa_evidence/` (untracked scratch).

The pass covers both hosts: `examples/basic_editor` (the quick-start shell)
and `examples/showcase` (the operational surface — the Import, Export, Doctor and
Last-known-good panels, the live subscription, the APP-01 pair).
Protocol:

1. Serve the **current** tree, not a stale build. In a container, start the web
   server for each example from the working copy
   (`flutter run -d web-server --web-hostname 0.0.0.0 --web-port <port>`) and confirm
   HTTP 200 before navigating; a `build/web/` from an earlier
   commit invalidates the whole pass.
2. **Enable accessibility before any geometry check**: click the
   `flt-semantics-placeholder` ("Enable accessibility") — Flutter web renders to
   canvas, so `browser_snapshot` yields per-widget pixel boxes only after
   semantics is on. The toggle resets on every navigation; re-enable after
   reloads. The placeholder is a 1×1 offscreen element, so a role-based
   click on it times out; evaluate `el.click()` on the element instead.
3. Screenshot inline with `browser_take_screenshot` `scale: css` (no `filename`:
   an isolated browser container cannot write the workspace filesystem).
4. Sweep the widths — **375×812**, **768×1024**, **1920×1080**
   (and 360×740 for the older stage-3 baseline). At each: verify
   the app-bar title vs the toggle do not overlap, that descriptions and
   indicator chips align with their row's indent column, that values wrap into
   the next `Wrap` run instead of clipping, that no widget is placed
   off-screen or clipped, and that the console shows no `RenderFlex overflowed`
   message.
5. **The four operation panels, one by one** (the stage-4 addition). Open
   each through the `operations-*` entries of the **`Tools…`** menu (`toolbar-tools`):
   the menu is a floating surface, so its entries exist ONLY while it is open —
   tap `Tools…`, then the entry. Under a Material host (`basic_editor`,
   `showcase`) the panel itself opens as a route/surface, not as a strip
   pushing the tree down; dismiss it with its Close affordance or `Escape`.
   Verify its distinctive content renders and nothing clips:
   * **Export** — the secrets checkbox, the array/secret caveat note, the commit
     command, and on success the honest "copy written" line plus the
     secret-stripped-ABSENT note.
   * **Import** — the source line, the "Merge into the saved document" action
     indicator, the fixed merge note, what changes, what happens to local secrets,
     every flag group (`preference`, `arrayMode`, `loadPreference`,
     `preserveLocalSecrets`) next to its label, the affected pointers, the active
     array/secret recap, and the commit and Close commands. The read-only merged
     candidate is **collapsed by default**: tap **Show details** to reveal it (and
     **Hide details** to fold it again) — revealing it must not reset the draft
     or steal the focus.
   * **Doctor** — the report, the three repair-class chips with their
     selected/not-selected state, and "Apply selected repairs" correctly
     **disabled** while no class is selected.
   * **Last known good** — on `web_local_storage` the honest
     "does not support last-known-good" line and the "nothing was changed" line; on a native build with a real `.back`
     chain, the recovered/absent/all-invalid/storage-error outcomes.
   * The **§D0 disabled state** in `basic_editor`: on a **native/desktop** build,
     with no host seam, Import and Export must be `[disabled]` and carry their honest
     hint strings, while Doctor and Last known good stay enabled. On a **web**
     build of the same seam-less host, Import and Export are now
     ENABLED: the browser default sink/reader stands in behind the seam, so Export
     must produce a real download and Import must open the platform picker
     (the picker/download round trip itself is NOT yet verified in a
     live browser — `TODO.md` T-122).
   * The **`Tools…` nine entries** — `Source · Export JSON5 · Import JSON5 ·
     Doctor · Last known good · Expand all · Collapse all · Show/Hide absent keys ·
     Show values as text/fields`; the four view commands are always enabled, and
     the two `⊞` / `⊟` quick buttons under the command run duplicate the
     expand/collapse pair. The raw **Source** panel is editable: `Edit` →
     `Validate` → `Save` must go through the same reviewed replace-mode commit,
     and `Edit` must be refused with the dirty guard while a draft is staged.
   * The **§40 help bubble** — hover or long-press any control and the bubble
     must appear AT that control (not parked at the surface's top-left),
     carry the same text as its accessible name, and add no layout shift;
     dismiss on any other pointer-down, a scroll, or `Escape`.
   * A **live base move** (the subscription path): an open panel must
     re-preview or close, and must never commit a candidate that
     describes the superseded base.
6. Interaction smoke: the Validate button (`Validate: ok` status line), a container toggle
   (the subtree collapses; the container's type chip shifts a few px when the glyph swaps
   `-`→`+`), the search field. **Known defect: the search `EditableText` publishes
   `enabled=false` on web only** — the DOM mirror is `<input disabled>`, so assistive tech
   and Playwright-by-role refuse it (canvas click + raw keyboard still work). The same
   field works fully on Android (`uiautomator`: focusable, accepts `input text`, shows live results).
7. Console: the only expected app-level message is the example's own startup
   printout (the chosen adapter's declared guarantees and the runtime location) and
   possibly the `Could not find a set of Noto fonts to display all missing
   characters` fallback notice (recorded as UIT-FONT-01; the example ships no font
   manifest, `build/web/assets/FontManifest.json` is `[]` and `pubspec.yaml` lacks
   `uses-material-design: true`). Any **error** or **`RenderFlex overflowed`** warning
   is a finding.
8. Density: at 375×812 most controls are deliberately 14–23 px
   tall (the dense settings-row design). That is an accepted
   residual (UIT-TOUCH-01), not a defect — do not "fix" the chrome to hit 44 px in this
   pass; record it and move on.

### Android (adb)

1. Emulator `emulator-5554` (1080×2400 @ 420 dpi, factor 2.625 px/dp). Launch: `adb shell monkey -p hk.emertech.basic_editor -c android.intent.category.LAUNCHER 1`.
2. Evidence: `adb exec-out screencap -p > qa_evidence/<name>.png`; `adb shell uiautomator dump /sdcard/w.xml && adb pull /sdcard/w.xml qa_evidence/<name>.xml` — parse the `bounds="[x1,y1][x2,y2]"` from the XML, divide by 2.625 for dp, never guess coordinates.
3. Interaction checks: `adb shell input tap X Y` DOES route to Flutter on this emulator (verify with a control tap: the container toggle collapses the tree, the node count in the dump drops; Validate prints `Validate: ok` into the dump). The theme toggle's write outcome is visible in `adb logcat | grep flutter` (`appearance: the mode write was refused …` on failure; nothing on success).
4. **Data caveat (root cause of the earlier "toggle tap does not register" report):** if the device runtime document predates the `appearance` section, `set /appearance/mode` is refused with `VALIDATION_ERROR` — logged only via `debugPrint`, invisible in the UI. Reset with `adb shell pm clear hk.emertech.basic_editor` and relaunch to re-seed (wipes app data — allowed for this check). After the re-seed the toggle cycles system → light → dark with correct persistence (`mode: "dark"` in the runtime file).
5. The web geometry defects reproduce identically on Android (descriptions/actions/indicator chips at x=8 dp vs row content from x≈73 dp; container-vs-leaf first-column drift) — see the uitester report findings.

## 9. Not verifiable in this environment

Per `ROADMAP.md` decision **D-06** and standing rule 13, "verified"
means what this environment can actually execute. The following are
**unverified** and must be reported as unverified rather than as passing:

* **Real browser bindings.** No browser is installed here, so
  `flutter test --platform chrome` and `dart test -p chrome` cannot run.
  `aiset_storage_web` is therefore tested on the VM against fakes over the
  same production classes; the real browser bindings under
  `packages/aiset_storage_web/lib/src/bindings/` (`dart:js_interop` /
  `package:web` localStorage and IndexedDB calls) are not
  executed. Web runtime behavior is checked only through the externally hosted
  Flutter Web build.
* **Android emulator.** No emulator image is running in this container; starting
  one is a manual step (`emulator -avd "$ANDROID_AVD_NAME" -no-window -no-audio
  -gpu swiftshader_indirect`, then wait for `sys.boot_completed` to report `1`).
  Until then no on-device check is claimed.
* **Desktop platform matrix.** No Linux desktop toolchain (clang, cmake, ninja,
  pkg-config) and no sudo, so the Linux/Windows/macOS desktop builds cannot be
  compiled or run here. The desktop claims stay unverified.
* **Full device/browser matrix for `aiset_flutter`.** The package and its
  widget tests exist and run on the VM (flutter_tester), and the two
  example hosts — `basic_editor` and `showcase` — run on the Android emulator and as
  Flutter Web builds (see §8); iOS/macOS/Windows and a real Chrome remain
  unavailable here (D-06), so amendment 25's accessibility/localization scenarios
  are covered only by the VM widget tests plus the manual §8 sweep, not on every
  platform.
* **Live remote parity.** `aiset_remote` is tested against fake transports and a
  recorded envelope contract. No check runs against a live Python backend in
  this environment, so `REM-01` and the tier-1 remote certification stay
  unverified by design (stage 7).
* **The upstream corpus refresh.** Regenerating
  `fixtures/python_compat/` needs the reference clone and its own green test
  suite (§5); a run without it replays the committed fixtures, which is the
  supported and required state for a fresh clone. The
  corpus's provenance and upstream attribution are recorded in
  `fixtures/NOTICE.md`.
