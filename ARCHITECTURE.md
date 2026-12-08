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
`d4adb45cff867811e69c7439f22a9df93b0d01a9` (2026-11-11, "regression fix") — the commit the
compatibility corpus is generated against and `fixtures/BASELINE` records. The first batch of upstream
defect reports (A1–A21 + F1) was implemented by the Python team between `cbb74c7` and this
commit; the corpus divergences that closed as a result are listed in
`proposal_stage2_core_pipeline.md`.
Requirements source: `SPEC.md`; amendments are cited below as `S:n`. Two approved amendments
are pending the next consolidation in the `SPEC_.md` overlay (the optional import
policies, `proposal_2.md`); they are cited as `SPEC_.md`.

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
                                  localization, standalone shell.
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

## 2. Logical component structure

Dependency direction is strictly inward: UI and adapters depend on core; core depends on nothing but
the Dart SDK (`S:1`, LIB-03).

These boundaries come from Dart and Flutter idioms and from real platform capability differences — pure
Dart core, widget layer, per-platform storage adapters, remote profiles — and NOT from the Python module
list. The Python project is a source of required behavior, not of structure (`S:30`).

| Boundary | Responsibility it encapsulates | Public surface | Must not know |
|---|---|---|---|
| core / json5 | Lossless JSON5 CST, byte-accurate splices, comment ownership, placeholder nodes. Status: implemented, corpus-verified against the baseline (1126-case generated corpus) | `parse`, `Json5Document.find` / `findParent` / `paths`, `applySet`, `applyAdd`, `applyRemove`, `applyMove`, `applyRename` | Flutter, files, HTTP |
| core / descriptor | Compile envelope 1.0 plus `x_aiset_flutter`, typedefs, fragments, structural rules, diagnostics; resolve the two `description`/`title` forms with the stable `key` and open-standard tag lookup (`S:41`, `S:43`, `S:46`). Status: implemented 2026-11-13 | `compileDescriptor`, `validateDescriptor`, `nodeAt`, `descriptorRevision`, description resolution | Storage, rendering |
| core / resolver | `${VAR}` single-pass resolution, precedence chain, conversion, provenance. Status: implemented 2026-11-13 | `resolveValue`, `buildEffective`, injected `Resolver` sources | Process environment, secret stores |
| core / validator | Type, constraint, limit, union and dynamic-key checks; the accepted regex dialect and bounded-integer policy of `docs/grammars.md`; structured issues. Status: implemented 2026-11-13 | `validateValue`, `validateDocument`, `Limits` | Presentation |
| core / service + bootstrap | The one write path: authorize → revisions → candidate → resolve → validate → preserve → probe → recheck → commit → apply → audit (`S:8`), plus `AisetBootstrap` source selection deciding parameters before any storage call, seeding only on confirmed absence, honest LKG and first-run-blocked outcomes (`S:11`, A45). Import is the `SPEC.md` §12 surface: `importDocument` takes a `mode:` and a `review:` token; a dry run answers an `AisetImportReview` (the reviewed source/descriptor revision pair, the incoming and candidate digests, the option set) and the confirmed commit binds its CAS `expected` to that **reviewed** pair, so a base move between preview and commit is `REVISION_CONFLICT` and writes nothing. Before the commit the same path enforces the §12 boundary trio — `read_only` (`_firstReadOnlyChange`), `const` (`_firstConstDeletion` for the deletion direction; a const *value* change is refused by the ordinary candidate validation) and `secret` (`_firstSecretWrite` / `_firstSecretDeletion`) — and the host pre-commit probe (`_runProbes`) runs for a `replaceDocument` commit; merge stays probe-free for backward compatibility with the pre-existing headless merge callers (`DECISION(import-probe-parity)`). `preserveLocalSecrets: true` with `ImportMode.replaceDocument` is refused `BAD_REQUEST`, never silently ignored. Two further OPTIONAL parameters carry `SPEC_.md`'s import policies: `unknownNodes` (`ImportUnknownNodes` — `reject` the default, or `drop` / `keep` a node the descriptor does not declare) and `fillMissing` (a host map of JSON Pointer → JSON5 value text that CREATES declared nodes the candidate omits — never overriding a held value, a refused call writing nothing). With neither passed the call is byte-identical to the shipped one, including the empty-by-default pointer report lists on `AisetImportResult`. Neither policy crosses the boundary trio: a merged `drop` that would remove a stored position governed as `read_only`, or as `secret` without `editSecret`, is refused, and a `fill` into `read_only`/`const` is `FORBIDDEN`, into `secret` without `editSecret` `SECRET_ACCESS_DENIED`; every report is pointer-only (SEC-01). The policy inputs — including whether `fillMissing` was supplied at all — are digested into `AisetImportReview.policyDigest`, so a confirmation under a different policy is refused `BAD_REQUEST` with nothing written. An audit-sink exception is contained at the delivery boundary and reported to the optional `onAuditSinkFailure` hook, never routed back to the failing sink. **Documented, unresolved tension:** `SPEC.md` §12 phrases whole-document replacement as the import default, while the shipped default is `ImportMode.merge` (replacement is opt-in through `mode:`); which way V1.0.0 ships is a user decision recorded in `proposal_1.md`, not a choice this document or an agent may make. Status: implemented 2026-11-13; the §12 import gates, the review binding, the replacement mode and the audit diagnostic hook 2026-12-01 (`proposal_1.md`); the optional import policies and their review binding 2026-12-03 (`proposal_2.md`) | `AisetService`, `AisetDocumentRegistration`, `runAisetBootstrap` / `AisetBootstrapSession` (the `S:14` session contract, refined names), operations, doctor, subscribe, `ImportMode`, `ImportUnknownNodes`, `AisetImportReview`, `AisetImportPolicyDigest`, `AuditSinkFailureListener`. The `S:14` `rollback` operation is the adapter-level `restoreBackup` on the io package's `AisetBackupChain`; no service-level rollback command exists (the deferred `4e-core-rollback` slice) | Transport details, widgets |
| core / storage port | Abstract adapter contract plus capability flags (`S:10`, `S:11`). Status: implemented — four members: capabilities, read, compareAndSwap, createIfAbsent (ratified decision A) | `AisetStorage`, `AisetStorageCapabilities`, `AisetCommitStatus` incl. `alreadyExists` | Concrete backends |
| `aiset_storage_io` | Native-file adapter: sidecar lock, atomic replace, backup `.back` chain (depth 5), LKG, conflicted copies, create-if-absent, and a pure-Dart FFI durability seam (ordered `syncFile`→rename→`syncDirectory`, honestly reported modes; TODO T-50/T-51 open). Status: implemented 2026-11-13 | the `local`/`native_file` adapter; `app_storage` (`S:10`) is this same adapter pointed at a private app directory, not a separate class — see `docs/integration.md` | Descriptor semantics |
| `aiset_storage_web` | `web_local_storage` (honest: no conditional write, no cross-context claim; explicit single-writer opt-in gate) and `web_indexed_db` (single-transaction CAS; both claims true), quota/availability outcome classes, envelope codec. Status: implemented 2026-11-13 (fakes on VM; `dart compile js` proof for the real bindings) | same port | Cross-tab promises it cannot keep |
| `aiset_remote` | HTTP clients for `aiset_service` and `document_api` profiles over an injectable transport: full 18-code envelope codec, timeout→uncertain on writes, A45 create-if-absent surfaced honestly as `UNSUPPORTED_CAPABILITY`. The response byte budget (`RemoteRequest.maxResponseBytes`) is enforced WHILE streaming by the transport (`BoundedBodyRead`) and is the CALLER's policy, not the transport's (`DECISION(response-budget)`): the two profiles pass their own `Limits` bound, and a transport that cannot honor it says so by ignoring it. Status: implemented 2026-11-13 (fake transports; live-server parity is stage 7); bounded response reading 2026-12-01 (`proposal_1.md` item 4) | same port plus profile config | Server-side file paths |
| `aiset_storage_host` | Bridge over a host-provided `AisetHostStorage` object: sealed read/commit/create outcome types keep absent/invalid/unavailable distinct; host capabilities forwarded verbatim (never upgraded); opaque revisions. Status: implemented 2026-11-13 | `AisetHostBridgeStorage` over the host's `AisetHostStorage` | Host storage internals |
| flutter / controller | Editor semantics: snapshots, staged operations, dirty state, validation, conflicts, permissions, search, reveal, commands. The stage-4f live subscription: `_activate()`→`_subscribe()` registers one root-path (`const <String>['']`) listener; on a delivered external event `_onExternalChange` defers via `Future.microtask` to `_adoptExternalChange`, which re-`reload()`s and notifies so an open editor shows another window's commit without a Reload tap (counter `externalRefreshCount`; self-echo filtered by the synchronous dirty check plus the revision guard; best-effort — a failed refresh leaves the last snapshot, per amendment 9; secret changes are filtered out by the service before delivery per SEC-01). The Apply batch boundary (`proposal_1.md` item 2): the submitted batch is copied out of the live draft and `_retireSubmittedBatch` removes **exactly that batch** by operation occurrence **with multiplicity** when the write lands, so an edit staged while a write is in flight survives; an uncertain commit retires nothing and repeats no write, and a refused commit keeps the uncommitted draft. The conflict banner: `_conflictArmedGen` is armed whenever a `REVISION_CONFLICT` is recorded, and the Apply success path clears `_conflict` **only when the counter still matches the value read at entry**, so a concurrent Apply that armed a conflict is not erased by an unrelated successful Apply (single-apply semantics are unchanged). Proposal merge and the subform session are stage 5 / `aiset_ai` surface. Status: implemented 2026-11-15 (stage 3 slices 3a–3d); live subscription 4f 2026-11-28; batch retire and conflict scoping 2026-12-01 (`proposal_1.md`) | `AisetEditorController`, `externalRefreshCount`, `reload()` | Rendering; the not-yet-built `AisetSubformSession` is PLANNED |
| flutter / presentation | Default UI, adaptive layout, theme tokens resolved through `Theme.of(context)` with `AisetTheme` as the fallback for aiset-only semantics; ARB resources for chrome strings; every interactive control publishes its localized hint to the semantics tree — the overlay `Tooltip` presentation on hover/long-press is tracked for the later hint-coverage slice (`TODO(l10n-hints)` in `editor_toolbar.dart` / `editor_rows.dart`) (`S:40`). The stage-4 editor surface now mounts FOUR operation panels — Export (`ExportPanel`), Import (`ImportPanel`), LKG (`LkgPanel`) and Doctor (`aiset_editor.dart`) — all sharing the §D0 inline panel rules; Export and Import are gated on the host **seams** being wired (`AisetExportSink` / `AisetImportSourceReader`, exported from `aiset_flutter.dart`) and otherwise render disabled with the honest §D0 hint. The `proposal_1.md` visual pass shaped the form without a new palette, a new widget library or any change to permissions, masking, staging or persistence: the tree is centered in a `Center` + `ConstrainedBox` column capped at `_kAisetFormMaxWidth` (840 px); each **top-level container** renders a `_SectionHeading` (`section-heading:<path>`, `Semantics(header: true, excludeSemantics: true)`) using the descriptor's own resolved title — the root and bare root-level leaves deliberately get none; a row is two columns at wide widths, where the name column is ONE content-sized shared width — `min(_kAisetNameColumnMaxWidth, widest visible name)`, measured per rendering through the `_AisetRowGrid` inherited scope — and each row absorbs its own depth into the cell (`cell = shared − indent × depth`), so the value/metadata group starts at the same x for every depth instead of shifting by the indent (`local_aiset_bug_report1.md` AISET-2, `local_aiset_bug_report2.md` AISET-10); it falls back to the content-aware `Wrap` flow when the two columns do not fit, a gate that reads the SAME content-sized width. At a compact form width (≤ `_kAisetCompactFormWidth`) the tree pads by `spacing.gutter` rather than `density.rowHorizontal`, and the row hairline is a keyed `row-separator:<path>` box inset to that content column while the row box and the reveal highlight stay full-bleed (AISET-11); closed-set bool and enum nodes render as labeled chip selectors (with a switch-style pair for bool) instead of a raw text field, while every other node keeps its raw input; a `details-technical-toggle` disclosure, collapsed by default and threaded down as `showTechnicalDetails`, hides only the raw key and the type chip and **never** the `chip-required` / `chip-const` / `chip-readonly` / `chip-secret` / `chip-noteditable` / `chip-pending` / `chip-invalid` indicators; the toolbar uses `_ToolbarEmphasis` — Apply changes PRIMARY (its `(N)` staged count is data appended to the chrome label, not an ICU placeholder), Discard SECONDARY (key still `toolbar-revert`), everything else NEUTRAL — and a `toolbar-document` overflow carries the Source and Reload commands under their unchanged `toolbar-source` / `toolbar-reload` keys; every tap affordance (`_TapArea`, `_FlatButton`, `_ToolbarButton`) is a stateful focusable control with its own `FocusNode`, an ENTER/SPACE `_activateOnKey` path and a `paint.accent` focus ring, and a disabled command is not a tab stop. The Import review's order is source → the explicit "Merge into the saved document" action indicator → what changes → what happens to local secrets (`importSecretsOutcome`) → the merge flag rows → the raw candidate **collapsed** behind a Show details toggle → the active array/secret policy recap → the commit button. Slots, decorators, typed bindings and the assistant panel are PLANNED (stage 5). Status: implemented 2026-11-19 (stage 3 vertical slice, coordinator+uitester verified); stage-4 panels 2026-11-19..28; the settings-form layout pass 2026-11-30 (`proposal_1.md` visual rows 1a/1b/2a/2b/3b) | `AisetEditor`, `AisetSettingsPage`, `AisetSettingsApp` | Built-in file/network IO (the export/import are host seams, not library IO); private core shortcuts (`S:16`); the AI layer as a hard dependency (`S:31`); descriptor content in library ARB (`S:41`); a new palette, icon-only controls or a state-management framework in place of the host theme; the not-yet-built `AisetBoundField`/`AisetGeneratedSubform`/`AisetSubformSession` are planned, do NOT treat as current entry points |
| `aiset_ai` | Bounded session, tool loop, proposals, approval binding, secret redaction; **the connection API that wires the assistant into the ready UI** (`S:31`) | `AisetAiProvider`, `AisetAiAssistant`, `AisetProposal`, `AisetAiPanel`, assistant connection entry point | Direct storage writes, which are forbidden (`S:21`) |
| `aiset_mcp` | **Deferred** (`S:33`): MCP facade over the existing service, permissions, revisions and codes, to be built only after Python ships one | optional entry point | A second validation path; building it ahead of the baseline |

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

Extension points, all registry-based and reachable only from trusted Dart code (`S:23`): descriptor and data
contributions, custom editors and helpers, semantic validators, resolvers, storage adapters, AI providers.
Nothing is registered by data arriving from a server (`S:18`).

## 3. Data structures and data flows

### 3.1 Principal representations

- **JSON5 CST** — a `Document` owning the original text plus object, array, scalar and template nodes, with
  member and item records carrying leading, mid and trailing comment lists and comma position. Every node keeps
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
  unsupported reason. Per adapter: persistent, conditional write, cross-context concurrency, source
  preservation, backup, history, load-LKG, change notifications, export access, validation authority
  (`S:11`, `S:15`).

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
| Apply | Draft plus expected revision pair | the full pipeline of `S:8` | one write through the selected adapter | Storage, audit, subscribers, host application handler |
| Remote read and write | Backend API | envelope mapping; for `document_api` the candidate is built and validated locally; each route reads the answer under the caller's own byte bound (`RemoteRequest.maxResponseBytes` ← `Limits.maxFileSize` for the raw document route, `Limits.maxBodySize` for the envelope routes), enforced mid-stream by `BoundedBodyRead`, so a chunked response of unknown length cannot exhaust memory: the breach stops the read and answers the value-free `RemoteResponse.failed(kRemoteResponseTooLarge)` — a failed round trip with `transportCompleted: false`, no fabricated status and no response content, which the profiles map to UNCERTAIN on a write (re-read, never auto-repeat) and `STORAGE_ERROR` on a read (never absence) | backend storage | Same session contract as local |
| Export | Current saved version | secret policy applied; no reformatting | delivered to the host `AisetExportSink` (a file or browser download) | User |
| Import | A host `AisetImportSourceReader` JSON5 copy | size and encoding → parse → version → validate → the optional policy stage (`unknownNodes` drop/keep, `fillMissing`) → dry-run diff review → confirm | revision-checked commit via the current adapter. The dry run answers an `AisetImportReview` token (the reviewed source+descriptor revision pair, plus the incoming and candidate digests, the option set and the `policyDigest` of the policy inputs — never a configured value); the panel replays it on the confirmed commit and the CAS `expected` binds to the **reviewed** pair, so a base move between preview and commit is `REVISION_CONFLICT` and never a silent overwrite, and a confirmation under a policy the preview did not review is refused `BAD_REQUEST`. `ImportMode.merge` combines by the amendment-49 rules and retains an omitted key; `ImportMode.replaceDocument` stores the validated incoming source verbatim — its comments, placeholders and CRLF — and removes what it omits, under the same permission, §12 boundary (`secret` / `read_only` / `const`), probe and CAS checks. A `drop` reports `droppedUndeclared`, a `keep` reports `keptUndeclared`, a fill reports `filledFromHost` and `filledFromDefault` — pointers only, all four empty on the default path | Same as Apply, plus the host probe and audit surfaces |
| Live adoption (4f) | An external `ChangeEvent` (service-filtered for secrets, SEC-01) | `microtask` → controller `reload()`; self-echo dropped by the dirty check and revision guard | none — read-only reread | Every open editor bound to the same document, no Reload tap |
| Audit failure diagnostic | A host audit sink that throws while the service delivers a post-commit event | the exception is contained at the one delivery boundary — the durable write result, the application state and the subscription delivery are untouched — and the event **name** plus the raw exception object go to the optional `AuditSinkFailureListener` (`onAuditSinkFailure`) | none | The host's own logging; the diagnostic is never routed back to the failing sink, and keeping it free of configuration values is the host's obligation |
| Doctor | Current document plus descriptor | report; explicitly enabled repair classes produce operations | only if the repaired candidate is valid | User, host |
| AI loop | Provider stream | tool calls limited to read, validate, stage | none — staging only | Proposal review UI, then Apply |

### 3.3 Invariants that cross boundaries

1. Only the service pipeline writes. Widgets, AI tools, extensions and the Config wrapper have no write path
   around it (`S:14`, `S:21`).
2. A rejected, failed or dry-run operation leaves the source byte-for-byte identical (`S:3`).
3. Every write is conditional on the source and descriptor revision pair (`S:8`).
4. Secrets are absent from effective payloads sent to clients, from the search index, from events to
   unpermitted principals, from the default export, and from every AI surface (`S:6`, `S:21`, SEC-01).
5. Presentation reads bindings and never reads storage; commands it emits are re-checked by the service
   (`S:17`, HUI-09).
6. An adapter reports only the guarantees it can honor; a missing capability is surfaced, not
   emulated (`S:11`).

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
