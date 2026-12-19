# aiset-flutter P6 — Part B: vault codec, token adapter, composed AppConfig

Status: approved (in progress)
Approval: user decision 2026-12-18 — "Да, стартуйте", together with D1–D5 answered
     in the same message and recorded in the Decision points section below.
     The separate P6 approval required by `proposal_aiset_flutter_update1.md`
     ("separate approved proposal, then its own loop") exists as of this date.
## Scope and requirements

Implements the Dart-specific Part B of `spec_aiset_extensions.md`
(A-F1 composed `AppConfig` with a routed remote branch; A-F2 the
`aiset_vault_v1` encrypting storage codec; A-F3 the token-supplying remote
adapter; A-F4 the `aiui_services` path convention). Builds on the spine that
just landed: P2 gave the opaque byte port (`AisetOpaqueStorage`,
`readOpaque`/`writeOpaque`, `ValidationAuthority.none`) and P1 the
storage-free seam; both are the substrates A-F1/A-F2 assume.

Measured premises (coordinator, `388c3e6`, disk-verified):

- **The Python-first rule binds here.** `aiset_vault_v1`, scrypt/AES-GCM and
  `TokenRemoteAdapter` exist ONLY as prose in the reference spec —
  `grep -rn "aiset_vault_v1|scrypt|aes.256.gcm|TokenRemoteAdapter" aiset-python/src/`
  returns **0 implementation hits**. There is therefore no oracle that can
  produce cross-implementation envelope or 401-flow vectors
  today. The compatibility corpus machinery (oracle ON, byte-for-byte) cannot
  watch any of this phase. Verification method is an
  explicit user decision (D2 below).
- Crypto deps are available offline in this container's pub cache:
  `pointycastle-4.0.0` (pure Dart: scrypt + AES-GCM), `crypto-3.0.8`
  (hashes only, no AEAD), plus `typed_data`/`collection` closures. Adding a
  dependency is a user-level decision; nothing in this repo adds
  one silently.
- `aiset_remote` today: `AisetRemoteProfile.headers` is a
  **static** map (`config.dart:22-69`), auth is host-supplied; the HTTP layer is
  already abstracted (`createAisetHttpTransport()`, `transport_io.dart` behind
  `dart:io`, `transport_stub.dart` for web, `facade.dart`), so a
  token-refreshing adapter is a wrapper over an existing seam, not a
  transport rewrite.
- Composition primitives exist: `MountLayer` + `applyMountLayers`
  (exported), `AisetBootstrap` with layered sources, import/export with
  secret-stripping (`AisetExportResult.secretStripped`).
- Open inputs recorded during the spine: **BT-04** (an oversized/undecodable
  vault slot needs an LKG story designed, not inherited —
  `loadLkg` refuses opaque by design) and **BT-08** (a hostile
  DESCRIPTOR may declare the `REDACTED` name; the write gate covers created
  keys only) are P6/vault-design items, deliberately not closed in P2/P3.
- **BT-04 narrowed by measurement (coordinator, 2026-12-18, `2049947`)**: the io
  adapter's size enforcement is NOT missing on the byte port — both opaque write
  paths check the snapshot against `Limits.maxFileSize` before taking the lock
  (`native_file_storage.dart:507` for CAS, `:529` for create-if-absent), each returning
  `AisetCommitStatus.rejected` with a size-only detail (no content, SEC-01), and
  opaque create already mirrors text create's backup-rotation posture
  (`:524-525`: rotates no slot, leaves rotation armed). So the open part of BT-04 is
  only the **read/LKG story for a vault slot**, which is a P6b design decision
  because an encrypted blob is larger than its plaintext by the envelope overhead
  (nonce + tag + base64 expansion), so a document that fit the plaintext quota can
  legitimately exceed it once encrypted. P6b must therefore state which quota governs a vault
  slot — the plaintext size the user edits, or the envelope bytes actually stored — and MUST NOT
  resolve it by letting the ciphertext trip a limit sized for plaintext
  (that is the "exceeds the plaintext quota" case BT-04 names).
- A-F4 needs the **other tenant's owner** to record the
  `aiui_services` convention in the aiui specification (`/workspace/aiui_services`
  holds a copy of the extensions spec; `/workspace/aiui` is
  off-limits to our agents per the binding PROJECT BOUNDARY). This phase cannot
  complete the convention half alone; the user mediates.

## Proposed split (each lands green on its own; no crypto decision blocks the rest)

- **P6a — token-supplying remote adapter (A-F3).** No new dependency, fully
  self-verifiable against a scripted fake transport (deterministic 401
  sequences): supplies `Authorization: Bearer <get_token()>`, **omits** the
  header when no token exists, runs the configured re-login/refresh flow
  **exactly once per session** on 401 (the "once" is pinned, not
  asserted by construction), keeps web (`transport_stub`) behavior
  honest. Wraps the existing profile/transport seams; `headers` remains
  the static escape hatch (additive, not a replacement).
- **P6b — `aiset_vault_v1` codec (A-F2).** Depends on D1 (dependency) and D2
  (verification method). Decorator over the **`AisetStorage` text port** —
  A-F2's words are "encrypts the **source text** on write and decrypts on read", so
  it wraps `read()` / `compareAndSwap({sourceText})` /
  `createIfAbsent(text)` and emits the envelope AS stored text
  (`AisetOpaqueStorage` is NOT its target; see the placement
  correction below — my first draft of this bullet said "byte port" and was
  wrong). Key from a host-supplied interface that is **never** persisted,
  logged or sent (SEC-01 class; audits record byte counts and revisions, never
  content — the `writeOpaque` audit already sets that shape, and the same rule
  binds the text path). Envelope fields exactly as the spec's json5 example
  (`format/kdf{n,r,p,salt}/cipher{nonce,ciphertext}`, base64). Source
  preservation stays a **plaintext-side** property: what the engine preserves is the
  JSON5 source the user edits, while the envelope is what the peer
  store sees. Wrong-key handling must be a distinguishable integrity
  failure, never garbage plaintext (D2 property test).
- **P6c — composed `AppConfig` + routed two-phase save (A-F1) and the A-F4
  convention.** Remote branch mounted at `aiui_services` from the service
  document, the rest in the vault; edits route by path; save =
  branch-first/vault-second with an **honest partial-success result** and
  idempotent retry (defines what "retry" re-verifies: each side's CAS revision);
  export/import operate on the composed whole, secrets excluded by
  default. Lands after P6a+P6b; the cross-tenant convention doc is the
  user-mediated step.

## Placement and layer decisions for P6b and P6c (coordinator, measured 2026-12-18)

Fixed before dispatch so neither round can rest on an assumed boundary:

- **The crypto dependency must NOT enter `aiset_core`.** Core is documented as depending on
  nothing but the Dart SDK (`README.md:42`, `ARCHITECTURE.md:126-127`) and that purity is
  **pinned by an executable rule**, LIB-03, in `packages/aiset_core/test/package_rules_test.dart`.
  Adding `pointycastle` to core would break a tracked test, not just a prose claim.
- **It must NOT enter `aiset_flutter` either.** A-F2 describes a storage codec, and a headless
  host (remote/MCP-style, no Flutter) needs it; putting a storage concern in the
  widget layer would invert the documented inward-only dependency direction.
- **Therefore: a new adapter package `packages/aiset_storage_vault`**, a pure-Dart package
  depending on `aiset_core` (path) plus `pointycastle`, holding the `aiset_vault_v1`
  codec as a **decorator over `AisetOpaqueStorage`** (`readBytes` / `compareAndSwapBytes` /
  `createIfAbsentBytes`, `storage.dart:414-437`), which matches A-F2's own words ("a decorator
  over the vault storage that encrypts the source text on write and decrypts on read").
- **Cost of the new package, stated up front** (so the round is not "discovered" later):
  the functional suites enumerate adapters as a **closed set**
  (`capabilities_honesty_test.dart` builds a per-adapter capability matrix;
  `bootstrap_decision_test.dart` is described as 53 cells = 7 adapters × the amendment-11 read
  classes). A new adapter either joins those matrices deliberately or is explicitly documented as
  out of their scope; silently skipping the join would overstate coverage. `TEST.md`'s package table,
  `ARCHITECTURE.md` §1/§2 boundary table, and `DOCUMENTS.md` also need the new row.
- **CORRECTION (coordinator, same day, after reading the port declarations): the
  decorator wraps the TEXT port, and the vault leg MAY be remote.**
  The bullet I wrote earlier on this line was wrong in both halves, and the error is
  worth keeping visible because it is the "inferred a boundary instead of reading
  the interface" class:
  * **A-F2 names the text port.** Its words are "encrypts the **source text** on write
    and decrypts on read", and source text is the `AisetStorage` port
    (`storage.dart:292-334`: `read() → AisetStoredDocument`,
    `compareAndSwap({required String sourceText})`, `createIfAbsent(String)`), not the
    opaque byte port. The envelope itself is JSON5 **text** (`format/kdf/cipher` with
    base64 fields), so it travels as stored source text.
    `validationAuthority` is a member of `AisetStorageCapabilities`, which
    **both** ports expose (`:290-291`, `:416`), so "declares server validation
    authority `none`" does not require opaque bytes either.
  * **A-F1 places the vault on `document_api`**, which is a remote
    text-port adapter (`AisetRemoteDocumentApiStorage implements AisetStorage`,
    `document_profile_storage.dart:87`), so "vault over remote" is the
    reference's OWN composition, not something that re-opens a decision.
  * **Therefore D-B does not block P6 at all.** D-B deferred
    `supportsOpaque` (the byte port) for web/host/remote — and indeed `grep
    implements AisetOpaqueStorage` finds it only on `AisetMemoryOpaqueStorage` and
    `AisetNativeFileStorage` — but a text-port codec needs neither flag.
    D3 confirms the transport shape independently: arbitrary bytes
    are "armored as text over HTTP, in the standard `source` field".
  * Consequences to carry into the dispatches: (i) P6b's decorator target is
    `AisetStorage` — **8 public adapters** implement it (memory, memory-opaque,
    remote service, remote document_api, host bridge, io native file, web IndexedDB,
    web localStorage), so its reach is the whole storage layer rather than
    two adapters; the private `_SourceSeamStorage` (`candidate.dart:510`) is the P1
    seam's internal stub, not an adapter, and is excluded from the count.
    The envelope's armored text is what gets stored;
    (ii) P6c's vault leg MAY be the remote `document_api` profile exactly as A-F1 says —
    the choice of vault adapter is a host choice, not a library restriction;
    (iii) **A-P6 opaque mode is orthogonal to the vault and cannot BE A-F1's vault
    leg** — settled by reading, not by preference. An opaque document is
    one the engine never parses (P2 ruling D-C: it bypasses parsing and the descriptor
    through `kOpaquePlaceholderDescriptor`), so an opaque registration cannot hold the
    editable `AppConfig` content A-F1 puts in the vault. Under the P6b codec the envelope
    stays **below** the engine's view: the engine reads and writes ordinary source text
    through the decorator, and only the storage peer ever sees the envelope. The vault is
    therefore a text-port document, and "opaque" remains exactly what P2 shipped — an
    inert host-owned blob, a different feature.
  * **Corroboration already in the shipped adapter** (coordinator, `2049947`):
    `AisetRemoteDocumentApiStorage` declares the two capabilities A-F2's sentence
    needs — `validationAuthority: ValidationAuthority.none`
    (`document_profile_storage.dart:177-182`, whose own comment cites amendment 10's rule
    that a backend performing no descriptor validation MUST declare it, and notes the
    library validates LOCALLY) and `sourcePreservation: true` (`:163-168`,
    "the server stores the EXACT bytes given and returns them again — this profile's
    whole contract") — and it is a dumb byte store with
    `backup: false, history: false, loadLkg: false` (`:169-173`). So "the document
    declares server validation authority `none`" is a fact about an adapter we
    already ship, not work P6b must add.
  * **Registered reference tension, NOT silently resolved.** A-P6's "Why"
    motivates OPAQUE mode with the vault ("The encrypted vault must store arbitrary
    (encrypted) content that has no schema", `spec_aiset_extensions.md:140-141`) and
    its example is `service.register("vault", opaque=True)`, while A-F1/A-F2 describe the
    same vault as a text-port encrypted document on `document_api`. The two are consistent
    only if the A-P6 sentence is read from the SERVER's side — to the server the
    stored bytes are schema-less, hence no validation authority — which is how this
    proposal reads it and how (iii) stays coherent. That reading is OUR
    interpretation. If the Python spec owners intend the vault itself to be an opaque
    registration, that is a requirements change and must return through the user; it is
    raised as a user-mediated question, not answered here.
  * BT-04's quota question survives this correction and gets sharper: on the text port,
    `maxFileSize` is enforced over the **raw bytes of the stored text**
    (`native_file_storage.dart:270-272`, "enforced over the raw bytes before the text is
    handed out"), so once the envelope replaces the plaintext, the stored text
    is strictly larger than what the user edited (base64 expands ~4/3, plus the
    KDF/cipher fields and the tag). "Which quota governs a vault slot" is therefore live
    for the text-port vault too, and P6b must answer it before P6c composes one.
- **Envelope validation lives in OUR layer, not the engine's** — and the reference says so
  explicitly: D3 (`spec_aiset_extensions.md:262-274`) splits the envelope-shape check across
  layers, with opaque mode validating nothing about content and the
  **host** applying the minimal shape check (format version, KDF id/params, cipher, nonce) in a thin
  validator above the store. Our vault codec IS that host-side thin validator. Consequences:
  * decode must **allow-list** `format`, `kdf.id`, `kdf.n/r/p` (with the measured
    `N <= 2^20` ceiling at `r = 8`) and `cipher.id`/nonce length **before deriving any key**, so a
    hostile or corrupt envelope cannot force an unbounded KDF (RFC 7914 §14 names this DoS risk);
  * the engine's opaque contract is untouched: P2 guarantees the engine never parses
    these bytes and reports `ValidationAuthority.none` (`storage.dart:147-161`,
    already declared by the opaque stores at `:131`, `memory_storage.dart:49,203`) —
    so "validation authority = none" stays TRUE of the stored document even though our
    decorator validates the envelope: the decorator is a *host*
    component above the store, not extra authority inside the settings engine.
  * **BT-08 attaches here, not to P3**: the marker-name gate covers *created keys* in a
    parsed document; an opaque vault document has no keys as far as the engine is
    concerned, so a hostile descriptor declaring `REDACTED` is a registration-layer question that
    P6b's thin validator can answer locally (reject an envelope whose plaintext re-enters the
    engine with a marker-named key) — and if it cannot be answered in scope, it stays
    registered rather than being silently closed.

- **P6c needs NEW composition code; the existing mount seam is the wrong primitive
  (measured, coordinator 2026-12-18).** `aiset_core` exports a mount vocabulary
  (`MountLayer`, `MountPointer`, `applyMountLayers`, `compositionRevision`,
  `mountIdentityFields`, `mountToPointer` — `aiset_core.dart:50,134,226,232,243,244`)
  and it is tempting to read "mounted from a separate remote document" (A-F1) as
  already built. It is not the same thing:
  * `MountLayer` (`layers.dart:3-24`, `SPEC.md` amendment 7) is a **read-time precedence
    merge**: "the document below wins every conflict", and "a layer's values are **never
    materialized into the document's source** — they appear in the effective view, and
    editing an inherited value creates an override in the main document".
    `applyMountLayers` (`:39-56`) merges layer trees into one `LayeredView` and records
    provenance; it does not send a write anywhere.
  * A-F1 requires the opposite for the branch: edits **under the branch path are written to
    the other document**, and the branch is authoritative for its own subtree
    (`SPEC.md` §22: in remote mode the backend is authoritative). A base-preferred,
    source-never-materialized merge would silently drop those edits into the vault.
  * There is **no public two-document / two-service composition API** in core (searched
    `compose|Composite|federat|mount` across `packages/aiset_core/lib`: the `composed*`
    hits are descriptor fragment composition in `compile.dart`, unrelated).
  Therefore P6c is a genuine new component — a router that holds **two** sessions
  (vault leg + remote branch leg), splits operations by path prefix, and performs the
  branch-first/vault-second save with the D4 `AisetComposedSaveResult`. Its
  design must state explicitly that it does NOT use `MountLayer`, and
  the composed view must define which document owns each pointer so a
  write can never be misrouted. This is the largest of the three sub-phases and it is
  where a wrong shortcut would be hardest to see later.

## P6b contract decisions (coordinator, measured at `2049947`)

Four contracts a text-port encrypting decorator can get
quietly wrong. Fixed before dispatch so the round builds to a decision
instead of inventing one:

- **`revision` is an opaque token — the vault decorator MUST forward the
  inner adapter's token, not compute its own.**
  *(CORRECTED 2026-12-19: this entry earlier prescribed
  `sourceRevisionOfText(envelopeText)`. That was WRONG and would have broken CAS;
  the correction is kept visible because the reasoning error is
  instructive.)*
  What is true: nothing in `packages/aiset_core/lib/src/pipeline/` re-derives a revision
  from text (grep `sourceRevisionOf*` there = 0 hits); the service only plumbs
  `stored.revision` (`service.dart:570`, `:572`, `:3095`). What my prescription got wrong
  is that the three text-port adapters **do not share one derivation rule**, measured:
  * memory hashes the TEXT (`memory_storage.dart:73`
    `sourceRevisionOfText(sourceText)`);
  * io hashes the raw BYTES (`native_file_storage.dart:281`
    `sourceRevisionOfBytes(bytes)`), and its read keeps the BOM inside
    `sourceText` via `_decodeText` (`:1023-1033`), so text- and byte-encodings are
    not interchangeable;
  * remote `document_api` uses TWO derivations inside one adapter: on read it hashes the
    response bytes (`document_profile_storage.dart:352`, with the ETag serving only as a
    cross-check that the body was not altered in transit, `:353-365`), while on write it
    takes the SERVER's token verbatim (`:387-398`, `revision = etag`). No local digest
    reproduces both.
  Moreover the CAS is executed by the INNER adapter against
  `expectedRevision` (memory `:66-71`, io `:287-289`), and the decorator hands it the
  **envelope as `sourceText`** — so the inner revision already IS the identifier of the
  stored envelope, which is the very property my rule was trying to obtain. Re-hashing in the
  decorator would create a second, desynchronizable token space: the bug I wrote the
  contract to prevent.
  DECISION, replacing the earlier text: **forward `AisetStoredDocument.revision` and the
  inner `AisetCommitResult.revision` VERBATIM, and treat the revision as opaque — the vault
  layer never interprets, rewrites or re-derives it.** Pins that keep this honest:
  (i) the revision a write reports equals the next `read().revision`; (ii) a CAS carrying the
  PREVIOUS revision conflicts even when the plaintext difference is invisible; (iii) two
  encryptions of the SAME plaintext under the SAME key yield DIFFERENT revisions — only
  observable if the token tracks the envelope, so (iii) is the pin that detects a
  decorator that hashed the plaintext; (iv) the decorator behaves identically
  over an ETag-style adapter, which fails loudly if any local digest is being
  substituted.
- **`loadedFrom` must name the composed store, not the inner adapter.**
  `storage.dart:184-192` (`DECISION(loaded-from-precise-token)`) makes it a
  per-load token that is stable for a backend and copied verbatim onto the snapshot, and
  `packages/aiset_core/test/functional/loaded_from_stability_test.dart` already pins that rule.
  A decorator changes the representation actually read, so returning the inner
  `remote` / `file` / `memory` token while handing back decrypted plaintext would
  claim a provenance that is no longer true. Decision: a distinct stable
  token of the form `vault_<inner>` and a pin that it stays identical across repeated
  loads. (The shipped token vocabulary is `memory`, `remote`,
  `host`, `web_indexed_db`, `web_local_storage`, plus engine-side `empty`/`invalid`/`lkg`.)

  TRAP MEASURED 2026-12-19 (this is what makes the contract easy to violate silently):
  `AisetStoredDocument.loadedFrom` has a DEFAULT VALUE of `'file'` (`storage.dart:169-176`),
  and the io adapter RELIES on that default — its `read()` never passes the parameter
  (`native_file_storage.dart:279-283`). So a decorator that builds
  `AisetStoredDocument(...)` and forgets `loadedFrom` does not fail to compile:
  it SILENTLY REPORTS `file` while reading through memory, remote or any other
  store. Half 2 MUST therefore (a) pass `loadedFrom` explicitly at every
  construction site, and (b) pin that a vault over a NON-file inner adapter
  never answers `file`.
  Related, must not be left accidental: `metadata`. io sets
  `{'storage': 'native_file'}` (`:282`) and its backup read adds `backupLevel` (`:761`). The
  decorator has to decide explicitly whether an inner provenance tag is forwarded,
  replaced, or paired with a vault marker — it is host-visible.
- **Quota (closes the open half of BT-04).** `Limits.maxFileSize` defaults to
  8 MiB and is host-overridable (`validator/limits.dart:20-36,65`); on the text
  port the limit is enforced over the raw bytes of the stored text
  (`native_file_storage.dart:270-272`, throwing `payloadTooLarge`). Since the envelope is
  strictly larger than the plaintext (base64 ≈4/3 + KDF/cipher fields + tag +
  framing), the decision is: **enforce over the envelope bytes — the stored
  representation, matching every built-in adapter — and document that the usable
  plaintext budget is therefore smaller.** The decorator must not
  double-enforce (inner + outer) in a way that refuses an in-limit document for no
  stated reason, and must not enforce on the plaintext while storing more.
- **Absence and non-decryptability are distinct outcomes, and neither is
  fabricated.** Both text-port reference adapters answer absence by
  THROWING `AisetFailure(notFound)` from `read()` (`memory_storage.dart:57-61`,
  `native_file_storage.dart:263-269`) — absence is never reported as an
  empty document, and the port's doc rule is that an
  unavailable backend is not an absent document (`STO-05`). A vault read of a
  stored-but-undecryptable envelope must therefore NOT be mapped onto `notFound` and
  must not be surfaced as an empty plaintext: it is a distinguishable integrity or
  key failure (D2). Whatever the inner adapter throws propagates unchanged.
- **Capability declaration is the decorator's own honesty problem.**
  `capabilities` is the adapter's single declared source of truth
  (`storage.dart:290-291`, `AisetStorageCapabilities` at `:47-131`), consumed
  directly by the pipeline (e.g. the `conditionalWrite` and `loadLkg` gates).
  A vault adapter MUST NOT blanket-forward the inner capabilities:
  `persistent`, `crossContextConcurrency`, `backup`, `history`, `loadLkg`,
  `changeNotifications` and `mode` are genuinely inherited from the inner store and
  must be re-read from it rather than restated.
  `sourcePreservation` is NOT an open question: the flag means
  "the adapter stores the original source text rather than a decoded-and-re-encoded map"
  (`storage.dart:79-80`), and the vault preserves exactly that — the plaintext
  round-trips byte-exactly and the stored artifact is opaque text, never a rebuilt
  map — so it stays `true` and the reason is documented rather than guessed.
  The `note` must say the document is encrypted at rest so a host is never
  surprised by an envelope in its own storage.
  `validationAuthority: none` is already true of the document_api
  profile (`document_profile_storage.dart:177-182`) and must stay
  declared, not assumed.

## P6a review dispositions (coordinator, 2026-12-18)

Verdict received: **ACCEPT-WITH-FIXES, 0 blockers.** I independently confirmed
every crux claim before accepting (rule 43), including the three I had not
looked at: the hardcoded prefix at `token_remote_adapter.dart:300` pinned by the test at
`:475`, the runtime-validation precedent at `config.dart:24-31`, and
`remote_transport.dart:126-130` as the authoritative justification for the
`transportCompleted` clause. One of the reviewer's premises turned
out to be stronger than stated: the service profile classifies **no**
status at all today (grep `401|unauthorized|forbidden` over `service_profile_storage.dart`
and `envelope_codec.dart` = 0 hits), so P6A-02 is not "a write path whose
semantics differ" but "a profile that has no verdict vocabulary yet".

| id | sev | disposition |
|---|---|---|
| P6A-01 | med | **FIXED (accepted).** Concurrent-401 pin, exactly as specified (three assertions: `flowRuns==1`, `isNot(2)`, `requests==3`). |
| P6A-02 | med | **FIXED (accepted, reframed).** Service-profile composition case, because the reviewer is right that this is where "resend once" re-issues a command-bearing POST. Given no 401 vocabulary exists in that profile, the honest assertion is the transport-level shape (one flow, two requests, the server's own answer returned) plus the profile's existing classification of that answer — NOT a new commit-status claim. |
| P6A-03 | med | **DOC HALF FIXED; behavior = USER DECISION.** The failure mode is now stated in the library doc, not just the recovery action. Whether "session" means instance or login epoch is a requirement reading of A-F3, which is the user's call, not mine or the coder's. |
| P6A-04 | med | **DOC HALF DONE; THE KNOB IS A USER DECISION.** My earlier text here claimed the configurable scheme was "the accepted fix, chosen by me" — that contradicted the dispatch limits I wrote for the same finding, and the coder correctly followed the LIMITS and reported the conflict instead of implementing my contradiction (finding P6A04-F1). Shipped today: one library-doc sentence stating the `Bearer ` prefix is ALWAYS applied under any configured header name, which bounds what `headerName` can express. Still open for the user: (i) add a configurable scheme (my recommendation), (ii) drop `headerName` as half-speculative, (iii) keep as documented.
  **USER RULED 2026-12-19: option (i) — add a configurable `scheme`**
  ("по вопросу 2: добавить scheme (Ваша рекомендация)"), approved as a follow-up
  round in `aiset_remote`; default stays `Bearer ` so the shipped contract does not
  change. The session-boundary question was answered the same day with
  "по вопросу 1 - пока оставляем" = the instance-as-session reading STANDS, no re-arm rule
  (recorded in `SPEC_.md` as our interpretation of A-F3, not as a stated requirement). |
| P6A-05 | med | **DEFERRED, not rejected.** Documentation is deliberately withheld to a single documenter pass at the END of the batch, per the user's batching ruling (D5) — P6b/P6c will change the same four rows (README auth paragraph, TEST.md count + coverage tables, ARCHITECTURE package row). Doing it now guarantees a second edit. This is the reviewer's most useful standing observation and it is recorded as a rule, not dismissed. |
| P6A-06 | low | **FIXED (accepted).** Both constructor preconditions become runtime validation. The reviewer's argument is the one that holds: not "asserts are wrong in general" but "the same package validates public config at runtime (`config.dart:24-31`) and asserts internal invariants (`transport_io.dart:83`)". |
| P6A-07 | low | **FIXED AS A TWO-HALF PIN.** The silent-field-drop risk is real. My wording here ("a compile-time-exhaustive pin") was IMPOSSIBLE as written, and the coder refuted it by measurement (finding P6A07-F1): a typedef over a constructor is only SUBSET-assignable, so an ADDED named parameter analyzes CLEAN — I reproduced this independently (a 3-param ctor assigned to a 2-param typedef: `No issues found!`, and the extra field arrived `null` at runtime). Delivered instead: a typedef half that does catch renamed/retyped/removed parameters at compile time, plus a RUNTIME half that enumerates the constructor's own signature via `runtimeType.toString()` and `Function.apply`, with every probe value chosen to differ from its default so a dropped field cannot hide. I independently reproduced the decisive control (adding `brandNewField` to `RemoteRequest` reddens EXACTLY the one pin, 0 collateral, with a named StateError). REJECTED for this round, as stated: `RemoteRequest.copyWith`, which would edit a file outside the write scope for a hazard that is not live today. |
| P6A-08 | low | **FIXED (accepted).** Keep the clause; replace the "future factory pair" rationale with the real in-tree contract, cited. This upgrades the comment from speculation to the documented STO-05 reason. |
| P6A-09 | low | **FIXED (accepted).** Cheap pin for "the retry itself fails at transport level". Reviewer read it as already correct; this only stops a future regression. |
| P6A-10 | low | **ACCEPTED AS DOCUMENTED BEHAVIOR.** The flow is transport-wide, not per-credential: a static-`Authorization` request can consume the instance's single re-login. Changing that is a behavior decision and the config shape that reaches it is discouraged; documenting it is the honest minimum. |
| P6A-11 | low | **FIXED AS A WARNING (accepted).** Confirmed on disk: `AisetFakeTransport` IS exported from `lib/` (`aiset_remote.dart:82`) and stores requests verbatim (`fake_transport.dart:141`). No change to the fake; one warning sentence for host integration tests, since a real-backend run through it retains and can print bearer-bearing requests. |
| P6A-12 | nit | **FIXED BY ME.** The `SPEC_.md` entry's "entire state is one boolean" was imprecise (the lowercase header name is also retained). Reworded to "only mutable state is one boolean" with the header name named as configuration. My text, my error. |

**Cross-cutting lesson recorded (the reviewer's strongest point):** a
once-per-X cap tested with `await` strictly inside a loop is **immune to the race by
construction** — the test suite proves the sequential property while the
production claim is about concurrent sends. Any future re-entry or
cap pin must therefore include at least one overlapping-`send`
shape, and a request-accumulating fake makes this easy to miss.

Also a standing wrapper-round checklist from P6A-05: when a new
public capability is exported from a package barrel, the four artifacts that
lag are `packages/<pkg>/README.md`, `TEST.md`'s expected-count row, `TEST.md`'s
coverage table, and `ARCHITECTURE.md`'s component row.

## Verified cryptographic premises (measured 2026-12-18, before P6b)

These were established by execution, not by reading documentation, so
that P6b cannot be built on an assumption about the dependency or the parameter set.

- **The dependency resolves offline and needs no network.** `pointycastle` 4.0.0 is
  present in the local pub cache with its own dependencies (`collection`, `convert`)
  already satisfied; `dart pub get --offline` succeeded in a throwaway
  probe package. The published constraint is Dart SDK `^3.2.0`.
- **The KDF is correct against the standard, verified two ways.** With
  `Scrypt` + `ScryptParameters(N, r, p, dkLen, salt)`, the four test vectors of
  RFC 7914 §12 (the authoritative text fetched from the RFC editor) all reproduce
  the published output, and they agree byte-for-byte with CPython's stdlib
  `hashlib.scrypt` — two independent implementations, machine-compared with no
  hand-transcribed expected value in the final check.
- **AEAD is correct against an independent implementation.** `GCMBlockCipher(AESEngine())`
  with `AEADParameters(key, 128-bit tag, iv, aad)` produced identical ciphertext and
  identical tag to Node's `crypto` (OpenSSL 3.5.5) on five cases, including the
  AES-256-GCM cases of NIST SP 800-38D Appendix C (14/15/16) and a 5000-byte
  payload; decrypt round-trips were checked in Dart, and an AAD
  modification was rejected by the independent implementation, proving the tag covers the AAD.
- **Web feasibility measured, including the runtime, not just the
  compile.** A dart2js build of scrypt + AES-256-GCM compiles clean
  (`dart compile js --platform-binaries=/opt/flutter/bin/cache/flutter_web_sdk/kernel`,
  235 KB of JS for the probe), and — the part that matters — it **produces
  byte-identical output to the Dart VM** for the shipped envelope parameter set
  (`n=32768, r=8, p=1` → same 32-byte key digest, same ciphertext+tag). This
  closes the classic `dart2js` 32/64-bit integer hazard for this specific dependency,
  which matters because scrypt's Salsa20/8 core is pure 32-bit modular
  arithmetic and a JS-int-semantics difference would have silently produced a
  DIFFERENT key in a browser build.
  The cost is measured too: the same derive took
  **321 ms on the VM vs 2 671 ms under Node** (~8×). So an unlock on
  web at `n=32768` is a ~3-second synchronous-scale operation, which
  P6b must treat as a real UX constraint (derive off the UI isolate or
  document the block; do not discover this in a browser test later).
  Both numbers are one-host measurements, not a benchmark.
- **Parameter ceiling — a real constraint on the envelope's KDF field.** This
  implementation validates `N` against `N <= 0x7fffffff / 128 / r`, so with `r = 8`
  the largest accepted `N` is **2,097,151**; `N = 2^21` and above are refused with an
  `ArgumentError` (measured: `N = 2^20` accepted, `N = 2^21` refused). Because `N` must
  also be a power of two, **`N = 2^20` is the highest work factor this
  dependency can express at `r = 8`**. The envelope the
  reference specifies (`kdf: {id: "scrypt", n: 32768, r: 8, p: 1}`) sits
  comfortably inside that ceiling, so **the specified parameter set is feasible** and
  no envelope-shape change is needed. The ceiling must still be enforced as our own
  precondition: a hostile or corrupt envelope can carry an
  arbitrary `N`, and RFC 7914 §14 names exactly this as a denial-of-service vector.
  Consequence for P6b: decode must reject an envelope whose KDF parameters fall outside a
  configured allowed set, **before** deriving any key.
- **Memory/time sanity.** `N = 2^20, r = 8, p = 1`
  completed in roughly 8 s on this host; `N = 16384, r = 8, p = 1` took about
  130 ms. Test suites must therefore use a small cost parameter, and the
  shipped default stays the reference's `n: 32768`.

No probe code from this measurement was added to the repository.

## Implementation plan

- [ ] P6a: token adapter over the existing transport seam; once-per-session 401
  flow; header-omission rule; tests against a scripted fake transport
  (io + web variants; no emulator, no server).
- [ ] P6b: vault codec (envelope encode/decode, KDF params pinned to the
  spec's `scrypt n=32768 r=8 p=1`, AES-256-GCM; wrong key ⇒ distinguishable
  integrity failure, never garbage plaintext); round-trip property tests; BT-04
  LKG story designed in this step (decision recorded before code).
- [ ] P6c: composed `AppConfig` view + path-routed edits; two-phase save
  with partial-success result type; idempotent retry; secret-free export default.
- [ ] Convention step (A-F4): user coordinates with the aiui_services owner to
  record `aiui_services` placement in their spec; until then Dart documents
  the path as OURS-only assumption, stated in README (no silent cross-project promise).

## Decision points — ALL RULED by the user 2026-12-18

- **D1 — crypto dependency. RULED: `pointycastle` is approved** ("Добавляйте
  нужные зависимости. используем pointycastle"). Pure Dart, present in the
  offline pub cache (`pointycastle-4.0.0`, sdk `^3.2.0`), provides scrypt and
  AES-256-GCM. An FFI/native package stays rejected: it would break the Web
  build, which this library must support (`aiset_storage_web`).
- **D2 — verification method for `aiset_vault_v1`. RULED: option
  (a)**, standard-vector verification ("Следуем Вашей рекомендации, вариант a"):
  RFC 7914 scrypt vectors + NIST AES-GCM KAT vectors + envelope property tests
  (round-trip, tamper-detect, key-sensitivity). Consequence recorded
  verbatim wherever the codec is described: the compatibility claim is
  **"to the documented envelope shape", NOT "byte-parity with the reference
  engine"** — the Python side implements neither `aiset_vault_v1` nor the
  token adapter (verified: 0 implementation hits in `aiset-python/src/`), so the
  oracle cannot watch this phase.
- **D3 — key-supply interface shape. RULED: follow the coordinator
  recommendation** = a raw host callback returning key bytes, with
  zero-storage in our layer and our own wipe-after-use discipline; no
  `SecretBox`-style wrapper object (it would create a second, longer-lived
  holder of key material for no gain).
- **D4 — partial-save result contract. RULED: follow the coordinator
  recommendation.** `AisetComposedSaveResult` reports: (a) which leg committed
  (branch / vault / both / neither) each with its OWN post-write
  revision token; (b) the failure of the leg that did not commit (stable code + a
  detail that carries no value content, SEC-01); (c) a `retrySafe`
  flag — `true` only when replaying the committed leg is provably a
  no-op (the branch replay answers "already at this revision" rather than
  double-applying), because A-F1 demands an idempotent retry and a blind
  re-run that double-applies is explicitly NOT retry-safe. Partial success
  is never reported as plain success (`AGENTS.md`: never simulate success).
- **D5 — sequencing. RULED by the user**: run the four work streams in
  **one batch, sequentially, with ONE combined verification at the
  end** ("сделайте все четыре пункта одним прогоном, по очереди, и
  потом общее тестирование"). Execution order derived from the same answer:
  **P6a** (token adapter) → **P6b** (vault codec) → **P6c** (composed `AppConfig`)
  → UI queue items that needed a ruling (T-118 = option (c),
  T-124 = option (a), ui-r1a-T = deferred, F-2 = option (a)) → the
  browser verification of web Export/Import (T-122, **authorized by the
  user**: "Да, гони") → the two `docs/overview.md` fixes ("давайте
  починим"). One full gate (all Dart suites + flutter + hygiene) after the
  batch, per the standing batching directive.
- **Also ruled in the same message: the three PROVISIONAL `SPEC_.md` entries
  are RATIFIED** ("Ратифицируем всё") — now taking precedence over the
  corresponding `SPEC.md` §20 / §48.1 wording; the F-4 ruling keeps per-cell
  selection pointer-only (`proposal_ui_update1.md` §15, ui-5).

## Acceptance and verification

- Each sub-phase: full standard loop (coder → reviewer → tester →
  documenter → coordinator gate), one user commit per sub-phase.
- P6a: scripted-transport tests cover: no-token ⇒ no `Authorization`
  header; token present ⇒ header supplied verbatim; 401 ⇒ exactly one
  re-login invocation per session even under N failing
  requests; non-401 errors never trigger it; web/stub build analyzes and
  runs the same suite.
- P6b: envelope round-trip byte-exact on the plaintext side; tampered
  ciphertext/nonce/tag ⇒ authenticated failure; wrong key ⇒ same; KDF params match
  the spec example; per D2, the chosen vector set runs as pinned tests;
  audit/diagnostic surfaces contain no key/plaintext
  (grep-class + behavior pins, SEC-01 checklist).
- P6c: composed-view reads mount both branches; path-routed edits land on
  the correct store ONLY; two-phase save matrix (both ok / branch ok
  vault refused / branch refused ⇒ vault untouched / retry idempotency) pinned with a
  fake pair of storages; export excludes secrets by default and says so via the
  existing `secretStripped` honesty fields.
- Cross-cutting: existing budgets unchanged (core analyze 0; flutter analyze
  26 / tests 720+ / ARB=goldens=261 unless the user approves a parity move);
  `fixtures`/`tool` untouched (nothing here is corpus-visible);
  oracle-ON runs must stay at 0 "bytes differ".
