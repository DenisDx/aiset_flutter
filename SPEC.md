# aiset-flutter specification

This specification defines the product contract, not a claim that every feature ships. Section numbers
are stable so that existing references to amendments 1–49 (including 24a) still resolve.
Section 28 contains the acceptance matrix. [ROADMAP.md](ROADMAP.md) defines the release
boundary; [ARCHITECTURE.md](ARCHITECTURE.md) describes the implementation.
The source amendment records mark §§47–48 and both core merge layers in §49 implemented.
That record is not a certification of the import UI or of upstream Python parity.

`aiset-flutter` is a standalone Dart/Flutter settings library with a native Flutter editor.
Compatibility is behavioral, not structural (§§24, 30, 32, 38). The authority is the newest
`main` of [Python aiset](https://github.com/DenisDx/aiset); code and tests take precedence
over prose. The verified local reference and [corpus record](fixtures/BASELINE) both identify
`d4adb45cff867811e69c7439f22a9df93b0d01a9`. This identifies the evidence, not a permanent pin.
Recheck and record the actual commit on each generation. **MUST** is mandatory, **SHOULD**
recommended, **MAY** optional. API examples describe contracts, not proof of availability.

## 1. Purpose, portability and project boundaries

- The library MUST be connectable without copying its sources, without a separate Python backend and
  without mandatory AI. It MUST run in mobile and desktop Flutter apps and in Flutter Web. The core
  MUST be usable from pure Dart.
- The library MUST own: source parsing and editing; descriptor compilation, value resolution and
  validation; revisions and the write pipeline; staged changes, tree, search and editors; storage and
  transport adapters; the API for connecting helpers, validators, AI providers and extensions; and the
  library AI assistant when the optional AI package is installed.
- The host MUST own its domain code, authentication, document placement, permission granting, runtime
  application of settings and credential delivery through the resolver. The host MUST NOT duplicate
  library algorithms.
- A minimal application MUST consist of: bootstrap connection parameters for one of the three storage
  modes, config and descriptor assets, localization and style parameters, and explicitly connected AI
  modules. For the standard editor the host MUST NOT need to write its own settings screen.
- Repository layout (package names normative; the physical split may be refined before implementation
  without changing architectural boundaries): `packages/aiset_core` (pure Dart: parser, descriptor,
  service, memory store), `packages/aiset_flutter` (widgets, controllers, theme, localization, app
  shell), `packages/aiset_storage_io` (file store, locks, backups; native only),
  `packages/aiset_storage_web` (localStorage and IndexedDB, different guarantees),
  `packages/aiset_remote` (`aiset_service` and `document_api` HTTP profiles),
  `packages/aiset_storage_host` (bridge to a provided host storage API), `packages/aiset_ai`
  (assistant, tools, proposals, provider interfaces), `packages/aiset_ai_openai` (OpenAI-compatible
  provider), `packages/aiset_mcp` (optional MCP facade); `examples/basic_editor`, `examples/showcase`,
  `examples/ai_assistant`, `examples/remote_editor`, `examples/extension_host`;
  `fixtures/python_compat`, `fixtures/preservation`, `fixtures/descriptors`; `tool/`; `docs/`.
- Package dependencies MUST point from adapters and UI toward core, never the reverse. `aiset_flutter`
  MUST provide convenient exports for ordinary consumers but MUST NOT pull AI, native file APIs or a
  server as mandatory dependencies. Production code MUST NOT import examples. Examples MUST import the
  public API only; access to `lib/src` is forbidden.
Build and test independence from operator tooling is specified in §37 (LIB-04).
Reference: acceptance IDs LIB-01, LIB-02, LIB-03, LIB-04.

## 2. Document model, views and immutability

- One `AisetService` MUST be able to register several allowlisted documents. For the `aiui` host exactly
  one main `AppConfig` document is registered; UI, AI, provider and plugin settings are branches of it
  (that aiui-specific convention is deferred by amendment 35; the multi-document capability is not).
  Other documents are permitted only by explicit host architecture, never as hidden independent
  per-module settings.
- Registration MUST carry documentId, storage mode (`remote_api`, `host_api` or `local`), adapter
  reference, descriptor source, typedef sources, fragments, resolver and access policy. User-facing APIs
  MUST accept a documentId, never an arbitrary file path.
- The library MUST distinguish four views: stored/source (original JSON5, comments, placeholders);
  effective (computed values, defaults, provenance); active (values applied by the application); draft
  (unsaved editor operation sequence).
- Absent, explicit null, `false`, zero, empty string and default are six distinct states. Metadata and
  provenance MUST NOT be written into user values.
- A snapshot MUST be immutable from the consumer's point of view; changes MUST go through the service
  pipeline, never by mutating a returned `Map`.
Reference: acceptance IDs DAT-01, STO-06.

## 3. JSON5 parsing and source preservation

- A lossless syntax-tree/token model bound to the source text is mandatory. Plain decode → Map → encode
  is NOT an acceptable JSON5 editor.
- Supported constructs, fixed by the compatibility corpus: `//` and block comments, single and double
  quotes, unquoted keys, trailing commas, Unicode, escaped strings, CRLF/LF, BOM, missing final newline,
  and quoted or unquoted `${VAR}` / `${VAR:-default}` placeholders.
- An unsupported token MUST be rejected with its position, never silently normalized. Duplicate keys are
  an error. Non-finite numbers MUST NOT reach ordinary JSON transport without an explicitly agreed
  representation.
- Write rules, all mandatory:
  1. Unchanged regions keep the original UTF-8 bytes.
  2. Comments keep their ownership of the corresponding field or element.
  3. Moving an array element moves its comments with it.
  4. Rename changes the key in place and is not performed as remove plus add.
  5. A placeholder is not replaced by a resolved secret on save.
  6. If safe preservation is impossible, return `COMMENT_PRESERVATION_CONFLICT`.
  7. A dry run and any pre-commit failure leave the source byte-for-byte unchanged.
- The offset model MUST explicitly separate UTF-8 byte offsets from UTF-16 string offsets; error
  positions and splices MUST NOT break on emoji and surrogate pairs.
Reference: acceptance IDs SRC-01, SRC-02.

## 4. Addressing: JSON Pointer and mount grammar

- The editing API MUST address nodes with JSON Pointer: root is the empty string, `/` is a key with an
  empty name, `~0` and `~1` escapes are supported. A numeric object key is not an array index. Dotted
  paths MUST NOT be used instead of Pointers in operations.
- The additional mount grammar MUST stay compatible: `workers.myworker`, `workers.items.[id=myworker]`,
  and escaped dots inside a key. Zero or multiple matches for an identity selector are an explicit error.
- Mount grammar and JSON Pointer are different API types and MUST be documented as such; conversion
  between them MUST be explicit.
Reference: acceptance IDs OPS-01.

## 5. Descriptor grammar and Flutter extensions

- The base envelope MUST stay compatible with Python `descriptor_version: "1.0"` (`descriptor_version`,
  `project`, `config_version`, `root`).
- Portable constructs: types `string`, `int`, `number`, `bool`, `null`, `object`, `array`, `union`,
  `any`; `required`, `nullable`, `default`, `enum`, `const`; `minimum`, `maximum`, `min_length`,
  `max_length`, `pattern`; `min_items`, `max_items`, `unique_items`; `children`, `children_options`,
  `additional_children`, `key_pattern`, `key_enum`, `id`; `description`, `title`, `ui`, `env.allowed`,
  `env.convert`; `secret`, `read_only`, `apply`; `typedef` and `typedef_sources`; descriptor
  fragments; validators, helper and hooks as declarable capability bindings.
- All structural restrictions carry over from the Python compiler and tests, including: `required` with
  `default` is incompatible, `enum` with `const` is incompatible, `key_pattern` with `key_enum` is
  incompatible, constraints inappropriate for scalar types are forbidden, typedef collision and
  cycle detection are errors, and shadowing of primitive types is not allowed.
- Unknown project metadata MUST be preserved, MUST NOT be executed, and MUST emit
  `UNKNOWN_DESCRIPTOR_PROPERTY` in development diagnostics. Strict validation turns unknown properties
  into errors. Arbitrary metadata MUST NOT be recursively interpreted as commands.
- New Flutter fields MUST NOT be presented as base Python 1.0 grammar. They use the namespaced envelope
  metadata `x_aiset_flutter` with its own `extension_version` and per-node entries keyed by data JSON
  Pointer, e.g. `"/audio/strength": {"primary": {"all": [{"path": "/audio/denoise", "op": "eq",
  "value": true}]}}`. The Flutter compiler recognizes the extension; a legacy Python validator may
  report unknown metadata, which does not mean the descriptor is fully compatible. Export to legacy mode removes the
  extension metadata from a separate export copy, never from the original.
The portable string and shared multilingual forms of `description` and `title`, their
language tags, stable keys and legacy export are specified in §§41, 43 and 46.
Reference: acceptance IDs DSC-01, DSC-02, DSC-03, SIM-01, HUI-11.

## 6. Resolver, variables and provenance

- Compatible tokens: `${VAR}` and `${VAR:-default}`. Resolution is single-pass: a variable value is data,
  not a re-executable template.
- Precedence: explicit host overrides → injected environment → injected dotenv mapping → inline fallback →
  descriptor or config default where applicable. `${VAR}` with an unset or empty variable yields an empty
  string; `:-` selects the inline default when the variable is unset or empty. Absent-versus-default
  behavior is verified by separate fixtures and is not conflated with the empty string.
- Resolution is allowed only when `env.allowed`. Conversion supports string, int, number and bool with
  exact format and range checks. The library MUST NOT read the global environment or a `.env` file without
  a host adapter. In Web, the environment mapping is a host-supplied source, not access to the user
  machine's environment. Server secrets MUST NOT be sent to the client to compute the effective view
  locally.
- Every effective value MUST carry provenance — source, default, override or environment, plus owning
  layer — without disclosing secret values.
Reference: acceptance IDs RES-01, SEC-01.

## 7. Merge, mounts and component contribution

- `merge(base, update, {preference, arrayMode})` MUST be a pure function. Objects merge recursively;
  for scalar, null, type and default whole-array conflicts, `preference` selects `base` (default) or
  `update`. Arrays are not automatically merged by id: §49 defines opt-in element-wise modes and
  identity. Merge does not delete object keys, does not preserve comments and does not
  replace the editing API. Merge MUST NOT mutate its inputs.
- For `aiui` the main config is `base` and a plugin's defaults are `update`, so user settings win — deferred
  with the rest of the aiui surface by amendment 35. The host defines the layer list and order; the library
  MUST NOT impose a universal policy.
- Descriptor fragments mount at descriptor coordinates (`/root/children/...`) with a free-space check. Data
  mounts are separate. Ordinary fragment composition MUST NOT overwrite an existing descriptor node.
- Intentional overrides are issued only through a separate trusted contribution API carrying target, owner,
  priority and explicit permission. A conflict without a resolving rule is forbidden. Changing the resulting
  descriptor changes `descriptor_revision` and invalidates stale drafts.
- Plugin effective defaults MUST NOT be silently materialized into source. Editing an inherited value
  creates an override in the main document; resetting an override returns to inheritance. Which operation
  applies depends on descriptor capability and node origin.
Reference: acceptance IDs MRG-01, EXT-01.

## 8. Revisions, concurrency and the write pipeline

- Separate `source_revision`, `descriptor_revision` and `active_revision` are mandatory. Internal
  layer, resolver and registry revisions are captured when a candidate is prepared and verified before
  commit.
- Writing and revision-bound validation require the expected source and descriptor revisions. Absent →
  `REVISION_REQUIRED`; mismatch → `REVISION_CONFLICT`. Automatically applying a stale draft over a fresh
  document is forbidden. The UI keeps the draft and offers reread, diff, rebase or cancel; after a rebase a
  new validation and a new confirmation of the changed candidate are required.
- In local mode these rules apply between two controllers or windows as well. An adapter claiming
  concurrent-write support MUST provide CAS or coordination across tabs, not only an in-memory mutex of
  one isolate. A restricted localStorage mode MUST explicitly declare the absence of that guarantee.
- Pipeline order is mandatory: authorize → check revisions → parse operations → build candidate → resolve →
  validate descriptor and semantic checks → verify preservation → pre-commit probe → recheck snapshot →
  commit → application handling → audit and subscriptions → result.
- Operation envelopes stay Python-compatible: `set` (`value_text`), `add` (`value_text`, `/…/-` append),
  `remove`, `move` (`from`, `path`), `rename` (`path`, `to`), `drop` (`path`). Operations apply
  sequentially to one candidate so later ones see earlier ones, including create-container-then-fill inside
  a single batch. The whole batch is saved by one write or not at all; this is not a distributed transaction
  and not a rollback of external actions.
- Permissions and restrictions for `required`, `const`, `read_only`, `secret` and fixed children carry over.
  `drop` is valid for an undeclared key and does not replace ordinary `remove`. `drop` admissibility inside a
  union considers all alternatives, and all affected descendants are checked.
- `apply` values are `live`, `reload`, `restart`; undeclared means `restart`; the strictest policy among
  changed paths determines the result. Result states: `applied`, `reload_required`, `restart_required`,
  `apply_failed`.
- A successful save is not a successful runtime apply. If a post-commit callback failed, the result MUST be
  `stored = true` with `apply_failed`; the library MUST NOT report as though the file were unsaved.
  `CommitReport` contains `committed`, `uncertain`, `revision`, `detail`; on uncertainty the state is
  re-read rather than the write blindly repeated.
- The host calls a public confirmation of a successful reload or restart, after which the active snapshot is
  updated. A no-op domain application is allowed only if the host genuinely uses the new live snapshots. The
  UI MUST show pending application separately from validation errors.
Reference: acceptance IDs OPS-01, REV-01, APP-01, STO-01.

## 9. Callbacks, subscriptions and capabilities

- Public pre-commit probes MAY reject a candidate before the write; post-commit observers MUST NOT cancel a
  committed result. All callbacks are bounded by timeout and cancellation semantics with a documented order.
  A long asynchronous probe MUST NOT hold a global storage lock; the snapshot is rechecked before writing.
- Subscriptions are filtered by document and path and return a cancellation handle. Events include changed
  paths, previous and current revision, application state and active revision. Permission filtering MUST NOT
  leak a secret subtree through events.
- Descriptor hooks and semantic validators execute only through the trusted registry. An unknown or
  unsupported mandatory binding MUST yield `UNSUPPORTED_CAPABILITY`, never silent success. Grammar
  acceptance and execution capability are different things.
Reference: acceptance IDs SEC-01, HUI-11.

## 10. Three persistent storage modes

- Each document selects exactly one mode and one authoritative source: `remote_api` (document on a remote
  backend, read and saved by the backend through an API); `host_api` (document in a host-defined place,
  read and saved by the host through a provided API); `local` (file or persistent device/browser storage,
  read and saved by a built-in adapter). The same editor and controller MUST work with all modes. Cache,
  effective snapshot and draft are not additional authoritative copies. The memory store remains for
  tests and temporary documents and is not a fourth persistent user mode.
- The persisted form is the original JSON5 text, not only a map of computed values; comments, placeholders
  and source formatting follow the preservation contract. Runtime state, resolved secrets and provenance are
  not written into user values automatically.
- `remote_api` MUST support two profiles. `aiset_service`: the backend provides aiset operations, tree,
  validation, revisions and apply. `document_api`: the backend provides source JSON5, a revision and a
  conditional save of the full candidate, while the library builds and validates the candidate locally.
  Local validation is not protection of the backend against an arbitrary client: server-side validation and
  access policy are a mandatory integration contract. If a backend performs no descriptor validation, that
  MUST be a declared capability and MUST NOT be presented as full `aiset_service` compatibility. The backend owns
  access, authoritative revisions, persistence and concurrent writes; backups, history and LKG
  exist only when the API declares support.
- In `remote_api` an offline draft is allowed with explicit indication. A network failure MUST NOT be
  treated as an absent document or as a successful save. After an indeterminate outcome the state is checked
  instead of a blind retry. Automatic fallback to local storage creating a second authoritative copy is
  forbidden.
- `host_api` minimal contract (names may change at API review, semantics are mandatory):
  `abstract interface class AisetHostStorage { Future<AisetStoredDocument> read();
  Future<AisetCommitResult> compareAndSwap({required String expectedRevision, required String sourceText});
  AisetStorageCapabilities get capabilities; }`. `AisetStoredDocument` carries sourceText, revision and
  permitted metadata. `AisetCommitResult` distinguishes committed, revision conflict, rejected and
  uncertain outcomes. Secret physical paths are not added to UI or AI metadata automatically. The host
  either provides atomic conditional write or honestly declares its absence; `read` plus unconditional write
  is not a safe concurrent write. Conditional write is mandatory for durable production storage; a legacy
  single-writer adapter is allowed only as an explicitly limited mode that must not claim
  concurrency protection. Backups, notifications and history are optional capability interfaces. The host
  MUST NOT reimplement the parser, descriptor validation, staged editor or AI tool loop.
- `local` backends: `native_file` (PC file, or a file in a directory accessible to a mobile app),
  `app_storage` (persistent private app storage on mobile or desktop), `web_local_storage` (source JSON5
  text in browser localStorage), `web_indexed_db` (additional browser persistent storage with
  transactions). localStorage support is mandatory as one Web option and IndexedDB does not cancel it. The
  backend is chosen explicitly, with no hidden substitution.
- For `native_file` the path and access policy are set at bootstrap; shipped assets are a seed only and never
  a mutable user file. For `app_storage` a namespace and document ID are set and no user-visible path is
  required. For Web, storage keys include the app namespace and document ID, JSON5 is stored as a string
  without decode-encode reformatting, and the adapter handles storage unavailability, quota and write
  errors. The UI MUST NOT show "saved" before the write is confirmed.
- localStorage MUST NOT claim multi-key transactionality. Where source, revision and backup metadata need an
  atomic update they are stored as one consistent envelope, or another explicitly chosen backend is used.
  Cross-tab writes are coordinated by a supported mechanism; a storage notification is not a lock. Full
  concurrent-write mode is allowed only with proven CAS or coordination capability; otherwise the documented
  single-writer/restricted mode applies, or IndexedDB is suggested. Silently promising no lost updates is
  forbidden.
- The physical location and durability boundary are reflected in the UI (browser storage, private app
  storage, or file). Clearing user storage MUST NOT be described as impossible data loss; export is the
  backup path.
Reference: acceptance IDs STO-01, STO-02, STO-03, STO-04.

## 11. Bootstrap, initial load, backup and restore

- Because the app must know which adapter to use before it can load the main `AppConfig`, bootstrap
  parameters are passed by the host when the runtime is created: storage mode, document ID, namespace, path
  or endpoint, credential references, and required descriptor references. Bootstrap is not a second
  independent store of functional settings.
- The host decides the bootstrap source — compile-time parameters, launch options, its own
  connection-choice storage, or onboarding — and the concrete method is documented. An endpoint needed
  before the first read MUST NOT depend solely on the contents of a file that has not been loaded yet. For
  `host_api` an adapter object is passed, not JSON containing executable code.
- Switching the source through the UI: verify the new connection → decide open-existing versus copy-current
  policy → show consequences → confirm → atomically switch the session binding. On error the previous source
  stays active. An unsaved draft requires an explicit user decision.
- Initial load sequence: select adapter from bootstrap → read source and revision → parse, resolve and
  validate against the chosen descriptor → build source and effective snapshots → hand results to the host
  and the editor.
- An absent document, an invalid source, a forbidden access and a network or storage failure are four
  different results. Seed or defaults are written only on a confirmed absence with an allowed initial-create
  policy; a read error never authorizes overwriting a document with defaults. Initial create uses
  create-if-absent or an equivalent so two launches do not overwrite each other. Descriptor defaults need
  not materialize into source before an explicit operation.
- Each adapter MUST declare `persistent`, `conditional_write`, `cross_context_concurrency`,
  `source_preservation`, `backup`, `history`, `load_lkg`, `change_notifications`, export access, and its
  validation authority level. A missing capability MUST NOT be imitated by an empty successful result; the UI
  explains the limitation. A remote or host backend without backup gets no LKG promise from a local
  non-authoritative cache. The memory store is explicitly marked ephemeral. Document size and storage quota
  are not conflated: a valid document within the library limit may not fit the chosen storage, which returns
  a storage error without damaging the previous version.
- Backup: depth is configurable for supporting adapters, with default 5 for native parity. A backup is
  created no more than once per editing session, where load or reload — not a widget rebuild — defines the
  boundary. `load` and `loadLkg` are separate calls. A fallback is reported to the host and MUST NOT
  overwrite an invalid current source; with no valid backup the result is `NO_VALID_BACKUP`. The host may
  request LKG after a failed domain startup probe. Destructive rollback and explicit history restore are
  different commands; restore is revision-checked and audit-logged. The browser equivalent preserves the
  chain and LKG meaning without promising `.back` files on disk. For `remote_api` and
  `host_api` physical backup is performed by the storage owner through its declared API.
Reference: acceptance IDs STO-05, STO-06, LKG-01.

## 12. Save As, Export and Import

- Action semantics: Apply and Save — apply the draft and save to the current authoritative source; Save As /
  Export JSON5 — write an external copy of the document; Import JSON5 — load an external file as the
  candidate for the current document; Open as document — optionally open a separate document without
  replacing the current one; Use as working file — optionally switch the native source to the selected file.
- Save As means export by default, not an adapter switch. Export and import are mandatory in all three
  storage modes. In Web export is a user-initiated download; native and mobile use the platform save or share
  mechanism. Cancelling the file picker is not an error and does not change state.
- Export emits the source document with comments, placeholders and formatting where the security policy
  allows. Resolved environment values, runtime state and secret-store contents are excluded. With a pending
  draft the user chooses the saved version or the validated candidate; exporting a candidate does not commit
  it. An invalid candidate is exported only by a separate "Export draft" command with a warning,
  never as an ordinary valid config.
- Direct secrets written as literal source values require a secret export policy and a separate permission.
  Safe export omits the entire secret field and labels the result a secret-stripped copy, even
  when the descriptor requires the missing field (§45). It is
  forbidden to promise both byte-identical source and removal of literal secrets. Credential references are
  exported as references. Secrets are never sent to a model to prepare an export. For a remote source,
  permissions are checked by the backend and export does not bypass a source or secret read ban.
- A successful export changes neither the revision, nor active settings, nor the authoritative source. An
  error or cancellation does not mark the draft saved.
- Import sequence: file selection → size and encoding check → JSON5 parse → version check → descriptor,
  resolver and semantic validation → candidate diff and review → confirmation → revision-checked commit
  through the current adapter → application policy live, reload or restart.
- Import replaces the whole document by default. Merge is a separate action with an explicitly chosen
  base/update policy and a preview; §49's array modes and secret pass apply only to merged imports,
  never to whole-document replacement. Replacement and merge MUST NOT be mixed without indication. Candidate
  source is not reformatted unnecessarily; when the whole source changes the user explicitly sees that the
  old file's comments may be replaced by the imported file's comments — a confirmed whole-document
  replacement does not violate the preservation contract for unrelated edits.
- Checked on import: supported version, allowed keys, types, limits, required values, references, and
  `read_only`, `const`, `secret` boundaries. Import grants no additional permissions. In remote mode the
  mandatory available server-side checks run, not only client-side ones. If the environment or server-only
  validators are unavailable, incomplete validation is displayed rather than unconditional validity; an
  ordinary commit requires the necessary authoritative checks to complete. Migrations are used
  only through the trusted migration pipeline.
- On error the current source, revision and active settings are unchanged, and the candidate can be fixed
  without losing the working configuration. If the revision goes stale after review, a reread and re-review
  are required, not an overwrite. Import never bypasses the remote or host API and never saves only to a
  local cache in secret. After commit, post-commit or application failure is reported honestly: `stored =
  true` may combine with `apply_failed`, and that is not called a cancelled import.
- Automatic AI repair is not started. Fixing through AI is a separate command with the usual proposal,
  validation and Apply.
Reference: acceptance IDs IO-01, IO-02, IO-03, IO-04, IO-05, IO-06.

## 13. Doctor and migrations

- Doctor is read-only by default. Repair classes are `clamp`, `coerce` and `drop_unknown`; `coerce` and
  `drop_unknown` are enabled explicitly and no class is applied without a user or host command.
- A fully repaired document is saved only if the result is valid. Parse errors, ambiguous unions, a missing
  `required` without default and other report-only cases are not fixed with invented values. `secret`,
  `read_only` and `const` ancestors are protected.
- Schema migrations are a separate trusted API: version gate → backup → dry run and diff → validation →
  atomic commit. A descriptor version change and a config version change are different events. A migration is
  not a hidden AI repair.
Reference: acceptance IDs DOC-01.

## 14. Public Dart API

- Mandatory high-level contract (names may be refined at API review; semantics are mandatory): construct
  `AisetService()`, `register(AisetDocumentRegistration(id, storage, descriptorSource, resolver))`,
  `openSession(documentId, principal)`, `session.load()`, then `AisetEditorController(session)`.
  Asynchronous storage MUST NOT block the UI. Resource ownership and `close`/`dispose` MUST be explicitly
  defined.
- Mandatory operations: `register`, `listDocuments`, `load`, `reread`, `loadLkg`, `get`, `getTree`,
  `validateValue`, `validateDocument`, `validateOperations`, `applyOperations`, `doctor`, `rollback`,
  `subscribe`, and descriptor diagnostics. `merge` and `resolve` MUST be usable without UI.
- The Config wrapper MUST provide immutable data, origin, revision, descriptorRevision, update and merge,
  mounts, reload, save through the service, and subscribe. The wrapper MUST NOT perform a raw bypass write.
- Typed errors MUST keep Python-compatible codes; the transport envelope and Dart exceptions share one
  source of codes. Optional transport adapters MUST NOT change validation semantics.
Reference: `ARCHITECTURE.md` §4; acceptance IDs LIB-01, LIB-03.

## 15. Generated Flutter editor — mandatory feature set

- Main widgets: `AisetEditor`, `AisetSettingsPage`, `AisetSettingsApp`. A separate host screen or router is
  not required. The controller is separated from the widgets.
- Mandatory features: expandable objects and arrays with type-aware scalar controls; staged batch with
  Apply, Validate, Revert and Reload; add, remove, move and rename according to snapshot capabilities;
  absent-keys view and values-as-text view; raw source editor; explicit-null switch and
  restore-declared-default; placeholder editor with variable and inline fallback edited separately; union
  shape chooser with object and array alternatives using full child controls; read-only, secret, origin,
  apply, default and description indicators; errors with path and reveal/focus; search over titles,
  descriptions, keys/paths and stored value text, excluding secret values (§42); programmatic `search`, `focusSearch`, `revealPath` and a
  context breadcrumb; preservation of focus, scroll and expanded state across updates; a warning when
  leaving with an unsaved draft.
- A template value and a resolved value MUST NOT share one editable field. An unavailable helper MUST NOT
  break ordinary editing where that is safe and permitted.
- The controller MUST expose `stageOperations`, `getPendingOperations`, `validatePending`, `applyPending`,
  `revert`, `reload`, `expandAll`, `collapseAll`, `showAbsent`, `valuesAsText`, `search`, `revealPath`. The
  editor model MUST NOT depend on a specific host state-management framework.
Masking and explicit permission-gated reveal on every display surface are specified in §44.
Reference: acceptance IDs UI-01, UI-02, SEC-03.

## 16. Ready default UI and headless editor architecture

- The library MUST provide a fully working standard editor and standard scenarios for display, input,
  checking, review and saving. The host MAY control appearance, layout, navigation and interaction
  scenarios but MUST NOT be required to. No override, custom renderer, custom helper, wizard or own design
  system is required for a standard connection: the absence of user builders means library components are
  used, not an error or an empty screen.
- Minimal embedded integration after creating a session and controller is `AisetEditor(controller:
  controller)`; a ready page is `AisetSettingsPage(controller: controller)`. Embedded widgets MUST NOT create
  a mandatory `MaterialApp`, router or global theme. A separate opt-in `AisetSettingsApp` provides a
  ready standalone shell for examples and simple apps. Settings, descriptor and the chosen storage are
  mandatory by their own contracts; needing a host storage adapter in `host_api` does not mean needing
  host UI.
- Layering: service, core and storage → `AisetEditorController` with typed bindings and draft → default UI,
  partial overrides, or fully custom host UI. The controller owns editor semantics (snapshots, staged
  operations, dirty state, validation, conflicts, permissions, proposal merging, commands); presentation
  owns rendering and user gestures.
- The standard UI MUST be built on the same public controller and binding contracts available to the host.
  If the standard editor needs a new contract, it is added to the public SDK rather than kept as a
  privileged private path. The host MUST NOT have to reproduce the parser, resolver, tree construction,
  null/absent/default/template semantics, revisions, storage pipeline, AI tool loop or conflict detection in
  order to change appearance. A fully custom UI is allowed but not required; it uses public commands, and a
  visible button never replaces a service check.
- When an AI assistant is connected, the ready UI MUST present it without host-written glue
  (amendment 31); when none is connected, the editor MUST be complete and show no assistant
  affordance.
- Four independent, combinable customization levels: **Theme** (colors, typography, spacing, density, radii,
  motion — the library keeps all components and behavior); **Components and slots** (individual controls,
  rows, headers, toolbar, feedback — the controller and remaining defaults stay); **Subforms and
  helpers** (editor for one node, a special form or wizard — the library keeps bindings, local draft,
  validation, staged acceptance); **Full presentation** (whole screen and scenario — the library keeps the
  headless controller and shared service contract). A new library version MUST provide defaults for new
  optional UI slots without editing every host.
- `AisetTheme` defines semantic design tokens; `AisetUiDelegate` and `AisetUiOverrides` define component
  construction. Changing theme values MUST NOT require custom builders, and substituting a builder MUST NOT
  require replacing the whole theme. The standard skin MUST use ambient `ThemeData` for Material
  properties (§48); it MAY use `ThemeExtension`. The public presentation contract MUST NOT require specific Material controls. The
  `theme` and `ui` parameters are optional; a passed override acts in the local editor area and does not
  change other instances through a hidden global registry — a shared registry may be passed to several
  instances explicitly.
Reference: acceptance IDs HUI-01, HUI-02, HUI-03, HUI-04.

## 17. Typed bindings, slots, decorators and renderer selection

- A builder receives a typed binding, not a name and value pair. The common part carries
  `stableNodeIdentity`, `path`, `label`, `description`, `sourceValue`, `effectiveValue`, `draftValue`,
  `presence`, `provenance`, `isDirty`, `isReadOnly`, `isSecret`, `issues`, `validationState`,
  `capabilities`. Presentation bindings are for UI and never contain values forbidden to the principal.
  Nullable, absent and permission-denied are distinct states, not one shared null reference.
- Typed variants: text, number, bool, enum, template, union, object, array. Commands expose only actions
  available to the variant — `editText`, `setValue`, `setNull`, `restoreDefault`, `resetOverride`, structural
  commands — and they change the draft without writing storage.
- Incomplete local input, for example a lone minus sign in a number field, is kept as an editing buffer and
  need not become a valid semantic value immediately. A snapshot refresh MUST NOT destroy input.
  Asynchronous validation results are bound to an edit revision; a stale result MUST NOT
  overwrite a newer one.
- Stable identity and binding lifecycle MUST be defined for reorder, rename and reload; a plain array index
  is not a permanent identity. The host MUST be able to use standard stateful bound fields instead of
  managing its own text controllers.
- Minimum slot groups: shell and layout, navigation, toolbar and actions; node header, section container,
  object row, array item row; scalar, enum, null and template and union editors; description, origin,
  default, apply, read-only and secret indicators; validation issues, loading, error and conflict panels;
  structural actions, Apply, Revert, import and export UI; search, breadcrumbs and reveal; AI activity,
  proposal, diff and approval presentation.
- A decorator MUST be able to wrap `defaultContent` without copying the internal implementation. Renderer
  selection MUST be deterministic in this order: explicit per-instance or per-node override; explicit
  registered editor ID from trusted presentation metadata; registered editor semantic role or type; standard
  editor. A generic override MUST NOT accidentally intercept an explicit editor ID. A conflict of equal
  priorities, or a target without a resolving rule, is a diagnostic error, not a
  random winner by import order.
- Fallback is computed by the library. A wrapper MUST NOT call its own override again and MUST NOT create
  recursion. An unknown optional editor ID shows diagnostics and the default editor where ordinary editing
  is permitted. An unknown required editor or helper needed to uphold a mandatory constraint blocks
  the action with `UNSUPPORTED_CAPABILITY`; this is not hidden by default UI. The presence of custom UI
  does not change permissions, and the service re-validates every command.
Reference: acceptance IDs HUI-02, HUI-04, HUI-09, HUI-11.

## 18. Custom subforms, wizards and isolated drafts

- A subform is presentation plus a local editing session for a specific target; a helper is a registered
  create or edit scenario. The registry belongs to trusted Dart host or extension code. A descriptor
  contains only references and parameters, never executable code. The base helper grammar is preserved
  (`tag`, `actions`, `presentation`); new fields such as a required presentation capability or editor IDs are
  expressed through the versioned Flutter extension of amendment 5, not added to legacy grammar.
- Default helpers and a generic generated subform are provided by the library. The host registers a special
  wizard only when needed. Modal and wizard presentation adapts to width — dialog, sheet or separate screen —
  through a default presenter. The host MAY override the presenter and navigation but
  MUST NOT be obliged to write them. Registering a custom helper does not mean the standard editor is
  hidden: availability of the ordinary path is decided by capabilities and descriptor, not by a visual
  preference for the helper.
- Draft nesting is stored source → main editor draft → isolated subform draft, with a single common Apply.
- The subform session MUST provide target and descriptor, an initial draft snapshot, a local draft,
  `field(relativePointer)`, `validate`, `buildPatch`, `accept` and `cancel`, using the same editor semantics
  as the main editor. Mandatory rules: opening changes neither the main draft nor the source; a subform
  starts from the current main draft, not only the last saved document; all changes are local until
  accept; cancel and closing without confirmation do not change the main draft; accept validates the
  patch and adds it to the main draft as one logical group while storage is still unchanged; the
  common Apply saves the whole candidate through the current adapter; dispose cancels pending
  validation and actions and removes subscriptions.
- A result accepted into the parent draft MUST NOT be called saved. The standard button label is "Done" or
  "Add to changes", never an ambiguous "Save".
- Creating a new array item uses a temporary identity. An empty object MUST NOT be added to the main draft
  merely to open a wizard. After accept the library forms the correct add and related operation group. A
  whole-object set is allowed only with explicit consequences for comment preservation and protected
  descendants. Nested subforms use the same semantics — accept into the immediate parent draft, never
  directly into storage — and nested sessions are limited by a configurable depth.
- A session records `sourceRevision`, `descriptorRevision` and `parentDraftRevision`. While a wizard is open
  the parent draft may change manually or through AI. Accept returns a minimal patch and checks overlap by
  affected paths and structural effects. Non-overlapping changes merge after re-validation. An overlap
  requires review or conflict resolution; silent whole-object replacement is forbidden. Parent
  reorder, rename or delete requires resolving the target by stable identity or an explicit conflict. A
  deleted target, a changed union shape or a changed descriptor revision must not allow writing a
  patch by a stale index.
- A local subform may remain provisionally invalid between steps. Before accept, its patch is validated in
  the current whole-document candidate, including cross-field and semantic checks. Required remote
  checks run through the available dry-run contract; where no authoritative check is available this
  is shown explicitly. Draft acceptance does not guarantee a future commit: the common Apply
  re-checks the whole document and current revisions. It is forbidden to claim "valid"
  after checking only widgets or ignoring protected descendants. Where no independent subtree validation
  exists, a whole-document dry run is used.
- The library MUST provide `AisetBoundField` and `AisetGeneratedSubform` so a custom form can reuse standard
  controls, theme and validation feedback. Paths are relative to the session target and use JSON Pointer
  semantics; arbitrary escape from scope is forbidden, and editing several permitted areas requires explicit
  session scopes. Generated sections and custom fields share one local draft. Control names do not
  become a new addressing mechanism for settings. Wizard steps MAY use standard Next, Back, Cancel,
  Done, progress, issues summary and adaptive presentation without a host implementation.
- Extra host actions inside a wizard — test connection, list models, discover device — run through
  registered action services, separate from draft mutation. They have capabilities, bounded input and
  output, timeout and cancellation, and stale-result protection. `CredentialResolver` gives a secret only to
  the permitted transport or action, not necessarily to a widget, diff or AI prompt. Checking an endpoint does
  not save the document and does not prove full domain validity. Actions with external side effects
  require corresponding confirmation. Cancelling the form does not promise to roll back an already
  created external resource; that result is tracked separately. The default UI MUST be able to show pending,
  error and success and allow retry, so the host is not obliged to write its own action feedback.
- Full visual control is a capability of a trusted host, not an obligation and not a right to bypass the
  core. Read-only, secret and permission rules are enforced independently of presentation. UI
  registries and callbacks are passed at bootstrap or registration and are never serialized into
  `AppConfig`; the single config stores theme values, chosen IDs and declarative
  options. JSON from a server MUST NOT install renderers or execute Dart. The default UI
  covers accessibility, localization, focus and error display, and custom widgets must satisfy the same
  presentation contract. A theme or renderer update MUST NOT recreate service or storage
  connections and MUST NOT reset the draft. Controller ownership is explicit: a host-provided controller is
  not disposed by the editor automatically, while an internal controller of the convenience shell is
  released by it.
Reference: acceptance IDs HUI-05, HUI-06, HUI-07, HUI-08, HUI-09, HUI-10, HUI-12.

## 19. Simple and advanced modes, primary flags

- Advanced shows every permitted setting. Simple shows entries with `primary: true` or a true
  primary condition. Ancestors remain as navigation containers. A setting that is not shown is neither
  deleted nor changed.
- Conditions are declarative: `any`, `all`, `not`, and comparisons by JSON Pointer against typed JSON
  values. The string `"true"` is not equal to boolean `true`. An absent path differs from null.
  Arbitrary expression evaluation is forbidden.
- Conditions are evaluated over the validated draft projection; when a draft field is invalid the last valid
  projection is retained and the error is displayed. Cyclic or undefined dependencies are diagnosed.
  `primary` is not an authorization mechanism.
Reference: acceptance IDs SIM-01.

## 20. UI, themes and localization

- The Flutter UI MUST be adaptive for compact, medium and expanded widths and usable with mouse, keyboard and
  touch. Theme tokens cover spacing scale, semantic palette, typography, density, radii, borders, motion
  and layout breakpoints. The theme integrates with the host and MUST NOT overwrite it globally.
- ARB localization, control hints and locale fallback follow §§40, 42 and 43. First launch uses the system locale
  unless the host explicitly selects one; support manual override and runtime switching. The AI
  answer language is chosen separately from the UI language.
- Descriptor text supports the shared localized-text wrapper and lookup order (§§41, 46).
  Flutter extension metadata may also carry locale keys, resolved by the host or extension;
  the original description remains the fallback. JSON paths, provider IDs and source text
  are not translated.
- The settings UI of the library itself MAY be placed in the `ui.settingsEditor` branch of the host
  main object. The library MUST NOT require a second hidden persistent config.
Declarative tokens, ambient host styling and platform day/night behavior are specified in §§47–48.
Reference: acceptance IDs LOC-01, LOC-02, LOC-03, LOC-04, UI-01.

## 21. AI modules

- AI functionality is an optional library layer, not per-example code, and its connection is a library
  feature of the Flutter layer: the host configures a provider, the library wires the assistant into the
  ready UI (amendment 31). Contracts: `AisetAiProvider`
  (completion and stream, tool calls, cancellation, capabilities); `AisetAiAssistant` (bounded
  sessions, instruction and skill context, tool loop); `AisetProposal` (operations plus
  source and descriptor revisions plus author and note); `AisetAiPanel` (reusable chat, activity,
  proposal UI); `CredentialResolver` (the secret is received by the transport adapter, not by the prompt
  builder). With no key configured, no `Authorization` header is sent at all (amendment 36).
- The first real integration is OpenAI-compatible Chat Completions. Other providers MUST connect without
  editor changes. A remote gateway is supported separately; the presence of a client endpoint does not make a
  key safe in Web.
- Provider failure, timeouts and malformed tool calls are explicit errors. In the standard mode tool
  arguments are accepted as strict JSON; tolerant parsing MAY exist only as a limited mode that executes no
  code.
- The minimum tool set matches the Python demo agent: `settings_get`, `settings_get_tree`,
  `settings_validate_operations`, `settings_stage_operations`. The agent principal has read source, read
  effective and validate by default — no write and no secret read or edit. Tool content
  is bounded by depth and length, and truncation is reported explicitly.
- Flow: read → propose → validate → stage → the user sees a diff → Apply through the service. AI MUST NOT
  write storage directly. Staging is not confirmation. Approval is bound to the exact operations and the
  revision pair; after the candidate changes, a new confirmation is required.
- AI proposals MUST NOT overwrite an existing manual draft: a conflict is shown and resolved
  explicitly. Cancellation applies nothing. Prompt injection from comments or descriptions MUST NOT extend
  permissions. Rounds, history, tokens, cost and time limits and the tool allowlist are configurable. Secrets
  MUST NOT reach the model through values, errors, provenance, diff or activity log.
- Production browser UI MUST NOT embed a server master API key. A shared provider account uses a gateway with
  authentication. BYOK is allowed only as an explicit mode that explains the key is
  available to the client runtime. Secret masking in the UI does not turn a client key into a server
  secret.
Reference: acceptance IDs AI-01, AI-02, AI-03, AI-04, SEC-01.

## 22. Remote HTTP and MCP

- `aiset_remote` MUST connect the Flutter UI to Python `aiset` through its existing endpoints and envelopes.
  Before full compatibility is promised, an API version and capability matrix plus a pinned corpus are fixed.
  A mandatory handshake that is absent from the Python implementation MUST NOT be invented: where it is
  absent, explicit configuration and compatibility tests are used.
- Local and remote MUST use one `EditorSession` contract. In remote mode the backend is authoritative and
  client-side validation MUST NOT substitute for server validation; an incomplete local check is marked
  advisory. The generic `document_api` uses the contract of amendment 10 and is not presented as full
  `aiset_service`. The host API bridge does not depend on the host having HTTP.
- An HTTP server written in Dart is an optional native-only adapter, not a Web UI dependency. The MCP facade
  is a new optional capability using the same service, permissions, revisions and errors; it MUST NOT
  be called an already finished Python MCP adapter (upstream states the MCP adapter and the
  lifecycle-hook dispatcher are not implemented). Because upstream has no implementation, the MCP facade is
  **deferred by amendment 33**; nothing in this amendment authorizes building it in the current scope.
- Auth, TLS, CORS and CSRF belong to the external host or transport integration and are documented
  explicitly. A demo principal MUST NOT be selected automatically in production.
Reference: acceptance IDs REM-01, STO-02.

## 23. Extensions and aiui plugin integration
(aiui-specific placement deferred by amendment 35; the registry requirements below are unaffected.)

- The public registry MUST support descriptor and data contributions, custom editors and helpers, validators,
  resolvers, storage adapters and AI modules. An extension is registered by trusted Dart code.
- An aiui plugin's settings are placed in `plugins.<id>.settings` of the single `AppConfig`.
  Connecting an extension MUST NOT require forking `aiset_flutter`. A plugin does not gain secret access
  merely because it provides UI.
- Disable or unregister completes subscriptions and invalidates the corresponding descriptor snapshot.
  Data of a removed extension is not deleted automatically; the unknown or orphan branch policy is chosen
  explicitly by the host.
- Namespaced IDs, version ranges, dependencies and deterministic registration are mandatory. Shared process
  memory is not considered a sandbox.
Reference: acceptance IDs EXT-01.

## 24. Compatibility corpus and parity checks

- A versioned corpus is generated from the behavioral baseline by **executing it** — importing the
  library and running its test suite — and not by transcribing Python prose documents;
  where prose and code disagree, code wins (amendment 32). Runtime Python implementation files MUST NOT
  be copied into the Dart library. Each generated fixture set records the baseline commit SHA it was
  produced from, which MAY be newer than the snapshot named in this file's header.
- Checked areas: parser acceptance, rejection and values; descriptor issues, types, defaults and unknown
  metadata; resolver precedence and conversion; JSON Pointer and mount edge cases; operation to resulting
  source text; authorization and error codes; source and effective trees and atomic batches; merge
  base and update behavior and input immutability; LKG, backup and application behavior; doctor reports and
  repairs.
- Known Python defects are not carried over for bug-for-bug equivalence. Any divergence is registered as an
  intentional correction with a fixture, a migration note and the upstream report required by §38.
  An older contradicting specification is not
  used to justify an unexpected change.
- The corpus pins **observable behavior only**. Matching a fixture never justifies reproducing a
  Python internal structure, name or mechanism; see amendment 30.
- The corpus covers the tier 1 and tier 2 areas of amendment 32. Presentation, interaction, API naming and
  other tier 3 matters are not corpus-pinned and MUST NOT be added to it to chase Python.
Reference: `ROADMAP.md` §2 stage 1; acceptance IDs DSC-01, RES-01.

## 24a. Test applications as part of the product

- All examples MUST run standalone on supported platforms, use the real packages and separate
  runtime storage. Tracked fixtures MUST NOT be modified by running an example. A seed is copied only when
  user state is absent.
- `basic_editor`: minimal editor connection and persistence across restart, demonstrated inside the real
  Material host shell with editable appearance specified in §48. `showcase`: all types, source preservation, operations, doctor,
  conflict and LKG; fixtures and declarative scenarios, with orchestration in a reusable harness.
  `ai_assistant`: a real model, read, validate and stage, review and apply; provider config, credential
  references, instructions, module registration. `remote_editor`: a real Python aiset backend; endpoint and
  auth config and bootstrap. `extension_host`: fragments, primary, helper and custom widget and plugin
  settings; the example extension is a separate package.
- An AI example MUST NOT contain a Dart copy of the Python demo agent inside the example. The tool
  loop, protocol handling, history, staging and AI panel live in the library's optional modules, and the
  assistant is attached to the editor by the library connection path of amendment 31, not by example glue. A normal
  consumer example contains only settings, descriptors, resources and glue over the public API. The
  extension test demonstrates a user implementation of an extension but does not copy the core.
  Special fault injectors live in test support, not in production example logic.
- Examples MUST demonstrate real application of live, reload and restart and side-panel state, not only file
  saving. `showcase` uses the library test harness with a declarative scenario registry, and the full scenario
  catalog lists requirement IDs and verification methods. `showcase` allows running a scenario and seeing
  source, effective, active and draft plus a report; it is not limited to static screenshots.
- `showcase` MUST include storage mode selection and display, a host-backed scenario, a localStorage
  scenario, Save As, invalid import, valid import with preview, stale import, and quota and error injection.
  The remote example checks `aiset_service` and the generic `document_api` separately.
- Without credentials the AI example starts with the editor and an explicit "AI not configured" state. An
  offline deterministic provider is used in CI and is not presented as live AI. A
  separate opt-in suite checks the real endpoint, and its results record provider, model and date without
  keys. Basic and showcase need no model, backend, account or Python. The remote example requires an
  explicitly chosen real server and must not start one implicitly on library import.
- `basic_editor` MUST work with no editor theme override, builder, custom helper or host-written editor
  presentation; the host's own shell and standard Flutter theme are not editor overrides (§48).
  This path is the primary quick start, not a reduced demo mode. `extension_host` adds separate
  scenarios: standard editor without overrides; theme tokens only; one replaced scalar control with the
  rest standard; a decorator around the default node; an own design system across several slots; a
  custom model-connection wizard using standard bound fields plus a special model picker; and a
  fully custom presentation over the public controller. All scenarios use one library implementation, and
  moving from the first to later ones requires no fork, no copied renderer and no new persistence
  implementation. The wizard example contains only domain markup, steps and action-service registration; local
  draft, conflict detection and validate, accept and cancel are provided by the library.
Reference: acceptance IDs LIB-02, AI-04, AI-05, AI-06, DEM-01, DEM-02, HUI-01, HUI-02, HUI-03, HUI-05.

## 25. Test matrix

- **Core**: Unicode, surrogate pairs, quotes, comments, templates, CRLF, BOM, missing final newline,
  duplicate keys, zero, false, null, absent and default, bounds, unions, dynamic keys, cycles, arrays, `any`
  and limits. Exact integer safety is verified between Dart native, Dart Web and Python: values
  outside the safe portable range MUST NOT be silently rounded. The default interoperable integer range is
  −9007199254740991 to 9007199254740991; larger values require an explicit lossless extension.
- **Storage and fault injection**: three storage modes and both remote profiles, bootstrap and source
  switching, Save As and import cancellation, invalid import, stale import, literal-secret export policy,
  host callback faults, localStorage availability and quota, two writers and two tabs for declared
  concurrency backends, stale descriptor and resolver snapshots, cancelled writes, lock timeout,
  interrupted commit, uncertain outcome, quota exceeded, read-only location, corrupt source, invalid
  backup, external edit. Both bytes and the observable guarantees of each adapter are verified.
- **Widget and integration**: every supported type, control and action, staged batches, AI proposals,
  search and reveal, absent, default, null, template, union object and array, unknown repair, responsive
  layout, text scaling, keyboard and focus, ARB switching, theme and host embedding. Disposal
  leaves no listeners.
- **Host presentation and subforms**: the standard path without overrides and every customization level.
  Mandatory checks include fallback of a missing optional override, local scope and
  deterministic priorities; absence of recursive decorator or fallback calls;
  typed null, absent, template and union semantics and the invalid editing buffer; retention of focus, scroll
  and draft across theme and renderer changes; create-wizard without adding an empty element to the parent
  draft; cancel with no change and accept with no storage write; child draft conflicts with manual input and
  AI proposals; parent reorder, rename, delete and descriptor change while the form is open; nested session
  lifecycle, stale async results and disposal; protected descendants and subtree scope enforcement; default
  presenter on compact and expanded, localization and accessibility; and one wizard contract across all
  three storage modes.
- **Security**: a secret under a union, array or subtree does not leak through an ancestor read, the search
  index, annotations, diagnostics, AI tools or logs. An unauthorized direct service call is rejected
  regardless of a hidden button. Read-only descendants are checked on composite replace. A remote client does
  not choose a server file path.
Reference: [TEST.md](TEST.md), acceptance IDs in §28.

## 26. Errors, limits and observability

- Base stable codes, identical to the Python `errors.py` set: `BAD_REQUEST`, `PARSE_ERROR`,
  `UNAUTHORIZED`, `FORBIDDEN`, `NOT_FOUND`, `REVISION_REQUIRED`, `REVISION_CONFLICT`,
  `COMMENT_PRESERVATION_CONFLICT`, `PAYLOAD_TOO_LARGE`, `VALIDATION_ERROR`, `INVALID_DESCRIPTOR`,
  `SECRET_ACCESS_DENIED`, `LOCK_TIMEOUT`, `CALLBACK_TIMEOUT`, `NO_VALID_BACKUP`, `STORAGE_ERROR`,
  `UNSUPPORTED_CAPABILITY`, `INTERNAL_ERROR`.
- Network errors and AI errors have their own namespaced codes and are not masked as validation failures. A
  structured issue contains path, rule or code, severity, message and source location where
  available. User-facing messages are localized by code; technical detail need not be translated and MUST
  NOT contain secrets.
- Measurable resource limits carry over. Initial compatibility profile: document or body up to 8 MiB, depth
  64, collection size 100000, string length 1048576, pattern length 512. The unit semantics of length
  values are documented. These limits do not guarantee instant rendering of a huge tree; the UI uses
  bounded or lazy snapshots and virtualization.
- Regex validation MUST NOT promise a safe timeout through an ordinary `Future`: the implementation
  chooses a bounded engine or worker, or refuses a potentially dangerous unsupported pattern. Restrictions of
  the regex dialect are fixed by the parity corpus; the Python baseline forbids lookarounds, named-group
  backreferences and numeric backreferences in descriptor patterns.
Reference: acceptance IDs IO-06, SEC-01.

## 27. Deliverables and documentation

- Mandatory deliverables: the packages, a public API reference, an integration guide, the descriptor and
  extension grammar, storage guarantees, a permissions guide, an AI module guide, a migration and
  compatibility report, the examples, fixtures, automated tests, and reproducible run and check commands.
- `README.md` MUST show the short connection path without a host renderer or backend.
  Facts about the actual implementation are separated from the roadmap. Tests are not considered passed
  because test files exist: a report contains the commands actually run and their results.
The developer guides and unbundled Markdown / in-app help boundary are specified in §§39 and 42.

## 28. Acceptance criteria

Each ID below is a mandatory, observable proof. A version is ready only against this matrix plus
documented exceptions and working examples — never because a similar UI exists.

| ID | Mandatory proof |
|---|---|
| LIB-01 | Package and standard editor connect without copying sources |
| LIB-02 | Basic and showcase examples run without Python and without AI |
| LIB-03 | Core does not depend on Flutter or native-only APIs |
| LIB-04 | A fresh clone builds, runs and passes its tests without an author's private tooling (§37) |
| DAT-01 | Absent, null, default, false and zero are distinguishable |
| SRC-01 | An accepted edit preserves unrelated bytes, comments and placeholders |
| SRC-02 | A preservation conflict does not cause full reserialization |
| DSC-01 | Portable Python descriptors pass the versioned corpus |
| DSC-02 | `title` and `description` accept a string or the specified wrapper; malformed wrappers and missing default-language entries are diagnosed at the field |
| DSC-03 | Legacy export flattens localized text to its default-language string without `key` and leaves the descriptor unchanged |
| TPL-01 | Descriptor templates round-trip between Python `aiset` and `aiset_flutter` over the shared grammar with the same meaning, in both directions |
| RES-01 | Resolver precedence and conversion match the corpus |
| MRG-01 | Base-first default and explicit update-first do not mutate inputs |
| MRG-02 | `arrayMode: replace` takes one whole array according to `preference` |
| MRG-03 | `both` unions by §49.3 identity in partition order; a match keeps the preferred copy rather than appending a duplicate |
| MRG-04 | `object` takes non-objects only from `update` and unions objects by the same identity and order |
| MRG-05 | Scalar keys are canonical across types; objects compare by keys recursively and nested arrays by membership, not order or counts (§49.3) |
| MRG-06 | The opt-in permission-gated secret pass preserves existing local secrets, including matched array elements, and allows a newly imported secret where none existed |
| MRG-07 | Omitted options reproduce the original tree and fixture outputs: whole-array replacement, no secret pass and unchanged inputs |
| OPS-01 | All six operations and a create-then-fill batch work atomically |
| REV-01 | Missing or stale revision pairs are rejected |
| STO-01 | Adapters with declared concurrency support lose no changes with two writers or Web tabs; limited adapters are marked explicitly |
| STO-02 | `remote_api` loads and saves through an API with a revision check; both API profiles verified |
| STO-03 | `host_api` uses the provided host adapter with no direct aiset access to host files |
| STO-04 | `local` supports native and mobile storage and Web localStorage; backend guarantees are shown |
| STO-05 | API or storage unavailability is not treated as a missing file and does not cause a seed overwrite |
| STO-06 | Bootstrap determines the source before the main AppConfig is read |
| IO-01 | Save As exports JSON5 in all three modes and does not change the working source |
| IO-02 | Export of saved or candidate does not commit a draft; secret policy is respected |
| IO-03 | Import passes parse, version, descriptor and semantic validation, diff and confirmation |
| IO-04 | An invalid or stale import changes neither the current source nor active settings |
| IO-05 | Import in remote or host mode is saved only through the selected API |
| IO-06 | Cancelling the file picker changes nothing; a storage or quota failure does not damage the old source |
| IO-07 | A secret-stripped export omits fields rather than masking them; merging it back retains local object secrets, with array limitations or preservation explicit (§§45, 49) |
| APP-01 | Stored and active differ; a callback error does not hide the commit |
| LKG-01 | Fallback does not overwrite an invalid current source |
| DOC-01 | Doctor does not save a partially repaired invalid candidate |
| UI-01 | The editor is driven by the public controller and works in all layouts |
| UI-02 | Search, reveal, raw, template, nullable, union, absent and default are covered by integration tests |
| HUI-01 | The standard editor and page work without a single host UI override |
| HUI-02 | The host replaces one component; the rest use ready defaults |
| HUI-03 | Fully custom UI uses the same public controller without private imports |
| HUI-04 | Theme tokens and renderer overrides are independent, local and do not reset the draft |
| HUI-05 | A custom wizard reuses bound fields, generic sections and the standard presenter |
| HUI-06 | Subform Cancel changes neither parent draft nor source; accept changes only the parent draft |
| HUI-07 | Parent or AI changes during a wizard are neither lost nor overwritten by a stale snapshot |
| HUI-08 | A temporary new element does not appear in the main draft before accept |
| HUI-09 | Required validation and permissions apply to any host renderer |
| HUI-10 | The application need not implement wizard layout or navigation when using defaults |
| HUI-11 | An unknown optional helper allows a safe fallback; a required capability is not ignored |
| HUI-12 | One subform contract works in all three storage modes |
| SIM-01 | Primary conditions change visibility, not data or permissions |
| LOC-01 | ARB, system and manual locale with runtime switching work |
| LOC-02 | Every interactive control exposes its hint on long press, hover and to screen readers, without relying on it as the sole label or state indicator |
| LOC-03 | Host selection precedes platform, then English; an unavailable locale produces diagnostics and a visible fallback notice |
| LOC-04 | Localized descriptor text follows normalized tag fallback and stable-key precedence; a locale-unaware consumer gets default-language text |
| HLP-01 | The three developer guides exist outside the running product; the host app neither ships nor browses/searches them |
| HLP-02 | Chrome, control hints and contextual mini-help come from ARB, including explicit English fallback for untranslated mini-help |
| AI-01 | A real model reads, validates and proposes staged operations |
| AI-02 | Source bytes are unchanged before Apply |
| AI-03 | A changed or stale proposal requires a new review |
| AI-04 | An example contains no own agent-loop implementation |
| AI-05 | One library connection call gives the standard editor a working assistant; no example code builds a panel, tool loop or proposal review |
| AI-06 | With no AI layer installed or connected, the standard editor is complete and shows no assistant affordance |
| SEC-01 | A secret subtree is unavailable without permissions on every surface |
| SEC-02 | No local-space data appears in tracked content; the leak check passes and suites without local configuration skip rather than fail |
| SEC-03 | Secret displays start fixed-length masked; reveal is explicit and permission-gated and saving never writes the mask |
| REM-01 | The remote example works with Python aiset through public endpoints |
| EXT-01 | A new plugin branch, widget and AI provider connect without changing library source |
| DEM-01 | Examples seed state only when absent and never modify tracked assets |
| DEM-02 | Every public capability has a runnable example scenario |

## 29. Implementation stages

1. Fix the compatibility corpus, the parser and source-preservation prototype, and the package boundaries.
2. Implement the pure Dart core, the three storage modes and bootstrap — memory for tests,
   native and app storage, Web localStorage and IndexedDB, the host API bridge and the remote
   contracts — plus revisions, descriptor, resolver, merge and core tests.
3. Release a working vertical slice: `basic_editor` with real persistence and the generated tree, with no
   throwaway UI.
4. Complete structural operations, the source editor, doctor, LKG, subscriptions, the mandatory Save As and
   Import JSON5, and `showcase`, up to tier 1 and tier 2 corpus coverage.
5. Add simple and advanced modes, theme and localization, fragments and extensions, and `extension_host`.
6. Add the optional AI module, the OpenAI provider, the reusable AI panel and the real `ai_assistant` app.
7. Verify remote Python compatibility, browser concurrency and the full platform matrix. MCP
   stays deferred under amendment 33 while Python has no implementation.
- A working default integration is preserved at every UI stage. A headless API is never a reason to shift
  the duty of drawing an editor onto the host. Before the presentation API is declared stable, three things
  must work together: the zero-override basic editor, a single-component override, and an isolated custom
  wizard. A fully custom UI is an additional extensibility check, not the primary connection path.
- Unexecuted hooks and validators are honestly marked unsupported; if they belong to a declared capability of a
  version, real implementation and tests are required.
Reference: `ROADMAP.md` §2.

---

## 30. Parity boundary: observable behavior, not Python structure

- Parity binds the **observable surface**, never the implementation beneath it. The surface is
  graded in three tiers by amendment 32, which governs wherever the two amendments differ: the settings
  file format and the semantic result of each operation — byte-identity with the text Python would produce
  is not required; what the descriptor grammar accepts and rejects and what a node means; resolution,
  precedence, conversion and provenance results; merge results; validation outcomes and limits; the
  stable error codes; the HTTP transport envelope on the remote path; and revision and CAS behavior
  against a real backend.
- Everything beneath that surface is **free and MUST be designed natively for Dart and Flutter**: package,
  library, file and directory layout; class, function and module names; internal data structures,
  including the CST representation and snapshot layout; algorithms, provided observable results and
  documented limits hold; the concurrency and locking model, using async and isolates rather than threads;
  the test framework and fixture format; the widget, controller and theming architecture; and the
  regular-expression engine within the accepted dialect subset.
- Conflict rule: a property that a host application, a settings file or a backend client can observe MUST be
  reproduced and proven by a corpus fixture. A property that exists only because of how Python `aiset`
  happens to be implemented MUST NOT be inherited. "Python does it this way" is not an argument for a Dart
  design decision, and no Dart API is shaped to mirror a Python name where an idiomatic design differs.
- Explicit non-goals: no file-for-file or module-for-module port; no reuse of Python source, of the
  generated web tree editor JS and CSS assets, or of Python test-runner machinery; no translation of
  Python idioms that have no Dart analogue.
- The mandatory editor feature set of amendment 15 is a behavioral requirement. It MUST be
  built from Flutter widgets, controllers and theming, and MUST NOT attempt to reproduce the Python web
  editor's DOM or JavaScript structure.
- Where a Dart-native design changes an observable surface, that is an intentional divergence and follows the
  registration rule of amendment 24.
Reference: `ARCHITECTURE.md` §1 and §2 are the target structure; §6 indexes behavior only.

## 31. AI assistant connection is a library feature of the Flutter layer

- The library MUST provide the connection path for the assistant. One explicit library call or bootstrap
  parameter attaches a provider and assistant to a controller or session, and from that moment the
  ready UI presents the assistant: an entry in the toolbar and actions slot plus the chat, activity and
  proposal surface. The host MUST NOT have to assemble any of it.
- The host and the examples MUST only choose a provider, configure it, and supply credentials through
  `CredentialResolver`. The panel, chat and activity views, proposal review and diff presentation, the tool
  loop, staging, approval binding, conflict handling and redaction are library-owned. An example that
  re-implements any of them is a defect, not a demonstration.
- Dependency shape is unchanged from amendment 1: `aiset_flutter` MUST NOT hard-depend on `aiset_ai` or
  `aiset_ai_openai`. The AI layer contributes its UI through the same public slot, delegate and registry
  contracts of amendments 16, 17 and 23 that a host or extension uses — there is no privileged private path
  from the default editor into the assistant.
- Absence behavior: when no assistant is connected, the standard editor is fully functional and shows
  no assistant affordance. A dead button, an empty panel, a placeholder error or a configuration prompt
  imposed by the library is not acceptable. Guidance shown because the host deliberately offers an
  assistant setup screen — the AI example without credentials in amendment 24a is that case — is host
  content, not a library affordance, and does not weaken this rule.
- The connection MUST work for the headless path as well, so a host with fully custom presentation
  gets the same assistant through the controller contract; the assistant is not bound to the
  default skin. `AisetSettingsApp` MUST host it on the same terms.
- Connection is per controller or session, never a hidden process-wide singleton:
  two editors in one process MAY have different providers or none.
- New acceptance IDs AI-05 and AI-06 are additions relative to the reviewed draft, introduced by this
  amendment.
Reference: acceptance IDs AI-01..AI-06, SEC-01, HUI-01, LIB-02.

## 32. Compatibility scope and behavioral authority

### Behavioral authority
- The authoritative statement of required behavior is the **newest commit of Python `aiset`**. Where Python
  prose (`README.md`, `SPEC.md`, `SPEC_.md`, `SPEC_service.md`, `AGENT_INTEGRATION.md`) contradicts Python
  code or tests, **code and tests win**, and the contradiction is reported rather than resolved
  in favor of the document.
- Expectations are derived by executing the baseline. It imports with zero runtime dependencies, so
  the generator in `tool/` calls it directly and also runs its test suite; prose only names
  which areas to cover.
- The baseline is re-fetched before each corpus generation and the commit SHA actually used is recorded with
  the produced fixtures.
### Compatibility tiers
- **Tier 1 — mutual compatibility, mandatory.** Descriptor templates MUST be mutually compatible: a descriptor
  Python `aiset` accepts MUST be accepted by `aiset_flutter` with the same meaning, and a Flutter descriptor
  using only shared grammar MUST be accepted by Python. The settings document format
  belongs to the same tier: JSON5 acceptance and values, placeholders, JSON Pointer and mount grammar,
  resolution and precedence, conversion, provenance, merge, validation outcomes and limits. A file written by
  one implementation MUST remain readable by the other.
- **Tier 2 — same logic, Flutter-native means.** The behavioral role MUST be preserved while the mechanism is
  Dart and Flutter native: descriptor-driven automatic construction of the editing interface, the embedding
  and integration model, one service write pipeline, revisions and CAS, staged operations and drafts,
  capability reporting, doctor, LKG and backups, subscriptions and permissions.
- **Tier 3 — no parity obligation.** Presentation and interaction, widget and controller architecture, public
  API naming, exception hierarchy and message text, concurrency and locking, storage and test frameworks, and
  the breadth of the feature set. Functionality MUST be similar to Python `aiset`; it MUST NOT be assumed
  identical, and no acceptance criterion requires identity in this tier. A Flutter-appropriate capability
  with no Python analogue is in scope as a platform vehicle, and a Python capability that is a DOM or
  CPython artifact is not. Net-new functional features are governed by amendment 33, not by this bullet.
- Remote interop is a wire contract, not a parity claim: a Flutter client addressing a running Python backend
  MUST match that backend's envelope and error codes on the path it uses. Byte-for-byte identity between a
  Flutter edit result and the result Python would produce for the same operation is not required; semantic
  equivalence plus the preservation guarantees of amendments 3 and 8 is.
- The 18 stable error codes are adopted as this library's own error vocabulary in their own right, and MUST
  match Python wherever tier 1 or the remote path depends on it.
Reference: acceptance IDs TPL-01, DSC-01, RES-01, MRG-01, REM-01; `ARCHITECTURE.md` §6.

## 33. Feature scope follows the Python implementation state

- **General rule.** A capability that the current Python `aiset` implementation does not have is out of
  scope for `aiset-flutter` for now. This library does not run ahead of the Python project. When Python
  implements such a capability later, it becomes in scope here under the tier rules of amendment 32, and the
  compatibility report records the baseline version it was taken from.
- Parity is **not** a goal in itself. The obligations are tier 1 configuration and descriptor compatibility
  and a close functional profile.
- Deferred by this rule, because upstream has no implementation: the **MCP facade** (`packages/aiset_mcp`)
  and the **descriptor lifecycle-hook dispatcher**. Hooks keep the upstream behavior exactly: the grammar is
  accepted and compiled, and execution is reported `UNSUPPORTED_CAPABILITY`.
- A deferred capability MUST NOT be presented as supported anywhere: not in `README.md`, not in the API
  reference, not in capability flags, not as a disabled control in the editor.
- Platform vehicles are not new features. Where Flutter requires a different mechanism for the same
  capability — widgets instead of a DOM, isolates and async instead of threads, an adapter object instead of
  a module-level singleton — that is tier 2 mechanism work and stays in scope. Net-new functional
  features with no Python counterpart are not, except where expressly approved (the shared
  grammar extensions and convergence windows in §§41, 46 and 49).
Reference: `ROADMAP.md` §5 and §7; amendments 22, 32.

## 34. License and dependency-license policy

- The project is licensed under the **MIT license**. The repository `LICENSE` carries the canonical MIT text
  with the notice `Copyright (c) 2026 DenisDx`; that string is normative, and every package under `packages/`
  and every example carries a `LICENSE` file with the same text and notice, plus the matching `license:` field
  in `pubspec.yaml`. A `LICENSE` file is also a hard requirement of pub.dev publishing,
  so it is present from the first commit of each package rather than added at release time.
- The upstream Python `aiset` declares MIT in `pyproject.toml` but ships no `LICENSE` file. Where this
  project reproduces upstream material verbatim — test fixture inputs and expected outputs in
  `fixtures/python_compat/` — it MUST keep an attribution notice with the copyright line and the
  MIT text alongside that material. Reproduced behavior needs no attribution; reproduced files do.
- **MIT does not restrict which dependencies this project may use.** The obligation runs the other way: MIT
  governs what recipients may do with this code, while each dependency's license governs what this project
  must do when distributing it. The policy below follows from that.
- Dependency license policy:
  - **Accepted without review** in any package: MIT, BSD-2-Clause, BSD-3-Clause, Apache-2.0, ISC, Zlib.
  - **Requires review** before adding: MPL-2.0 and other file-level weak copyleft, LGPL, any dependency
    that links native code (Kotlin, Swift, Objective-C, C, C++), and anything with a copyleft
    clause whose scope is unclear for a source-distributed Flutter library.
  - **Not permitted** in `aiset_core`, `aiset_flutter`, the storage and remote packages or
    `aiset_ai`: GPL, AGPL, SSPL, and licenses restricting field of use or commercial use. Such a
    dependency would impose source-availability or relinking obligations that MIT distribution
    cannot honor.
  - An example or a `tool/` script MAY take a stricter dependency only when it is not redistributed as
    part of a published package, and the reason is recorded next to the dependency.
- Vendoring is not a loophole: copying third-party source into this repository keeps its original
  license obligations attached, so the same tiers apply to vendored code.
- No secret, credential or signing key is ever committed; this is enforced by `.gitignore`
  and by review.
Reference: `ROADMAP.md` §4 D-04; amendment 27.

## 35. aiui host integration deferred from the MVP

- The `aiui` host integration surface is out of the first implementation increment: the
  single `AppConfig` document convention, the `plugins.<id>.settings` placement, and the
  `ui.settingsEditor` wiring.
- Deferred provisions, named exactly: amendment 2 "For the `aiui` host exactly one main `AppConfig` document is
  registered…"; amendment 7 "For `aiui` the main config is `base` and a plugin's defaults are `update`…";
  amendment 23 "An aiui plugin's settings are placed in `plugins.<id>.settings` of the single `AppConfig`."
- Still mandatory, because these are generic mechanisms and not aiui policy: registering several allowlisted
  documents in one service; merge with host-defined base and update roles; descriptor and data fragments
  mounting at coordinates with a free-space check; the public contribution registry; bootstrap source
  selection before the main config is read (STO-06); and the rule that UI registries and callbacks are
  never serialized into config data.
- No `aiui`-specific name, path or default may enter the library API, fixtures or documentation on the strength
  of a deferred integration. Where a generic contract needs an example, an example under `examples/` is used,
  not an `aiui` shape.
- When the user schedules `aiui` work, the deferred provisions above become active without
  changing the generic contracts. Until then they are confirmed requirements that are not implemented and MUST
  NOT be counted toward acceptance or described as supported.
Reference: `ROADMAP.md` §1 rule 10, §5 and §7; amendments 1, 7, 23.

## 36. Local environment data must not enter version control

- **Prohibited in tracked content:** IP addresses and host names of private or local infrastructure,
  private-range IPv4 literals, non-default ports of local services, API keys, tokens, passwords and signing
  material, computer and user names, absolute paths that reveal a local account, e-mail addresses and
  identifiers of private services, and any equivalent local-space detail. This applies to source, tests,
  fixtures, documentation, comments, commit messages and generated artifacts alike.
- **Mechanism.** Machine-specific values and secrets go into a `.env` file, which `.gitignore`
  excludes; ordinary configuration is passed by variable or argument. A tracked file MUST NOT name
  a value — it names the variable or the file pattern instead.
- **`local_*` is an exception, not a default.** A `local_`-prefixed file is created only when exclusion cannot
  be achieved by the ordinary means above — chiefly for a local replacement of a governed document, or for a
  machine-specific file that must keep the original name and path. Ordinary project files, fixtures and
  test configurations MUST NOT be duplicated into `local_` copies to hide them from review or from a
  check. The count of `local_*` files is expected to stay near zero.
- **Templates.** Where a consumer needs to know which keys exist, a placeholder-only template is committed
  (`.env.example`), with key names and empty or obviously absent values. A template carrying a real value is a
  violation, not a convenience.
- **Tests and tools MUST degrade without local configuration.** A suite that needs a local endpoint or a
  reference clone MUST skip with an explicit reason when the configuration is absent, and MUST NOT fail, hang
  or silently substitute a stub. A skipped suite is reported as skipped, never as passed.
- **The AI test endpoint specifically.** The endpoint is supplied out of band through git-ignored local
  configuration. When no key is configured the client MUST omit the `Authorization` header entirely: an empty,
  placeholder or fabricated token is a defect, because the endpoint validates tokens and rejects a request
  carrying a non-existent one.
- **Verification.** A leak check runs over tracked content for private-range address literals, host
  names, key and token shapes, and local absolute paths. It is part of the test suite, and a finding is
  reported to the user immediately rather than fixed by rewriting history, which is the user's action.
Reference: acceptance IDs SEC-01, SEC-02; `ROADMAP.md` §1 rule 11.

## Known intentional differences from the Python baseline

Record intentional corrections in the compatibility report with fixtures (§§24, 38).
- Python `Service.register(document_id, path, descriptor_source, ...)` binds a document to a
  file path. The Dart contract MUST bind it to a storage adapter object instead, which is what makes
  `host_api` and `remote_api` first-class modes rather than file storage plus a proxy.
- Python `Resolver` defaults `environ` to the process environment. The Dart core MUST NOT read any
  environment implicitly; the mapping is injected by the host.
- Python ships one durable backend, a file `Store` with `.back` rotation and a file lock. The
  Dart port generalizes this into the adapter capability model of amendment 11; the native file
  adapter MUST reproduce the Python guarantees, including the default backup depth of 5.
- Python exposes a generated web editor as static assets. The Flutter editor is a native reimplementation of
  the same tree and capability contract, not a WebView wrapper around those assets.
Reference: `ARCHITECTURE.md` §6.

## 37. Repository and tool independence

The project MUST build, pass its tests, run and be documentable from a fresh clone without
any author's agent, editor, shell or operating-environment tools. In particular it MUST NOT depend
on `AGENTS.md`, `memory/`, `.opencode/` or `local_tools/` in build scripts, tests,
fixtures, package manifests or commands readers are told to execute. Personal tooling
stays out of version control. Documentation MAY name an exclusion but describes the
policy rather than a private tool path. Other authors may use their own tools. The
corpus, fixtures, baseline provenance and commands defining the checks stay versioned (LIB-04).

## 38. Corrections to the Python baseline

Do not reproduce Python defects, crashes, misleading errors or poor decisions for parity.
Keep the baseline output bytes as evidence, add a `divergence` reference to the upstream
report, and assert the corrected behavior; do not skip a known correction or weaken its
expectation. In addition to the compatibility report and fixture (§24), send the Python
team a reproducible notice and change request: actual baseline call and result, why it is
incorrect, and the requested behavior. This correspondence is local and unversioned; its
location is recorded in project context. Tier 1 formats and semantics of valid input remain binding.

## 39. Developer documentation

There are two audiences, not two ways to deliver help to end users (§42). The README is
the short entry point to three English Markdown guides for developers integrating the library:

| Document | Contents |
|---|---|
| [Overview](docs/overview.md) | How the system is built and behaves; links to the specification and architecture for detail. |
| [Build from source](docs/build-from-source.md) | Clone, build and run with examples. Separate prerequisites cover toolchain versions, Android SDK/emulator, browser access and Python for corpus generation. |
| [Integration](docs/integration.md) | A minimal working example in a few lines, three storage modes, bootstrap, editor embedding, permissions, localization and extensions. |

The documenter owns these guides; other contributors report gaps to the owner.
Translations follow `docs/<name>.<lng>.md`; the translation coverage of the three guides
is a separate decision from the supported UI locales. [Grammars](docs/grammars.md) is a
technical record of accepted subsets and limits, not a fourth guide.

## 40. Library localization and control hints

The library ships its own ARB resources. English is primary; the specified language set
is English, Simplified Chinese, Cantonese and Russian. Adding a language MUST NOT require
editing library code. The release roadmap determines when the translations ship.
All library labels, hints, errors, prompts and empty states come from resources, not literals.
Detect missing translations at build/check time; mini-help has the explicit fallback in §42.

Every interactive control MUST expose a localized platform tooltip on long press and hover
and publish its hint to accessibility. It also has a visible label and semantics value;
disabled state, errors and progress remain perceivable without the hint.
Select the explicit host locale, then platform locale, then English. Report unavailable
locale fallback through diagnostics and tell the user that another language is displayed.
Normalize tags and resolve variants as in §43.

## 41. Multilingual descriptor descriptions and titles

Both `description` and `title` accept a plain string or a localized wrapper, e.g.
`{ default: 'en', text: { en: 'Retry count', ru: 'Число повторов' }, key: 'retry.count' }`.
The language map belongs **inside `text`**; a bare map is not valid. `default` and `key`
are optional; unknown wrapper members are descriptor errors. The effective default
language must have a string entry in `text`; report a missing entry at the field.
A plain string is default-language text and can be displayed verbatim without a translation.
Locale-unaware consumers always receive a string (the default-language text). A source
comment provides default-language text only; it is never translated and an explicit
description wins. The host may translate descriptor text; library ARBs are for chrome.
The definitive lookup order, including stable keys, is in §46.

The wrapper is a shared grammar extension agreed for Python (handoff F1). Descriptors
targeting a reader without the extension must use strings. Add cross-implementation
cases through normal re-baselining when upstream support lands. Legacy export flattens
the wrapper to its default-language string **in a copy**; the original is unchanged.

## 42. End-user help and search

The running application MUST NOT package, load, browse, render or search the project's
Markdown guides. They are developer documents, not host-app user content; a product
release is complete without bundling them. User help has three layers: localized chrome,
control hints (§40), and ARB-backed mini-help explaining screens, sections, primary
actions and error classes. For first-stage mini-help, explicitly fall back to English
instead of omitting help; full translation is still required.

Search MUST match title, description, key/path and stored value text in the current locale.
It SHOULD also match the descriptor default language and MAY match all available languages.
It MUST NOT index secret values.

## 43. Language-tag grammar and lookup

Follow BCP-47 / RFC 5646 syntax over ISO 639 subtags, not a Flutter-only subset.
Accept case variants and normalize by the standard. Accept extended tags (`yue`,
`zh-Hant`, `sr-Latn-RS`) and syntactically valid 5–8 letter primary subtags (e.g.
`english`, upstream request F2). Lookup truncates subtags (`ru-RU` → `ru`) before
default-language and literal fallback (§46). Cantonese is `yue`; `yue-Hant` may fall
back to `yue`. `zh-Hant` denotes Traditional Chinese, not Cantonese.

## 44. Secret presentation

A `secret: true` field is masked by default using a **fixed length**, independent of
the real value. Reveal is explicit and impossible without `settings_read_secret`.
Mask all display surfaces, including fields, values-as-text, search results, diffs and
previews; do not change authoritative bytes. Editing uses the normal `edit_secret`
permission and pipeline; the mask itself is never saved.

## 45. Secret omission on export

File and JSON exports take `export_secrets`, default `false`. Omit a secret field and
its entire subtree: the key is **absent**, not a mask, null or other replacement.
Label the result a **secret-stripped copy**: a required secret may now be missing.
Merge-import must not interpret an absent object key as deletion of its local value;
explicit whole-document replacement warns instead. `export_secrets: true` requires
separate secret-export permission and cannot bypass a remote source/secret read ban.
The export warning must explain the remaining array limitation: the default array mode
takes one whole array, so an imported array can displace a local secret-bearing element.
Element-wise merge alone is not secret preservation; see §49 for the separate opt-in.

## 46. Stable translation keys

The wrapper's optional `key` is a nonempty string identifying the **text**, not the
node path. Nodes may deliberately share a glossary key; moving a node must not break
lookup. For a wrapper, use the first match: host translation of `key` in the active
locale; active-locale `text` entry; host translation of `key` in the descriptor default
language; default-language `text` entry. Apply §43 tag fallback. Never translate a result
twice. For a plain string a host translation of the literal remains optional; otherwise
show it unchanged. English is the default when none is declared. Editing that literal
can orphan its translations; new descriptors SHOULD use stable keys and generated or
scaffolded descriptors MUST include them. Legacy export drops `key` with the wrapper
in the exported copy. Readers without key support may reject it; track cross-project
convergence through the upstream request F3.

## 47. Declarative style

A host-supplied JSON5/JSON style document and optional user settings resolve to the
same `AisetTheme`. When both are present the host declares their deterministic precedence
at construction. `AisetTheme.fromTokens(Map)` constructs it; the settings app and page
accept it without a custom renderer. Stable, versioned flat tokens cover page, text,
secondary text, accent, selection, error and border colors; base size and title, label,
caption, field, control and section-header scales; indent, edge, inset, gutter and chip
gap; control radius; and compact/comfortable/expanded density.

Ignore unknown keys. Fall back per malformed value without rejecting the rest, or to
the built-in theme on total parse failure; report fallback through diagnostics. The
default theme must provide WCAG AA text contrast, hierarchy, spacing and recognizable
controls. The example demonstrates settings → theme → editor for primary/text colors,
base size and density; reading style from settings is optional for hosts. Style tokens
must neither carry nor reveal secrets, and cannot change masking or secret search rules.

## 48. Host theming and the basic editor example

### 48.1 Flutter theme integration

Standard elements use ambient Material `ThemeData` (`ColorScheme`, `TextTheme`), including
readable text when no explicit style is set. `AisetTheme` projects common tokens into
a normal Material 3 color scheme and text theme, retaining aiset-specific semantics
(masking, validation, indent, density, reveal). A host-supplied `ThemeData` governs
standard elements. Integration does not require forked controls or a theme override.

### 48.2 Day/night behavior

Provide light and dark variants. On Android, iOS and desktop default to system brightness;
on Web offer an explicit switch. Persist the choice in the settings document
(`appearance.mode: system|light|dark` plus applicable color, density and size keys);
switching must repaint and survive restart.

### 48.3 The demo as a host application

`basic_editor` demonstrates both the zero-override editor and a real host: Material 3
shell, app bar, readable typography, spacing, host `ThemeData`, brightness and editable
appearance settings. Include enough fields to exercise scalars, enums, arrays, objects,
placeholders, masked secrets, read-only/const, unions and nesting. The library default
remains neutral and accessible. On Android the demo defaults to a writable platform
directory; `path_provider` is allowed in the example, not the library. Document
`--dart-define=AISET_RUNTIME_DIR` as the manual override.

## 49. Element-wise array merge and preservation of local secrets

### 49.1 Two independent layers, strictly separated
- **Layer 1 — array merge mode** (`arrayMode`): decides, at an array/array collision under the
  same key, how the two arrays combine. It is **purely syntactic**: it reads only the two values
  and the mode; it MUST NOT inspect any descriptor and MUST NOT know whether any node is a
  secret. It is orthogonal to the collision preference: `preference` (`base`/`update`) still decides
  the winner for a same-key scalar conflict and, in `replace`, for a whole array.
- **Layer 2 — secret preservation** (`preserveLocalSecrets`): a separate, opt-in pass on a
  **merged import / load only**, applied AFTER Layer 1. It keys ONLY on `node.secret`
  (descriptor-inherited, as today) at the matched pointer, plus array-element
  provenance under Layer 1. It changes nothing when off, and nothing for documents with no
  secret nodes. Keeping the two layers independent preserves the amendment-35 / library-neutrality
  rule: the generic mechanism is built without binding it to the deferred `aiui` host flow.

### 49.2 Layer 1 — the three array modes
`merge(base, update, {preference, arrayMode})` gains `arrayMode` ∈ {`replace`, `both`, `object`},
default **`replace`** so existing behavior and every current fixture stay byte-identical. At a
collision where both values are arrays (the same key present in both base and update):

- **`replace`** — the OLD behavior, unchanged: the whole array is taken from one side by
  `preference` (`base` → the existing/base array wins; `update` → the loaded/update array wins).
  Elements are never combined. This is the only mode that ignores element structure.
- **`both`** — a result element is kept if it is present in **at least one** input array (a union
  by the §49.3 identity rule). When an identical pair is found (the element is in both arrays) it
  is NOT duplicated: the surviving copy is the one selected by `preference`. Elements unique to
  either side are each included exactly once.
- **`object`** — at an array↔array collision:
  * **NON-object elements** (scalars, `null`, `TemplateRef`, and any nested array) come from
    **`update` ONLY**, regardless of `preference`; base non-objects are dropped. This is the
    typical case: a homogeneous list of scalar names being wholesale replaced by the loaded list.
  * **OBJECT elements** union by the §49.3 identity rule, exactly as in `both`.

  **Rationale** (user, 2026-11-19 — keep this reasoning in the docs and `docs/grammars.md`):
  real configurations hold mostly **homogeneous arrays** — either objects (a list of AI models) or
  scalars (a list of names). The typical merge task is to **combine object arrays and replace
  scalar arrays**. Stating that as a direct rule would leave mixed arrays ambiguous; `object` makes
  them unambiguous, so it is the mode applied as a rule in real configs.

For an **array/object or object/array type mismatch** at a key the mode is inert and the collision
preference selects the whole value (matching the existing "type mismatch keeps the preferred side"
behavior; the mode only governs array↔array).

### 49.3 Identity ("identical") rule — Layer 1 internals
> Scalar identity follows the **canonical-key rule** below. Every non-`null`
> scalar reduces to one canonical string key and two scalars are identical **iff their keys are equal**,
> which makes `≡` a true equivalence relation (reflexive, symmetric, **transitive**) — so `both`/`object`
> is order-independent, with no "which existing element matched first" effect. Both implementations
> MUST implement this function directly and MUST NOT use native `==`/`str()`/`toString()`
> (verified on the executed baseline `d4adb45`: Python `1 == True` → `True` but Dart `1 == true` →
> `false`; `str(True)` → `"True"` but `true.toString()` → `"true"`; and `str(1.0)` / `1.0.toString()` both
> → `"1.0"`, **not** `"1"` — so the zero-fraction strip below is required, the native conversion is
> not the key).

- **Canonical key** `key(v)`:
  * `bool`: `true` → `"1"`, `false` → `"0"`.
  * number (`int`/`double`): shortest decimal rendering with a **zero fractional part stripped**
    (`1.0` → `"1"`, `0.0` → `"0"`, `-3.0` → `"-3"`, `2.50` → `"2.5"`, `2.5` → `"2.5"`). The strip is
    REQUIRED: neither Dart `1.0.toString()` nor Python `str(1.0)` yields `"1"` on its own.
  * **Precise canonical-number algorithm** (both sides implement identically): if `n` is
    integer-valued AND `|n| <= 9007199254740991` (the safe-integer range of amendment 25) → emit
    the integer decimal form (no `.0`, no exponent). Otherwise (a non-integer double, or an
    integer-valued double outside the safe range) → emit the shortest round-trip decimal rendering
    WITHOUT a forced trailing `.0` (so `2.50` renders `"2.5"`, `1.5` renders `"1.5"`).
    Beyond the safe range the implementations may diverge
    in extreme exponent form (`1e21` is acceptable as a stable
    rendering), but per the user (2026-11-19) such collisions are not a
    concern: the rule is pinned in the corpus only for the values real configs hold.
  * `String`: the string as-is (no quoting).
  * `null` and a `TemplateRef` placeholder are NOT in the key space (handled next).
- **`null`** is identical only to `null`; **`TemplateRef`** is one opaque value, identical only to itself,
  never resolved, coerced, or compared field-by-field (unchanged from amendment 7).
- **Implementation guard:** the array-merge identity helper MUST be a new function; it MUST NOT
  reuse the existing `sameScalarValue`/`_numeric`/`sameTreeValue` helpers. Reasons (all
  verified against the code, 2026-11-19): `sameScalarValue` collapses `true` ≡ `1` and
  `1` ≡ `1.0` via `_numeric` (which matches the rule above) but does NOT collapse
  a number with its textual form (`1` ≢ `"1"` — `_numeric` returns null for a `String`),
  and `sameTreeValue` compares arrays **positionally**, while §49.3 array identity is by
  membership. Likewise do not reuse `renderStoredValue`: it renders a `bool`
  as `"true"`/`"false"` for audit/UI, whereas the identity key renders `true`→`"1"`.
- **Identity results** (pinned by the corpus): `1` ≡ `1.0` ≡ `"1"` ≡ `true` (all key `"1"`);
  `false` ≡ `0` ≡ `"0"`; `2.5` ≡ `"2.5"`; `null` ≡ `null`.
  **Derived and accepted** (such heterogeneous collisions are rare in real configs; the user said to
  pick the cleanest transitive rule): because a `String` is used as-is, the literal string `"1.0"`
  (key `"1.0"`) is NOT identical to the number `1.0` (key `"1"`) — only `"1"` is. Transitivity forces this
  choice; honoring both `1 ≡ "1"` and `1.0 ≢ "1"` simultaneously is impossible.
- **Arrays** (as elements of an array being merged): identity is **by membership, not position**
  (user 2026-11-19): two arrays are identical when every element of each is present
  in the other at any position. Order NEVER breaks identity (`[1,2]` and `[2,1]` are
  identical); counts are not compared. Element equality inside this membership test is
  recursive per this §49.3.
- **Objects**: identical by structural, key-by-key recursive comparison (same key set, every value
  identical by this §49.3). Equivalent formulation: canonical JSON objects with keys sorted
  and each scalar rendered per the canonical rule above, then compared character-for-character.
  Key order in source does NOT break identity (sort before compare).
- **Result order** (deterministic; the **partition rule**, pinned by the user's mixed-array
  worked examples 2026-11-19): a `both`/`object` result places **all scalar (non-object)
  elements first, then all object elements**. Within each of the two groups the order is
  **base-then-unique-update**: that group's `base` elements appear first in
  `base` order, and each `update` element of the same group that is **not** identical to
  any element already in the result is appended at the end in `update` order.
  For `object` mode the **scalar group takes its elements from `update` only** (base non-objects
  are dropped), while its **object group follows the same base-then-unique-update rule**.
  Worked examples (here `a`,`b`,`c` are objects `{name:"a"}` etc.), base `[10, a, b]`,
  update `[20, a, c]`: `both` → `[10, 20, a, b, c]` and `object` → `[20, a, b, c]` (the base scalar
  `10` is dropped only in `object` mode — that drop is the rule, not a typo). For homogeneous
  arrays the partition is invisible and the union result is the same either way
  (e.g. `[1,2] + [1,3]` and `[1,2] + [3,1]` both give `[1,2,3]`). Order is observable and pinned by the corpus.

### 49.4 Layer 2 — secret preservation on a merged import / load
- The import/load path that merges an external document into the current stored tree
  takes a boolean `preserveLocalSecrets`, **default `false`** (a plain merge import behaves exactly
  as Layer 1 dictates, with no secret awareness).
- When `preserveLocalSecrets` is `true`, AFTER the Layer-1 merge the pass walks the matched nodes
  (and array elements under Layer 1) and, for every node where the descriptor `node.secret` is
  `true`:
  - an **existing local** secret value is kept: the imported value does not overwrite it, and an
    import that omits the secret does not delete it (amendment 45's "absence is not a write"
    principle, extended to array elements — this is the case the array merge had broken);
  - a secret that exists **only in the imported document** (the local document has
    no value there) IS imported and stored — preservation protects an existing local secret, it does
    not block a fresh secret arriving through a legitimate import (user 2026-11-19).
- The pass is **security** behavior and honors the existing permission model: it requires the
  secret-read/secret-write permissions of amendments 12 and 45 and is inert under an unauthorized
  principal. It is computed from the descriptor already loaded for the document being merged
  (import is always descriptor-validated, amendments 12/IO-03; the descriptor is never
  a secret). It does not read secrets the principal cannot see and never logs or echoes a secret value.
- The import UI warning MUST name the mode combination in effect (`arrayMode` + whether secret
  preservation is on), so a user is never told a merged import preserved secrets when the flag was off.

### 49.5 Interaction, wire form, defaults
- The two layers apply in order: Layer 1 (array mode) then Layer 2 (secret preservation). They do not
  overlap in intent: `both`/`object` can combine or duplicate secret-bearing array elements
  when `preserveLocalSecrets` is off; that is the documented default consequence of an
  element-wise merge, and the reason secret preservation is a SEPARATE opt-in rather than a side effect
  of the array mode.
- JSON/HTTP wire names, all optional and defaulted: `preference` ∈ {"base","update"} (unchanged);
  `arrayMode` ∈ {"replace","both","object"} (default "replace"); `loadPreference` ∈ {"loaded","existing"}
  (which document is `base` vs `update` in the import direction: "loaded" layers the incoming file as
  `update` on the existing `base`; "existing" inverts it); `preserveLocalSecrets` boolean (default
  false). `mergeLabeled` accepts the string forms and rejects an unknown value as `BAD_REQUEST`, matching
  the existing preference handling (and the A37 request that Python raise `BadRequest` here too).
- Every default reproduces today's exact behavior (scalar/object/array conflict resolved by `preference`,
  arrays replaced, no secret pass), so existing fixtures and the §7 input-immutability
  guarantee do not change. The new behavior is reachable only when a caller opts in.
- Compatibility is **tier 1**: a merged import that one implementation reads under a
  given `(preference, arrayMode, loadPreference, preserveLocalSecrets)` tuple MUST yield the same tree in
  the other. Therefore the Python side must adopt the same `arrayMode`/secret-preservation grammar; this
  is delivered as handoff item **F4** to the Python team (follows F3). Until Python lands F4, these knobs
  are a one-sided Flutter-extension surface: a document merged with `arrayMode != replace` or
  `preserveLocalSecrets == true` is not guaranteed to re-merge identically under the current Python release,
  and the compatibility corpus keeps its present baseline pin while gaining the mode matrix on the normal
  re-baseline path after the upstream change (the F1/F3 pattern).
