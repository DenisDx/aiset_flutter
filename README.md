# aiset-flutter

A comment-preserving **JSON5 settings editor library for Flutter**, with a pure-Dart
core that is behaviorally compatible with the Python `aiset` reference implementation.

You give it a **descriptor** (a JSON document that declares your settings: types, ranges,
enums, defaults, secrets, read-only and const rules) and your **settings document** (JSON5,
comments and formatting intact). It builds the editor UI for you, validates every edit
against the descriptor, keeps an offline draft, writes through a revision-checked
compare-and-swap, and never loses the bytes it did not touch.

Nothing in the library opens a file, resolves a path or touches a socket by itself: storage and
import/export destinations are chosen and provided by **you**, the host. The one built-in
default is for **web** builds that wire no seam, where Export uses the browser's own download
and Import uses its file picker — a host seam always overrides it.

## What is here

| Path | What it is |
|---|---|
| `packages/aiset_core/` | Pure Dart: the lossless JSON5 CST, the descriptor compiler, the placeholder resolver, the validator, the merge, the service pipeline (revisions, permissions, doctor, import/export, last-known-good, subscriptions), the storage port, `AisetBootstrap`. No Flutter dependency. |
| `packages/aiset_flutter/` | The Flutter layer: `AisetEditorController` (headless editor semantics), `AisetEditor` (the generated tree UI), the optional shells `AisetSettingsPage`/`AisetSettingsApp`, the theme/style token layer, the ARB chrome resources, and the host seam contract types for Export and Import. |
| `packages/aiset_storage_io/` | The `native_file` local adapter: cross-process sidecar lock, atomic replace, ordered durability, the `.back` backup chain and last-known-good read-back, conflicted copies. |
| `packages/aiset_storage_web/` | The browser adapters: `web_local_storage` and `web_indexed_db`. |
| `packages/aiset_storage_host/` | The `host_api` bridge over an adapter object **you** provide. |
| `packages/aiset_remote/` | The `remote_api` HTTP clients for the `aiset_service` and `document_api` backend profiles. |
| `examples/basic_editor/` | The quick-start host: connection glue only, **no editor UI code**. |
| `examples/showcase/` | The operational-surface host: wires the real Import reader and Export sink, the Doctor repair panel, the Last-known-good panel, the live change-event subscription, and the honest stored-but-apply-failed pair. |
| `docs/` | [`overview.md`](docs/overview.md) ·
             [`build-from-source.md`](docs/build-from-source.md) ·
             [`integration.md`](docs/integration.md) ·
             [`grammars.md`](docs/grammars.md) (a technical record of the accepted regex dialect, the bounded-integer policy, the array-merge rules and the JSON5 accept/reject frontier with its comment-ownership model). |
| `fixtures/` | The generated compatibility corpus and its provenance record. |
| `TEST.md` | How to run every suite in this repository. |

## Requirements

- **Flutter 3.47 or newer / Dart 3.13 or newer** (`aiset_flutter`'s published floor is
  `flutter: ">=3.47.0"`, `sdk: ^3.13.0`). Everything under `packages/` except `aiset_flutter`
  is pure Dart and needs no Flutter at all.
- The library packages' dependency set is deliberately tiny:
  `aiset_core` depends on nothing; `aiset_flutter` depends only on Flutter,
  `flutter_localizations` (from the SDK), `intl` (the gen-l10n placeholder
  formatter) and `package:web` (the browser bindings of its optional web
  Export/Import default, see Usage), plus `aiset_core`; the adapters add only
  `package:web` too (browser bindings). Plugins such as `path_provider` exist in the
  **examples only**, never in the library.
- No network, no browser, no emulator and no Python are needed to **build or run**
  a host app. Python is needed **only** to regenerate `fixtures/python_compat/`.

Verified platforms in this project's development environment: **Flutter Web** and
**Android**. Other platforms compile against the same public API but
have not been built or run here, so no claim is made about them. See
[`docs/build-from-source.md`](docs/build-from-source.md).

## Install

The packages are not published to a package registry yet, so consume them **from this
repository by path**, exactly as the two examples do. In your app's `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  aiset_flutter: ^0.1.0
  aiset_core: ^0.1.0
  aiset_storage_io: ^0.1.0     # native/mobile/desktop file storage
  aiset_storage_web: ^0.1.0    # browser builds

dependency_overrides:
  aiset_core:
    path: <path-to>/aiset-flutter/packages/aiset_core
  aiset_flutter:
    path: <path-to>/aiset-flutter/packages/aiset_flutter
  aiset_storage_io:
    path: <path-to>/aiset-flutter/packages/aiset_storage_io
  aiset_storage_web:
    path: <path-to>/aiset-flutter/packages/aiset_storage_web
```

Then `flutter pub get`. Only the adapters you actually depend on are compiled; an app that
installs none of them still gets a working editor over whatever `AisetStorage` object it
supplies itself.

Do **not** add a plugin dependency (for example a file-picker or `path_provider`) to
the library side of your split — the library packages enforce their own
dependency limits in tests, and the examples' `path_provider` use is example-only glue.

## Quick start

The smallest complete connection: pick an adapter, run `AisetBootstrap`,
hand the session to a controller, and render it.

```dart
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';

final storage = AisetNativeFileStorage('/absolute/path/to/settings.json5');

final result = await AisetBootstrap(
  source: AisetBootstrapSourceLocal(storage),
  documentId: 'myapp.settings',
  principal: Principal.demo(),          // your own Principal in a real host
  descriptorSource: descriptorText,     // the descriptor JSON, as text
  seedText: seedSettingsText,           // written ONLY on a confirmed absence
).run();

final session = result.session;
if (session == null) {
  // An honest refusal (absent-and-unseedable, invalid, forbidden, unavailable).
  // `result` names the class; nothing was guessed or overwritten.
  throw StateError('aiset bootstrap failed: ${result.summary}');
}

final controller = AisetEditorController.fromBootstrap(session);

// The one-liner shell — the only place the package creates a MaterialApp.
runApp(AisetSettingsApp(controller: controller));
```

Under your own `MaterialApp`, embed the page or the editor instead:

```dart
Scaffold(body: AisetSettingsPage(controller: controller))
```

```dart
AisetEditor(
  controller: controller,
  exportSink: myExportSink,      // `AisetEditor` only, not the shells
  importReader: myImportReader,
)
```

`AisetEditor(controller: controller)` on its own creates no `MaterialApp`, no router and no
theme, and renders bare — which is what an embedded, host-styled tree wants.

The same connection with a browser backend uses
`AisetWebLocalStorageStorage.forDocument(namespace: …, documentId: …)` or
`AisetWebIndexedDbStorage`. localStorage declares **no** conditional write,
so a document on it must opt in explicitly to the limited
single-writer mode with `allowSingleWriterStorage: true`; the library refuses to
write through such an adapter silently. See
[`docs/integration.md`](docs/integration.md) for every mode, including `host_api` and
`remote_api`.

## Configuration

Everything the runtime needs is passed as **parameters** to `AisetBootstrap`
before any storage is touched. It reads no process environment, no `.env` file and no
config of its own: deciding *where* those parameters come from is the host's job and is
the host's to document.

| Parameter | Meaning |
|---|---|
| `source` | The storage mode plus the adapter object you constructed: `AisetBootstrapSourceLocal`, `…SourceRemoteApi` (with `profile:`), `…SourceHostApi`, `…SourceMemory`. A mismatch between the named mode and the adapter's own declaration is refused, never silently corrected. |
| `documentId` | The addressable id. A user-facing API takes this, never a file path. |
| `principal` | Who is acting, and which of the nine `settings_*` permissions it holds. This is what gates reads, writes, secret access, LKG and secret export. |
| `descriptorSource` | The descriptor your document is validated against. |
| `seedText` / `seedPolicy` | The initial document, written **only** through the adapter's create-if-absent over a **confirmed** absence. A failed or unavailable read is never treated as absence. |
| `lastKnownGood` | The backup-chain seam, wired only from an adapter that really declares `loadLkg` (the `aiset_storage_io` chain). No seam means no LKG promise — and the UI says so. |
| `resolver` / `typedefSources` / `fragments` / `layers` | The `${VAR}` value layers, descriptor typedefs, mounted descriptor fragments and mounted data layers. |
| `allowSingleWriterStorage` | Your explicit acceptance of an adapter with no conditional write. |
| `limits` | The resource-limit profile (lengths, ranges, the pattern budget). |
| `service` / `audit` | Register this document into an existing `AisetService`, and receive its audit events. A sink is host code, so an optional `onAuditSinkFailure` listener reports a sink that throws; the durable write result of that commit is never corrupted by it. |

**Visual style** is configuration too, not a fork: `AisetStyleTokens.fromMap` /
`aisetThemeFromTokens` accept a flat token document (colors, font sizes, spacing, radius,
density) and resolve it over a base `AisetTheme`, which projects into a
standard Material 3 `ThemeData` via `AisetTheme.toThemeData()`. Unknown keys are ignored and every
ignored or malformed value is reported, so a broken style file degrades instead of failing. The
format and the precedence rules are in [`docs/integration.md`](docs/integration.md).

## Usage

The generated editor renders the whole descriptor tree: sections and nodes, per-leaf state
(absent, explicit null, false, zero, empty string, default-applied are six distinct states and
are drawn distinctly), validation chips per path, the absent-keys view, search and reveal,
and inline edit / add / rename / move commands. Each row starts with the setting name and
value; the quieter group beside them shows the type and flags such as *read-only* or
*protected*, and the raw key and type live under a **technical details** toggle —
security and error states are never hidden by it. Any read-only **display** text in a
row — the setting name, the value line (a masked secret selects only its mask),
the stored key path, the descriptor description and a validation message — is
selectable: drag over it with a mouse and copy with Ctrl/Cmd+C. This is deliberately
a pointer capability with no per-cell toolbar or handles, so it adds no chrome; touch
keeps scrolling the tree, and the `⧉` copy affordance and the Source view remain
available. A plain `bool` or `enum` is a labeled switch or selector rather
than a text field. Every control is keyboard-operable
(ENTER or SPACE, with a focus ring drawn from your own theme), and every interactive
control shows its localized hint as a help bubble on hover and on long press and publishes
that same string as its accessible name (the two inline text fields publish the name and are
the one documented exception, pending decision). Small controls that must not
dominate their row carry a text glyph instead of a word — `⧉` copy, the `+`/`−` row
toggles, and the two `⊞` / `⊟` quick buttons — and their word lives in exactly that hint.
These labels are informational. **Every command goes back through the
service pipeline** — the UI advises with permission and capability checks, and the service
decides.

Day-to-day loop: edit → the draft accumulates staged operations → **Validate** previews the
candidate → **Apply changes (N)** commits the whole batch as one conditional write or not at
all. A `REVISION_CONFLICT` preserves your draft untouched so you can re-read and
rebase; an edit you stage while a write is in flight is not swept up by that write.

The **`Tools…`** overflow holds the five document commands (Source, Export,
Import, Doctor, Last known good) plus the four view commands. Their availability is honest
(§ "no seam, no command"), and the
entries exist only while the menu is open (it is a floating surface, not an inline
list):

- **Source** — shows the document's stored source text, and its descriptor.
  `Edit` turns the same panel into a raw editor: `Validate` runs the real dry-run
  pipeline and `Save` replays that reviewed candidate as a
  `ImportMode.replaceDocument` commit — the same conditional, revision-checked
  write gate as any other commit, never a new one. Raw editing is refused while a
  draft is staged, because a raw save replaces the whole document.
- **Import JSON5** — enabled by your `importReader`, or by the browser default on a web
  build. Reads a source through
  your seam, runs a real dry run, and reviews it in the order a reader needs: the file,
  what will change, what happens to local secrets, the merge options, the resulting
  candidate under **Show details**. The commit is bound to the candidate that was
  actually reviewed, and it goes through the same permission, boundary and
  revision-checked write checks as any other commit. The shipped panel merges and stays strict;
  the core API additionally offers whole-document replacement (`ImportMode.replaceDocument`)
  and, in either mode, two optional import policies for a headless host — what to do with a key
  the descriptor does not declare, and a host map of values for declared nodes the candidate
  omits. See [`docs/integration.md`](docs/integration.md).
- **Export JSON5** — enabled by your `exportSink`, or by the browser default
  on a web build. Exports the saved version through
  `exportDocument`; secret values are omitted unless you explicitly turn
  secret export on, which needs both secret permissions plus a separate confirmation tick.
- **Doctor** — reports the document's problems, lists the three repair classes with the reasons
  each skipped item was skipped, and applies only the classes you select.
- **Last known good** — a live, read-only query of the backup chain. It
  reports which of the five outcomes it got and offers to hand a recovered copy to the Import
  review; it never silently replaces your document.

The library also supports **live updates**: `AisetEditorController` holds one
change-event subscription over its document, so a commit from another window or another actor
is adopted by the open editor without a Reload tap — unless you have an unsaved draft, in which case
the draft is never silently re-based and your next write reports the conflict instead. A principal
that may not read a secret subtree never receives that subtree's change events.

Secret values are masked in the UI by default with an explicit reveal, are absent from the default
export, from events the principal may not see, and from every AI-facing surface.

Chrome text (labels, hints, refusals, empty states) comes entirely from the
package's ARB resources — `app_en.arb` today, the other first-stage languages are pending —
so adding a language does not require editing library code.

### The source seam: `editSource` / `validateSource`

A headless host that owns its own persistence and revision/CAS can validate
or edit a JSON5 **source string** against a descriptor with no storage and
no registration. `editSource` and `validateSource` (exported from
`package:aiset_core/aiset_core.dart`) take exactly what the host already holds for a
`register` call — `descriptorSource` (plus optional `typedefSources`,
`fragments`, `layers`, `resolver`), the `source` string, the `principal`, `limits`,
and for `editSource` the `operations` batch. `editSource` returns a source-preserving
`CandidateOutcome`, `validateSource` an `AisetIssueList`; both default to
`Limits.defaultProfile` and the `kSourceSeamOrigin` origin label. Neither touches a
storage port and neither needs an `AisetService`. Both are for **text** JSON5 documents
you intend to parse: an opaque (vault) document is not a seam subject — the placeholder
descriptor is not a "works-with-anything" descriptor, and validating a vault body
through the seam proves nothing about it. Opaque documents live on the byte port instead
(see below). The two entry points mirror
`AisetService.applyOperations(dryRun: true)` and `AisetService.validateDocumentSource`
and are pinned to agree with them on the shared case matrix.

Two contracts differ on purpose and are documented at the functions themselves. The
seam's result is **UN-PROJECTED**: a `secret` value the batch did not address appears in
`candidateText` verbatim even for a principal that lacks `read_secret`, so a host
that shows a seam result to a client must apply its own redaction with the existing view
helpers first (the registered read path takes the opposite posture and REFUSES an
inaccessible raw source — see the marker note below). And the seam gates on
`AisetPermission.validate`, not `write`: it persists nothing, so a refusal to
write is not what the seam is checking. A host that then saves the returned
text does so under its own authority, outside the library.

An unparseable `source` **throws** `Json5ParseException` on `editSource`,
exactly as `buildCandidate` does; `validateSource` reports the same case as
one `parse` issue and never throws — the shape `validateDocumentSource` uses for
an external candidate. `ARCHITECTURE.md` §3.3 records the invariants this rests on;
the code's own dartdoc and the header of
`packages/aiset_core/lib/src/pipeline/candidate.dart` state what the seam deliberately
does not do. The requirement is tracked as **A-P1** of the compatibility update
(`proposal_aiset_flutter_update1.md`).

### Opaque documents

A document may be registered `opaque: true` (`AisetDocumentRegistration`).
Its **bytes are never parsed or validated** by aiset: the library enforces only
`Limits.maxFileSize` — checked by the adapter, which is the only place that
sees the bytes — and the revision/CAS protocol, and reports
`AisetStorageCapabilities.validationAuthority` as `none` for its store. The
discriminator between an opaque-capable store and a text-only one is the capability flag
`supportsOpaque` (`false` by default, so an adapter that has not opted in says
so); `validationAuthority` alone does not distinguish them because several text
adapters already report `none`.

Storage adapters that support the mode implement `AisetOpaqueStorage` alongside
`AisetStorage` — the byte port is `readBytes` / `compareAndSwapBytes` / `createIfAbsentBytes`,
returning `AisetOpaqueDocument` (bytes, revision, `loadedFrom`, metadata). Two adapters
ship it today: `AisetMemoryOpaqueStorage` in `aiset_core` and the
`aiset_storage_io` native file adapter, which carries both interfaces on one class so the
opaque path shares the same cross-process lock, quota check and durability-ordered
atomic replace as the text path. The remaining adapters (the two browser ones, the host
bridge, the two remote profiles) stay text-only and simply do not implement the interface;
the opaque blob is deliberately NOT carried through a Dart `String`, so a
host that needs a byte-safe transport on the remote paths must design one
(see `proposal_aiset_flutter_update1.md` D-B for the phasing).

The service-side entry points are `AisetService.readOpaque(documentId, principal:)`
(gated on `AisetPermission.readSource` — the body IS the raw stored source; there is no
effective/parsed view) and `AisetService.writeOpaque(documentId, bytes:,
expectedRevision:, principal:)` (gated on `AisetPermission.write` — the same gate
`applyOperations` uses outside a dry run, because a whole-blob replacement is the same
durable act). An opaque document's only write is the whole-blob replacement; the
initial create is the host's own `AisetOpaqueStorage.createIfAbsentBytes` on the adapter,
which the service does not wrap in the shipped core. A non-opaque registration reached
through `readOpaque` / `writeOpaque` is refused `BAD_REQUEST`, and an opaque registration whose
adapter does not implement the byte port (or declares `supportsOpaque: false`) is refused
`UNSUPPORTED_CAPABILITY` — never silently routed through the text port.

An opaque registration carries `kOpaquePlaceholderDescriptor` as its `descriptorSource`: the
smallest always-valid descriptor (an empty object root), because `AisetDocumentRegistration`
requires a compiled descriptor for its revision plumbing. That placeholder is NEVER used to
validate, resolve, project or interpret the opaque body. Every parse-implying surface on
`AisetService` (`load` / `reread` / `get` / `getTree` / `applyOperations` /
`validateOperations` / `setValue` / `validateValue` / `validateDocumentSource` /
`importDocument` / `exportDocument` / `doctor` / `confirmApplied` / `revisionPair`, and also
`descriptorSourceOf` / `subscribe` / `loadLkg`) refuses an opaque registration with
`UNSUPPORTED_CAPABILITY` — and the same guard sits one layer down at the engine's own doors
(`buildCandidate`, `validateResolved`), so even a public call that bypasses
`AisetService` cannot make the library parse the vault. The requirement is tracked as
**A-P6** of the compatibility update (`proposal_aiset_flutter_update1.md`).

### The `REDACTED` key marker

`REDACTED` as an object **key name** is rejected on every write route. An
operation route (`set`, `add`, `rename`) answers the batch's one `operation` veto;
the Import commit — merge or replace — answers the code-level `FORBIDDEN`
its `read_only` and `const` gates use, because an import has no staged
operation to blame. Either way the refusal names the position and never a value.
This library never **produces** a redacted representation:
`AisetSnapshot.sourceText` refuses an inaccessible raw source with `SECRET_ACCESS_DENIED`
rather than returning a redacted copy, so there is no redacted string to
leak back as an original. The marker can therefore only arrive from a host's own
redacted view being pasted back as input, and the gate exists to stop that
hostile input from silently persisting as a real key. It is rejection, not a redaction feature:
nothing in a read, view, export or import-preview path emits or consults the
marker. The refusal is asked only of the key NAME a write
**creates**; overwriting or removing a `REDACTED` key the document
already holds is allowed, so a host's legacy row stays repairable. The gate is
policy, not an option a host turns on or off. The requirement is tracked as **D4** of
the same compatibility update; `ARCHITECTURE.md` §3.2 and §3.3 point at the rungs in
`packages/aiset_core/lib/src/pipeline/authorization.dart` and in the Import candidate gates
of `service.dart`.

### Selecting and copying tree text

Read-only display cells of a row are individually selectable — drag across
the setting name, a value line, a stored key path, a description or a validation message,
then copy with Ctrl/Cmd+C. Selection is per cell rather than across the whole tree, so it
adds no toolbar and no new strings, and it does not intercept gestures the tree already
owns: a touch drag still scrolls, a click still opens the inline editor, a held press still
raises the help bubble, and a selectable cell adds no keyboard focus stop. A masked
secret exposes only the mask, never the value behind it. Interactive labels (editor fields,
toggles, chips, commands, the search field) are deliberately not selectable, because
selecting a label is not what a user means there. The whole raw source stays separately
selectable in the **Source** view.

## Run the examples

Both examples are ordinary Flutter apps.

```bash
cd examples/basic_editor
flutter pub get
flutter run -d web-server --web-hostname 0.0.0.0 --web-port 8080   # browser
flutter run                                                            # device / emulator
flutter build apk --debug
flutter build web
```

```bash
cd examples/showcase
flutter pub get
flutter run
```

The examples resolve their runtime document directory in three tiers (an explicit
`--dart-define=AISET_RUNTIME_DIR=…`, then the app's own documents directory, then the working
directory) and print the winner to the dev console; each example's `README.md` documents
the reset path. Editing a bundled seed asset changes what a **first** run starts
with, never an existing runtime document.

## Testing

`TEST.md` is the protocol: the per-package commands, the functional suites, the hygiene scans,
the compatibility-corpus rules, and what cannot be verified in a given environment. The
compatibility corpus is committed data, so a fresh clone runs its whole suite
with no Python installed.

## License

MIT — see [`LICENSE`](LICENSE). Each package and each example carries the same notice. The
generated compatibility corpus under `fixtures/` derives its expected values from the upstream
Python `aiset` reference implementation; its attribution is
[`fixtures/NOTICE.md`](fixtures/NOTICE.md).
