# Integration

How to put `aiset_flutter` into a host project. The runnable form of everything here is
the two examples: [`examples/basic_editor/`](../examples/basic_editor/) is the
quick start with zero UI code of its own, and
[`examples/showcase/`](../examples/showcase/) is the full operational surface with
real host seams. How the system behaves is
[`overview.md`](overview.md); the normative text is `SPEC.md`, together with the approved
amendments pending consolidation in `SPEC_.md`.

## Contents

1. [What you add](#1-what-you-add)
2. [Choose the storage mode and build the adapter](#2-choose-the-storage-mode-and-build-the-adapter)
3. [Run the bootstrap](#3-run-the-bootstrap)
4. [Permissions](#4-permissions)
5. [Build the controller](#5-build-the-controller)
6. [Embed the editor](#6-embed-the-editor)
7. [The import and export seams](#7-the-import-and-export-seams)
8. [Last-known-good and the `load_lkg` capability](#8-last-known-good-and-the-load_lkg-capability)
9. [Live change events](#9-live-change-events)
10. [The application callback](#10-the-application-callback)
11. [Localization hookup](#11-localization-hookup)
12. [Visual style: the token file format](#12-visual-style-the-token-file-format)
13. [Extensions and contributions](#13-extensions-and-contributions)
14. [Owning and disposing](#14-owning-and-disposing)
15. [Honest degradation](#15-honest-degradation)

## 1. What you add

Only the packages you use. A minimal native/desktop or mobile host:

```yaml
dependencies:
  flutter:
    sdk: flutter
  aiset_core: ^0.1.0
  aiset_flutter: ^0.1.0
  aiset_storage_io: ^0.1.0     # local: native_file
```

A browser build swaps `aiset_storage_io` for `aiset_storage_web`; a host that owns its
own storage uses `aiset_storage_host`; a backend service uses `aiset_remote`.

Inside this repository the packages resolve through `dependency_overrides` with a
`path:` target, while each `dependencies:` entry keeps the hosted version constraint —
that combination is deliberate: a literal `path:` inside `dependencies` makes a
package unpublishable and the analyzer reports it. Your app may use plain `path:`
dependencies to a local checkout.

The library packages accept **no plugin and no third-party dependency**. In particular the
examples' `path_provider` use is example-only glue for picking a writable runtime
directory; nothing under `packages/` may gain it, and a test enforces that.
A file picker, a share sheet, or an HTTP client belongs to **your**
side of the seam, which is what makes the library platform-neutral.

## 2. Choose the storage mode and build the adapter

`SPEC.md` amendment 10 defines three **persistent** modes. Each document selects exactly
one mode and one authoritative source; the same editor and controller work
with all of them. A fourth value, `memory`, is the ephemeral store for tests and
temporary documents and declares itself non-persistent, so no UI can present it as a saved
place.

**You** construct the adapter; the bootstrap never builds a backend and never
detects the mode by reading the document. It cross-checks the mode your source
variant names against the mode the adapter itself declares, and refuses a mismatch
rather than quietly using the wrong place.

### `local` — a file (native, mobile, desktop)

```dart
final storage = AisetNativeFileStorage('/absolute/path/to/settings.json5');
```

One adapter instance is one document file. It gives you: real cross-process
compare-and-swap under a sidecar lock, an atomic replace, an ordered durability seam,
the bounded `.back` backup chain (default depth 5, one rotation per editing session),
the last-known-good read-back, and timestamped conflicted copies for rejected external bytes.
The parent directory need not exist — the first committed write creates it.

```dart
final storage = AisetNativeFileStorage(
  path,
  settings: const AisetNativeFileSettings(backupDepth: 5),
  onAudit: (name, payload) => myLog.info('aiset storage: $name'),
);
```

It honestly declares `changeNotifications: false` (external edits are adopted by an
explicit reread) and no cross-isolate concurrency for one process, so **use one adapter
instance per document per process**. `SPEC.md` amendment 10 also lists an
`app_storage` flavor of `local`: a persistent private app directory. The
adapter above is the one shipped implementation — point it at a
path inside that private directory, which is exactly what the examples do through
their own platform glue.

**If your audit sink throws.** The `audit:` sink of `AisetBootstrap` (§3) and
`AisetService` (§10) is host code, and a host sink that throws must not turn a durable
write into an exception. The service contains the throw at the single audit-delivery
boundary — the commit result, the application state and the subscription delivery are
unaffected — and reports the failure to the optional `onAuditSinkFailure` named
parameter, available on both `AisetService` and `AisetBootstrap`:

```dart
import 'package:aiset_core/aiset_core.dart';   // AuditSinkFailureListener

final result = await AisetBootstrap(
  …
  audit: myAuditSink,
  onAuditSinkFailure: (event, error) => myLog.shout('aiset audit sink failed on $event'),
).run();
```

The typedef is `void Function(String event, Object error)`. You receive the audit **event
name** and the exception object; the event payload is never routed to this hook, and the
diagnostic is never delivered back to the sink that threw. The library hands you the
exception **raw** — it does not stringify or truncate it — so keeping your own diagnostic
free of configuration values is your obligation, not something the library can do for
you. A listener that itself throws is swallowed; it cannot break the write result. With
no listener installed, a failing sink stays swallowed silently exactly as before. Note that
the bootstrap's parameter configures the service the bootstrap **constructs**;
if you pass an existing `service:`, install the listener on that service instead.

### `local` — the browser

```dart
// localStorage: mandatory Web option, simple, no cross-tab coordination.
final storage = AisetWebLocalStorageStorage.forDocument(
  namespace: 'myapp',
  documentId: 'settings',
);

// IndexedDB: transactional, honestly claims conditional write.
final db = AisetWebIndexedDbStorage.forDocument(
  namespace: 'myapp',
  documentId: 'settings',
);
```

The storage key carries your namespace and the document id, and the JSON5 is stored verbatim
with no decode-encode reformat.

**The localStorage single-writer rule.** The HTML spec gives no locking between
same-origin tabs, so the localStorage adapter declares `conditionalWrite: false`, and the
pipeline **refuses to write through it** unless the host explicitly accepted that limited
mode:

```dart
AisetBootstrap(
  source: AisetBootstrapSourceLocal(storage),
  allowSingleWriterStorage: true,   // your explicit, documented acceptance
  …
)
```

One browsing context per document is then your integration contract, and the UI states the
limitation rather than hiding it. For a genuinely multi-tab document use
`web_indexed_db`, whose readwrite transaction really does serialize per origin.

### `host_api` — you own the storage

Implement `AisetHostStorage` and bridge it:

```dart
final storage = AisetHostBridgeStorage(MyHostStorage());   // host_api
```

The contract is deliberately small and its answers are **sealed outcome types**, so a
host cannot accidentally conflate two different situations:

- `read()` answers one of: present, **absent**, invalid, forbidden,
  unavailable. Absent means "the host's place confirms that nothing is stored
  there", and it is the only answer that can license a first-run seed. If your host
  *cannot tell* — a timeout, an internal error, unknown backend state — it must answer a
  failure, **never** absent. That distinction is the difference between seeding and
  destroying a document (`SPEC.md` amendment 11, STO-05).
- `compareAndSwap()` / the optional create answer committed / conflict /
  rejected / uncertain (plus `alreadyExists` for a create that raced).
- `capabilities` must state the truth. The bridge forwards every flag
  **verbatim** and never upgrades a claim; a `read` plus an
  unconditional write is not a safe concurrent write, and the pipeline treats
  your declared limits as real limits.
- Revisions may be opaque tokens of your choosing; the library forwards them
  verbatim and never decodes them. Do not assume "revision == sha256 of the bytes":
  that holds for the local models and is explicitly not claimed for a host.

Amendment 10 forbids a host from reimplementing the parser, the descriptor validation, the
staged editor or the AI tool loop; `host_api` supplies a *place*, not a
second engine.

### `remote_api` — a backend service

```dart
final transport = createAisetHttpTransport(endpoint: 'https://settings.example.com');
final config = AisetRemoteConfig(
  transport: transport,
  base: '/api/settings',          // the baseline's default API base path
  documentId: 'myapp.settings',
  requestTimeout: const Duration(seconds: 10),
  headers: {'authorization': myBearerToken},   // never logged, never audited
);

// Profile A: the backend runs the aiset pipeline.
final service1 = AisetRemoteServiceStorage(config);

// Profile B: the backend stores source + revision + a conditional save,
// and the library builds and validates the candidate locally.
final service2 = AisetRemoteDocumentApiStorage(config);
```

Pick the profile that matches your backend and declare it in the source:

```dart
AisetBootstrap(
  source: AisetBootstrapSourceRemoteApi(
    AisetRemoteServiceStorage(config),
    profile: AisetRemoteProfile.aisetService,
  ),
  …
)
```

Notes that matter for an integration:

- The **transport is a seam** (`RemoteTransport`), not a hard-wired client. Inject
  `createAisetHttpTransport` for production, your own object for authentication or
  a proxy, and the shipped `AisetFakeTransport` for tests. A browser build gets a
  loud stub, never a silently failing native socket.
- A **timed-out read** answers `STORAGE_ERROR`; a **timed-out write** answers
  **uncertain**, never "rejected". Uncertain means the library forces a re-read
  to establish the state instead of blindly retrying, so an ambiguous
  network moment cannot produce a double apply or a phantom save.
- An **absent document is not a local file's absent document**. The
  `aiset_service` profile has no create route, so the first run reports
  a failure honestly and applies no seed by a blind write. Provision the document
  server-side, or use `document_api`, which expresses create-if-absent atomically.
- Local validation is **not** protection of your backend against an
  arbitrary client. Server-side validation and access policy remain your mandatory
  integration contract, and a backend that performs no descriptor
  validation must declare it rather than be presented as full
  `aiset_service` compatible.
- Backups, history and last-known-good exist on a remote document **only if the API
  declares** them. A local cache never lends an LKG promise to a backend that
  has none.
- **The response byte budget.** Every request carries an optional
  `RemoteRequest.maxResponseBytes`, and the shipped native transport enforces it **while it
  reads the stream**, so a chunked answer with no declared length cannot allocate
  itself into memory first. The two profiles set it from their own `Limits`:
  `maxFileSize` for the raw document route, `maxBodySize` for the envelope routes. The
  transport itself stays policy-free — the budget is the caller's.
  A breach stops the read and answers the value-free failed round trip
  `RemoteResponse.failed(kRemoteResponseTooLarge)`: `transportCompleted` false, **no**
  fabricated status, **no** response content. The profiles then map it the way they map
  any unverified outcome — **UNCERTAIN** on a write (the state is re-read; the write
  is never automatically repeated) and `STORAGE_ERROR` on a read (never "absent").
  `AisetFakeTransport` and any host transport that ignores `maxResponseBytes` are
  documented as **not** enforcing it: if your transport cannot bound the buffer, you
  must not promise bounded memory.

Live interop against a running Python backend is a **later stage** in this project's own
plan: the client contract, the envelope codec and the 18 stable codes are implemented and
tested against fakes, and the certification pass has not been run.

## 3. Run the bootstrap

One call decides the source from **parameters**, reads, registers, loads, and seeds only on
a **confirmed** absence:

```dart
final result = await AisetBootstrap(
  source: AisetBootstrapSourceLocal(storage),
  documentId: 'myapp.settings',
  principal: Principal('desktop-user', {
    AisetPermission.readSource,
    AisetPermission.readEffective,
    AisetPermission.validate,
    AisetPermission.write,
  }),
  descriptorSource: descriptorText,
  seedText: seedText,                      // optional
  lastKnownGood: null,                     // see §8
  allowSingleWriterStorage: false,
).run();

if (result.session case final session?) {
  // Loaded (and possibly seeded). `result` also reports where it came from,
  // e.g. recovered from last-known-good, or started empty.
} else {
  // No session. `result` names the class of the outcome: an
  // invalid descriptor, a refusal, an unavailable backend, a first run that
  // may not create. This is a REPORTED state, never an exception to catch.
  showError(result.summary);
}
```

The important behavioral promises:

- It reads **no** process environment, no `.env` file, no platform channel, and no
  config of its own. Deciding where the parameters come from is your job and is yours to
  document; the bootstrap consumes the decision.
- A parameter rejection, a confirmed absence, an invalid source, a refusal and an
  unavailable backend all come back as a **result value** naming the class. A
  failed or unavailable read is **never** treated as an absent document, so a network
  blip cannot wipe a user's configuration.
- The seed is stored **verbatim** through the adapter's create-if-absent,
  and never merged or reformatted. Two racing launches converge on one document
  instead of clobbering each other.
- `result.session` carries the `AisetService`, the registered `documentId`,
  the `principal` and the loaded snapshot. Pass that service into any later
  `AisetBootstrap` call to register a second document into the same runtime.
- A **shipped sample asset is a seed, never the mutable user file**. Copying your bundle's
  default into the runtime location on first run, and then editing that copy, is
  the intended pattern (that is what both examples do).

## 4. Permissions

`Principal` is your authenticated actor plus a set of permission **names**. The nine
`AisetPermission` constants are the baseline's set, kept name-for-name, because a host's
access policy and a remote `aiset_service` backend both speak them:

| Permission | Gates |
|---|---|
| `settings_read_source` | the raw stored source text; also the raw export path |
| `settings_read_effective` | the resolved view — the minimum for a load |
| `settings_validate` | a dry run, an import preview |
| `settings_write` | every commit: Apply, an import commit, a doctor repair |
| `settings_read_secret` | reading a value under a `secret` node |
| `settings_edit_secret` | writing a value under a `secret` node |
| `settings_export_secret` | an export copy that *includes* secrets (with `read_secret`) |
| `settings_load_lkg` | requesting the last-known-good copy |
| `settings_descriptor_raw` | reading the raw descriptor document |

`Principal.demo()` (all nine) is a single-user local demo convenience; a real host builds
its principal from its own authentication layer. `Principal.none(id)` is the shape an
anonymous caller gets.

Two integration consequences:

- **A refusal is a refusal, never a partial answer.** A call lacking a
  permission fails with `FORBIDDEN`; an anonymous call fails with `UNAUTHORIZED`
  before any document is touched.
- **Advisory UI state is not security.** The editor pre-disables a control whose
  permission is missing, and that is chrome only: the service re-checks every call
  itself. A host that builds its own controls must not treat a
  permission query as an authorization grant.

## 5. Build the controller

```dart
final controller = AisetEditorController.fromBootstrap(session);
```

Two options worth knowing at construction: `initialSnapshot:` for a per-principal
projection you loaded separately, and `locale:` / `translator:` /
`searchLanguageMode:` for the localized descriptor text (§11).

`AisetEditorController` is a `ChangeNotifier`: listen to it and rebuild. Its
headless surface is the whole editor vocabulary — `snapshot`,
`stagedOperations` / `pendingOperations`, `isDirty`, `draftEpoch`, `conflict`,
`lastValidation`, `validatePending()`, `applyPending()`, `stageOperation(s)`,
`removeStaged()`, `clearStaged()`, `revert()`, `reload()`, `load()`,
`loadSource()` / `loadDescriptorSource()` (the raw view), `search()`,
`revealPath()`, the capability queries `canEdit` / `canAdd` / `canRemove` /
`canRename` / `canMove` / `canDrop`, the convenience `canWrite` /
`canValidate`, and the view hints `expandAll` / `collapseAll` /
`showAbsent` / `valuesAsText`.

`service`, `documentId` and `principal` are public: a panel, a command bar, or your
own feature can call `service.exportDocument(...)`,
`service.importDocument(...)`, `service.doctor(...)`, `service.loadLkg(...)`
directly through the same triple. Nothing in the editor is a privileged
path — every command goes through the full pipeline, and no visible button
replaces a service check.

There is a second constructor (`AisetEditorController({service, documentId, principal, snapshot})`)
for a host that registered its document without `AisetBootstrap`. Prefer
`fromBootstrap`.

## 6. Embed the editor

Three levels, in the order a host normally outgrows them.

**(a) The opt-in standalone shell** — the one place the package creates a `MaterialApp`. Good
for a settings-only tool, an example, or a first integration:

```dart
final controller = AisetEditorController.fromBootstrap(session);
runApp(AisetSettingsApp(controller: controller));
```

**(b) The ready page under your own app** — `AisetSettingsPage` gives you the editor
plus its header, and injects only what is genuinely missing (a direction,
media metrics, a Material theme, a chrome localization scope) so it renders
identically embedded or bare:

```dart
MaterialApp(
  theme: myThemeData,
  home: Scaffold(
    appBar: AppBar(...),
    body: AisetSettingsPage(controller: controller),
  ),
)
```

This is what `examples/basic_editor` does, and it is the shape `SPEC_.md`
amendment 48 asks for: the app bar, the scaffold, the day/night switch and the
host's own design belong to **you**; the generated tree conforms to them through the
standard ambient `ThemeData`.

**(c) The editor widget directly:**

```dart
AisetEditor(
  controller: controller,
  exportSink: mySink,          // §7
  importReader: myReader,      // §7
  rowDecorator: (context, path, defaultContent) => ...,
)
```

This is what `examples/showcase` does, and it is **the only way to use the two host
seams**: `AisetSettingsApp` and `AisetSettingsPage` intentionally do not thread
`exportSink` / `importReader`. So: pick (a) or (b) for a plain editor, and (c) when you
want Import and Export to be live commands. `AisetEditor(controller: controller)`
on its own creates no `MaterialApp`, router or theme and renders bare.

`rowDecorator` wraps a node row's default content without copying the row
implementation — currently the single open content slot. Typed bindings, custom
editors, subform sessions and the assistant panel are later stages; do
not treat names for them in `ARCHITECTURE.md` as current entry points.

**What the generated form looks like** (so you know what your theme has to
supply, and what you may address from a test):

- The tree is **centered in a width-capped column** (840 px), so on a wide desktop the
  controls do not strand at the left edge while the dividers stretch across the viewport.
- Every **top-level container** renders a visible **section heading** — the
  descriptor's own resolved title for that node, published as
  `Semantics(header: true)`. The root is not a section and gets no heading, and a
  heading never appears twice for one container.
- At wider widths a row is **two columns**: a name column and an expanded value/metadata
  group, so sibling values line up on one edge. That column is **shared and content-sized** —
  one width per rendering, taken from the widest name the visible rows actually paint at the
  `title` shape (plus the `caption` key line while technical details are open), so 260 px is
  its **cap** rather than its width and a short title no longer opens a column of dead space.
  **Depth moves the name, not the value**: a row's cell is that shared column less its own
  depth slot (`spacing.indent * depth`), so the value and metadata group starts at the
  same x at every depth. That x holds for one rendering and can move when the visible name set
  changes — expanding or collapsing a subtree, or opening the technical-details
  disclosure, which makes the key lines count too. The **wide/compact gate** reads that same
  measured cell: a row whose own cell drops below the usable floor (48 px), or that cannot
  leave the value column as much room as the inline editor's own field (`spacing.fieldWidth`)
  takes, falls back to the content-aware wrap flow rather than a blanket stack, and there
  the value follows its own title.
- The tree sits behind one **content inset**, and the section headings follow it: at a form
  width of 480 px or less it is `spacing.gutter` (16 by default, never less than the row's own
  `density.rowHorizontal`), so on a phone the tree reads as one column beside the host's own
  inset cards; above that width `density.rowHorizontal` (8 by default) applies. The row
  separator (`row-separator:<path>`) is drawn inside that content column instead of spanning
  the viewport, while the row box and its reveal-highlight decoration deliberately stay
  full-bleed.
- A **technical-details disclosure** at the top of the tree (collapsed by default) reveals
  the raw key token and the type chip. Security, read-only, required, const, pending and
  invalid badges **always** render, collapsed or not. Opening or closing it resets
  neither the draft nor the focus.
- A **closed-set** `bool` or `enum` node is a labeled chip switch or
  selector, and the raw text input is not offered for it; a template,
  union or any other open-ended node keeps the raw JSON5 field. Choosing a chip and
  pressing **Stage** only ever stages an operation — nothing is saved until Apply.
- **Every tap affordance is keyboard-operable**: the row chips, the flat buttons and the
  toolbar commands are focusable controls activated by ENTER or SPACE, each drawing a
  focus ring in the **host theme's accent**. A disabled command is not a tab stop. No new palette
  color and no icon-only control is introduced anywhere in this layout.
- The toolbar gives **`Apply changes (N)`** the one primary treatment (accent outline, bold
  label; `N` is the staged count appended to the localized label), **`Discard`** the
  secondary treatment, and `Validate` / `Document tools` / `More` a neutral one. The
  new **`Document tools`** overflow holds the `Source` and `Reload` commands under their
  existing `toolbar-source` / `toolbar-reload` keys, so a host or a test that addresses them
  still can; the revert button keeps its `toolbar-revert` key.

**Panel rules you inherit** (worth knowing when you build your own chrome around
the editor):

- An operation with no host seam renders **disabled with a hint naming what
  is missing** — never enabled-and-dead, never simulated. That is why
  `basic_editor` shows Import/Export greyed out and `showcase` does not.
- Each panel holds its buffers **only in its own widget state**, and closing drops
  them; no document copy outlives a closed panel.
- Refusals arrive as **values with a stable code**, and are painted, never thrown
  into your widget tree.
- Doctor and Last-known-good have **no seam**: Doctor is a service call, and
  LKG is a live on-demand query, so both are available in every one of
  the three embedding levels.

## 7. The import and export seams

Export and Import are **not** built-in I/O: the library never opens a file, a share
sheet, a clipboard or a browser download. You provide a callback each way.
The four contract types plus `AisetSinkOutcome` are exported from the
barrel (`package:aiset_flutter/aiset_flutter.dart`), so you never import an
implementation path.

### The export sink

```dart
typedef AisetExportSink = Future<AisetSinkOutcome?> Function(
    AisetExportRequest request);
```

```dart
Future<AisetSinkOutcome?> mySink(AisetExportRequest request) async {
  try {
    await saveWithPlatformDialog(
      suggestedName: request.suggestedName,   // "<documentId>.json5", a LABEL
      bytes: utf8.encode(request.text),
    );
    return const AisetSinkOutcome(success: true);
  } on Object catch (e) {
    // Your code, painted VERBATIM by the panel, so a host-side write
    // failure is distinguishable from a core refusal.
    return AisetSinkOutcome(success: false, failureCode: 'SAVE_FAILED_${e.runtimeType}');
  }
}
```

`AisetExportRequest` is `{ text, suggestedName, secretStripped, verbatimWithSecrets }`:

- `text` — the exported source bytes: the secret-omitted copy, or the
  **verbatim stored source** when the export ran with secrets on.
- `secretStripped` — the core's flag: at least one `secret` node and its whole subtree were
  omitted from the copy.
- `verbatimWithSecrets` — the copy includes the secret values, because the command ran in
  the ON direction.
- `suggestedName` — a display-only name suggestion. **The library neither stores
  nor resolves a path**; you may use it or ignore it.

The two flags carry the amendment-45 label **with** the bytes, so your sink names the copy it
writes honestly instead of re-deriving its nature from a toggle state it saw earlier.
`showcase` logs both.

Returning `null` means the **user cancelled** (`SPEC.md` IO-06): nothing changes,
no status line is painted, no error is reported. A sink that hangs is a contract violation
on your side: the panel blocks re-entry while a sink is in flight and offers no
cancel of its own, because the core call has already returned the text and there is
nothing left in the pipeline to cancel.

The confirmation ladder is the panel's, not yours: exporting
with secrets needs `settings_export_secret` **and** `settings_read_secret`, and the ON
direction needs a separate explicit tick before the command enables. `exportDocument` is a
read: a successful export changes neither the revision nor the active settings.

**Freshness of an exported copy.** `exportDocument` answers from the running
`AisetService`'s state, like every other read surface (`load`, `get`,
`getTree`, `doctor`). With **one** service shared by several editors or controllers,
a commit in one is visible to the next export of another. With **two independent
services over one shared store**, each service's cache is its own, so an export gives
what that instance last loaded. Every **write** path is protected by the revision-checked
compare-and-swap; a read surface is not. If your integration has that second shape,
call `service.reread(documentId, principal: …)` (which is what the editor's Reload button does)
before exporting, or state the limitation.
`examples/showcase/README.md` documents it for the shape the example supports.

### The import source reader

```dart
typedef AisetImportSourceReader = Future<AisetImportSourceResult?> Function();
```

```dart
Future<AisetImportSourceResult?> myReader() async {
  final picked = await openWithPlatformPicker();
  if (picked == null) return null;                    // user cancel
  return AisetImportSourceResult(
    text: picked.utf8Text,                           // the raw JSON5 source
    displayName: picked.name,                           // an optional LABEL
  );
}
```

`text` is the raw source the core parses and merges. `displayName` is
the label the review shows — a file name you choose to share. **Share no label rather
than a path the library must interpret**: with no `displayName` the review simply omits the
source row, because the library stores and displays no host path.

A reader that **throws** is treated as a host read failure and rendered by the shared
refusal channel; it is never rethrown into the widget tree. Do not throw where
you mean "cancelled" — a `null` is the cancel, and a throw claims a failure
that did not happen.

What the panel then does with your text, and what you should not duplicate:
it runs a real **dry run** (`importDocument(dryRun: true)`), shows the merge settings in
effect, the affected pointers and the merged candidate, re-runs that preview on **every
flag change** (a preview made under one flag set is never committed under another),
and commits only on your user's confirmation, through the ordinary revision-checked write
path. Every merge knob is the core's:

| Knob | Type | Values (default first) |
|---|---|---|
| collision preference | `MergePreference` | `base`, `update` |
| which document is the base | `LoadPreference` | `loaded` (stored is base), `existing` (incoming is base) |
| array merge | `ArrayMergeMode` | `replace`, `both`, `object` |
| secret preservation | `bool preserveLocalSecrets` | `false`, `true` |

Defaults reproduce whole-value replacement and no secret awareness, and the wire
names are the same on the HTTP surface (`SPEC.md` amendment 49). The
identity rule `both` and `object` use is in [`grammars.md`](grammars.md).

**The two import modes.** `importDocument` takes a named `mode:` (`ImportMode`,
exported from `package:aiset_core/aiset_core.dart`):

- `ImportMode.merge` — the default, and the only mode the shipped panel offers. The
  incoming document is combined with the stored one by the four knobs above; a key the
  incoming file omits is **retained**. Existing headless merge callers need no change:
  the parameter is additive and defaults to `merge`.
- `ImportMode.replaceDocument` — whole-document replacement per `SPEC.md` §12: the
  validated incoming JSON5 source is stored **verbatim**, comments, placeholders
  and CRLF included, and a key the incoming file omits is **removed**. The merge knobs are not
  consulted (§12 keeps the array modes and the secret pass on merged imports only),
  and passing `preserveLocalSecrets: true` with this mode is refused `BAD_REQUEST` rather
  than silently ignored, because preservation cannot hold a secret a replacement drops.
  The replacement runs the same permission checks, the same §12 boundary
  checks (`secret`, `read_only`, `const`), the same host pre-commit probe and the
  same revision-checked commit as any other confirmed write.

`arrayMode: ArrayMergeMode.replace` is **not** document replacement — it is the
Layer-1 rule for one colliding array inside a merge.

**The review token.** A dry run answers an `AisetImportResult` whose `review` field is an
`AisetImportReview`: the source/descriptor revision pair the **preview** read, the digest of
the incoming bytes it parsed, the digest of the candidate bytes it produced, the option
set it merged under, and (for a policy call) the digest of the policy inputs described
below. Pass that token back on the confirmed call:

```dart
final preview = await service.importDocument(id, incomingText,
    principal: p, arrayMode: ArrayMergeMode.object, dryRun: true);
final review = preview.review;                       // null when nothing was reviewable
// … the user reads the diff and confirms …
final result = await service.importDocument(id, incomingText,
    principal: p, arrayMode: ArrayMergeMode.object, review: review);
```

The commit then drives the conditional write from the **reviewed** pair, so a document
that moved between the preview and the confirmation answers `REVISION_CONFLICT` and writes
nothing instead of storing a candidate nobody reviewed. The token carries revisions, digests
and option names only — never a configured value — so it is safe to hold
in a client buffer or send on the wire. A commit with no `review:` keeps its previous
one-shot behavior (it binds to the state read under the write gate), which is why existing
callers do not have to change.

What the shipped panel does with all of this: it previews, captures the settled
preview's token, and passes it on the commit — so the panel's stale-review rung is enforced by
the core, not only by the widget. The source text your reader picked is kept, so a user whose
review went stale does not pick the file again; the panel offers a reload-and-re-review, and
there is no automatic re-commit anywhere in the import path.

The panel's review order leads with what a reviewer needs first: the source, the explicit
"Merge into the saved document" action line, what will change, what happens to local secrets,
the merge options next to their labels, then the raw candidate **collapsed** behind a
**Show details** toggle, the active array/secret policy recap, and the commit command.
Opening the details never resets the draft or steals the focus.

Whole-document **replacement** is deliberately **not** selectable in the shipped
panel: which of the two modes is the default, and whether the UI offers the choice, is a
§12-level product decision that is still open (see `proposal_1.md`), not something a
host should infer from library code. Hosts that build their own UI can call
`importDocument` with `mode: ImportMode.replaceDocument` today.

### Your own UI instead of the panel

The seams are also usable headlessly, since the two service methods are public and
answer values:

```dart
final export = await controller.service.exportDocument(
  controller.documentId,
  principal: controller.principal,
  exportSecrets: false,
);
if (export.sourceText case final text?) {
  // export.secretStripped tells you what the copy is.
}

final preview = await controller.service.importDocument(
  controller.documentId,
  incomingText,
  principal: controller.principal,
  arrayMode: ArrayMergeMode.object,
  dryRun: true,
);
// preview.diff.added / preview.diff.changed / preview.diff.removed (pointer lists),
// preview.validation.issues, preview.candidateText, preview.review,
// preview.stored, preview.write, preview.failure
```

### Optional import policies

`importDocument` takes two further optional named parameters, for a host that loads a
configuration file it did not write (`SPEC_.md`, the two "Optional import policy" amendments):

| Policy parameter | Type | Values (default first) |
|---|---|---|
| `unknownNodes` | `ImportUnknownNodes` | `reject` (the shipped strict refusal), `drop`, `keep` |
| `fillMissing` | `Map<String, String>?` | a JSON Pointer → JSON5 value-text map, or `null` (a missing required node is refused, a missing optional node stays absent — the shipped behavior) |

`ImportUnknownNodes` is exported from `package:aiset_core/aiset_core.dart`. Passing neither
parameter reproduces the previous call exactly: the same refusals, the same stored bytes, the
same answer. Each policy applies to **both** modes. The shipped Import panel passes neither —
the interactive path stays strict — so a host using the headless call opts in explicitly.

```dart
final result = await controller.service.importDocument(
  controller.documentId,
  externallyEditedText,
  principal: controller.principal,
  mode: ImportMode.replaceDocument,
  unknownNodes: ImportUnknownNodes.drop,
  fillMissing: {'/maxRetries': '3'},
);
// result.droppedUndeclared / result.keptUndeclared /
// result.filledFromHost / result.filledFromDefault — pointer lists, empty where the
// policy did nothing.
```

**`unknownNodes: drop`** removes each undeclared node before the candidate is built. The
undeclared members are spliced out of the incoming bytes, so a `replaceDocument` — whose
candidate is that text — keeps the comments, CRLF and layout of everything that stays. A
`merge` filters the **merged** tree as well, because that candidate also carries the stored
side's undeclared keys and cleaning only the incoming side would commit them anyway. A removal
the policy would make on the **stored** side is refused if the position's governing node is
`read_only`, or `secret` without `editSecret`: the policy cleans undeclared keys and never
destroys a protected position. A merged import adds every removed top-level key to its
changed-paths set, so the application policy weighs the removal exactly as it weighs an
equivalent batch.

**`unknownNodes: keep`** stores the undeclared nodes as part of the candidate. Only the
undeclared-key rules leave the refusal set: every other validation rule and every
`read_only` / `const` / `secret` boundary still applies. The consequence is worth knowing before
you choose it — a kept undeclared key is the state an externally edited file already
produces, so a **later** ordinary commit refuses on that key until it is dropped
(Doctor's `drop_unknown` repair) or declared by the descriptor. The relaxation belongs to
this reviewed import, not to the document.

**`fillMissing`** **creates** declared nodes the candidate omits — it never overrides:

- The subject is the **candidate**: the (post-drop) incoming document of a
  `replaceDocument`, the merged tree of a `merge`, once the drop policy has cleaned both sides.
- Where the map names the pointer, the host's value is used; at any other omitted node that
  declares a `default`, that default is materialized — in a `merge` only when the node is absent
  from **both** sides. Supplying the map switches the declared-default pass on together with the
  host pass.
- A map entry whose target node the candidate already holds is refused `BAD_REQUEST` and nothing
  is written — never applied silently, never ignored silently.
- A target governed as `read_only` or `const` is refused `FORBIDDEN`; a `secret` target needs
  `editSecret`, exactly as an ordinary secret write does (`SECRET_ACCESS_DENIED` otherwise).
- The fill does not build a tree, and every map pointer is checked before anything is written:
  a malformed JSON Pointer, a pointer that addresses no declared node, a pointer whose
  parent object is not in the candidate, an array-index position (a fill creates object keys), and
  a value that is not a single JSON5 value are each refused `BAD_REQUEST`. A defaulted node whose
  parent object is missing is simply left absent and not reported as filled.
- Every check runs before the first fill is written, so a refused policy stores nothing and
  leaves the document byte-for-byte as it was.

**Reporting.** `droppedUndeclared`, `keptUndeclared`, `filledFromHost` and `filledFromDefault`
are `AisetImportResult` fields that default to empty lists and stay out of `toMap()` while
empty. They carry **pointers only**, and so does every policy refusal: no detail or issue
echoes a value the host passed, or a secret value the document already held. A merged drop
refused inside a secret subtree names the **outermost** secret-governed position rather than the
undeclared key below it. A `dryRun` preview reports what the policy *would* drop, keep or fill,
which is what a host review has to show before its user confirms.

**The policies are part of the review.** The `AisetImportReview` token carries
`policyDigest` — the digest of the policy inputs, the `unknownNodes` value and the exact fill map,
including whether a map was supplied at all (the service computes it with
`AisetImportPolicyDigest.of`; the host only passes the same parameters on both calls).
A confirmation under a different policy than the preview ran with — including
a call that drops a map the preview reviewed, or adds one it did not have — is refused
`BAD_REQUEST` and writes nothing: the same "commit what you reviewed" contract the merge options
enforce. A token issued before these parameters existed carries no digest and still confirms a
default (no-policy) call.

## 8. Last-known-good and the `load_lkg` capability

Last-known-good is a **capability of the adapter**, not a feature the library can add.
`AisetStorageCapabilities.loadLkg` says whether the backend owns a backup chain to consult.
The chain in this tree is `aiset_storage_io`'s `.back` rotation, exposed as
`AisetBackupChain`:

```dart
import 'package:aiset_storage_io/aiset_storage_io.dart';

final storage = AisetNativeFileStorage(path);   // implements AisetBackupChain too
final AisetLastKnownGoodLoader lkg = storage.loadLkg;

final result = await AisetBootstrap(
  source: AisetBootstrapSourceLocal(storage),
  lastKnownGood: lkg,        // wired ONLY because this adapter really declares the chain
  …
).run();
```

`AisetLastKnownGoodLoader` is the typedef `Future<AisetStoredDocument> Function()` —
"return the newest valid backup version, or throw a failure whose stable code
is `NO_VALID_BACKUP`". The core cannot name your type (the chain lives in the adapter
package), so **you wire the seam** from the adapter you chose. Wiring it anyway, on an
adapter that declares `loadLkg: false`, is exactly what amendment 11 forbids: the
bootstrap consults the seam only where the capability says it exists, and
a remote or host backend without a backup gets no LKG promise from a local non-authoritative
cache.

So on the browser and remote/host shapes, pass `lastKnownGood: null` — and
the UI then honestly reports "this storage backend does not support last-known-good
copies" instead of an empty success. That is the `showcase` web build's behavior versus its
native build's real recovery.

The command itself, `service.loadLkg(documentId, principal: principal)`, needs
`settings_load_lkg`, answers five outcomes as **values**
(`recovered` / `absent` / `unavailable` / `allBackupsInvalid` / `storageError`),
and throws `NOT_FOUND` for an unregistered id and `FORBIDDEN` for a
principal without the permission — both before any result exists. A recovered
snapshot is already the **caller principal's authorized projection**, so you need no
second redaction pass. When the principal may not read the raw source, offer the summary
without the text affordances.

The panel's contract is "a live query, never a cached banner": opening
the panel IS the command. It is read-only and writes nothing; the only action it offers is
handing a recovered copy to the Import review, which then goes through the full merged-import
review, flags, diff, confirmation and CAS commit. There is **no restore
button**: promoting the fallback over the current source without the user's
explicit decision would be the exact LKG-01 violation the core forbids. A session that
started from a fallback says so in its status banner as well.

## 9. Live change events

Two controllers over one service, another window, another actor, or your own
out-of-band write: the editor adopts the change automatically.

`AisetEditorController` registers **one** subscription for its lifetime, watching the
root pointer of its document (the honest spelling of "the editor watches its whole
document"), under its `principal`. On a delivered event, a controller with a
**clean** draft rereads through the service and notifies, and its editor paints a one-shot
status line. You get two public affordances:

- `controller.externalRefreshCount` — moves **only** for a refresh that actually reread the
  document. A user's own Apply or Reload, a dirty editor whose adoption was deferred, and a
  suppressed secret event all leave it alone. Useful if you want your own indicator.
- the editor's status line, which relabels the refresh with the existing Reload chrome.

Guarantees that shape your integration:

- **A draft with unsaved work is never silently re-based.** The external commit still
  reaches storage; the editor's next `validatePending()` / `applyPending()` answers
  `REVISION_CONFLICT` and writes nothing, and the draft is preserved so the user can
  re-read and rebase. This is the amendment-8 rule and `REV-01` is its acceptance ID.
- **Secrets do not leak through events.** The service's per-principal filter
  is the *only* gate: a subscriber watching a path that overlaps a
  secret subtree the principal may not read simply does not receive that event. Your
  UI re-derives nothing. (A pointer can be disclosed where the value is not;
  the same pointers are already disclosed by the `secret_redacted` snapshot report.)
- **Registration failure is not fatal.** A principal without `settings_read_effective`, or
  a document id the service does not know yet, gets no subscription — and such a
  controller keeps the manual `reload()` as its refresh path. "May not watch the document"
  must not become "may not construct an editor over it".
- **Cancel is on `dispose()`**, first thing. You never see the handle:
  `SubscriptionHandle` is core data and the controller owns it.
- A change event **does not carry the new document**. It carries a revision and
  changed paths; the refresh is a reread. So do not build a second document model out
  of the events.

Adapters declare `changeNotifications`. The native-file adapter declares `false` and
`aiset_storage_io`'s external-edit behavior is adopt-by-reread; a `host_api` host that truly
has notifications may declare so, and forward them into
`service.subscribe(...)` itself.

## 10. The application callback

`SPEC.md` amendment 9's last pipeline step: after a successful commit, the service tells
your app what changed, so the running process can act on it (reopen a connection,
re-resolve a path, restart a subsystem).

```dart
session.service.onApplication((previous, current, changedPaths) {
  if (changedPaths.contains('/network/proxy')) reconnectTheWorld();
});
```

The callback receives the **immutable plain maps/lists** of the old and new effective
trees plus the changed pointers — never the storage, never a mutable tree, and never a
value the principal may not see. It is registered on the **service**
(per-instance, not process-wide), and is bounded by the service's
`callbackTimeout`.

**A thrown error is a value, not a crash, and it does not undo the write.** The
commit is already durable, so the result reports `stored: true` **and**
`applyFailed`, and the audit line is written. Your UI must show both halves —
that is `APP-01`. `examples/showcase` demonstrates it with a callback that throws on
one demonstration sentinel, so a stored commit and a failed
application step are both reported, exactly as the core produced them. A related rule: the
**required `apply` policy** of the batch — the strictest among the changed paths, where an
undeclared node means `restart` — decides what happens next: the callback
runs only when that policy is `live` or `reload`, and a `restart` result is
reported as `restartRequired` without invoking it.

Also available, for the same purpose: `service.onAfterSave(...)` post-commit
observers — run after the gate is released and after the subscription
listeners, inside the same delivery, and which **cannot cancel** an already-committed
result; `service.onProbeChanges(...)` pre-commit probes, which
may veto a candidate before it is written (the extension point for a host's own
semantic checks); and `AisetService(audit: …)` audit sinks, which receive
values-free event payloads (ids, outcome labels, stable codes, never
document content).

## 11. Localization hookup

Two separate channels, deliberately never merged.

**Chrome** — every label, hint, refusal, confirmation and empty state in the generated UI
comes from `aiset_flutter`'s own ARB resources, and no user-facing string literal lives in library
code. Hooking it up is the standard `gen-l10n` integration, and the shells do it
for you:

```dart
MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: AisetSettingsPage(controller: controller),
)
```

`AppLocalizations` is at `package:aiset_flutter/l10n/app_localizations.dart` and is
**not** re-exported from the barrel, because your app generates its own
`AppLocalizations` for its own chrome and a re-export would collide.

Locale selection order: your explicit parameter, then the platform locale, then English. The
controller's `locale` is a BCP-47 language tag string (`String?`), and a
forced-but-unshipped tag simply lets the platform resolution run. Today the only
shipped resource is `app_en.arb`, so **every language other than English currently falls
back to English**; the first-stage set (English, Chinese Simplified, Cantonese, Russian) is
later-stage work, and the rule it will follow is that a missing translation is
a build/check-time finding, not a runtime silent fallback. Adding a language is ARB-only:
`lib/l10n/app_<locale>.arb`, re-run `flutter gen-l10n`, no widget-code change.

**Descriptor text** — a node's `description` and `title` are yours, not the library's
resources. Two forms are accepted:

- a plain **string**, which doubles as its own translation key and is shown verbatim when
  nothing translates it; or
- a **wrapper object** `{ default, text, key }`: `text` maps
  normalized language tags to strings, `default` names the descriptor's own default language
  (the object **must** contain that entry, so a locale-unaware reader still resolves a string),
  and `key` is a stable identifier of the **text** (never the node), so moving a node in the tree
  cannot orphan its translations.

Resolution order is: translator by `key` (active locale) → `text`[active locale]
(with RFC-4647 truncation, so `ru-RU` falls to `ru`) → translator by `key` (descriptor
default language) → `text`[default] → the plain string. A value produced at one step
is never fed to a later one. Hook in your own translator:

```dart
final controller = AisetEditorController.fromBootstrap(
  session,
  locale: 'ru',
  translator: (key, language) => myCatalog.lookup(key, language),
);
```

Language tags follow the open standard (RFC 5646 over ISO 639) and are parsed leniently with
case normalization. Comments stay in one language and are never translated, and
where a `description` field and a source comment both exist, the field wins.

Two obligations to keep in mind for controls **you** add: every interactive
control exposes a hint (long-press on touch, hover on pointer, and published to accessibility),
and a hint is never the only carrier of meaning — the control also has a visible label and a
semantics value. The library's own per-control tooltip presentation is a later-stage
polish item.

## 12. Visual style: the token file format

`SPEC_.md` amendments 47 and 48: your design is the source of truth, and the
editor conforms to it through the standard ambient `ThemeData`. You get there either by passing
your own `ThemeData` (level: code) or by driving the declarative token layer
(level: configuration).

**The token document.** It is JSON5 or JSON, decoded by you, and parsed
by `AisetStyleTokens.fromMap` (or the `aisetThemeFromTokens(map, base: …)`
shorthand). The vocabulary is a **flat, versioned key set**; the names
are stable identifiers, never display text.

| Group | Keys | Value form |
|---|---|---|
| colors | `backgroundColor`, `textColor`, `secondaryTextColor`, `accentColor`, `highlightColor`, `errorColor`, `borderColor` | a String, `#RRGGBB` or `#AARRGGBB` (whitespace trimmed; six digits mean opaque). Anything else — including a bare integer like `0xFF0063B1` — is a reported type error, never a guess |
| type | `fontSize` (the base, which scales the sized roles proportionally), and the absolute per-role overrides `titleFontSize`, `labelFontSize`, `captionFontSize`, `fieldFontSize`, `controlFontSize`, `sectionHeaderFontSize` | a positive number (a `String` that parses as a finite number is accepted); zero, negative, `NaN` and infinity are rejected |
| geometry | `indent`, `edge`, `inset`, `gutter`, `chipGap`, `radius` | a non-negative number. `radius` sets both corner roles |
| density | `density` | the String `compact`, `comfortable` or `expanded` |

**Parsing is lenient at the edges and honest in failure.** Unknown keys are ignored.
A malformed value falls back to its default and the **rest of the document still applies** — a style
file is never rejected wholesale. A total parse failure yields the built-in default theme. The parser
itself never prints, never throws and never decides what to report: every ignored or
malformed value is listed in `AisetStyleTokens.diagnostics`, and **you** print it. Both examples
do exactly that: one `myapp: style: …` console line per reason.

**Then install it the Flutter-typical way:**

```dart
final theme = aisetThemeFromTokens(map, base: AisetTheme.defaultLight);
MaterialApp(
  theme: theme.toThemeData(),
  …
)
```

`toThemeData()` projects the common tokens into a standard Material 3 `ColorScheme`
and `TextTheme` (`toColorScheme()` and `toTextTheme()` are public for a host that wants one
or the other), and it registers the `AisetTheme` facets on the resulting
`ThemeData` for you. Your app bar, scaffold and buttons then take the same look as the
generated tree, because the tree reads `Theme.of(context).colorScheme` / `.textTheme` first and
falls back to `AisetTheme.of(context)` only for the semantic roles Material does not have
(secret mask, validation states, tree indentation, density, reveal highlight).
If you build your **own** `ThemeData` instead, merge the facets into it with
`AisetTheme.themeDataWith(myThemeData, theme: resolved)` — it adds only the
extensions and touches no other field of your theme (see
`packages/aiset_flutter/test/shell_theme_test.dart` for the shape).

`AisetTheme` also ships `defaultDark` (`AisetTheme(colors: AisetColors.dark())`).
One design rule the examples follow and that a host should copy
(`SPEC_.md` amendment 48, decision D5): a **color** token from a file or from user
settings applies to the **light** variant only; brightness-neutral tokens (font sizes, density,
spacing, radius) apply to **both**. A light-tuned accent stored in the settings document can
then never contaminate the dark scheme.

The library **never installs a theme on you**: `AisetEditor` renders with whatever
is ambient, and the defaults are the shipped token set. The full
customization ladder (host theme → tokens → `rowDecorator` → custom editors and
bindings → fragments) is `SPEC.md` amendment 16; only the levels named in this document
exist today.

## 13. Extensions and contributions

Everything pluggable is **registry- or parameter-based and reachable only from trusted Dart code.
Nothing is ever registered by data arriving from a server** (`SPEC.md`
amendment 23; the one exception class, a server-contributed **descriptor
fragment**, is data-only, is mounted explicitly, and never registers behavior).

What you can contribute today:

- **Descriptor typedefs** — `AisetBootstrap(typedefSources: [text, …])`, shared node
  definitions the descriptor references.
- **Descriptor fragments** — `AisetBootstrap(fragments: [DescriptorFragment(source: …,
  mount: '/path')])`, contributed sections mounted at a JSON Pointer, with a primary
  fragment owning a subtree. Useful for a plugin system where several teams
  contribute parts of one settings page.
- **Value layers** — `AisetBootstrap(layers: [MountLayer(…)])`, mounted data layers
  in precedence order (highest first) merged over the stored document by the
  amendment-7 merge rules. `${VAR}` resolution itself is the injected `Resolver`:
  the library reads **no** process environment, so you hand it the maps you decided to
  expose (this is where an `env` policy is satisfied without the library
  touching `Platform.environment`).
- **Semantic probes, after-save hooks, application callbacks, audit sinks** — §10. A
  probe may refuse a candidate before the write, which is the sanctioned way to add
  host-specific invariants without touching the pipeline.
- **A custom `AisetStorage` adapter** — implement the port (capabilities, read,
  compare-and-swap, create-if-absent) and pass it in `AisetBootstrapSourceLocal` /
  `…SourceHostApi` / `…SourceRemoteApi` as your mode requires. Declare only
  what you can honor.
- **Contributed editor content** — the `rowDecorator` slot today (§6); the richer
  override levels are later stages.
- **A translator** — §11.

Deferred by standing decision, so do not plan against them yet: the MCP facade
(`SPEC_.md` amendment 33), the descriptor lifecycle-hook **dispatcher** (grammar is
accepted; binding execution answers `UNSUPPORTED_CAPABILITY`, because upstream has
none), and the `aiui` host integration surface (`SPEC.md` amendment 35). The AI assistant
connection is a **library** feature of the Flutter layer in the plan, and `aiset_flutter`
must not hard-depend on the AI packages; it is not built in this revision, and no
affordance for it appears in the UI.

## 14. Owning and disposing

- **You own the `AisetEditorController` you constructed.** The editor widget must
  **not** dispose a controller it was handed; you call `controller.dispose()`. The
  convenience shells dispose controllers they created **internally**, and
  `AisetSettingsApp` does not dispose a controller passed to it.
- `AisetEditor` listens to the controller only while mounted: it adds its listener in
  `initState`, removes it in `dispose`, and re-hooks on a controller swap. Swapping
  `controller:` on a live editor is supported and resets the panels and the
  inline editor.
- **You own the `AisetService`.** One service per storage owner is the
  supported shape; several controllers may share it (that is how `showcase` models two
  windows), and each holds its own draft. Remember the export/
  read cache consequence of two services over one store (§7).
- `service.register(...)` replacing an id drops that document's cached state — which is
  what a descriptor reload looks like.
- The **storage adapter** is yours too: the library never closes a file or a
  transport you handed it.

## 15. Honest degradation

A host is expected to be able to say "no" in a way a user can read. The library does
this in three places, and a build for a target with no adapter should do the same:

- A **declining stub** instead of fake persistence: both examples have a
  third `runtime_source` variant for a target with neither `dart:io` nor
  `dart:js_interop`, which compiles and shows an information screen.
- A **missing capability is surfaced, never emulated**: no LKG chain says so, a
  backend that validates nothing says so, localStorage's no-cross-tab rule says so.
- A **refusal names its stable code**: the UI paints the code from the
  amendment-26 set, and a host-side failure keeps the host's own code so the two
  classes stay distinguishable.

The `AisetBootstrapOutcome` on a session-less result is the same idea at
connection time, and the seven values never collapse into one
another: `loaded` is distinct from `seeded` and from `recovered_from_lkg`
(a fallback is reported, not folded into a plain load), and a
no-session answer distinguishes `invalid_parameters`,
`first_run_blocked` (absence confirmed, a seed offered, but the
backend's nature refuses the create) and `failed` (the source was
unavailable or forbidden — surfaced as itself, never as absence —
or was invalid and the fallback produced nothing valid). None of them
silently becomes "the document is empty".
