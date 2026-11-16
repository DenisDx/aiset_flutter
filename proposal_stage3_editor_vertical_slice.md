# Stage 3 — editor vertical slice (`aiset_flutter` + `examples/basic_editor`)

Status: approved
Approval: user directive 2026-11-13 ("запускайте 2E и далее, контролируйте продолжение
работы, не останавливайтесь пока разработка и тестирование не будут успешно завершены")
+ stage plan `ROADMAP.md` §2; requirements `SPEC.md` amendments 15–20 and
`SPEC_.md` 40–44.

## Scope and requirements

**Goal (exit = LIB-01, LIB-02, UI-01, STO-04, DEM-01):** a Flutter host connects the
library WITHOUT writing its own settings screen, and a runnable `basic_editor` example persists
for real through the native-file storage. This is the FIRST point where a working UI can be
demonstrated.

**In scope:**
- `packages/aiset_flutter`: `AisetEditorController` (headless semantics: snapshot, staged
  operations, dirty state, validation, conflicts, permissions, proposal merge, commands) + default
  widget tree (tree/sections, typed bindings, raw-source placeholder, add/remove/move/rename affordances, validation/error display, search, reveal, simple/advanced scaffolding hooks) + `AisetSettingsPage`/`AisetSettingsApp` shells + `AisetTheme` token scaffold + ARB l10n scaffold (English only this stage; other languages land stage 5).
- `examples/basic_editor`: zero-override integration — bootstrap (local mode,
  `aiset_storage_io` native file, seed from `pubspec`-shipped `settings.json5` + descriptor)
  → controller → `AisetEditor(controller: controller)`; persistence across restarts; per-app runtime dir;
  never modifies tracked seed assets (DEM-01).
- Cross-platform guards: conditional-import file paths where needed, mobile-safe default storage location (docs note the desktop/web caveats), `flutter test` (flutter_tester VM) as the main gate — verified executable in this container 2026-11-14.

**Out of scope (stage 4+):** structural-op parity sweeps beyond basic add/remove/move/rename,
doctor, Save As/Import, LKG UI, subscriptions UI, theme deep polish, localization beyond the scaffold,
fragments/extensions, AI.

**Constraints:**
- Default UI is MANDATORY-usable: absence of host builders must yield the working library
  UI, never an empty screen (`S:16`).
- UI reads bindings, never storage; commands re-checked by the service (`S:17`, HUI-09).
- `aiset_flutter` MUST NOT hard-depend on `aiset_ai`/native file/server (amendments 1, 31; storage selection is host-glue in examples, keeping the UI package portable).
- Secrets: masked-surface *requirements* exist (`SPEC_.md` 44) but full masking UI is stage 5; this stage must at least NOT render secret values in plain text where a read-only principal could see them — implement the minimal honest read-gate display (value hidden + reason) rather than deferring all secret presentation.
- No local-space data in tracked files (36); author neutrality (37).

## Implementation plan (bounded sequential sub-slices; fresh session each)

- [x] **3a** `aiset_flutter` skeleton: package + pubspec (Flutter dep allowed HERE; aiset_core path dep), analysis options, LICENSE/README; `AisetEditorController` headless core + unit/widget smoke tests (controller state machine only, no rendering).
- [x] **3b** Default tree rendering: snapshot → section/node widgets using the controller's bindings; read-only/secret/required/absent indicators; select/edit a scalar value with validation feedback (the minimal editable path).
- [x] **3c** Commands + structural basics: set (raw value text incl. placeholder syntax), add/remove for dynamic-keyed objects and lists, rename/move where capability allows; dirty state, staged-op list, Apply/Revert buttons, conflict surfacing (revision conflict after external edit).
- [x] **3d** Search + reveal + status panels: search over title/description/key/value honoring SEC-01 path rules (`SPEC_.md` 42; no secret values in results), revealPath from diagnostics, validation issues panel, save/apply status + error surfaces.
- [ ] **3e** (split 3e-i/3e-ii below) Shells + theme/l10n scaffolding: `AisetSettingsPage` (embedded page w/o forcing MaterialApp) + `AisetSettingsApp` (standalone), `AisetTheme` tokens (Material 3 integration, semantic names), ARB + `AppLocalizations` for all chrome strings (English .arb only now, keys stable).
- [ ] **3f** `examples/basic_editor`: minimal glue app over `aiset_storage_io` native file mode + seed-on-absent via bootstrap (`createIfAbsent`), persists across restart, runs `flutter run` (web/mobile per environment), README + pubspec; tracked seed immutable at runtime (DEM-01).
- [ ] **3g** Stage-3 verification: widget/integration tests green (flutter_tester), analyze clean, hygiene scans, Playwright browser smoke run of `basic_editor` compiled to web (server up, screenshot, no console errors) + Android-emulator build/install smoke IF emulator start proves reliable; report which platform gates actually ran (D-06 honesty: only claim what executed).

## Acceptance and verification
- LIB-01: example connects via package deps (no copied sources) and shows the working default editor for a non-trivial descriptor.
- LIB-02: `basic_editor` runs with no Python, no AI; bootstrap+storage only.
- UI-01: editor driven purely by public controller API; layout adapts narrow vs wide (widget tests at 2 breakpoints).
- STO-04: `local` native-file storage persists across restart in the example; backend guarantees surfaced (capabilities note shown in an About panel).
- DEM-01: seed copied only when runtime file absent; tracked `assets/settings.json5` never modified (test asserts byte-identity after a run cycle in temp dir).
- SEC-01 baseline: no secret value visible in any unauthorized view incl. search; at least one widget test proving secret value hidden for no-readSecret principal.

## Notes for execution
- This stage introduces the FIRST Flutter code: `flutter pub get`/`flutter analyze`/`flutter test`
  commands; no Chrome → widget tests run on flutter_tester; `dart compile js` is NOT the web path for
  Flutter apps — use `flutter build web` for the 3g browser smoke.
- Keep every slice green on hand-back; red tree = failure. Bounded sessions (stage-2 deaths were all oversized).

## Slice notes
- 2026-11-14 **3a done + coordinator-verified** (analyze clean, 22 tests green):
  package skeleton + headless `AisetEditorController` (ChangeNotifier),
  staged-op draft with epochs, service-backed validate/apply, conflict
  state, permission-derivation for RENDERING hints, controller-level
  search honoring SEC-01/T2C-SECR-02 and revealPath.
  **PATTERN for all future Flutter packages/examples here:**
  hosted version constraint + `dependency_overrides: path:`
  (a literal path dep trips `invalid_dependency` and breaks publishability).
  Core gaps logged for later slices (no per-path authz-preview API; no
  tree→pointer walker) — deliberately NOT widened in 3a.
- 2026-11-14 **3b done + coordinator-verified** (analyze clean; 45 flutter tests incl. 23 widget):
  public `AisetEditor` (tree rendering, six-leaf-state distinctness,
  scalar stage→validate→chip→apply loop, SEC-01/44 secret read-gate display, showAbsent).
  HUI-09 held (widgets read bindings only; commands via controller/service).
  Core gaps resolved in the WIDGET layer (positional tree→pointer walker),
  core UNTOUCHED. Two named interim decisions for 3e: DECISION(interim-l10n) (chrome strings in
  lib/src/l10n_strings.dart, migrate to ARB) + DECISION(interim-palette) (const palette,
  no forced Theme). Widget-layer pattern for amendment-16 bare render:
  no Material leaf controls; inject Directionality+MediaQuery only when absent (EditableText works).
- 2026-11-15 **3c done + coordinator-verified** (analyze clean; 66 tests = 45 + 21
  structural/toolbar tests; siblings unchanged; clone pristine). Toolbar
  (Validate/Apply/Revert/Reload), draft panel with per-row removal +
  clear-all, add/remove/rename/move affordances staged through the controller,
  create-then-fill atomic (both landed in ONE apply; invalid sibling →
  whole batch refused, bytes untouched), conflict banner over BOTH external
  paths (raw bytes and service applyOperations),
  per-identity dismiss semantics, gating (read_only/const/secret rows
  offer nothing; HUI-09 pinned: hints true + hostile direct
  stage → SERVICE refuses).
  **COORDINATOR RULING (S3C-REVERT-BANNER):** the lib is right —
  a conflict is DOCUMENT state; revert clears the DRAFT only and must
  not silently forget a stale-source fact. Brief item reworded accordingly:
  "revert clears staged list; conflict persists until Reload or explicit
  dismiss".
  **S3C-FOCUS-01 logged as TODO T-77 (a11y polish, non-blocking): the
  structural mini-form shares ONE FocusNode between its two
  EditableText fields → keyboard Tab cannot move between key/value
  fields (tap-then-type works). Give each field its own FocusNode in a later
  polish slice (bundle with 3e a11y/theme pass).

- [x] **3e-i** l10n ARB machinery (chrome strings migrated to `lib/l10n/app_en.arb` + generated `AppLocalizations`; interim file deleted). **3e-ii** shells/theme/palette (separate session).

## Slice notes (continued)
- 2026-11-15 **3d done + coordinator-verified** (analyze clean; 79 tests = 66 + 13
  search/status; a real lib bug S3D-LASTAPPLY-01 was FOUND by a tests-only
  session — `_lastApply` never assigned so a refused Apply dropped its diagnostics —
  left as a deliberately-red regression test, then fixed in a
  one-hunk lib session; test passes unedited. Coordinator rulings on the pinned
  deviations: S3D-SEARCH-POINTER-01 (hidden secret yields NO search row, pointer
  disclosed only via the secret_redacted diagnostics line — consistent with the
  accepted T2C-SECR-02 line) and S3D-STALE-01 (staging clears validation, so the
  stale chip's only reachable shape is external-write-then-load) — both ACCEPTED as
  implemented, doc wording to follow.
- 2026-11-15 **3e-i (l10n machinery) done + coordinator-verified** (analyze clean;
  85 tests = 79 + 6; 126 chrome strings migrated BYTE-IDENTICALLY to
  `lib/l10n/app_en.arb` + generated, COMMITTED `AppLocalizations`
  (`relax-syntax` for literal `{…}`/`${VAR}`; non-synthetic; `flutter test`
  does NOT regenerate so the generated files are build
  input); interim `l10n_strings.dart` deleted; `AisetEditor` injects a
  claim-all+clamp chrome delegate so bare (no-MaterialApp) render still
  localizes and a host locale flows through verbatim — DECISION(l10n-ancestor)).
  **S3E-I-DEPS-01 resolved by the coordinator's license policy:**
  `flutter gen-l10n` forces `flutter_localizations` (SDK-pinned) + `intl`
  (verified BSD-3-Clause, Dart project authors) — both fall under
  `SPEC_.md` 34 "accepted without review" (BSD-3) or are Flutter SDK companions,
  so the amendment-1 "core + Flutter only" intent holds and
  the two deps are RATIFIED. Test-golden consts moved to
  `test/test_utils/l10n_goldens.dart` (test code; amendment 40 governs LIBRARY code).
- 2026-11-15 **3e-ii done + coordinator-verified** (analyze clean; **99 tests** = 85 + 14):
  `AisetTheme` ThemeExtension (six facets, per-facet merge precedence pinned;
  token fallback == the interim literals, pinned independently;
  theme swap provably never touches the controller/draft) and the shells
  `AisetSettingsPage` (bare OR host-embedded) + `AisetSettingsApp` (standalone
  MaterialApp shell for examples, theme-overridable, HUI-09 end-to-end through
  the app). DECISION(interim-palette) CLOSED. Shells verified to import
  no dart:io/storage (test-enforced).
