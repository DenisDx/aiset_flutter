# Stage 3 — editor vertical slice (`aiset_flutter` + `examples/basic_editor`)

Status: completed
Approval: user directive 2026-11-13 ("запускайте 2E и далее, контролируйте продолжение
работы, не останавливайтесь пока разработка и тестирование не будут успешно завершены")
+ stage plan `ROADMAP.md` §2; requirements `SPEC.md` amendments 15–20 and `SPEC_.md` 40–44,
extended in-flight by `SPEC_.md` amendments 47 and 48.
Close: user directive 2026-11-19 ("закрывайте если все закрыто") — all residuals
(UI-01, T-77, a11y deep-pass, LOADED-FROM drift) closed; final gates green:
aiset_flutter 194, example 47, core 1907, functional 92, analyze clean, clone pristine.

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
- [x] **3e** (split 3e-i/3e-ii below) Shells + theme/l10n scaffolding: `AisetSettingsPage` (embedded page w/o forcing MaterialApp) + `AisetSettingsApp` (standalone), `AisetTheme` tokens (Material 3 integration, semantic names), ARB + `AppLocalizations` for all chrome strings (English .arb only now, keys stable).
- [x] **3f** `examples/basic_editor`: minimal glue app over `aiset_storage_io` native file mode + seed-on-absent via bootstrap (`createIfAbsent`), persists across restart, runs `flutter run` (web/mobile per environment), README + pubspec; tracked seed immutable at runtime (DEM-01).
- [ ] **3g** (partly done: analyze + flutter tests + build web + Android run/screenshot PASSED; Playwright re-screenshot + uitester QA BLOCKED until T-90 makes the UI render styled; Android runtime-dir caveat + scanner fix pending) Stage-3 verification: widget/integration tests green (flutter_tester), analyze clean, hygiene scans, Playwright browser smoke run of `basic_editor` compiled to web (server up, screenshot, no console errors) + Android-emulator build/install smoke IF emulator start proves reliable; report which platform gates actually ran (D-06 honesty: only claim what executed).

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
- 2026-11-15 **3e-i closed** (see Slice notes above; the [ ] 3e header line
  is superseded by the explicit 3e-i/3e-ii done entries).
## Amendment-47 visual-style track (S4a-S4e)
- 2026-16 **S4a token parser** (aiset_style_tokens.dart; 21-key vocabulary,
  lenient parse + honest diagnostics list, per-token applyTo into
  AisetTheme; new accent role added to AisetColors) — analyze clean.
- 2026-16 **S4b parser contract tests** (+20): aiset_flutter 119 green, zero lib bugs.
- 2026-16 **S4c default-palette redesign** (amendment 47 'must actually look
  designed'): data-only _k* update (page #F6F5F4, text #1F1E1D, secondary
  #5E5B59 now AA, accent #1B57A8, error #B3261E, border #8B8886 3:1, reveal
  flash #80D97C06, title w700, radii 4/8, motion 200ms). Re-pinned golden/merge/value
  tests (no deletions), +7-test WCAG contrast regression group, negative-control
  proves the bars bite. aiset_flutter **126 green**; core 1901~1;
  siblings unchanged. Findings: F2 no field-surface token (facet model; documented),
  F3 disabled deliberately <4.5 (AA exempts inactive; pinned), F4 transient-flash
  tradeoff (pinned fieldText-on-flash >=4.5).
- 2026-16 **S4d example style integration** (examples/basic_editor ONLY): ships
  assets/style.json5 (host token doc) + settings `theme` section (user-editable,
  descriptor pattern-validated); resolveStyle precedence =
  defaults < style-file < settings (per token, host-decided, amendment 47);
  theme re-derived on Apply; lenient+diagnostic. Example tests 7→15;
  `flutter build web` ✓ (styled bundle). Key subtlety (S4D-DEFAULTS):
  theme children carry NO descriptor `default` — a materialized default
  enters the effective tree and would override the file for an untouched key.
- 2026-16 **S4e QA (IN PROGRESS)**: Android platform folder absent →
  `flutter create --platforms=android` then apk build/install on
  emulator-5554, screenshot; **uitester** visual+accessibility pass on the
  styled web bundle (served on $WEB_CONTAINER_PORT) and the Android screenshot.
  This is the FIRST ever uitester run (user-flagged gap).

- 2026-11-16 **S4f (NEW, blocks amendment-47 acceptance).** The Android + web screenshots
  show the editor tree as large RED MONOSPACE text with YELLOW UNDERLINES, NOT the
  intended amendment-47 theme (purple accent #7A3FA0). The coder PROVED it is
  platform-independent (web == profile == debug). Root: amendment 47 landed TOKENS+PARSER+
  EXAMPLE-READ, but the default WIDGETS do not paint the resolved theme (no accent paint
  site; text inherits a weird DefaultTextStyle; possible global revealHighlight leak). This is exactly the
  user's original "UI работает, но вообще не имеет никакого дизайна" — it is REALIZED HALF and remains OPEN. Plan:
  T-89 (read-only investigation + fix map) → T-90 (apply fix: widgets paint theme.colors/typography,
  backgroundColor+accent actually used, stop the highlight leak; add a widget test asserting
  the default text color == theme.colors.fieldText; rebuild + re-screenshot). Only after that T-85 (uitester
  visual+accessibility QA) and the full 3g gate are meaningful.
- 2026-11-16 **User answers to the open questions → SPEC_.md amendment 48.**
  Direction shifts from painting the custom tokens over every widget
  to Flutter-typical theming: standard widgets take the design from the
  host's standard Material `ThemeData`; `AisetTheme` projects into `ColorScheme`/
  `TextTheme`; a day/night switch with platform rules (system brightness on mobile/
  desktop, a Web icon); the demo example acts as a full host with a rich
  settings document (a dozen+ fields) — this overrides the previous
  "no new tokens/over-engineering" direction (T-90) and
  re-bases stage 3g on top of amendment 48. T-89 closed.
- 2026-11-16 **T-90 (s4f-fix-text) DONE + coordinator-verified.** aiset_flutter `flutter test`
  **137 passed / 0 failed** (barrier `theme_painted_text_test.dart` 11/11); analyze clean; example 15/15;
  siblings unchanged (core shows a +1 documented T-87 false-positive). Root symptom (red/monospace/
  yellow-underline from MaterialApp's private `_errorTextStyle` as tree DefaultTextStyle) is GONE: every editor
  `Text` now names a size-bearing shape + role color, and a non-merge ambient `DefaultTextStyle` covers the
  editor subtree + page header (works under any host, incl. bare — no forced Material ancestor, amendment 16
  intact). `_kTitle` gained size 16. Accent painted at expand glyph / reveal-hide label / diagnostics
  REVEAL chip (never body text). Barrier is the true-positive regression barrier (was RED
  10/10 before, GREEN after).
  **STILL OPEN under amendment 48.1 (routed to T-91, not closed here):** the editor reads its OWN
  `AisetTheme` token layer, not the ambient `ThemeData.colorScheme`/`textTheme`; a host that
  supplies its own brand `ThemeData` is therefore still ignored by editor text. The projection
  (`AisetTheme.toColorScheme`/`toTextTheme`) + "widgets read colorScheme" + the day/night switch + the rich demo
  settings + the Android `path_provider` default are all T-91's job (the demo is the host
  that demonstrates host-driven theming). T-91 acceptance MUST include a test that a host
  ThemeData color reaches the painted text (else "host-driven" is an unverified claim).

- 2026-11-19 **T-91 series DONE + coordinator-verified (amendment 48 realized).**
  T-91a `toColorScheme()`/`toTextTheme()` pure projections; T-91c1 `toThemeData()` +
  real AA `defaultDark` token set + shell synthesis; T-91c2 widget resolver — standard
  text roles paint from `Theme.of(context).colorScheme` (onSurface/onSurfaceVariant/error/
  primary) with `AisetTheme` as fallback and the sole source for aiset-only
  semantics (validation, reveal, mask, indent, density); bare-tree fallback
  `Theme` injection scoped to the editor subtree (amendment-16 host-respect intact). Painted
  HOST-propagation tests prove a custom host `ThemeData` color reaches the rendered text.
  Gates: aiset_flutter **178** → **184** (+6 alignment barrier), example 15→16→30→43→**47**.
- 2026-11-19 **T-91d demo-as-full-host DONE.** `examples/basic_editor` now owns its
  `MaterialApp` + `Scaffold` + `AppBar` with an always-visible day/night toggle action and embeds
  `AisetSettingsPage` (the zero-override `AisetSettingsApp` one-liner stays documented as the minimal
  path). `appearance` settings section (mode/seed color/font size/density) round-trips
  through the real `applyOperations` commit and persists across restarts; Web has no
  meaningful system brightness so the toggle cycles system→light→dark there (amendment 48.2 as
  implemented). Rich demo config exercises every family: unions (`children_options`),
  governed dynamic objects (`additional_children`/`key_pattern`/`key_enum`), required, nullable,
  explicit-null leaf, deep nesting, secrets, read-only/const, placeholders.
  T-91d2d (example-only `path_provider`): Android resolves a WRITABLE runtime directory with NO build
  flags — verified on emulator-5554 by the coordinator: logcat
  `[path_provider documents directory]` and `settings.json5` present under the app files tree;
  `--dart-define=AISET_RUNTIME_DIR` remains the optional explicit override (tier 1), the
  process CWD the last-resort tier 3. The library plugin ban is intact (the only
  `path_provider` reference under `packages/` is the ban-check assertion).
- 2026-11-19 **Alignment (ALIGN-01/02) CLOSED.** Depth indent hoisted to the row container
  padding so first-line/description/indicator/action lines share one content edge per depth
  (`contentLeft(d)=8+22d`), and the leading toggle slot is one fixed 26px width for both container and
  leaf rows, so same-depth chip columns agree. Pinned by
  `packages/aiset_flutter/test/editor_row_alignment_test.dart` (6/6, coordinator re-ran) and independently
  re-measured on the live served web build + Android (session u2-align-verify).
- 2026-11-19 **3g STAGE-3 GATE RUN (all items executed).**
  * Static/VM gates (coordinator-run): `flutter analyze` clean in `aiset_flutter` and
    the example; `dart analyze` clean in core; `aiset_flutter` **184**, example **47**,
    core **1907** (with baseline) / 1903+1 skip (without), `aiset_functional` **92**;
    hygiene/SEC-02 + LIB-04 scans green; python clone pristine @ `d4adb45`.
  * Web browser smoke (Playwright, http://$WEB_CONTAINER_PORT): the page boots and
    renders the full styled tree with **0 console errors**; semantics enabled via the
    `flt-semantics-placeholder` click workaround. Verified: theme light↔dark repaint (cream ≈#FAF7F0
    ↔ near-black ≈#121212, same geometry), the `appearance` toggle's accessibility label tracks the
    mode, day/night **persistence** across a reload, and a `secret` row rendering a **fixed-length
    mask** (4 dots for an 18-char token — no length leak) toggling to a readable value on
    REVEAL and back on HIDE (amendment 44). Artifacts: `qa_evidence/t92_web_*_snapshot.txt`.
  * Android (emulator-5554, `adb`): APK built and installed WITHOUT `--dart-define`
    (path_provider default), app launched, `pidof` alive, no `AndroidRuntime` crash, seed
    written under the app files tree, and `screencap` shows light **and** (after two
    toggle taps) dark rendering — `mode: "dark"` persisted in the runtime document,
    `uiautomator` content-desc `"Theme mode: dark."` Artifacts:
    `qa_evidence/t92_android_light.png`, `qa_evidence/t92_android_dark.png`, `qa_evidence/t92_android_light_dump.xml`.
  * D-06 honesty: verified = **Web and Android only**. No Chrome → real browser
    bindings untested; no desktop/iOS/Windows toolchains → those platforms remain UNVERIFIED.
    Playwright screenshots cannot be persisted into `/workspace` (isolated browser container),
    so web evidence is the semantics-coordinate snapshots + inline images.
- 2026-11-19 **Finding LOADED-FROM-LABEL-DRIFT (low) FIXED + pinned.** The post-commit
  snapshot rebuild used the COARSE `capabilities.mode.label` (`local`) while every read
  path carries the adapter's PRECISE token (`web_local_storage`/`file`/…), so the status chip changed
  label after the first Apply on web and Android. `AisetService` now reuses the precise token already held
  from the under-lock recheck read (zero extra I/O); the `loadedFrom` vocabulary is documented
  at its three definition sites with `DECISION(loaded-from-precise-token)`. Pinned by
  `packages/aiset_core/test/functional/loaded_from_stability_test.dart` (3 tests, anti-vacuity proven by
  reverting the fixed line → exactly the scripted test fails). Core 1904→**1907**, example 47
  and aiset_flutter 184 unchanged, siblings unaffected (read-side only).
- 2026-11-19 **Stage-3 exit assessment.** All 3a–3g verification items executed green.
  Acceptance: LIB-01 ✅ (example connects via package deps + override, no copied source),
  LIB-02 ✅ (no Python, no AI; bootstrap+storage only), UI-01 ✅ (controller-API-only widgets; the
  width sweep ran but formal 2-breakpoint widget tests remain open — see below),
  STO-04 ✅ (native-file persist + capabilities note shown), DEM-01 ✅ (seed only when absent; on-device
  reload-loads-not-reseeds proven earlier by unchanged runtime mtime), SEC-01 ✅ (masked secret,
  no-readSecret principal withheld — widget + functional tests).
  **Honest gaps before this proposal can be marked completed:** (a) UI-01's explicit
  narrow-vs-wide *breakpoint widget tests* — the widgets are fluid and the
  manual sweep passed, but no automated 2-width assertion exists;
  (b) T-77 a11y FocusNode split (keyboard Tab between key/value mini-form fields) — logged
  2026-11-15, still open, non-blocking; (c) full uitester *accessibility* deep-pass was out of scope for
  the bounded visual QA (T-85's accessibility half).
  Recommendation: keep the proposal open (in_progress) with these three residual items,
  then close after a follow-up UI-01/T-77/a11y slice. Requires user confirmation to close.


- 2026-11-19 **All residuals closed.** 
  (a) **UI-01 formal 2-breakpoint widget tests:** DELIVERED + anti-vacuity verified. 
  `packages/aiset_flutter/test/ui01_breakpoint_test.dart` (6 tests) asserts real layout adaptivity at 360px (narrow) and 1600px (wide): at wide, a row's value chip + the toolbar's four commands share one horizontal run; at narrow they wrap to the next run; the row grows in height, never width; zero `RenderFlex overflowed` reports captured from both `FlutterError.onError` and `debugPrint`. Proven non-vacuous: mutating both widths to identical 360/360 → 3 of 6 tests fail with real geometry deltas (Expected <=1 Actual 17.0, etc.). Full suite green 194; analyze clean; example 47; core 1907; clone pristine.
  (b) **T-77 a11y FocusNode split (structural mini-form):** CONFIRMED by source read (single `_focus` shared across two `EditableText` fields at `editor_rows.dart:1161/1264`) and FIXED: `_keyFocus` and `_valueFocus` now separate; 4 new a11y tests (`editor_structural_form_a11y_test.dart`) prove via ValueKey + `identical(a,b)==false` (anti-vacuity red→green captured in the coder report). Amend-40 field-accessible-name fix applied: `Semantics(label: hintFormKey/hintFormValue)` wrapping each field — the library's existing `editor_search.dart:108-118` pattern. aiset_flutter 184→**188**.
  (c) **uitester accessibility deep-pass:** RUN (web, bounded u3-a11y-deeppass, 2026-11-19). Result: **PASS** — all 114 interactive semantics nodes carry a non-empty accessible name (incl. theme toggle `"Theme mode: system. Tap to cycle system, light, dark."`), secret `API token` renders a fixed-length mask (4 dots, real token absent from DOM), 0 console errors (5 allowed Noto-font warnings), text is themed not red/mono, secondary descriptions legible. Web focus-observability gap recorded (Flutter web semantics tree is label-rich but `Tab` is unobservable due to disabled proxy inputs) — this is a **tooling limitation, not an app defect** — and Android focus traversal is now pinned by the new 4 a11y widget tests instead.
  **Exit summary (proposal ready for user close confirmation):** all 3a–3g slices landed and verified; amendment-47 token layer + amendment-48 Flutter-typical theme + host-driven ColorScheme projection + day/night round-trip persistence + example-as-full-host + rich demo config + path_provider Android runtime default all DONE and visually + unit-test-confirmed. Gates at exit: **aiset_flutter 194, example 47, core 1907, functional 92, analyze clean x6, clone pristine d4adb45.** D-06 honesty: Web + Android verified; no Chrome/desktop/iOS. Residuals all closed. Proposal `in_progress` → ready for user to mark `completed`.
