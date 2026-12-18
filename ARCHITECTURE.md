# ARCHITECTURE.md — aiset-flutter

Implementation status: **stage 1, the stage-2 core, the stage-3 editor vertical slice and the
stage-4 operations surface are implemented and tested** (packages and rows below marked
`implemented`). The AI layer, remote interop against a live backend and the wider platform
matrix are not built; for those, this document records the approved target architecture
from `SPEC.md`.
Per `AGENTS.md` each section carries a status marker and MUST be rewritten to
actual state as soon as the corresponding stage in `ROADMAP.md` lands; until then
`Status: planned` means "not built", never "done".

Behavioral authority: the **newest commit** of Python `aiset`, with its code and tests preferred
over its prose documents (`S:32`). Current baseline pin: `main` @
`294f3db766c50d603db3d23de7760b23e511c5d3` — the commit the compatibility corpus is
generated against and `fixtures/BASELINE` records (re-pinned by P0-c, 2026-12-14;
the corpus previously recorded `d4adb45cff867811e69c7439f22a9df93b0d01a9`
(2026-11-11, "regression fix")). The first batch of upstream
defect reports (A1–A21 + F1) was implemented by the Python team between `cbb74c7` and this
commit; the corpus divergences that closed as a result are listed in
`proposal_stage2_core_pipeline.md`.
Requirements source: `SPEC.md`; amendments are cited below as `S:n`. The `SPEC_.md`
overlay holds the amendments pending the next consolidation by the user: the two
optional import policies (`proposal_2.md`) and the UI-chrome / theming entries of
`proposal_ui_update1.md` — of which three are marked **PROVISIONAL** (coordinator
decisions the user has not yet ratified, so they take no precedence over the
baseline). They are cited as `SPEC_.md`, and this document names the provisional ones
wherever a claim rests on them.

---

## 1. Project file structure

```text
aiset-flutter/
  AGENTS.md                     Agent workflow code (protected, read-only).
  SPEC.md                      Normative requirements (protected, read-only; §§1–49 + 24a).
  SPEC_.md                      Approved-amendment overlay pending consolidation (per `AGENTS.md`).
  ARCHITECTURE.md               This document.
  ROADMAP.md                    Stage plan, deferred directions, open decisions.
  TODO.md                       Near-term actionable tasks.
  DOCUMENTS.md                  Document catalog and restrictions.
  memory/                       Shared project memory (history.md, context.md).
  packages/                     Published artifacts. Status: implemented (core layer, 2026-11-13).
    aiset_core/                   Pure Dart: JSON5 CST, descriptor compiler, resolver, validator,
                                  merge, pointer, service pipeline, memory store, error codes.
    aiset_flutter/                Widgets, AisetEditorController, typed bindings, theme, ARB
                                  localization, standalone shell, the adaptive chrome seam
                                  and help bubble (`lib/src/widgets/chrome_presentation.dart`,
                                  `chrome_tooltip.dart`) and the web default
                                  export/import (`lib/src/io/`).
    aiset_storage_io/             the `local`/`native_file` adapter — file lock,
                                  backup chain, LKG. Its `app_storage` flavor (`S:10`) is
                                  this same adapter pointed at a private app directory.
    aiset_storage_web/            web_local_storage and web_indexed_db adapters.
    aiset_remote/                 HTTP clients for the aiset_service and document_api profiles.
    aiset_storage_host/           Bridge to a host-provided AisetHostStorage implementation.
    aiset_ai/                     Assistant, tool loop, proposals, provider interfaces, AI panel.
    aiset_ai_openai/              OpenAI-compatible Chat Completions provider.
    aiset_mcp/                    Optional MCP facade over the same service. DEFERRED (S:33).
  packages/aiset_functional/    Dev-only cross-adapter functional suite (test-only,
                                publish_to: none, no lib/). Status: implemented 2026-11-13.
  examples/                       Runnable apps, also the product's living documentation.
    basic_editor/                   Zero-override quick start (S:24a).
    showcase/                       Stage-4 operational surface: wires the real
                                    host seams (Import reader, Export sink) plus the LKG and
                                    Doctor panels, the live-subscription path, and the honest APP-01
                                    pair.
    ai_assistant/                   Real model; read, validate, stage only.
    remote_editor/                  Against a real Python aiset backend, both profiles.
    extension_host/                 Fragments, primary, and each customization level.
  fixtures/                       Versioned parity corpus, generated from the baseline.
    python_compat/                  Expected inputs and outputs extracted from Python behavior.
    preservation/                   Source-preservation fixtures (comments, BOM, CRLF, Unicode).
  tool/                           Corpus generator and codegen utilities. Status: implemented
                                  (generate_corpus.dart, corpus_cases.dart, python/corpus_driver.py).
  local_tools/                    Operator-side helpers, e.g. the stall-retry wrapper. NOT project
                                  source and NOT versioned: the local_* ignore rule excludes it.
  docs/                           User documentation and technical records. Status: created.
    overview.md                     Human-readable description of the system (`S:39`). Implemented.
    build-from-source.md            Clone, prerequisites and build steps with examples. Implemented.
    integration.md                  How to embed the library in a host project. Implemented.
    grammars.md                     Accepted regex dialect and bounded-integer policy. Implemented.
    api/                            Generated API reference. Planned.
    compatibility-report.md         Tier 1 and tier 2 coverage and declared divergences. Planned.
```

`README.md`, `TEST.md`, `.gitignore`, `docs/overview.md`, `docs/build-from-source.md`,
`docs/integration.md`, the package `LICENSE` files and the whole implemented
`.dart` tree all now exist. Still not created: `docs/api/` (generated API
reference) and `docs/compatibility-report.md`; `ROADMAP.md` §3 lists the remaining deliverables.

The compatibility-spine surfaces (the A-P1 source seam, the A-P6 opaque byte port,
the D4 redaction-marker gate) add **no new file** — each lives in an existing
pipeline file, so the layout above is unchanged:

| Surface | File |
|---|---|
| `editSource`, `validateSource`, `kSourceSeamOrigin`, the private `_SourceSeamStorage` | `packages/aiset_core/lib/src/pipeline/candidate.dart` (the seam is in this file because the file is `part of 'pipeline.dart'`, which is what reaches the private `_resolveAndValidate` and the private `CandidateOutcome` constructor) |
| `AisetOpaqueStorage`, `AisetOpaqueDocument`, `AisetStorageCapabilities.supportsOpaque` | `packages/aiset_core/lib/src/pipeline/storage.dart` |
| `AisetMemoryOpaqueStorage` (implements `AisetStorage` + `AisetOpaqueStorage`; the text members throw `UNSUPPORTED_CAPABILITY`) | `packages/aiset_core/lib/src/pipeline/memory_storage.dart` |
| the io byte port on the same class as the text port (`readBytes`, `compareAndSwapBytes`, `createIfAbsentBytes`, `_opaqueBlob`) | `packages/aiset_storage_io/lib/src/native_file_storage.dart` |
| `AisetDocumentRegistration.opaque`, `kOpaquePlaceholderDescriptor` | `packages/aiset_core/lib/src/pipeline/principal.dart` |
| `AisetService.readOpaque` / `writeOpaque`, the `_reload` / `descriptorSourceOf` / `subscribe` / `loadLkg` opaque refusals, the Import marker sweep `_firstNewMarkerKey` | `packages/aiset_core/lib/src/pipeline/service.dart` |
| `_AisetSelectableCell` (a read-only display cell wrapped in `SelectableRegion` on a caller-owned `FocusNode(skipTraversal: true)`) and `_AisetCellSelectability` (binds the cell's own `RenderParagraph` to that region) | `packages/aiset_flutter/lib/src/widgets/editor_rows.dart` |
Per-cell text selection has one constraint that is load-bearing and mutation-pinned. A
`SelectableRegion` publishes a live `SelectionContainer` scope, and a `Text` that finds that scope
switches to the framework's *selectable* branch, whose outermost render object is a `MouseRegion`
above the paragraph. `Element.renderObject` resolves DOWN to that first render object and
`SemanticsController.find` walks UP from it, so a keyed cell answers `RenderMouseRegion` where the
painted-text barrier and the section-landmark read expect a `RenderParagraph` — a naive wrap broke ten
committed tests. The cell therefore blanks the scope for its own subtree
(`SelectionContainer.disabled`, keeping the plain `Text` branch, its key, its painted style and its
semantics node exactly as they were) and re-registers the paragraph with the region through the
public `RenderParagraph.registrar` setter, re-asserted post-frame because `RichText.updateRenderObject`
clears it on every rebuild. That is why `aiset_editor.dart` carries a scoped
`package:flutter/rendering.dart` import showing only `RenderParagraph, SelectionRegistrar`: the
host-neutral rule against Material is untouched (`rendering.dart` re-exports no Material type), and a
`Text` SUBCLASS was rejected on purpose — `find.byType(Text)` compares
`runtimeType` exactly, so subclassing would silently drop cell text out of the
rendered-text scans that guard secret non-disclosure.

| the D4 marker gate `_redactionMarker` / `_refuseRedactionMarker` / `_refuseCreatedMarkerKeys` | `packages/aiset_core/lib/src/pipeline/authorization.dart` |

## 2. Logical component structure

Dependency direction is strictly inward: UI and adapters depend on core; core depends on nothing but
the Dart SDK (`S:1`, LIB-03).

These boundaries come from Dart and Flutter idioms and from real platform capability differences — pure
Dart core, widget layer, per-platform storage adapters, remote profiles — and NOT from the Python module
list. The Python project is a source of required behavior, not of structure (`S:30`).

| Boundary | Responsibility it encapsulates | Public surface | Must not know |
|---|---|---|---|
| core / json5 | Lossless JSON5 CST, byte-accurate splices, comment ownership, placeholder nodes. Status: implemented, verified by unit tests for the grammar frontier and corpus-verified against the baseline (1128-case generated corpus) | `parse`, `Json5Document.find` / `findParent` / `paths`, `applySet`, `applyAdd`, `applyRemove`, `applyMove`, `applyRename` | Flutter, files, HTTP |
| core / descriptor | Compile envelope 1.0 plus `x_aiset_flutter`, typedefs, fragments, structural rules, diagnostics; resolve the two `description`/`title` forms with the stable `key` and open-standard tag lookup (`S:41`, `S:43`, `S:46`). Status: implemented 2026-11-13 | `compileDescriptor`, `validateDescriptor`, `nodeAt`, `descriptorRevision`, description resolution | Storage, rendering |
| core / resolver | `${VAR}` single-pass resolution, precedence chain, conversion, provenance. Status: implemented 2026-11-13 | `resolveValue`, `buildEffective`, injected `Resolver` sources | Process environment, secret stores |
| core / validator | Type, constraint, limit, union and dynamic-key checks; the accepted regex dialect and bounded-integer policy of `docs/grammars.md`; structured issues. Status: implemented 2026-11-13 | `validateValue`, `validateDocument`, `Limits` | Presentation |
| core / service + bootstrap | The one write path: authorize → revisions → candidate → resolve → validate → preserve → probe → recheck → commit → apply → audit (`S:8`), plus `AisetBootstrap` source selection deciding parameters before any storage call, seeding only on confirmed absence, honest LKG and first-run-blocked outcomes (`S:11`, A45). Import is the `SPEC.md` §12 surface: `importDocument` takes a `mode:` and a `review:` token; a dry run answers an `AisetImportReview` (the reviewed source/descriptor revision pair, the incoming and candidate digests, the option set) and the confirmed commit binds its CAS `expected` to that **reviewed** pair, so a base move between preview and commit is `REVISION_CONFLICT` and writes nothing. Before the commit the same path enforces the §12 boundary trio — `read_only` (`_firstReadOnlyChange`), `const` (`_firstConstDeletion` for the deletion direction; a const *value* change is refused by the ordinary candidate validation) and `secret` (`_firstSecretWrite` / `_firstSecretDeletion`) — and the host pre-commit probe (`_runProbes`) runs for a `replaceDocument` commit; merge stays probe-free for backward compatibility with the pre-existing headless merge callers (`DECISION(import-probe-parity)`). `preserveLocalSecrets: true` with `ImportMode.replaceDocument` is refused `BAD_REQUEST`, never silently ignored. Two further OPTIONAL parameters carry `SPEC_.md`'s import policies: `unknownNodes` (`ImportUnknownNodes` — `reject` the default, or `drop` / `keep` a node the descriptor does not declare) and `fillMissing` (a host map of JSON Pointer → JSON5 value text that CREATES declared nodes the candidate omits — never overriding a held value, a refused call writing nothing). With neither passed the call is byte-identical to the shipped one, including the empty-by-default pointer report lists on `AisetImportResult`. Neither policy crosses the boundary trio: a merged `drop` that would remove a stored position governed as `read_only`, or as `secret` without `editSecret`, is refused, and a `fill` into `read_only`/`const` is `FORBIDDEN`, into `secret` without `editSecret` `SECRET_ACCESS_DENIED`; every report is pointer-only (SEC-01). The policy inputs — including whether `fillMissing` was supplied at all — are digested into `AisetImportReview.policyDigest`, so a confirmation under a different policy is refused `BAD_REQUEST` with nothing written. An audit-sink exception is contained at the delivery boundary and reported to the optional `onAuditSinkFailure` hook, never routed back to the failing sink. **Documented, unresolved tension:** `SPEC.md` §12 phrases whole-document replacement as the import default, while the shipped default is `ImportMode.merge` (replacement is opt-in through `mode:`); which way V1.0.0 ships is a user decision recorded in `proposal_1.md`, not a choice this document or an agent may make. Status: implemented 2026-11-13; the §12 import gates, the review binding, the replacement mode and the audit diagnostic hook 2026-12-01 (`proposal_1.md`); the optional import policies and their review binding 2026-12-03 (`proposal_2.md`) | `AisetService`, `AisetDocumentRegistration`, `runAisetBootstrap` / `AisetBootstrapSession` (the `S:14` session contract, refined names), operations, doctor, subscribe, `ImportMode`, `ImportUnknownNodes`, `AisetImportReview`, `AisetImportPolicyDigest`, `AuditSinkFailureListener`. The `S:14` `rollback` operation is the adapter-level `restoreBackup` on the io package's `AisetBackupChain`; no service-level rollback command exists (the deferred `4e-core-rollback` slice) | Transport details, widgets |
| core / storage port | Abstract adapter contract plus capability flags (`S:10`, `S:11`). Status: implemented — four members: capabilities, read, compareAndSwap, createIfAbsent (ratified decision A). A **second, additive interface** `AisetOpaqueStorage` (the byte port of A-P6: `readBytes` / `compareAndSwapBytes` / `createIfAbsentBytes`) sits BESIDE `AisetStorage` rather than widening it, so an adapter opts in and the four text members are unchanged; `AisetStorageCapabilities.supportsOpaque` (default `false`) declares honestly whether an adapter implements it | `AisetStorage`, `AisetStorageCapabilities` incl. `supportsOpaque`, `AisetCommitStatus` incl. `alreadyExists`, `AisetOpaqueStorage`, `AisetOpaqueDocument` | Concrete backends |
| `aiset_storage_io` | Native-file adapter: sidecar lock, atomic replace, backup `.back` chain (depth 5), LKG, conflicted copies, create-if-absent, and a pure-Dart FFI durability seam (ordered `syncFile`→rename→`syncDirectory`, honestly reported modes; TODO T-50/T-51 open). Status: implemented 2026-11-13 | the `local`/`native_file` adapter; `app_storage` (`S:10`) is this same adapter pointed at a private app directory, not a separate class — see `docs/integration.md` | Descriptor semantics |
| `aiset_storage_web` | `web_local_storage` (honest: no conditional write, no cross-context claim; explicit single-writer opt-in gate) and `web_indexed_db` (single-transaction CAS; both claims true), quota/availability outcome classes, envelope codec. Status: implemented 2026-11-13 (fakes on VM; `dart compile js` proof for the real bindings) | same port | Cross-tab promises it cannot keep |
| `aiset_remote` | HTTP clients for `aiset_service` and `document_api` profiles over an injectable transport: full 18-code envelope codec, timeout→uncertain on writes, A45 create-if-absent surfaced honestly as `UNSUPPORTED_CAPABILITY`. The response byte budget (`RemoteRequest.maxResponseBytes`) is enforced WHILE streaming by the transport (`BoundedBodyRead`) and is the CALLER's policy, not the transport's (`DECISION(response-budget)`): the two profiles pass their own `Limits` bound, and a transport that cannot honor it says so by ignoring it. Status: implemented 2026-11-13 (fake transports; live-server parity is stage 7); bounded response reading 2026-12-01 (`proposal_1.md` item 4) | same port plus profile config | Server-side file paths |
| `aiset_storage_host` | Bridge over a host-provided `AisetHostStorage` object: sealed read/commit/create outcome types keep absent/invalid/unavailable distinct; host capabilities forwarded verbatim (never upgraded); opaque revisions. Status: implemented 2026-11-13 | `AisetHostBridgeStorage` over the host's `AisetHostStorage` | Host storage internals |
| flutter / controller | Editor semantics: snapshots, staged operations, dirty state, validation, conflicts, permissions, search, reveal, commands. The stage-4f live subscription: `_activate()`→`_subscribe()` registers one root-path (`const <String>['']`) listener; on a delivered external event `_onExternalChange` defers via `Future.microtask` to `_adoptExternalChange`, which re-`reload()`s and notifies so an open editor shows another window's commit without a Reload tap (counter `externalRefreshCount`; self-echo filtered by the synchronous dirty check plus the revision guard; best-effort — a failed refresh leaves the last snapshot, per amendment 9; secret changes are filtered out by the service before delivery per SEC-01). The Apply batch boundary (`proposal_1.md` item 2): the submitted batch is copied out of the live draft and `_retireSubmittedBatch` removes **exactly that batch** by operation occurrence **with multiplicity** when the write lands, so an edit staged while a write is in flight survives; an uncertain commit retires nothing and repeats no write, and a refused commit keeps the uncommitted draft. The conflict banner: `_conflictArmedGen` is armed whenever a `REVISION_CONFLICT` is recorded, and the Apply success path clears `_conflict` **only when the counter still matches the value read at entry**, so a concurrent Apply that armed a conflict is not erased by an unrelated successful Apply (single-apply semantics are unchanged). Proposal merge and the subform session are stage 5 / `aiset_ai` surface. Status: implemented 2026-11-15 (stage 3 slices 3a–3d); live subscription 4f 2026-11-28; batch retire and conflict scoping 2026-12-01 (`proposal_1.md`) | `AisetEditorController`, `externalRefreshCount`, `reload()` | Rendering; the not-yet-built `AisetSubformSession` is PLANNED |
| flutter / presentation | Default UI, adaptive layout, theme tokens resolved through `Theme.of(context)` with `AisetTheme` as the fallback for aiset-only semantics — a host `ColorScheme` therefore governs the standard color roles **for free** (the single choke point is `AisetPaint.of`, `theme_resolve.dart`, ruling R5: its six named roles — text, secondary text, error, accent, border, disabled — come live from the ambient scheme, plus `scheme.scrim` and `scheme.inverseSurface` for the transient surfaces, while the text SHAPES and every geometry facet stay on the `AisetTheme` extension), and `AisetTheme.fromColorScheme`/`fromThemeData` (`lib/src/theme/aiset_theme.dart`, round ui-r5) build the library theme FROM a host theme, the exact inverse of `toColorScheme()` for the seven roles that projection publishes; see the theming posture in §2 below for the honest boundary and for the provisional `SPEC_.md` entries this rests on; ARB resources for chrome strings; every interactive control publishes its localized hint to the semantics tree AND shows that same string as the library's own help bubble on hover and on long press (`chrome_tooltip.dart`, round ui-r2c) — the `S:40` presentation half is **shipped**, not deferred (the one open interpretation is the two inline text-INPUT fields, tracked as T-118). The stage-4 editor surface now mounts FOUR operation panels — Export (`ExportPanel`), Import (`ImportPanel`), LKG (`LkgPanel`) and Doctor (`aiset_editor.dart`) — all under the §D0 panel rules; since round ui-r4b the first THREE are presented through the adaptive seam below, while Doctor keeps the inline shared scaffold. Export and Import are gated on a **seam** being available: yours (`AisetExportSink` / `AisetImportSourceReader`, exported from `aiset_flutter.dart`) or, on a web build that wires none, the library's browser default (`lib/src/io/`); with neither, they render disabled with the honest §D0 hint. The `proposal_1.md` visual pass shaped the form without a new palette, a new widget library or any change to permissions, masking, staging or persistence: the tree is centered in a `Center` + `ConstrainedBox` column capped at `_kAisetFormMaxWidth` (840 px); each **top-level container**'s OWN row is its header — the descriptor's resolved title, painted once, wrapped in `Semantics(header: true, excludeSemantics: true)` on `row-title:<path>`; the root and bare root-level leaves deliberately get none (the `_SectionHeading` widget and its `section-heading:<path>` key are retired, round ui-r1d); a row is two columns at wide widths, where the name column is ONE content-sized shared width — `min(_kAisetNameColumnMaxWidth, widest visible name)`, measured per rendering through the `_AisetRowGrid` inherited scope — and each row absorbs its own depth into the cell (`cell = shared − indent × depth`), so the value/metadata group starts at the same x for every depth instead of shifting by the indent (`local_aiset_bug_report1.md` AISET-2, `local_aiset_bug_report2.md` AISET-10); it falls back to the content-aware `Wrap` flow when the two columns do not fit, a gate that reads the SAME content-sized width. At a compact form width (≤ `_kAisetCompactFormWidth`) the tree pads by `spacing.gutter` rather than `density.rowHorizontal`, and the row hairline is a keyed `row-separator:<path>` box inset to that content column while the row box and the reveal highlight stay full-bleed (AISET-11); closed-set bool and enum nodes render as labeled chip selectors (with a switch-style pair for bool) instead of a raw text field, while every other node keeps its raw input; a `details-technical-toggle` disclosure — since `proposal_ui_update1.md` §7 a control **of the toolbar command run** rather than a row of the tree body, keeping its key and its `Semantics` shape — collapsed by default and threaded down as `showTechnicalDetails`, hides only the raw key and the type chip and **never** the `chip-required` / `chip-const` / `chip-readonly` / `chip-secret` / `chip-noteditable` / `chip-pending` / `chip-invalid` indicators; the toolbar command run is SIX equal-width primary controls (`Validate · Apply changes (N) · Discard · Reload · Details · Tools…`, emphasis by `_ToolbarEmphasis` only — Apply changes PRIMARY with the `(N)` staged count appended to the chrome label as data, not an ICU placeholder; Discard SECONDARY, key still `toolbar-revert`; the rest NEUTRAL) and its ONE overflow is `Tools…` (`toolbar-tools`), whose nine entries — §7's five `Source · Export JSON5 · Import JSON5 · Doctor · Last known good` plus §15's four view commands `Expand all · Collapse all · Show/Hide absent keys · Show values as text/fields` (`view-expand-all`, `view-collapse-all`, `view-show-absent`, `view-values-as-text`; the last two FLIP their label with the state over ONE persistent hint resource, because `AisetChromeMenuItem` carries no checked state) — are presented through the presentation seam below; `toolbar-document` and `toolbar-operations` are retired with that round, while the `toolbar-source` / `toolbar-reload` keys are unchanged (Reload is a primary button, Source a menu entry); the two square text-glyph quick buttons `toolbar-expand-all` / `toolbar-collapse-all` (`⊞` / `⊟`, key row `toolbar-quick-commands`) form a right-biased line of their own immediately UNDER the measured run — they are deliberately NOT in the equal-width group and duplicate the two `Tools…` commands through the same controller call. Every tap affordance is a stateful focusable control with its own `FocusNode`, an ENTER/SPACE key path (`_activateOnKey` in the row/toolbar classes, the seam's own `_activateOnChromeKey`) and a `paint.accent` focus ring, and a disabled command is not a tab stop: that now covers `_TapArea` (and with it `_QuickCommand`, which is a `_TapArea` wrapper), `_FlatButton`, `_ToolbarButton` and the seam's own `_AisetChromeAction` rows and panel close affordance — the seam half became fact in ui-r2b-c, which is also the round that restored the §20 keyboard wall around a floating surface (two named limits of that wall are in the seam row below). The Import review's order is source → the explicit "Merge into the saved document" action indicator → what changes → what happens to local secrets (`importSecretsOutcome`) → the merge flag rows → the raw candidate **collapsed** behind a Show details toggle → the active array/secret policy recap → the commit button. Since round ui-r4b the three operation panels (Export / Import / LKG) are **bodies** under that seam: each returns only its content `Column` (`export-panel` / `import-panel` / `lkg-panel`) and the seam owns the shared `AisetEditorPanel` scaffold for all three presentation paths, so the inline path rebuilds byte-identical pixels by construction (ruling `UIR4-F1`); Doctor still builds that scaffold itself. The raw Source panel is the editor's **own** shape and keeps it (the only thing the seam presents for it is its §8 dirty-guard message, a one-line panel of its own): it is readable by default and `source-edit` turns the same panel into the editor, whose Save replays the held `importDocument(mode: ImportMode.replaceDocument)` review token through the existing commit site (`SPEC_.md` "Raw-save of the editable source reuses the existing import commit pipeline"; the dirty-draft guard and the round ledger are `proposal_ui_update1.md` §8). Slots, decorators, typed bindings and the assistant panel are PLANNED (stage 5). Status: implemented 2026-11-19 (stage 3 vertical slice, coordinator+uitester verified); stage-4 panels 2026-11-19..28; the settings-form layout pass 2026-11-30 (`proposal_1.md` visual rows 1a/1b/2a/2b/3b); the ui-r1a–r5 / ui-r2a–c / ui-r3 / ui-r4a–b / ui-3 / ui-6 rounds 2026-12-08..13 (`proposal_ui_update1.md` §15) | `AisetEditor`, `AisetSettingsPage`, `AisetSettingsApp` | Built-in file/network IO — the host seams are the contract, and the only library-side default is the browser download and picker of `src/io/` behind those same seams (no plugin, no `dart:io`, no path); private core shortcuts (`S:16`); the AI layer as a hard dependency (`S:31`); descriptor content in library ARB (`S:41`); a new palette, a state-management framework or a Material leaf control in place of the host theme — an icon-only affordance is allowed ONLY as the narrow quick-button exception of `SPEC_.md`'s §40 amendment and only with its word reachable through the help bubble and semantics (the shipped form is a localized TEXT glyph); the not-yet-built `AisetBoundField`/`AisetGeneratedSubform`/`AisetSubformSession` are planned, do NOT treat as current entry points |
| flutter / chrome seam | `lib/src/widgets/chrome_presentation.dart` — the ONE adaptive presentation seam for the editor's transient chrome (`proposal_ui_update1.md` §2, round ui-r2a): a panel body or menu list is written once by its owner and wrapped per what the host tree really provides. `AisetChrome.modeOf(context)` chooses the runtime path: **hostDialog** (the widgets-level `RawDialogRoute` pushed on the host's ROOT `Navigator`) when a `Navigator` is reachable AND `Localizations` resolves a `MaterialLocalizations`-typed delegate; **overlayFloat** (a bottom slide-out in the library's own `AisetOverlayHost` theatre, which `ensureHostBasics` installs INNERMOST so a surface inherits the same direction, metrics, theme and chrome scope the tree body sees) when only an `Overlay` is reachable; **inline** (the shipped `AisetEditorPanel` verbatim, zero layout of the seam's own) when neither is. Because `modeOf` resolves from the OWNER's context, which sits above the editor's own theatre, an `AisetEditor` in a bare host answers `inline` for the panels presented from its `build` and `overlayFloat` for surfaces presented from below that theatre (the `Tools…` menu); under a `Navigator` + Material chrome both answer `hostDialog` (measured, finding UIR4B-PATH-SELECTION). The seam is DECLARATIVE: `presentPanel`/`presentMenu` are called from the owner's `build` and RETURN a widget — the surface itself installs on the frame after the one that asked for it, because inserting an `OverlayEntry` or pushing a `Route` rebuilds an ancestor. `onClose` is the single dismissal hook (close affordance, barrier/scrim tap, back gesture, inline Close), and an owner-initiated hide deliberately does not call it. Keyboard operability (ui-r2b-c): every `_AisetChromeAction` owns a `Focus` with `canRequestFocus: enabled`, activates on ENTER/NumpadEnter/SPACE and shows the 2 px `paint.accent` ring; the floating surface is a `FocusScope` (`skipTraversal: true`, and NOT a `canRequestFocus: false` refusal — that measured to deny its own descendants), autofocuses the menu's first enabled row or the panel's close affordance, handles `Escape` on itself and hands the keyboard back to the opener. `lib/src/widgets/chrome_tooltip.dart` is the SHIPPED hover/long-press presentation half of `S:40` (round ui-r2c): `AisetChromeTip.attach(context, tip:, debugName:, child:)` installs a `MouseRegion` + long-press trigger and an owned `OverlayEntry` in the nearest `Overlay.maybeOf` theatre — deliberately NOT the SDK's `RawTooltip`, whose deferred child adds a semantics node while open — so the bubble text IS the control's published `Semantics` label by construction (one expression at the call site), no rect moves, and nothing is announced twice. Wired by construction into every shared affordance class, the operation panels, the search field and the seam's own rows (12 `attach(` sites in `lib/`); `_ToggleCircle` and `_QuickCommandSquare` need no own attach (pure paint inside a hint-bearing `_TapArea`). Honest degradations: no tip and no wrapper at all when the tip is null/empty or no theatre is reachable (a bare host keeps the accessible hint, §17), and NO bubble when the anchored control is gone (ui-6/D1 — the retired top-left fallback made the help unusable). Status: implemented 2026-12-09..2026-12-13 (ui-r2a, ui-r2b-c, ui-r2c, ui-r4b, ui-6/ui-6b); the §20 obligation it satisfies is recorded as **PROVISIONAL** in `SPEC_.md` ("UI chrome: keyboard operability of a transient presented surface", coordinator decision 2026-12-10) — implemented but not yet ratified by the user, so it takes no precedence over the baseline. Two honest residuals: a menu whose entries are ALL disabled takes no keyboard, so `Escape` is then the host's key (finding UIR2B-C1-F1); and on the host-dialog path an asynchronously settling body makes the seam rebind its route page and the surface loses autofocus, so traversal can reach the content behind a still-live barrier (finding UIR4B-F2, open as `TODO.md` T-121) — the suite documents that boundary instead of asserting a modality the seam does not deliver on that path. | `AisetChrome.presentPanel` / `presentMenu` / `modeOf` / `hasMaterialChrome` / `hasHostNavigator`, `AisetChromeMode`, `AisetChromeMenuItem`, `AisetOverlayHost`, `AisetChromeTip.attach`, and the seam's keys: `chrome-mount`, `chrome-panel:<keyName>`, `chrome-title:<keyName>`, `chrome-hint:<keyName>`, `chrome-body:<keyName>`, `chrome-close:<keyName>`, `chrome-scrim:<keyName>` (the theatre path's barrier; the host path uses the route's own), `chrome-scroll`, `chrome-menu:<keyName>`, `chrome-menu-item:<keyName>:<index>` (the laid-out box) and `chrome-menu-item:<keyName>:name:<item.keyName>` (the STABLE value key on the row's `Semantics` node, finding UIR2B-F1), plus `chrome-tip` | The barrel export (both files are public by LOCATION and deliberately NOT exported from `aiset_flutter.dart` — the same posture as `aiset_host_basics.dart`, reached from `test/` via `package:aiset_flutter/src/...`); `package:flutter/material.dart` (26-issue `deprecated_member_use` budget + §17 bare-render: the Material chrome is DETECTED, never imported, so a floating surface gets the host `ColorScheme` and `TextTheme` but NOT a `Material` elevation/shape); `AisetEditor`'s own open/closed bits (each owner keeps its `_showing*` flag and drives `visible`) |
| flutter / web default IO | `lib/src/io/` — the browser default behind the existing Export sink / Import reader seams (`proposal_ui_update1.md` §9, round ui-r4a), so a **web** host that wires no seam gets a working built-in for free. `web_io_facade.dart` is a conditional export on `dart.library.js_interop` (`webIoSupported` + `createWebExportSink` / `createWebImportReader`); `web_io_html.dart` is the only file that touches `package:web` + `dart:js_interop` (an in-memory `Blob` + `URL.createObjectURL` + a detached `<a download>` click, and a hidden `<input type="file">` whose `change`/`cancel` answers the file text or the IO-06 cancel); `web_io_stub.dart` answers `webIoSupported = false` on the VM and `UnsupportedError` from both factories; `web_io_binding.dart` holds the decision logic over an injectable `AisetWebIoChannel`, which is what makes that logic VM-testable with a fake channel. Engagement rule (`aiset_editor.dart`): a host-supplied seam always wins, the web default is used only where `webIoSupported` is true, so on desktop/Android with no seam the command stays a disabled §D0 entry — a native dialog needs a plugin and the library owns no host IO. `package:web` is a pub dependency of `aiset_flutter` (BSD-3, same justification and constraint as `aiset_storage_web`); it is bindings, not a plugin, so §9's posture and the renders-bare rule hold. **Verification boundary, stated not implied:** the decision logic is VM-proven (unavailable → `WEB_IO_UNAVAILABLE`, throw → `WEB_DOWNLOAD_FAILED_<type>`, `null` picker → IO-06 cancel, unreadable file → a refusal that propagates), the `package:web` layer is type-check-proven by `dart compile js` of the committed `packages/aiset_flutter/web/compile_smoke.dart` with wrong-arity negative controls, and the REAL browser runtime is UNVERIFIED in this environment (T-122). Status: implemented 2026-12-11. | `webIoSupported`, `createWebExportSink`, `createWebImportReader`, `AisetWebIoChannel`, `webExportSink`, `webImportReader`, `kWebIoUnavailableCode`, `kWebIoDownloadFailureCode` — none of them in the barrel | The barrel export (a host gets the default by supplying NO seam, never by importing this); a file path, a directory or a stored copy (the names it passes are §D1/§D2 LABELS); any claim of a verified browser run |
| `aiset_ai` | Bounded session, tool loop, proposals, approval binding, secret redaction; **the connection API that wires the assistant into the ready UI** (`S:31`) | `AisetAiProvider`, `AisetAiAssistant`, `AisetProposal`, `AisetAiPanel`, assistant connection entry point | Direct storage writes, which are forbidden (`S:21`) |
| `aiset_mcp` | **Deferred** (`S:33`): MCP facade over the existing service, permissions, revisions and codes, to be built only after Python ships one | optional entry point | A second validation path; building it ahead of the baseline |

**The pipeline's two entry points beyond the registered service path.** The
core/service boundary above is normally reached through
`AisetService`, which owns the registration, the cached state, the revision pair
and the storage port. The compatibility spine added two further public entry
points into the same engine, and **both are additive on the text path**: neither changes
an existing member's name or type, and a non-opaque document routed through the registered
service behaves exactly as before — the only new checks in existing methods
(`_reload`, `descriptorSourceOf`, `subscribe`, `loadLkg`) fire only when a host registers
`opaque: true`. (The D4 marker gate described below is a separate, deliberate addition of
policy to the existing write routes.) The two extensions to existing types are an
added optional named parameter, `AisetDocumentRegistration.opaque` (default `false`), and an
added optional capability flag, `AisetStorageCapabilities.supportsOpaque` (default `false`, so
every pre-existing capabilities literal compiles and reads unchanged — pinned by a test).

1. *The source seam* (`editSource`, `validateSource`) — a
   registration-free, storage-free call into the candidate engine. The two
   functions live inside `pipeline/candidate.dart` precisely because that file is
   `part of 'pipeline.dart'`: the same-library reach to the private `_resolveAndValidate`
   and the private `CandidateOutcome` constructor is what makes them reuse the one
   engine instead of duplicating it, which was the phase's whole requirement (A-P1). Their
   registration is built over the private, never-exported `_SourceSeamStorage` whose every
   read and write throws, so a seam path structurally cannot observe or fake stored bytes; that
   stub is a structural guarantee and a future-change tripwire, not
   a behavior a test distinguishes today.
2. *The opaque byte port* (`AisetOpaqueStorage`) — a second interface an
   adapter implements **alongside** `AisetStorage` and advertises through the
   `supportsOpaque` capability flag. Two adapters ship it: `AisetMemoryOpaqueStorage`
   (a separate class, so `AisetMemoryStorage` is unchanged) and the
   `aiset_storage_io` native file adapter (both interfaces on one class, so the byte path
   shares the same lock, quota and durability helpers and simply runs no codec).
   Widening `AisetStorage` itself was rejected: it would edit every implementer of
   the port — the six shipped adapter classes (native file, both Web stores, the host
   bridge, the two remote profiles) plus core's `AisetMemoryStorage`, its new opaque
   sibling and the seam's own stub — for a capability no text adapter needs.

`README.md` documents both from the host's side; the invariants that make them safe are
§3.3 items 7–9.

Autonomy boundaries. `aiset_core` is independently executable as a Dart library and is the only package that
must compile without Flutter. Each storage adapter, the remote profiles, the AI packages and MCP are separately
deployable optional dependencies: an application that does not install them MUST still get a working editor
(`S:16`, LIB-02). `packages/aiset_functional` is a test-only boundary: a dev-only aggregator (no lib/,
`publish_to: none`) whose dev_dependencies reach all five implementation packages. This exists because
cross-adapter invariants (CAS integrity, capability honesty, durability ordering) cannot be tested
from inside any single adapter package without violating the dependency direction — production
packages still depend only inward toward core.

For the AI layer this is two-sided: it is optional to install, yet when it is installed the
assistant is connected and rendered by library code, not reassembled by the host or an example (`S:31`,
AI-05, AI-06).

**Theming posture (`S:17`, `S:48.1`, round ui-r5).** `AisetPaint.of(context)`
(`widgets/theme_resolve.dart`, ruling R5) resolves the six scheme-fed COLOR roles —
text, secondary text, error, accent, border, disabled — live from
`Theme.of(context).colorScheme`, so a host that installs its own `ThemeData`
recolors the editor **for free**, with no registration step and no `AisetTheme` object to
build. Everything else stays the library's: the text SHAPES (size/weight/family), spacing,
radii, density and motion come from the `AisetTheme` extension facets, because
`AisetPaint` reads color from the scheme and shape from the extension on purpose, and the
two documented color exceptions — `revealHighlight` (the secret-reveal flash) and
`pageBackground` (the shell page fill) — deliberately stay on the extension so the
amendment-47 token layer keeps control of them. `AisetTheme.fromColorScheme`
/`fromThemeData` (round ui-r5) build a library theme FROM a host theme — the exact
inverse of `toColorScheme()` for the seven roles that projection publishes, pinned as
a round-trip law for `defaultLight` and `defaultDark`; `revealHighlight` keeps its
brightness-selected shipped default instead of being guessed from a container role, and the
other five facets stay at their documented fallbacks because a `ColorScheme` carries no
font, geometry, density or motion. The factory changes no painted pixel: widgets keep
reading the ambient scheme through `AisetPaint`. The library never installs a theme on a
host; a bare tree gets the shipped tokens through `withFallbackTheme`.
Two `SPEC_.md` entries frame this narrowing and are marked **PROVISIONAL** — coordinator
decisions of 2026-12-10 that the user has NOT yet ratified, so neither takes precedence
over the baseline: *"Host Material theme governs color and typography, not the library's own
surface shape"* and *"UI chrome: the toolbar command run may re-flow onto more than one
row"* (and the §20 obligation the seam's keyboard wall satisfies is a third such
entry, *"UI chrome: keyboard operability of a transient presented surface"*). The fourth
relevant entry, *"AisetTheme constructed from a host ColorScheme or ThemeData"*, is NOT
provisional: it is the user's instruction of 2026-12-09 and is implemented.

**Presentation posture (`S:17`).** The seam uses Material only where the
host already offers it and DETECTS rather than imports it (`hasMaterialChrome` probes the
`MaterialLocalizations` delegate TYPE through `Localizations`), so the bare path
still renders and the package's `deprecated_member_use` budget stays at 26.
The accepted consequence, recorded in `chrome_presentation.dart`'s own doc: a floating
surface gets the host's `Navigator`, the host's `Theme` (every role in its body
still resolves through `AisetPaint`) and a real modal barrier, but NOT a `Material`
widget's elevation or shape — the same trade ui-r1b made for its copy glyph, and the direct
cause of the provisional §48.1 narrowing above.

Within `aiset_flutter`, three boundaries are drawn by *visibility*, not by
directory: the barrel `lib/aiset_flutter.dart` is the public-API gate, and a file
that is public by LOCATION yet deliberately absent from it is not part of the contract a
host consumes — the code's own words are "reached from `test/` through
`package:aiset_flutter/src/...` and by no external host". The precedent is
`aiset_host_basics.dart`; the chrome presentation seam (`chrome_presentation.dart`),
the help bubble (`chrome_tooltip.dart`) and the web default IO (`lib/src/io/`) keep that
posture, which is what lets them use `Overlay`/route machinery, or a browser API, without
freezing a published contract. §4 lists the entry points a host may actually call.

Extension points, all registry-based and reachable only from trusted Dart code (`S:23`): descriptor and data
contributions, custom editors and helpers, semantic validators, resolvers, storage adapters, AI providers.
Nothing is registered by data arriving from a server (`S:18`).

## 3. Data structures and data flows

### 3.1 Principal representations

- **JSON5 CST** — a `Document` owning the original text plus object, array, scalar and template nodes, with
  member and item records carrying leading, mid and trailing comment lists, the C6 gap slots
  (`MemberNode.keyTrivia`, `MemberNode.separatorTrivia`, `ItemNode.separatorTrivia` and the container
  `beforeClose`), and comma position. Ownership is a role annotation (`CommentRole`) rather than per-role
  lists; see `docs/grammars.md` §4.3. Every node keeps
  source offsets. Offsets are maintained in both UTF-8 byte and UTF-16 code-unit space so a splice and an error
  position stay correct across emoji and surrogate pairs (`S:3`).
- **Compiled descriptor** — envelope metadata plus a node tree: type, constraints, default, enum, const,
  children map, key pattern or key enum, id field, env policy, secret, read-only, apply, validators, helper,
  hooks, ui, description, title. Carries `revision` (hash of descriptor source) and the recognized
  `x_aiset_flutter` extension keyed by data JSON Pointer (`S:5`).
- **Four value views** — stored source text and CST; effective tree plus provenance map; active snapshot (what
  the application applied); draft (ordered staged operations plus editing buffers). Six distinct leaf states:
  absent, explicit null, false, zero, empty string, default (`S:2`, DAT-01).
- **Operations** — `set`, `add`, `remove`, `move`, `rename`, `drop` with JSON Pointer paths and `valueText` held
  as JSON5 source text, so a placeholder or a number format survives a round trip (`S:8`).
- **Identity** — stable node identity for bindings and subform targets, derived from the descriptor `id` field,
  the pointer, and a session-local token for newly created items. A bare array index is never identity
  (`S:17`, `S:18`).
- **Issues** — path, rule or code, severity, message, optional line and column. Errors carry one of the 18
  stable codes shared by exceptions and transport envelopes (`S:26`).
- **Capabilities** — per node: edit, add, remove, reorder, add-child, remove-child, key options, key pattern,
  unsupported reason. Per adapter (`AisetStorageCapabilities`, verified against the
  class): mode, persistent, conditional write, cross-context concurrency, source
  preservation, backup, history, load-LKG, change notifications, validation authority,
  `supportsOpaque` — whether the adapter also implements the byte port — and a value-free
  limitation `note` (`S:11`, `S:15`). `validationAuthority` does NOT discriminate an opaque store:
  the memory and native-file text adapters already declare `none`, so `supportsOpaque`
  is the only honest flag.
- **Stored document vs opaque document** — `AisetStoredDocument` carries
  `sourceText` (a String the pipeline parses); `AisetOpaqueDocument`
  is its sibling and carries `bytes` (`List<int>`), the revision computed by the same
  `sourceRevisionOfBytes`, the per-load `loadedFrom` token and permitted metadata.
  Bytes in, bytes out, never decoded: the type has no text field on
  purpose, because arbitrary (e.g. encrypted) bytes cannot be carried losslessly
  in a Dart `String` and any conversion would itself be the parse A-P6 forbids.
  Both carry a `sha256:`-prefixed revision over the stored bytes — the text document's
  comes from `sourceRevisionOfText` (the UTF-8 bytes of its text), the opaque one from
  `sourceRevisionOfBytes` — so the two agree for the same bytes and one host-side
  CAS loop serves a text document and an opaque vault alike
  (`spec_aiset_extensions.md` A-P6).

**User-facing text.** Two independent channels, deliberately not merged (`S:40`, `S:41`):
library chrome — labels, buttons, hints, errors, confirmations — comes from the package's ARB
resources; today only the English resource (`app_en.arb`) ships, with the Chinese (Simplified),
Cantonese and Russian resources planned post-V1.0.0; element descriptions come from the
descriptor, either as a string used as a translation key or as a language-tagged object,
optionally translated by a host-supplied translator. Locale selection is host parameter, then platform,
then English, with a reported fallback rather than a silent one.

### 3.2 Where data comes from and goes

| Flow | Input origin | Transformation | Durable output | Consumers |
|---|---|---|---|---|
| Initial load | Bootstrap parameters select an adapter; the adapter returns source text plus revision | parse → resolve → validate → build snapshots | none | Host, editor |
| Edit | User gesture or AI proposal | binding command → staged operation in the draft | none until Apply | Editor, validation |
| Apply | Draft plus expected revision pair | the full pipeline of `S:8`. The authorization stage of `set`, `add` and `rename` additionally asks the D4 marker question of every object-key NAME the operation creates: `_refuseCreatedMarkerKeys` walks the submitted container (so a marker nested one level down is caught) and `_refuseRedactionMarker` refuses the leaf, as an `operation` veto naming the position and never a value (SEC-01). A name the document already holds is a value overwrite, not a creation, and is allowed — the repair route for a host's legacy row | one write through the selected adapter | Storage, audit, subscribers, host application handler |
| Remote read and write | Backend API | envelope mapping; for `document_api` the candidate is built and validated locally; each route reads the answer under the caller's own byte bound (`RemoteRequest.maxResponseBytes` ← `Limits.maxFileSize` for the raw document route, `Limits.maxBodySize` for the envelope routes), enforced mid-stream by `BoundedBodyRead`, so a chunked response of unknown length cannot exhaust memory: the breach stops the read and answers the value-free `RemoteResponse.failed(kRemoteResponseTooLarge)` — a failed round trip with `transportCompleted: false`, no fabricated status and no response content, which the profiles map to UNCERTAIN on a write (re-read, never auto-repeat) and `STORAGE_ERROR` on a read (never absence) | backend storage | Same session contract as local |
| Export | Current saved version | secret policy applied; no reformatting | delivered to the sink the editor resolves: your `AisetExportSink`, or on a web build with no seam the browser default of `lib/src/io/` (a `Blob` + object URL + a `<a download>` click — the platform picks the destination; no path is ever resolved or stored) | User |
| Import | The JSON5 copy a reader answers with — your `AisetImportSourceReader`, or on a web build with no seam the browser file picker behind `lib/src/io/` (a `null` answer is the IO-06 cancel, an unreadable file throws so the panel paints a refusal, never a fabricated cancel) | size and encoding → parse → version → validate → the optional policy stage (`unknownNodes` drop/keep, `fillMissing`) → dry-run diff review → confirm | revision-checked commit via the current adapter. The dry run answers an `AisetImportReview` token (the reviewed source+descriptor revision pair, plus the incoming and candidate digests, the option set and the `policyDigest` of the policy inputs — never a configured value); the panel replays it on the confirmed commit and the CAS `expected` binds to the **reviewed** pair, so a base move between preview and commit is `REVISION_CONFLICT` and never a silent overwrite, and a confirmation under a policy the preview did not review is refused `BAD_REQUEST`. `ImportMode.merge` combines by the amendment-49 rules and retains an omitted key; `ImportMode.replaceDocument` stores the validated incoming source verbatim — its comments, placeholders and CRLF — and removes what it omits, under the same permission, §12 boundary (`secret` / `read_only` / `const`), probe and CAS checks, plus the D4 marker gate at the same commit-only site — `_firstNewMarkerKey` reports the outermost reserved key NAME the merged or replaced candidate CREATES and stores nothing; a marker the stored document already holds is treated as a value overwrite or a removal, i.e. it stays repairable (finding R5-01). A `drop` reports `droppedUndeclared`, a `keep` reports `keptUndeclared`, a fill reports `filledFromHost` and `filledFromDefault` — pointers only, all four empty on the default path | Same as Apply, plus the host probe and audit surfaces |
| Live adoption (4f) | An external `ChangeEvent` (service-filtered for secrets, SEC-01) | `microtask` → controller `reload()`; self-echo dropped by the dirty check and revision guard | none — read-only reread | Every open editor bound to the same document, no Reload tap |
| Audit failure diagnostic | A host audit sink that throws while the service delivers a post-commit event | the exception is contained at the one delivery boundary — the durable write result, the application state and the subscription delivery are untouched — and the event **name** plus the raw exception object go to the optional `AuditSinkFailureListener` (`onAuditSinkFailure`) | none | The host's own logging; the diagnostic is never routed back to the failing sink, and keeping it free of configuration values is the host's obligation |
| Raw-source save (ui-r3) | The text the user typed into the raw **Source** panel (`source-edit`, refused with a localized guard while a draft is staged) | `Validate` = `importDocument(mode: ImportMode.replaceDocument, dryRun: true)`, whose `AisetImportReview` token the editor HOLDS (dropped on every keystroke); `Save` replays that held token — never a fresh preview | the same `importDocument` commit site as an Import (`_commit(` stays 3, no new write path), so the CAS pair, the §12 boundary trio and the probes all apply; a refused save keeps the edited buffer | Storage, audit, subscribers, every open editor |
| Source seam (A-P1) | The descriptor text and the source TEXT the host already holds, plus operations and a principal | the SAME `buildCandidate` / `_resolveAndValidate` engine a registered document runs (`editSource` / `validateSource`, over the private throwing `_SourceSeamStorage`), with no storage call, no registration and no revision bookkeeping | none — the host persists the returned text under its own authority | The host's own preview, review or CLI surface. The result is UN-PROJECTED, so a host that shows it to a client must project it first |
| Opaque byte read and write (A-P6) | A whole byte blob handed to `AisetService.writeOpaque`, or read back from `readOpaque` | NOTHING: no codec, no decode, no parse, no descriptor validation, no projection. The adapter enforces `Limits.maxFileSize` before any byte lands (both stores check a write; the io adapter also checks an over-limit `readBytes`, mirroring its text `read`), and the revision protocol is the text port's | one byte-exact conditional write through the adapter's byte port | The host's vault/cipher layer, which owns any envelope-shape check — the reference model splits that check into the host layer precisely because A-P6 forbids aiset from parsing (extensions document D3); the service audits `opaque_write` with the outcome and the byte COUNT only, never the bytes |
| Doctor | Current document plus descriptor | report; explicitly enabled repair classes produce operations | only if the repaired candidate is valid | User, host |
| AI loop | Provider stream | tool calls limited to read, validate, stage | none — staging only | Proposal review UI, then Apply |

### 3.3 Invariants that cross boundaries

1. Only the service pipeline writes. Widgets, AI tools, extensions and the Config wrapper have no write path
   around it (`S:14`, `S:21`). The one write that does not run the JSON5 candidate pipeline is the
   opaque whole-blob replacement (item 7): it is an `AisetService` method gated on
   `write` and conditional on the revision, but it calls
   `AisetOpaqueStorage.compareAndSwapBytes` on the adapter directly — it takes neither
   `_commit` nor the service's `_awaitWrite` serialization, because the body must not
   enter the pipeline at all. Concurrency safety therefore comes entirely from the
   adapter's own CAS (for io, the cross-process sidecar lock). The initial opaque create is
   deliberately NOT service-wrapped in this phase — it is the host's
   `AisetOpaqueStorage.createIfAbsentBytes`, the same create-if-absent contract `S:11` states
   for the text port.
2. A rejected, failed or dry-run operation leaves the source byte-for-byte identical (`S:3`).
3. Every write is conditional on the source and descriptor revision pair (`S:8`).
4. Secrets are absent from effective payloads sent to clients, from the search index, from events to
   unpermitted principals, from the default export, and from every AI surface (`S:6`, `S:21`, SEC-01).
5. Presentation reads bindings and never reads storage; commands it emits are re-checked by the service
   (`S:17`, HUI-09).
6. An adapter reports only the guarantees it can honor; a missing capability is surfaced, not
   emulated (`S:11`).
7. **Opaque bytes are never parsed.** Every parse-implying surface on `AisetService` refuses an
   opaque registration with `UNSUPPORTED_CAPABILITY`: the `_reload` choke point covers the whole
   family at once (load, reread, get, getTree, applyOperations, validateOperations, setValue,
   validateValue, validateDocumentSource, importDocument, exportDocument, doctor, confirmApplied,
   revisionPair) and the three surfaces that read the registration without `_reload` —
   `descriptorSourceOf`, `subscribe`, `loadLkg` — gate explicitly. The invariant is ALSO enforced
   one layer DOWN, at the engine's own doors (`candidate.dart`: `buildCandidate`,
   `_resolveAndValidate`, `validateResolved`), so a public call that bypasses `AisetService`
   cannot parse an opaque registration either. All seven refusal sites (4 service + 3 engine) share ONE
   private helper of the `pipeline.dart` library (`_refuseOpaqueRegistration`;
   the service's `_refuseOpaque` forwards to it), so the refusal text is single-sourced.
8. **Redaction is refusal, not a redacted view.** `AisetSnapshot.sourceText` THROWS
   `SECRET_ACCESS_DENIED` when `rawSourceVisible` is false; there is no redacted-string surface
   anywhere in the library, and the `REDACTED` literal exists only as the private
   `_redactionMarker` used to REJECT input on write paths (`authorization.dart`). Proof is by
   surface, not by grep: the marker appears in no read/view/export path and is not exported.
9. **Shared gates: new surfaces inherit.** A new write or read-body route MUST run through the shared
   gates (`_applyAuthorized`, `_reload`, `_require`, plus the per-policy gates `_refuseRedactionMarker`,
   `_firstReadOnlyChange`, `_firstConstDeletion`, `_firstNewMarkerKey`); a door that does not
   call them silently exempts itself. Four instances of the pattern are on
   record — most recently BT-01 (2026-12-17, the opaque gate was service-level only while
   the exported engine entries parsed opaque registrations; closed at the engine doors): R-P1-01 (2026-12-01, Import skipped the `read_only` gate), SEC-01 R2-01/02/03
   (2026-11-14, `confirmApplied`, a secret ROOT node and the bootstrap `recoveredFromLkg`
   snapshot each skipped the shared authorization), R5-01 (2026-12-16, Import skipped the D4
   marker gate).

## 4. Runtime object model (entry points)

```text
AisetService
  register(AisetDocumentRegistration) -> void
  listDocuments / load / reread / loadLkg / get / getTree
  validateValue / validateDocumentSource / validateOperations / applyOperations
  doctor / subscribe / descriptorSourceOf / exportDocument / importDocument /
  confirmApplied
    importDocument(documentId, sourceText, {required principal,
        mode: ImportMode.merge | ImportMode.replaceDocument,   // default merge
        review: AisetImportReview?,                            // the token from the dry run
        unknownNodes: ImportUnknownNodes.reject | .drop | .keep,   // default reject
        fillMissing: Map<String, String>?,       // JSON Pointer -> JSON5 value text; default null
        dryRun, preference, arrayMode, loadPreference, preserveLocalSecrets})
      -> AisetImportResult (.review on the preview and on the commit;
         .droppedUndeclared / .keptUndeclared / .filledFromHost / .filledFromDefault
         pointer lists, empty on the default path)
  AisetService({…, onAuditSinkFailure: AuditSinkFailureListener?})
    readOpaque(documentId, {required principal}) -> AisetOpaqueDocument
      // opaque documents only (A-P6); gated on readSource; every parse-implying
      // surface above refuses an opaque registration with UNSUPPORTED_CAPABILITY
    writeOpaque(documentId, {required bytes, required expectedRevision,
        required principal}) -> AisetCommitResult
      // the ONLY write an opaque document has; gated on write; routed through
      // AisetOpaqueStorage.compareAndSwapBytes on the adapter, so the
      // `grep -c '_commit(' service.dart == 3` gate is unchanged
editSource({required descriptorSource, required source, required operations,
    required principal, typedefSources, fragments, layers, resolver,
    limits = Limits.defaultProfile, documentId = kSourceSeamOrigin}) -> CandidateOutcome
validateSource({required descriptorSource, required source, required principal,
    typedefSources, fragments, layers, resolver, limits, documentId}) -> AisetIssueList
  // the A-P1 source seam: the same engine with no storage and no registration,
  // gated on validate; the returned text is UN-PROJECTED
AisetOpaqueStorage / AisetOpaqueDocument / AisetMemoryOpaqueStorage
  // the byte port (readBytes / compareAndSwapBytes / createIfAbsentBytes),
  // advertised by AisetStorageCapabilities.supportsOpaque; memory + io ship it
kOpaquePlaceholderDescriptor   // the descriptor an opaque registration carries
kSourceSeamOrigin              // the default origin label of the source seam
runAisetBootstrap(AisetBootstrap) -> AisetBootstrapResult (.session -> AisetBootstrapSession)
  AisetBootstrap({…, onAuditSinkFailure}) — the same optional audit-failure hook: it
  configures the service the bootstrap CONSTRUCTS, and guards the bootstrap's own audit
  record; a host that passes an existing `service:` configures the
  hook on that service itself
AisetBootstrapSession   the service + registration + principal + initial snapshot,
                        plus reread(); the per-load view the controller starts on
AisetEditorController   stageOperations / getPendingOperations / validatePending / applyPending /
                        revert / reload / expandAll / collapseAll /
                        showAbsent / valuesAsText / search / revealPath
AisetSubformSession     PLANNED (stage 5), not built: target / field / validate / buildPatch /
                        accept / cancel / dispose
Assistant connection    PLANNED (stage 6, `S:31`): one library call or bootstrap parameter per
                        controller or session attaches a provider and assistant, and the ready UI
                        then surfaces it. Per-instance, never a process-wide singleton.
```

`AuditSinkFailureListener` is `void Function(String event, Object error)`, exported from
`package:aiset_core/aiset_core.dart`: the audit-delivery boundary hands it the event
**name** and the exception object, never the audit payload, and never back
into the sink that threw. Keeping the reported diagnostic free of configuration values is
the host's responsibility.

`SPEC.md` `S:14` names the high-level contract `openSession(documentId, principal)` /
`session.load()` / `AisetEditorController(session)` and lists a `rollback` operation; it also
states the names "may be refined at API review; semantics are mandatory." The refined names
actually shipped are `runAisetBootstrap` + `AisetBootstrapSession` (the session carries the
service, registration, principal and initial snapshot), with the service's read path
`load` / `reread`. The `rollback` of `S:14` is the destructive backup-slot restore
that `aiset_storage_io` exposes as `restoreBackup` on the adapter's
`AisetBackupChain`; there is NO service-level `rollback` command, and routing one through the
write gate is the deferred `4e-core-rollback` slice (a third `_commit` site, needs explicit approval).

Ownership: the service owns adapters and registries; a bootstrap session owns the
registration and principal pairing; the controller owns the draft; a
subform session (planned) would own an isolated child draft. Disposal rules and the host-versus-internal controller ownership
split are normative in `S:14` and `S:18`.

## 5. Platform and toolchain constraints (verified 2026-11-10)

This table describes **one development environment**, not a requirement on a contributor's machine and
not the product's platform support matrix, which is `SPEC.md` amendment 25. It is recorded because it bounds
what the team here may honestly claim as verified. Nothing in the build or test path may depend on
the tooling named below (`SPEC_.md` 37).

| Capability | State in this container | Architectural consequence |
|---|---|---|
| Flutter 3.47.9 stable, Dart 3.13.7 | available | SDK floor for all packages |
| `flutter test` on the VM | available | Primary gate for core and widget tests |
| Android SDK 36, build-tools 36.0.0, an adb-managed AVD, adb, JDK 21 | available | Mobile target; the `native_file` adapter is verified on device, including its `app_storage` flavor (`S:10`) under the app's own files directory |
| pub.dev and pub storage | reachable | Third-party packages may be fetched |
| Chrome, `--platform chrome` | absent | Web checks are compile-level here; browser runtime goes through the Playwright container only |
| Linux desktop toolchain (clang, cmake, ninja, pkg-config) | absent, no sudo | Linux desktop build and run cannot be verified; `native_file` is verified on the Dart VM and Android instead |
| iOS, macOS, Windows toolchains | absent | Not verifiable in this environment; residual risk in `ROADMAP.md` §6 |
| Playwright MCP browser container | configured | The only sanctioned Flutter Web runtime check |
| Live OpenAI-compatible endpoint | available, no authorization | Opt-in AI suite can run for real (AI-01, AI-05). Address and model are local-space data: they live in the git-ignored `.env` and are referenced by variable name only (`S:36`) |
| Verification scope agreed 2026-11-10 | Web and Android | "Verified" claims are limited to these two platforms until further toolchains exist |
| Python 3, ripgrep, jq, sqlite3 | available | Corpus generation from the baseline and fixture diffing |
| Git write access to the upstream repo | none; anonymous read only | Upstream is a fixed reference; parity data is vendored into `fixtures/` |

## 6. Python baseline: behavior index (not a target layout)

Read-only reference used to generate the compatibility corpus, verified against the pinned commit.
**This section is not a porting plan.** §1 and §2 are the only target structure. There is no expectation
that a Python module becomes a Dart file, package or class, and no line below authorizes copying a
Python internal design (`S:30`).

Each row names behavior that a fixture may pin, per `SPEC.md` amendments 24, 30 and 32, and is worth
consulting for tier 1 and tier 2 logic. Line counts belong to the baseline files and indicate only how
much behavior each area covers. Expectations come from **executing** the baseline, not from its prose.

| Python module | Lines | Observable behavior to pin | Corpus area (amendment 24) |
|---|---|---|---|
| `src/aiset/jsonsrc.py` | 1217 | JSON5 acceptance, rejection and values; comment ownership; byte-exact source text produced by each splice | parser; operation to resulting source text |
| `src/aiset/descriptor.py` | 1216 | Grammar acceptance and rejection, type and constraint semantics, defaults, unknown-metadata reporting | descriptor issues, types, defaults, unknown metadata |
| `src/aiset/validator.py` | 444 | Validation outcomes, `Limits`, exact-integer boundary, forbidden regex features | descriptor; authorization and error codes |
| `src/aiset/resolver.py` | 374 | Placeholder resolution, precedence chain, conversion, provenance | resolver precedence and conversion |
| `src/aiset/service.py` | 1736 | Pipeline outcomes, authorization, operation semantics, atomic batches, subscriptions | authorization and error codes; trees and atomic batches |
| `src/aiset/store.py` | 384 | Persistence guarantees: atomic replace, lock behavior, backup rotation, conflicted copy, LKG | LKG, backup and application behavior |
| `src/aiset/tree.py` | 462 | Source and effective tree shape, per-node capability reporting | source and effective trees |
| `src/aiset/doctor.py` | 595 | Report content, the three repair classes, skipped reasons | doctor reports and repairs |
| `src/aiset/merge.py` | 60 | Base-or-update preferred merge result, input immutability | merge base and update behavior |
| `src/aiset/pointer.py` | 110 | Pointer parse, escape, resolve, append marker | JSON Pointer and mount edge cases |
| `src/aiset/config_obj.py` | 284 | Host-facing read and write semantics, mount resolution and placement | resolver; merge |
| `src/aiset/errors.py` | 190 | The 18 stable codes and their HTTP mapping | authorization and error codes |
| `src/aiset/httpd.py`, `asgi.py` | 451, 207 | The HTTP contract a Dart client must satisfy against a real backend | remote interop, stage 7 |
| `src/aiset/cli.py` | 316 | Descriptor validation exit behavior and diagnostics | descriptor issues |
| `src/aiset/assets/*` | — | Evidence of which editor **capabilities** exist, not of their appearance or structure. The generated JS and CSS are **not** a source to translate and not a visual target: the Flutter editor is built from `S:15` and `S:16` with native widgets, the Flutter way (`S:32` tier 3) | editor feature checklist, manual verification |
| `demo2/agent.py` | 500 | Tool loop semantics, bounded content, the four tool contracts | AI tool contracts |
| `tests/` | 406 test functions in 12 modules | Regression evidence for every area above | `fixtures/python_compat` |

HTTP routes to satisfy client-side in `aiset_remote` — this is genuine interop and MUST match the
backend: `GET /descriptor`, `GET /tree`, `GET /documents`, `POST /validate`, `POST /document/doctor`,
`POST /document/validate`, `POST /operations`, `POST /operations/validate`, `POST /env`, `POST /load`,
`POST /load/lkg`, `POST /descriptor/validate`, plus `GET {base}/health` and `/assets/` static serving, with
`base` defaulting to `/api/settings`.

Python capabilities that do **not** exist upstream and MUST NOT be presented as parity — verified in the
baseline README and `SPEC_service.md` §11: the MCP adapter, and the descriptor lifecycle-hook dispatcher. Hook
grammar is accepted; binding execution returns `UNSUPPORTED_CAPABILITY`.

Where a Dart-native mechanism differs beneath the observable surface — CST node representation, isolate and
async concurrency, file locking strategy, widget and controller architecture, test framework — the
Dart-native design wins; only the pinned behavior above has to match (`S:30`).
