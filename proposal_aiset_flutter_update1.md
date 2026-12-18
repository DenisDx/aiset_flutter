# aiset-flutter compatibility update

Status: in_progress — **the spine P0–P3 is complete**: P0+P1 committed (`1d4f4da`/`298bb30`), P2+P3+p23-fix committed (`388c3e6`), and the bt-fix round (BT-01/02/03 BLOCK closes + BT-06 coverage + doc-only clauses) sits VERIFIED in the working tree (coordinator battery: core +2523 ~1, oracle +2524 / 0 "bytes differ", functional +902, io +113) awaiting the user commit. Next phase: P6 (`proposal_aiset_p6_vault.md`, draft — needs user approval + decisions D1–D5).
Approval: P0 approved and executed per the standing rule (user 2026-12-06 adopt-or-register
per cluster; user decisions D-1..D-5 of 2026-12-06..12-15, all ratified in
`SPEC_.md`; P0-c re-pin approved 2026-12-14 "Да, делайте"). The user closed the tail
by committing `67bd3f6 "undergoing proposal1"` (2026-12-16), which carried the docs-truth
pass, `SPEC_.md` PENDING-A52..A55 and the comment-only corrections.

## Scope and requirements

This handoff describes the semantic changes implemented in Python aiset 0.1.1
for [spec_aiset_extensions.md](spec_aiset_extensions.md). Dart names and existing
APIs may differ; preserve their compatibility. Apply a capability only where it
is relevant to aiset-flutter. This document does not claim that Dart changes
have already been implemented or that the Dart-specific work is approved.
The host remains responsible for authentication, storage and deployment.

### Source-only JSON5 operations

Provide a storage-independent way to validate and edit a JSON5 source string
against a descriptor, returning a source-preserving candidate. Preserve
comments and unaffected source, descriptor restrictions and secret
permissions; invalid edits must fail without modifying storage. Keep existing
file and remote APIs working. A trusted composition primitive merges ordered
sources with later layers preferred, resolves substitutions and validates the
combined result. Its result may contain secrets and is not a client projection.

### Tenant-aware remote documents

Where a Dart service or adapter supports the corresponding host APIs, use the
authenticated principal's tenant by default. An administrator may explicitly
select a tenant when authorized by the host. A client-supplied tenant is not
proof of authorization. Never expose another tenant's source or values.

### Layered composition and editing

Support a single composed view of user, published and private layers when the
host exposes them. Merge in that order. Ordinary users may edit the user layer;
published values are read-only to them, while authorized administrators may edit
them without bypassing independently read-only descendants. Private data is
server-side and absent from ordinary client descriptors, trees, values,
errors and events. Server keys are absent from ordinary responses even for an
administrator.

Keep separate user, published and private revisions. A published update alone
must not invalidate a user revision. The host validates a write against a
consistent current snapshot and atomically checks all captured layer revisions
when persisting exactly one layer; otherwise reject with a revision conflict or
re-read and revalidate. Reject mixed-layer batches without writing any layer.
Report a composed tree as such, never as an exact source file. Provide separate
authorized original sources and source-preserving edits. Avoid silently
replacing a stored substitution with a synthetic resolved tree value.

Python's host integration uses explicit published, private and key JSON Pointer
boundaries; it conservatively hides a dynamic container containing protected
descendants and only accepts fixed object-child published boundaries. The host
must classify all private nodes and server-generated keys, own quotas and
backups, and filter its own notifications. A Dart client must respect the
capabilities and projections it receives rather than infer privacy from values.

### Sensitive source policy

Show server-generated keys only to an authorized administrator after a clear
warning and explicit confirmation. Cancellation makes no disclosure request.
The default redacted source is explicitly read-only and must never be saved as
an original. Reject the redaction marker in key fields, including template
fallbacks and resolved values. Do not prohibit unrelated authorized edits solely
because another layer contains a key. Where decryption is unavailable, an
authorized view may display encrypted values without decrypting them.

### Opaque storage

Represent opaque source as arbitrary bytes, with byte-exact create, read and
revision-checked replacement. Do not parse or partially validate the encrypted
content; report server validation authority as `none`. The Python HTTP API
transports bytes in a base64 `source` field, requires authentication and uses
non-cacheable responses. The host owns atomic CAS, exclusive creation,
aggregate quota including backups, and envelope validation.

### Dart-specific additions from the original specification

These are requested in Part B of the original specification, not implemented
by the Python changes and not evidence of existing Flutter functionality:

- Compose an `AppConfig` with `aiui_services` mounted from the remote service
  document and the rest stored in the encrypted vault. Route edits by path.
  A branch-first, vault-second save reports partial success if the second write
  fails and supports idempotent retry. Export/import operates on the composed
  whole; export excludes secrets by default.
- Provide an encrypting storage decorator that round-trips the exact JSON5
  source, obtains the key from the host, and sends only the encrypted envelope
  to the server. Follow the envelope and cryptographic parameters in Part B;
  never send the key or plaintext to the server.
- Provide a token-supplying remote adapter with refresh/re-login hooks. Omit
  `Authorization` when no token exists; invoke the configured 401 flow once
  per session as specified.
- Use the stable top-level `aiui_services` path in `AppConfig`; its cross-project
  convention must also be documented in the aiui specification by its owner.

The original specification's Python-first rule still applies: do not infer
approval for a Dart-only core capability absent from Python from this handoff.
Resolve that scope with the product owner before implementing such a capability.
Do not treat the optional async-native Python store path as implemented: the
existing ASGI adapter uses the shared synchronous dispatcher.

## Implementation plan

- [x] Compare these contracts with existing Dart capabilities and agree the
  applicable scope before changing public APIs. — DONE: the P0-a analysis, the
  D-1..D-5 decision set and the P4/P5 exclusion (user 2026-12-05) resolved
  scope; recorded in `SPEC_.md` "adopted engine semantics" and the divergence entries.
- [ ] Implement applicable source, storage, projection and editor changes while
  preserving existing behavior. — IN PROGRESS: the P0 compatibility spine is
  COMPLETE (see the P0 ledger below); this box closes with
  P1 (source-only seam), P2 (opaque documents) and P3 (sensitive source policy).
- [ ] Coordinate host integration and the `aiui_services` convention with their
  respective owners. — NOT STARTED: belongs to P6, which needs its own approved proposal.

## Coordinator sync plan (draft; phases are NOT approved work — approve per phase)

Preconditions. `aiset-flutter` is at `6955131` ("proposal_2"), clean except this
untracked handoff. The Python reference clone is pulled to `294f3db` (aiset `0.1.1`),
pristine. Agents never run git write operations: every checkpoint below is a
commit/tag the user makes.

Checkpoint discipline. Each phase ends with the tree green and is a separate commit, so
any phase can be abandoned without poisoning the rest.
**Batching method (user directive 2026-12-16, supersedes the one-commit-per-phase
default BELOW for this batch only):** the user asked to do a
**larger code section per iteration and verify once**, to save the repeated
*full-suite* gates. Accordingly **P2 + P3 are implemented as sequential focused coder
rounds but share ONE consolidated verification** (full core+oracle+all sibling suites,
reviewer, tester, documenter) run once after both land, ending in ONE user commit.
This relaxes the "abandonable per-phase commit" property for P2/P3
(bisect surface becomes 2 phases wide); MITIGATION: each phase's tests
live in its own file with a phase-prefixed group (`P2 …`, `P3 …`) so a failure localizes
without bisecting, and a cheap targeted check (analyze + the just-changed files' suites)
still runs after EACH round to stop compounding errors — only the EXPENSIVE full battery is
deferred to the end. The design/requirements rows below are unchanged. Before each long or risky
operation the coordinator appends a resume anchor to `memory/history.md` (tree md5s, suite
state, in-flight sessions), because windows have died mid-cycle twice. Invariants re-checked at
every checkpoint: `dart analyze` clean in all packages; `_commit(` in
`service.dart` == 3; chrome-resource parity ARB == getters == goldens == 261 (count grew with ui-3..ui-6;
the gate is `test/UI1-ARB-01` per `TEST.md`); the Python clone stays
pristine; `AGENTS.md`/`SPEC.md` untouched.

| Phase | Capability (spec §) | Dart state today | Risk | Checkpoint |
|---|---|---|---|---|
| P0 **DONE 2026-12-16** | Compatibility re-anchor: regenerate `fixtures/BASELINE` + `fixtures/python_compat` from `0.1.1` (at planning time `BASELINE` pinned `d4adb45`, the known `corpus_generator_test` failure) | executed: `BASELINE` now pins `294f3db766…`, `counts.total = 1128` (measured today); the re-pin was approved by the user 2026-12-14 and run with the **oracle ON** | low, but it **rewrites committed compatibility expectations** → needs the user's explicit approval — given | gate achieved: `dart test` **+2385 ~1** (the `~1` is the sanctioned skip of `corpus_generator_test`'s byte-for-byte case when `AISET_PYTHON_BASELINE` is unset — `test/corpus_generator_test.dart:14-20,57`) and **+2386, 0 failures, 0 "bytes differ"** with it set |
| P1 | A-P1 source-only seam: storage-independent validate + edit returning a source-preserving candidate | `validateDocumentSource` validates text but needs a registered, storage-backed document; `buildCandidate` is already public yet requires an `AisetDocumentRegistration` whose `storage` is a **required** ctor param → no registration-free edit entry point (measured at `1d4f4da`, see the P1 design section) | low (additive API) | P1-commit |
| P2 **IMPLEMENTED 2026-12-16 (uncommitted, in batch review)** | A-P6 opaque documents: arbitrary bytes, byte-exact create/read/CAS-replace, `validation authority = none`, no parsing/partial validation | `ValidationAuthority.none` exists; the storage port and `AisetStoredDocument` are **text-only** (`sourceText`) → a port extension is required | medium: touches the storage port and every adapter | P2-commit |
| P3 **IMPLEMENTED 2026-12-16 (uncommitted, in batch review)** | D4 / sensitive source policy: redacted source is explicitly read-only and never saveable as an original; `REDACTED` rejected in key fields (incl. template fallbacks and resolved values); encrypted values displayable without decrypting | **MEASURED-DOWN 2026-12-16:** the "never saveable as original" half is ALREADY satisfied — Dart has no redacted-STRING surface (`REDACTED` grep=0) and `AisetSnapshot.sourceText` REFUSES rather than redacts (`principal.dart:224`); encrypted-display is covered by P2 opaque `readBytes`. Only the `REDACTED`-in-key-field write rung is real work | **small** (was "medium"; see the P3 design section) | P3-commit |
| ~~P4~~ | ~~A-P2 per-principal/tenant resolution + A-P4 principal-specific descriptor views~~ | **EXCLUDED by user decision 2026-12-05** — Python/host-specific (`hosted.py`), not a core capability; recorded in `SPEC_.md`. A Dart host composes it from existing primitives (a distinct `AisetStorage` per tenant; descriptor `read_only`). | — | — |
| ~~P5~~ | ~~A-P3 layered composition (user/published/private, per-layer revisions, mixed-layer rejection)~~ | **EXCLUDED by the same decision** — recorded in `SPEC_.md`. The existing `SPEC.md` §7 mounted-layers model stays as-is and is not extended toward the Python model. | — | — |
| P6 | Part B Dart-specific: A-F1 composed `AppConfig` with a routed remote branch + honest two-phase partial-save and idempotent retry; A-F2 encrypting storage codec (`aiset_vault_v1`, scrypt n=32768/r=8/p=1, aes-256-gcm, key never to the server); A-F3 token-supplying remote adapter (omit `Authorization` when no token; run the 401 flow exactly once per session); A-F4 the `aiui_services` path convention | `aiset_remote` has profiles and static `headers` (auth is already host-supplied) but no token/refresh/401 lifecycle; no crypto dependency; no composed-multi-storage document | high: adds a cryptographic dependency and cross-implementation vectors | separate approved proposal, then its own loop |

### P1 design — the string-based source seam (approved by the user 2026-12-16 "Да, продолжайте по плану")

Requirement text: `spec_aiset_extensions.md` A-P1 (reference clone, read-only): operations that take and
return the JSON5 **body as a plain string** without touching storage; the host owns persistence and
revision/CAS; existing stores and APIs keep working with no regression.

Measured premises (coordinator, `1d4f4da`, quoted from disk):

* `buildCandidate` is **already public** (`aiset_core.dart:231`) and returns the already-public
  `CandidateOutcome` (:218). Its body never reads `registration.storage`
  (`candidate.dart:127-200`): the only registration fields it uses are `documentId`,
  `descriptor`, `resolver`, `layers`.
* `AisetDocumentRegistration` (`principal.dart:103-119`) makes `storage` a **required** positional-style
  parameter, so a host holding only descriptor text + source text cannot construct it without fabricating
  an `AisetStorage` (`AisetMemoryStorage` is exported, so the workaround exists — but it is
  undocumented, and it hands a caller a storage object that the seam must never use).
* The proposal's own P1 table row says "`buildCandidate` is internal" — **stale**; corrected
  by the ledger note below. The gap that remains is the **registration requirement**, not visibility.
* `validateDocumentSource` (`service.dart:996-1035`) is NOT the A-P1 seam: it resolves
  `registrationOf(documentId)` and reports `revision`/`descriptorRevision` from `_states`/`_reload`, so it is bound to
  a registered, storage-backed document.
* `applyOperations(..., dryRun: true)` (`service.dart:706+`) is the closest existing preview, and it is the
  consistency oracle for this phase: same engine, same candidate, plus a projection
  (`_candidateForPrincipal`) and revision bookkeeping the source seam must not fake.

Design decision (the whole point of the phase: **one engine, no second implementation**):

1. Both seam entry points live **inside `lib/src/pipeline/candidate.dart`**, which is
   `part of 'pipeline.dart'` (`candidate.dart:1`) — the **same Dart library** as `_resolveAndValidate`
   (candidate.dart:275) and `_applyAuthorized` (**defined in `authorization.dart:59`, same
   library**). Library privacy makes this the only honest placement: a new
   file or a `package:`-level wrapper could not reach those private helpers and
   would have to **reimplement** the candidate pipeline — the failure mode this phase must avoid. Consequence:
   `aiset_core.dart:180` exports `src/pipeline/pipeline.dart` with a **`show` list**, so the two new names must be
   added there explicitly (that list is also the audit trail of the public surface).
2. The seam takes the same inputs the host already holds for `register`: `descriptorSource`
   (+ optional `typedefSources`, `fragments` — the same composition the C4 revision covers),
   optional `layers` / `resolver`, the `source` string, `operations`, `principal`, and
   `limits` defaulting to `Limits.defaultProfile` (`service.dart:56`, `limits.dart:65`), plus an optional
   `documentId` used only as the JSON5 `origin` label in messages (default a stable
   non-path sentinel).
3. Because `AisetDocumentRegistration` requires a storage, the seam builds one
   with an internal **non-addressable** adapter that throws on every `read`/`compareAndSwap`/
   `createIfAbsent`/`delete`, with a message naming the seam. It is private and never
   exported: a source-seam caller structurally cannot reach storage through it, and an attempted
   write fails loudly rather than reporting a fake success (`AGENTS.md`: never silently simulate
   success). Registration itself compiles the descriptor exactly once, on the same
   `compileDescriptor(...)` path the service uses (`principal.dart:115`). **Nature of the stub
   (P1-F1, ruled):** because `buildCandidate` never reads `registration.storage`, this adapter is a
   **structural guarantee and a future-change tripwire**, not a behavior observable today —
   it is NOT to be given test-visible exposure, which would widen the public surface for a
   path the design keeps unreachable on purpose.
4. Public surface (additive only):
   * `CandidateOutcome editSource({...})` — string in, source-preserving candidate string out, with the same
     `issues` / `preservable`-equivalent signals as the registered pipeline (`preservationConflict`,
     `vetoedOperation`, `failure`). Returning the existing `CandidateOutcome` is deliberate: a new result class
     would duplicate its six fields for no gain.
   * `AisetIssueList validateSource({... source ...})` — the descriptor/validation half over a candidate
     string with no operations (parse error → a `parse` issue, mirroring
     `service.dart:1007-1015`, never an exception).
   Both are synchronous and storage-free by construction; neither reads
   `_states`, `_reload`, `registrationOf`, or any `AisetStorage`.
5. Permission model is **unchanged**: the seam runs the same `_authorize*` gates,
   including `AisetPermission.validate`-style checks where the registered path applies them, and the
   secret/`read_only`/`const` rungs of `authorization.dart`. The seam returns the
   **un-projected** candidate text (the host persists what it asked for); it performs
   no secret redaction and must not be presented as a client-safe projection.
   Any host that shows the result to a client must project it with the existing view helpers.
6. Out of scope for P1 (each needs its own decision): the trusted **composition primitive** from the
   proposal's §"Source-only JSON5 operations" (merge-ordered sources → resolve → validate, may contain
   secrets) — `merge`/`applyMountLayers`/`buildEffective` already exist publicly, so a
   convenience wrapper is a separate, smaller call; a **compiled-descriptor overload of the
   seam** (to avoid the per-call `compileDescriptor` cost the reviewer measured, ~108 ms at 600
   keys) would expose `CompiledDescriptor`-as-input — a new surface decision, tracked under
   R-P1-07; a **public pure projection helper** for un-projected seam output (reviewer
   R-P1-04(b)) is a NEW secret-handling capability and must NOT be smuggled into P1;
   opaque bytes (P2); sensitive-source policy (P3); tenant/layered models (excluded P4/P5).

Acceptance (what makes this phase stable):

* `editSource` and `validateSource` produce results identical to the registered pipeline for the same
  inputs: pinned by a **cross-check test** comparing `editSource` against
  `AisetService.applyOperations(dryRun: true)` (same `candidateText`, same issue set) on a
  representative batch matrix — this is the guard against the seam drifting from the engine.
* No storage access on the seam path: pinned by asserting the internal adapter throws if
  reached, and by a test that registers nothing (`AisetService` untouched) yet edits/validates.
* Existing behavior unchanged: the full suite stays green at
  **+2388 ~1** (0 failures) plus any new cases, oracle-ON at **+2389** with 0 "bytes differ",
  `test/functional` **+767**, `dart analyze` **No issues found!** — my own baseline at `1d4f4da`.
  Flutter is untouched by P1 (core-only change), so the 26-issue flutter budget and ARB/goldens
  261 must not move.
* Zero corpus/fixture change (a P1 regression here would mean the seam diverged from the
  engine, not that the corpus needs a re-pin).

### P2 design (draft for approval) — opaque bytes, ADDITIVE-first

Measured enablers (coordinator, `1d4f4da` + working tree):
* `sourceRevisionOfBytes(List<int> bytes)` ALREADY EXISTS (`revision/revision.dart:44`) → the bytes→revision
  primitive is not new work.
* `ValidationAuthority.none` exists and is ALREADY emitted by the P1 seam stub → no new enum case.
* `AisetStoredDocument` is `String sourceText` ONLY (storage.dart:156-200); `AisetStorage.compareAndSwap({
  required String expectedRevision, required String sourceText})` / `createIfAbsent(String sourceText)` /
  `read()→AisetStoredDocument` are text-typed. **9 implementing classes** (re-counted after P2 landed: text memory,
  `AisetMemoryOpaqueStorage` [new, dual-port], io native_file [dual-port], web indexed_db +
  local_storage, host bridge, remote document_profile + service_profile, `_SourceSeamStorage`;
  11 `implements`-clause matches across 8 files).
* All 8 adapter packages are **dart-only (0 flutter deps)** → their suites run under `dart test`
  (no flutter-serialization budget), BUT `dart test` and `flutter test` must still never run concurrently.
* Arbitrary bytes CANNOT be carried in a Dart `String` losslessly → a port extension is unavoidable somewhere.

Design (chosen to MINIMIZE blast radius, i.e. the user's fewer-tests-per-iteration goal):
* **Omit opaque from the JSON5 operation pipeline entirely.** A-P6 opaque docs accept only WHOLE-BODY
  writes (`set`/replace of the byte blob) + byte-exact `read`, validated authority = `none`,
  size limit only (`limits.maxFileSize`). No parse, no resolve, no preservation,
  no `applyOperations` — so `buildCandidate`/`authorization`/`get_tree` are NOT on the opaque path.
* **Additive bytes port, not a rewrite of `AisetStorage`.** Introduce a separate
  interface (working name `AisetOpaqueStorage`) with byte methods
  (`Future<OpaqueDocument> readBytes()`, `compareAndSwapBytes({required expectedRevision, required List<int> bytes})`,
  `createIfAbsentBytes(List<int> bytes)`), advertised via a new `AisetStorageCapabilities` flag
  (`supportsOpaque`, default false). Existing text adapters are **UNTOUCHED** (they simply
  do not implement the opaque interface); only `AisetMemoryStorage` (+ optionally one file adapter)
  gains an opaque sibling to make the path testable.
* Registration gains an `opaque: bool` (and the doc carries bytes not text); the service
  branches: an opaque document routes read/write to the bytes port, reports `validationAuthority: none`, and
  REFUSES any operation/validation that implies parsing (loud `BAD_REQUEST`/`UNSUPPORTED_CAPABILITY`,
  never a silent partial check — `AGENTS.md`).

Coordinator architecture rulings (these are internal SHAPE decisions, not product
requirements; the *what* is fixed by A-P6. Surfaced for the user's review at the
end-of-batch gate, since the user directed a larger chunk per verification):
* **D-A — RULED: separate `AisetOpaqueStorage` interface, additive.** Widening `AisetStorage`
  would edit all 8 adapters + 25 `.sourceText` sites for capability NO text adapter needs;
  the additive interface touches only the adapters that opt into opaque.
  Also aligns with the user's fewer-tests goal (untouched adapters → their suites need no re-run).
* **D-B — RULED: ship opaque support in `memory` (test reference) + ONE real adapter =
  `aiset_storage_io` native file (dart-only, byte-exact, trivial to prove).** web/host/remote
  opaque is DEFERRED: the encrypted-vault remote/host wiring is explicitly P6 (A-F2 crypto codec),
  and web IndexedDB byte-carry is a separate platform decision. This keeps
  P2 a core+io change (all `dart test`, no flutter budget) instead of an all-adapter sweep.
* **D-C (new, the real crux) — opaque MUST bypass BOTH the JSON5 parse path and the
  required compiled descriptor.** `AisetDocumentRegistration` forces `compileDescriptor` (:115) and the
  service `_adoptRead` parses `stored.sourceText` into a `Json5Document` (:374).
  An opaque vault has arbitrary (encrypted) bytes with NO schema. Ruling: an opaque registration carries
  a **minimal placeholder descriptor** (so the type system + existing descriptor-revision
  plumbing stay intact) that is NEVER used to validate the body, AND the service routes opaque
  docs through a bytes read/write that skips `Json5Document(...)` entirely. `validationAuthority:
  none` is reported; any operation/validation implying a parse is refused LOUDLY
  (`AGENTS.md`: never simulate a partial check as validation).
If the user rejects any of D-A/D-B/D-C at the review gate, the change is localized
(D-A interface, D-B one adapter, D-C the service branch) — none of them bake into the corpus.

**Batch-review dispositions (p23-review + batch-test, coordinator rulings
2026-12-17):**
* **NIT-2 (io opaque CAS rotates the backup chain with vault blobs)** — accepted as designed
  (D-B chose io for exactly that durability parity), RECORDED as a host-facing fact:
  prior encrypted blobs persist in `.back` slots, which the host's trust/retention model must
  account for. (documenter places it in integration/P6 notes.)
* **BT-04 (opaque io `readBytes` has no LKG branch; an oversized file makes a host-wired
  `lastKnownGood` seam throw outside the five outcomes)** — NOT this batch (the engine/service
  gate from BT-01 refuses opaque registrations at `loadLkg` anyway); recorded as a
  P6/A-F2 vault-design input ("encrypted blob exceeds the plaintext quota" is an EXPECTED
  case for a vault).
* **BT-05 (memory opaque CAS seeds on absent; io refuses)** — documented posture of a test
  double; the interface dartdoc now states the durable rule (CAS onto absent MUST refuse)
  so a host modeling its store on the memory reference cannot inherit seed-on-absent silently.
* **DOC-03 (`_commit(` == 3 invariant does not count `writeOpaque`)** — ACCEPTED as designed
  and verified by me: `_awaitWrite` serializes only in-isolate cached state (`_states`/
  `_activeTrees`/in-flight flags), which an opaque document NEVER populates (every `_reload`
  route refuses); durability + CAS are the adapter's contract (io: cross-process sidecar lock). The
  invariant line above gains this qualifier so the next audit does not file it as a
  fourth skipped door.
* **BT-03 (io `_opaqueBlob` kept a caller `Uint8List` by identity; revision hashed after
  awaits ⇒ a mutating caller desynchronises revision from file; tester: 3983/4000)** —
  BLOCK per batch-test, FIXED in `bt-fix`: unconditional `Uint8List.fromList` snapshot.
  This was P2-introduced; the text path is structurally immune. Test-shape lesson
  (BT-FIX-01, generalizes): a caller scribble AFTER the future completes is VACUOUS
  (the digest is taken inside the awaited commit); the discriminating witness mutates
  MID-COMMIT via the adapter's own durability seam (`syncFile` runs after write,
  before rename). `bt-fix` keeps both cases and cites the mid-commit one;
  mutation `m-alias` reverts the identity form and goes RED only on it.
* **BT-01/BT-02 (opaque gate was service-level only; public `buildCandidate`/validation funnel
  parsed opaque registrations; seam + placeholder could call an opaque body "valid")** —
  BLOCK per batch-test, FIXED in `bt-fix` (three engine doors, no new public surface; seam
  dartdoc + README state the text-only scope — the seam builds `opaque:false` registrations so
  runtime self-detection is impossible; BT-02 closes as a DOCUMENTED BOUNDARY, not a fake check).
  Honest coverage note from `bt-fix`: deleting the funnel guard (b) alone
  SURVIVES today — every public route refuses earlier; it is defense-in-depth for a
  future caller and is claimed as exactly that in its comment, not as a behavior pin.
* **BT-06/BT-07 (coverage gaps + the sparse-descriptor verification trap)** — all five
  scenario families (move-carrying-marker, seam-route declared marker, import gate
  precedence trio, replaceDocument marker-drop, marker-in-new-array-item) shipped in
  `bt-fix` (12 new cases), each with its ZZZ differential control per BT-07.
  Finding BT-FIX-04 recorded from the same round: the import gate order is
  secret → read_only → const → marker → revalidation, with descriptor VALIDATION_ERROR
  upstream of all four — pinned so the next reader does not "fix" it.
* **NIT-1 (memory opaque `readBytes` does not re-check the limit)** — accepted: writes
  self-enforce (the ONLY core enforcement that exists), so an API-entered blob cannot exceed the
  limit; documented in the class dartdoc per `bt-fix` FIX 4.

**Design FROZEN by measurement (p2 coder returned `partial`
with ZERO code — correct call — and REFUTED two premises above; I re-verified all of
it on disk this turn). The next round implements this, re-deriving nothing:**
* **CORRECTED:** "`ValidationAuthority.none` distinguishes opaque" is FALSE —
  `memory_storage.dart:49` and `native_file_storage.dart:219` **already** declare `none`
  (verified). So D-C's "reports none" is a no-op for the two chosen adapters. The
  **only** discriminator is the NEW `supportsOpaque` flag. Honesty/regression
  test must assert `supportsOpaque:false` on a text adapter and
  `validationAuthority` **UNCHANGED** (may be `none`) — do NOT assert "descriptor".
* **CORRECTED:** `AisetCommitStatus` has **5** members
  (`committed, revisionConflict, rejected, uncertain, alreadyExists`) — there is **no `absent`** (verified).
* **CORRECTED:** `Limits.maxFileSize` has **no reader in aiset_core** (only `limits.dart:24` decl;
  io enforces its OWN copy at `native_file_storage.dart:262/298`). The **core memory opaque
  store must implement the size check itself** — nothing inherits it.
* **D-B(a) settled → SEPARATE class `AisetMemoryOpaqueStorage`** (NOT a `bool opaque` flag on
  `AisetMemoryStorage`): the flag forces double-dispatch across ~8 members + 2 state reps
  = regress risk on the hundreds of text cases. Separate class keeps `memory_storage.dart`
  byte-identical. io carries BOTH interfaces on ONE class (no flag) — it must share the
  lock/durability helpers.
* **io is already byte-typed internally** (`_casLocked(Uint8List)`, `_createIfAbsentLocked(Uint8List)`,
  `_atomicReplace`, `_readCurrentBytes()→Uint8List?`) → opaque path = thin wrappers under
  the SAME `lock.hold`; byte-exactness is structural (no decode/encode).
* **Gate = the `_reload` choke point (VERIFIED: 11 call sites).** One opaque check in
  `_reload` (service.dart:356) refuses the whole parse-implying family at once
  (load/get/getTree/applyOperations/validateOperations/setValue/validateValue/validateDocumentSource/
  import/export/doctor/confirmApplied/revisionPair — 9 of the 11 are the
  `_states[id] ?? await _reload(id)` form). Only **2** public methods read the placeholder
  descriptor WITHOUT `_reload` and needed explicit gates: `descriptorSourceOf` (:136), `subscribe` (:219) — and after batch-test R1-01/p23-fix, `loadLkg` is the THIRD such gate (closed in p23-fix, pinned with a store that declares `loadLkg: true`). **Engine backstop (batch-test BT-01, CLOSED in `bt-fix`):** the invariant now ALSO holds at THREE engine doors — `buildCandidate` (head, before any parse), the shared `_resolveAndValidate` funnel, and `validateResolved` (which does NOT route through the funnel — it is its callee; the coder caught my brief missing this and gated it per the stated contingency). All seven refusal sites (4 service + 3 engine, plus the 2 inverted byte-surface guards in `readOpaque`/`writeOpaque`), via one shared private `_refuseOpaqueRegistration` in the part library refuse with byte-identical text, pinned by 'the engine refusal is the service refusal, byte for byte' (mutation `d-refusal-wording-drifts` KILLS it).
  **R1-01 (p23-review, MEDIUM): my "already inert, don't re-gate" note was WRONG for the io adapter D-B ships.** It held only for memory (`memory_storage.dart` `loadLkg: false`); `native_file_storage.dart` sets `loadLkg: keepsChain` (true whenever the backup chain is enabled), and `loadLkg` reaches `buildSnapshot` -> `Json5Document(sourceText, ...)` = the full parse path. So an opaque io+keepsChain+`lastKnownGood` vault would get a PARSED view through the one surface P2 called inert. Not live in shipped P2 wiring (no opaque registration there combines io+keepsChain+LKG), but a latent A-P6 violation. **RULING: close it (p23-fix R1) — one `if (registration.opaque) _refuseOpaque(registration);` in `loadLkg` right after `registrationOf` and before the `capabilities.loadLkg` check, + a test over an opaque registration whose store reports `capabilities.loadLkg == true` asserting `UNSUPPORTED_CAPABILITY` (not `.unavailable`/`.recovered`).** Recurrence class: SEC-01 R2-0x (2026-11-14) and R5-01 (import) — a second read/write door that skipped the shared gate.
* **Permissions (mirrors the P1 seam reasoning):** `readOpaque`→`AisetPermission.readSource`
  (the opaque body IS the raw stored source; there is no effective/parsed view); `writeOpaque`→
  `AisetPermission.write` (durable whole-blob replacement = `applyOperations`' non-dry gate). A
  non-`AisetOpaqueStorage` / `supportsOpaque:false` storage under an opaque registration throws
  `UNSUPPORTED_CAPABILITY` — never falls back to the text port.

### P0 measured breakdown (coordinator, 2026-12-05, scratch-only — `fixtures/` untouched)

The committed corpus pins Python `d4adb45`; `fixtures/BASELINE` and a regenerated
`0.1.1` corpus (same generator `sha256`, 1126 cases) differ in **124 fixture
files, 119 of them semantically**. Measured the real gap by running the corpus
suites against scratch expectations with `AISET_COMPAT_FIXTURES` (no repo file written):
**78 failing cases** — compat 16, descriptor 5, merge 1, resolver 2, validator 5,
pipeline 49. Root-cause clusters (not 78 independent bugs):

1. **`fileUnchanged` semantics** (25+): `0.1.1` reports a write whose stored bytes do
   not change as file-unchanged; Dart's staged-batch result differs.
2. **Extra `key_pattern@/masked/w1` validation issue** (4 dry-run cases): Python now
   emits an additional key-pattern issue on the pipeline fixture document.
3. **`bool` vs `int` merge equality** (`true` == `1` under Python `==`): a documented Python
   weakness — a divergence candidate for the registered-divergence mechanism, not a Dart fix.
4. **Descriptor `revision` hashes** (5): descriptor-revision computation changed in
   `0.1.1`; wire-visible, so it must be decided, not silently re-pinned.
5. **Aggregate effective-view change** (case `view_effective_snapshot`,
   principal `demo`). Observed three-way, from the fixtures themselves (corrected after
   inspection — an earlier draft of this note mis-stated it as a
   "principal without read_secret denial", which is **wrong**: `demo` holds all
   permissions, and both Python revisions already exclude `secret_token` from this
   view):
   - Python `d4adb45` (committed expectation): populated object **minus** secret
     children.
   - Python `0.1.1` (regenerated): **empty** object aggregate (`{"k":"object","v":[]}`).
   - Current Dart: full map **including `secret_token`**.
   So there are two distinct questions here, and neither is settled by
   re-pinning: (a) does `0.1.1` now empty a populated secret-bearing
   aggregate for `demo` (a Python-side behavior change to confirm as intended, part of the
   `fbee278` mixed-secret hardening); and (b) does Dart disclosing `secret_token` in
   the effective aggregate diverge from **both** Python revisions — a possible pre-existing
   Dart disclosure gap independent of this handoff. Item (b) must be raised for security
   review regardless of the P0 decision on (a). **Direction to be confirmed by the reviewer
   before any action** — this note records the evidence, not yet a verdict.
6. **Parser accept/reject moves**: `comment_before_colon`, `space_before_colon`,
   `space_before_comma` moved reject→accept; `members_without_commas` moved accept→reject.

Decision rule for P0 (already documented in this repo, so no new mechanism is needed): for
each cluster either **adopt the Python behavior in Dart**, or register a
**divergence with evidence** — the generator's own contract: "where the baseline
output is a defect, the case asserts the correction authored in the catalog, and the
baseline's observed result is written next to it under `baselineEvidence`" (`SPEC_.md`
amendment 38; `docs/grammars.md` 107, 402). A cluster must never be resolved by merely
re-writing expectations to match whichever side currently fails.

Therefore **P0 is split**: P0-a = analysis + decision per cluster (reviewer, then the
user approves the adopt/diverge choice); P0-b = the adopted fixes (coder, standard loop,
security cluster first); P0-c = the corpus re-pin + `TEST.md`/`ARCHITECTURE.md` baseline
sentence, as one commit that turns `corpus_generator_test` green and the gate
skip-free. P0-c must come last, otherwise the gate would hide the gap.

### P0-a RESOLVED and independently re-measured by the coordinator (2026-12-06)

Reviewer `p0a-analysis` returned; I re-verified its load-bearing claims in code and
then **re-measured the whole gate myself with the fixture repaired** (scratch
repo copy `/tmp/dev-probe/p0b-scratch`, corpus regenerated into
`/tmp/dev-probe/corpus-fixed` with `tool/pipeline_cases.dart:94` `key_pattern` changed
`"^w"` → `"^w.*"`; **no repo file was touched by these measurements**).

**Dominant root cause (the reviewer's F-01) — confirmed and it dwarfs the rest.** It was
never an engine divergence: `tool/pipeline_cases.dart:94` (our own generator) declares
`key_pattern: "^w"` — a prefix idiom that was legal while Python `key_pattern` used
`re.search` and became illegal when `0.1.1` switched to `re.fullmatch`
(`python src/aiset/validator.py:315-320`, `fullmatch=True`; commit `8876041`). One
never-matching key pattern invalidates the shared pipeline fixture document on disk, so
`0.1.1` refuses every operation on validation and `fileUnchanged` (a derived
`true`) is a *symptom*. **`fileUnchanged` semantics did NOT change.** So my clusters
"C1 fileUnchanged" and "C2 extra key_pattern issue" collapse into this one fixture bug,
and the `view_effective_*` aggregates are the same document-invalid artifact
(verified: OLD and NEW `view_effective_snapshot` have byte-identical `revision`/
`descriptorRevision`; only `invalidOnDisk` flips).

**My "security cluster" hypothesis is refuted by the reviewer with evidence.**
There is no `0.1.1` secret-redaction change on this path and **no Dart disclosure gap**:
on a **valid** document Python `0.1.1` hands `secret_token` to `demo` (which holds
`settings_read_secret`) and withholds it from a principal without that permission — exactly what
Dart's permission-gated projection does; the committed `d4adb45` expectation itself already
contains `secret_token`. **No P0-b security sprint.** The one real, still-open
security item is **coverage**, not behavior: case `view_effective_secret_denied` is registered
divergence **A40 (SEC-01)**, and after the re-pin its evidence becomes an empty aggregate (the
document is invalid for the unrelated regex reason), so the divergence would be
**recorded as fixed by an accident of the corpus without ever being tested**. A40 must be
re-executed on the repaired corpus and closed or re-filed **on evidence** — and the
re-pin must not be allowed to green it while its asserted field is empty.

**Re-measured residual: 78 → 34 failing cases.** 45 of the 78 were the regex artifact (43
pipeline + 2 views) and ~30 of the remainder are the same
invalid-document artifact (they vanish only with a *valid* document —
the re-measurement shows they still fail for other, genuine reasons listed in the decision
table the reviewer produced). The 34 residual failures cluster into the
**real** sync work, each a distinct decision:

- **Grammar (C6)** — `0.1.1` moved to standard JSON5: trivia before `:`/`,` now **accepted**, and
  the comma-less member form `members_without_commas` now **rejected**. Dart has four genuine
  parser defects, two of them *over-accepting* (the dangerous direction). **ADOPT all four**; `docs/grammars.md`
  currently claims the grammar is "pinned case by case by the corpus" — that sentence
  becomes false and must be rewritten in either decision.
- **Source-byte correctness (C7a)** — 8 `operations/*` cases where `d4adb45` *corrupted* source (orphan comment re-indented to
  column 1, a comment **duplicated**, a comment silently deleted) and `0.1.1` fixed it. I verified the OLD/NEW
  `expected.output` directly for 4 of them (e.g. duplicate `// lead` → single). Dart currently
  reproduces the OLD (buggy) bytes → **Dart violates its own preservation contract today**. This is the largest genuine
  implementation item of P0-b and the **only cluster that changes stored bytes**.
- **Descriptor revision (C4)** — `0.1.1` added `_composition_revision`: when typedefs/fragments are present the revision
  hashes a tagged, length-prefixed composition, not the bare source. Exactly 5 of 48 `descriptor_compile` cases change, all fragment/typedef ones.
  Dart hashes the **pre-composition** source (`compile.dart:364` uses `descriptorRevision(source)` although it receives `typedefSources`/`fragments`)
  → **different composed descriptors share one `descriptorRevision`**, i.e. a client's `expected_descriptor_revision` CAS can pass against the
  wrong schema. This is a **Dart correctness bug**, so **ADOPT (Dart change + re-pin together)**; a corpus-only re-pin would
  assert a revision Dart cannot produce. Unverified prerequisite: byte-identical SHA-256 over the tagged/length-prefixed byte stream between Dart's
  SDK-only `_Sha256` and Python `hashlib` — must be probed before coding. Blast radius: every surface that echoes `descriptorRevision`.
- **Merge type equality (C3) — INVERTED from my brief.** I reproduced it directly in Dart:
  `merge(1, true, preference: update)` → `1` and `merge(true, 1, preference: update)` → `true`, i.e. **`preference` is ignored for a bool/int
  conflict** because `sameScalarValue` treats them as equal (and `test/merge_array_mode_test.dart:749-756` *pins that defect*). `0.1.1` **removed**
  the weak-equality branch, so Python is now equivalent to strict typing and matches `SPEC.md` §7. **Dart is the defective side → ADOPT**, and do **not**
  edit `sameScalarValue` itself: it also feeds changed-paths, import diff and the secret pass — the fix must be local to the merge conflict branch.
  - **C3 scope note (added 2026-12-08, user decision).** The paragraph above covers only the
    `bool`/`int` pair. Implementing it locally left a second pair undecided: because `valuesDiffer`
    kept the baseline's weak numeric equality, `merge(1, 1.0, preference: update)` returns the `int`
    `1`, while Python `0.1.1` `_merge` has **no** equality test in that leaf branch
    (`return _copy(base if prefer == BASE_FIRST else update)`) and returns the preferred `1.0`.
    Measured on both engines (Dart probe + the reference clone directly), so this is real engine
    divergence, not a reading difference. **The compatibility corpus cannot watch it**:
    `describeMismatch` compares leaves with Dart `==` (`1 == 1.0`), and both
    `merge_int_vs_double_base`/`merge_int_vs_double_update` pass under either behavior - so
    deferring the choice would have silently blessed the divergent reading at P0-c instead of
    leaving it visibly untested. **User decision 2026-12-08: adopt Python parity** - every
    scalar pair whose values differ is a conflict and `preference` decides, confined to the merge
    conflict branch, with `sameScalarValue`/`sameTreeValue` untouched (the constraint in the
    paragraph above holds). Requirement text: `SPEC_.md` "adopted engine semantics", C3 bullet
    (state: confirmed requirement, not yet implemented - lands in P0-3).
- **`key_pattern` governance semantics (C2b)** — `0.1.1` unified all sites on `fullmatch`; Dart deliberately uses **prefix** (`patternGovernedKey` =
  `matchAsPrefix`, our registered divergence **A25**). Adopting *narrows which keys existing user documents govern* — a semantic change for real descriptors,
  not just fixtures. **User-level decision.**
- **Error-code / rule-name changes (C7f, C7g, C7d, C7h)** — `const` writes reclassified `VALIDATION_ERROR` → `FORBIDDEN` (this aligns Python with
  Dart's own architecture per `SPEC.md:340`, so ADOPT); union-null rule name `nullable` → `union` (adopt, and re-anchor A35); provenance wire shape single
  `variable` → `variables[]` + `source` (Dart already emits both conditionally — adopt the exact emission rule); depth overflow `max_depth@/deep` →
  `operation@/container` — **user-level** (which stable rule name hosts may branch on).
- **New relaxation I isolated (worth deciding, not just adopting):** `op_drop_union_drifted_key` — dropping a drift key under a
  union **whose second alternative is `read_only`**. `d4adb45` refused it `FORBIDDEN`; `0.1.1` (on a valid document) **stores the write**.
  The case description still claims it "is denied", so this must be confirmed as intentional upstream (the union
  `option_nodes` are identical between revisions, so the change is in the service authorization path) — **user/product decision with a
  security flavor**: does `read_only` on a *non-active* alternative still fence a drift-key drop?
- **Stale registered divergences (C7b)** — `0.1.1` fixed crash/bug classes that our catalog still asserts as divergences: **17 of 68** divergence
  cases become stale (the gate reports 1 because it aborts on the first hit — the true number is 17, all in `resolver_effective`).
  Mechanically remove those `divergence`/`baselineEvidence` blocks in P0-c, keeping a "closed in `0.1.1`" note so the anchors aren't lost.
  Also: `numeric exact_range` now extends from `int` to integer-valued `number` nodes (C7c) — tightens a published numeric contract, **user-level**, and
  `docs/grammars.md` §2.3 justifies its rule by baseline parity that no longer holds.

**DECIDED by the user 2026-12-06** (D-1 fullmatch, D-2 exact_range on integer-valued `number`,
D-3 depth as a pre-write `operation` veto, D-4 keep strict + register divergence,
D-5 remove the inconsistency by adopting `edit: true` for an absent `read_only` node). Recorded as
approved amendments in `SPEC_.md` (two entries: adopted engine semantics, and the union-drop
divergence).

**A40 re-verification — DONE by the coordinator, and it came out better than the blocking
scenario.** My earlier reads of `view_effective_secret_denied` looked inside `expected`, but
`baselineEvidence` sits at the **fixture top level**. Top-level evidence, repaired-regex
corpus: committed `d4adb45` = `invalidOnDisk:false`, **19** effective keys, `secret_token`
present with value `s3cr3t`, `secretVisible: true`; repaired `0.1.1` = `invalidOnDisk:false`,
**18** keys, `secret_token` absent, marker `s3cr3t` nowhere in the evidence, `secretVisible:
false`. So with a **valid** document the leak is real in the pinned baseline and **fixed in
0.1.1**: the correction converges with the baseline, so **A40 must be closed as
converged** (divergence block removed, like the C7b set) — not left asserted as
a divergence whose evidence no longer diverges. The vacuity risk the reviewer flagged came
from the *broken-regex* corpus (empty aggregate); the repair dissolves it. No non-vacuity
guard is required to green this case, but a guard against asserting a divergence whose
`baselineEvidence` equals the correction remains a reasonable idea for a later update proposal.

**Two-sided greenness criterion for every P0 sub-stage** (a single monolithic corpus makes
"green" ambiguous mid-sync; this is how each stage is judged stable):
- unit/functional suites and `dart analyze` green — no behavior regression;
- against the **cured** scratch expectations (`AISET_COMPAT_FIXTURES=/tmp/dev-probe/corpus-fixed/python_compat`)
  the failure count **strictly decreases**: it was **34** at P0-a close, target **0**;
- against the **committed stale** corpus, new failures appear **only** for the cases adopted in
  that same stage (the gap becoming visible, not a regression);
- `corpus_generator_test` stays the one known with-clone failure until P0-c re-pins it (already the
  accepted status quo).
At P0-c the committed corpus becomes the cured corpus, so both sides converge to zero.

**P0-1 result + two NEW items found by the coordinator's verification (2026-12-06).**
Coder `p0-1-bytes` returned no report (recurring silent-death), but its tree
change is real and I verified it independently: analyze clean; catalog repair landed
(`tool/pipeline_cases.dart:94` → `"^w.*"`); against the **cured** corpus `compat_corpus` went
**16 → 8** and the 8 C7a formatting cases now pass. My brief listed 10 "stored-bytes" files from
the audit's shape list; two of them are **not** C7a formatting:
`remove_array_item_no_comma_middle` now ends `PARSE_ERROR` (that is grammar cluster **C6**, already
decided as ADOPT and scheduled later) and `move_target_uses_source_container` now ends
`BAD_REQUEST / PathError` — **a cluster nobody had identified (new: C8)**: `0.1.1` tightened `move`
so the target container is validated, while `d4adb45` read only the target index and ignored the
container. The catalog's own description even states the old laxness as the point
("the target container is ignored, as in the baseline"). Needs a decision (recommend **adopt**:
accepting a move whose target container does not exist is the wrong engine to trust).

**The blocker found in verification (needs the user, not an agent).** Adopting C7a changed
comment-ownership bytes, which collides with **three pins that the user committed on
2026-12-02/03 as verified behavior**:
- `test/functional/import_policies_test.dart` — "a replacement splices the undeclared member out and
  keeps every other byte" pins the removed member's trailing comment being **re-owned** to the next
  member (`' // trailing note\r\n'` survives, de-indented); `0.1.1` **deletes it with its owner**.
- `test/functional/preservation_pipeline_test.dart` — F6 ×2 (`c6942c6d…` → `0421fd6d…`): the pinned
  F6 accepted-bytes hash and the pinned post-refusal `revision` constant both embed the same
  old behavior. The file's header records that this ownership table was cross-checked
  byte-identical against Python `d4adb45` — "a baseline fact and not our invention". The baseline
  has now moved, so those pins are stale **by construction**, not broken by the coder.
Interpretation (my recommendation): `0.1.1`'s reading is the better one and is consistent with
`SPEC.md:82` rule 2 ("Comments keep their ownership of the corresponding field or element") — a comment
about a removed member should leave **with** that member, not silently become a
comment about the *next* member. That means re-blessing the three pins as part of the adopted
change. **But these are user-committed, user-visible contract expectations (the drop-policy
comment behavior is even described in `docs/integration.md`), so it is a requirement
call, not a code call.** Also noted for honesty: the F6 rejection test aborts at the
pinned-`revision` assertion, which is *before* its byte-for-byte and hash
all-or-nothing checks — so this run does not by itself demonstrate that those invariants
still hold; they must be re-run after the pin decision.

**Revised P0-b/P0-c ordering (this is the actionable consequence).** P0-b starts with
**the fixture repair** (`tool/pipeline_cases.dart:94` → an anchored pattern) because it is what makes the remaining signal honest; then
**C7a** (byte-correctness, the largest code item), **C3** (merge equality), **C4** (composition revision — with the
cross-engine SHA-256 vector checked first), **C6** (JSON5 grammar, paired with the `docs/grammars.md` rewrite),
then the code/rule-name adoptions (**C7f**, **C7d**, **C7h**). **This blocker is CLEARED (2026-12-14/16).** Every decision it names was given and
ratified in `SPEC_.md`: **C2b/D-1** full match (pinned: group `D-1: key_pattern governs by
full match`); **C7c/D-2** exact-range over integer-valued `number`
(groups `D-2: the exact range covers integer-valued number nodes`, `… a descriptor
default obeys the same range`); **C7g/D-3** depth as a pre-write `operation` veto
(group `D-3: depth overflow is a pre-write 'operation' veto`); the **union-drop
relaxation/D-4** kept strict and registered as a named divergence (group
`D-4: the union drift-drop divergence stays refused (registered)`); and **A40** re-verified
and CLOSED as converged — `fixtures/python_compat/pipeline_views/view_effective_secret_denied.json`
now carries the class tag `A40-closed` and **no `divergence` key** (measured today).
P0-c ran with the **oracle check ON**: my own verification at `8f7b139` was
`AISET_PYTHON_BASELINE=… dart test` → **+2386, 0 failures, 0 "bytes differ"**, and
`fixtures/BASELINE` records `294f3db766…` with `counts.total = 1128` (measured today).
The 17 stale C7b divergence blocks are gone from `resolver_effective` (measured: **0**
fixtures there still carry a `divergence` key; **43** remain elsewhere, each an
active registered divergence).

**CLOSED (coordinator ruling 2026-12-16, option (b)) — originally OPEN, found during the
p0-3 review verification (2026-12-15), measured not inferred.** `authorization.dart:434` asks "was a protected descendant changed?" by **VALUE**
(`sameTreeValue`), while the reference `_candidate_changed_paths`/`source_of` (`service.py:2115-2126`,
`jsonsrc.py:617`) answers for **EVERY** path by **BYTES** of the value node. Measured on the
clone at `294f3db` (fresh store per case): a `read_only` descendant re-spelled with the same
value (`"keep"` → `'keep'`) → **reference `Forbidden`, Dart stores**; a `secret` descendant under
a principal that HAS `edit_secret` → both store (agree). This is NOT a p0-3 regression
(the value branch predates C7f), and **when I found it it was ratified nowhere**: `SPEC_.md` D-5 ratifies
the *creatability of an absent `read_only` node*, not the basis of this exemption, so the code comment
calling it "the ratified D-6/D-5 reading" was a mis-attribution (mine: I believed the comment — the rule-43
class). It is now registered, not ratified by the user as a requirement change: see
`SPEC_.md` **PENDING-A53** (the user committed that entry in `67bd3f6`).
The claim that a byte-parity change would move `op_set_container_untouched_readonly_child` is
also NOT confirmed: that fixture submits a **byte-identical** descendant, so it
passes either way. Real cost of parity is therefore a genuine acceptance narrowing
(rewriting a protected descendant at all becomes refused). Options were: **(a)** adopt byte-parity for
`read_only`/`secret` too (full parity with the ratified reference target; my recommendation at
the time), or **(b)** keep value-semantics and register a NAMED divergence (precedent: D-4
strictness in one direction).

**Ruling: (b).** `SPEC_.md` **PENDING-A53** is the authoritative record; the
recommendation of (a) is **withdrawn**. Reasons, in order of weight: (i) option (a) is not a
sync fix but a NEW product requirement — it narrows acceptance so that ANY rewrite
of a protected descendant, value unchanged, is refused; the standing P0 rule authorizes adopting a
reference behavior or registering a divergence, and registering (b) is what that rule
prescribes when keeping implemented behavior; (ii) the ratified D-3 ruling of 2026-12-15 is scoped to
the `const` boundary, so it does not extend here — the two gates now answer different questions
on purpose (value for `read_only`/`secret`, source bytes for `const`), and `SPEC.md` §12's
"affected descendants" wording does not decide the basis of the test; (iii) hosts that
re-serialize a whole object with different quoting or number spelling would start being refused, which
is the compatibility cost we are not taking for free.
Also corrected here, from my own measurements: the earlier claim that
`op_set_container_untouched_readonly_child` corroborates value-semantics is **not valid as
discriminating evidence** — that fixture submits a byte-identical protected descendant, so it
passes under either reading (it evidences only that an untouched `read_only` child does not block a
container write). And the code comment calling the exemption "the ratified D-6/D-5 reading" was
a mis-attribution (D-6 = C7a source-preservation, D-5 = absent-`read_only` creatability); the
comment is corrected in p0-3e6 to point at PENDING-A53. The shape stays
**not corpus-visible**; the A52 sibling gap (the absent-`const` direct write) received its
missing behavioral pin in the same round.

### P0 ledger — COMPLETE (coordinator, 2026-12-16; every row verified against disk)

The two-sided greenness criterion above reached 0 on both sides at P0-c, and the
tail (docs truth + `SPEC_.md` A52..A55 + comment corrections) is the user's commit
`67bd3f6 "undergoing proposal1"`. Cluster dispositions:

| Cluster | Decision | Where it lives (verified today) |
|---|---|---|
| C1/C2 (`fileUnchanged`, extra `key_pattern` issue) | NOT a divergence — our own generator bug | `tool/pipeline_cases.dart:94` is `"^w.*"` (measured); the 45 pipeline/view artifacts vanished with a valid document |
| C2b / **D-1** key_pattern full match | ADOPTED | `descriptor/grammar.dart:206` (`^(?:$pattern)$`, doc cites D-1); group `D-1: key_pattern governs by full match` |
| C3 bool/int merge equality | ADOPTED | `SPEC_.md` C3 bullet; groups in `merge_scalar_conflict_test.dart` |
| C3 scope int-vs-`1.0` | ADOPTED (user 2026-12-08) | implemented: `merge/base_update.dart` `valuesDiffer` `sameKind` branch — a differing numeric KIND is a conflict and `preference` decides; `sameScalarValue`/`sameTreeValue` untouched (test `sameTreeValue still calls 1 and 1.0 one value`); pinned `test('int base against double update')` (:88) |
| C4 descriptor composition revision | ADOPTED (Dart bug fixed + re-pin together) | `descriptor/compile.dart:366` `compositionRevision(source, typedefSources, fragments)`; group `composition revision (C4)`; the cross-engine SHA-256 vector prerequisite passed at the oracle-ON re-pin |
| C6 JSON5 grammar frontier | ADOPTED (+ explicit non-adoption of brace-depth templates) | p0-3b/p0-3e in `8f7b139`; `test/json5_grammar_c6_test.dart` (38 = 23 `test` + 15 `characterize`) + `test/errors_test.dart` (19); `docs/grammars.md` §4 rewritten |
| C7a source-byte correctness | ADOPTED (D-6) | removal geometry + ownership in `json5/mutations.dart`; the three user-committed pins were re-blessed with the user's approval (the p0-2 stages recorded in `TODO.md` T-115): `test/functional/import_policies_test.dart:268` now pins that an own-line comment **goes with** the member it documents (measured), and the stale F6 constant from the `d4adb45` era no longer appears in `test/functional/preservation_pipeline_test.dart` (`grep c6942c6d` → 0 hits, measured); the suite is green at the counts below, which is the actual guard |
| C7b 17 stale divergence blocks | CLOSED as converged at the re-pin | `grep '"divergence"' fixtures/python_compat/resolver_effective` → **0**; A40 likewise — `view_effective_secret_denied.json` has `divergence: null` and class `A40-closed`; 14 `*-closed` tags in total record the anchors |
| C7c / **D-2** exact-range over integer-valued `number` | ADOPTED | `validator/validate.dart:141-143` (`exact_range`), `numbers.dart:122 withinExactRange`, `compile.dart:832/842`; groups `D-2: …` (:254/:312/:400); `docs/grammars.md` §2.3 rule 3 |
| C7d union-null rule name (`nullable` → `union`) + re-anchor | ADOPTED (+ user variant-A amendment: the union's own `nullable` flag governs a null) | group `C7d: a union with no null-admitting alternative reports 'union'` + `UNION-NULL: …` + the `SPEC_.md` entry "Union null governance"; `validate.dart:122` keeps `nullable` ONLY for a non-union node, `:371` emits `union` for an aggregated miss |
| C7f / **D-3** const write boundary | ADOPTED, byte-parity finalized in p0-3e | `pipeline/authorization.dart` tri-state `_changesFixedValue` / `_fixedValueRespelled` / `_refuseFixedValue` ×6; group `C7f: a changed 'const' value is refused FORBIDDEN` (U1..U6 + U1b/U-batch/U-spell/U-pad); 16 D5 characterization cases |
| C7g / **D-3** depth overflow rule name | ADOPTED (pre-write `operation` veto) | `pipeline/candidate.dart:143-154`; group `D-3: depth overflow is a pre-write 'operation' veto` |
| C7h provenance wire shape `variables[]` | ADOPTED | `resolver/provenance.dart`; group `C7h: provenance records every contributing reference` |
| C8 move target container validation | ADOPTED (my P0-1 recommendation accepted) | `json5/mutations.dart:161-171` — a cross-array move throws (`'A move must reorder items within the same array'`), and the catalog no longer describes the old laxness as the point; `SPEC_.md` C8 bullet |
| Union drift-drop relaxation | **DIVERGENCE registered (D-4: keep strict)** | group `D-4: the union drift-drop divergence stays refused (registered)`; `SPEC_.md` "deliberate divergence on union drift-drop" |
| Absent-`read_only` creatability inconsistency | **D-5: adopted `edit: true`** | group `D-5: an absent read_only child is creatable and reports edit:true` |
| Direct write at a declared-absent `const` | **DIVERGENCE registered — PENDING-A52** | `authorization.dart` absent-const rung; pinned by the `PENDING-A52` group `A52-1..3` (p0-3e6) — proven RED by removing the rung, restored byte-exact; reference `294f3db` STORES the matching creation and answers a mismatch with `VALIDATION_ERROR` + `const@…` (measured twice, independently) |
| Re-spelling a protected descendant (value vs bytes) | **DIVERGENCE registered — PENDING-A53** (ruling above, option (b)) | `authorization.dart` (:381/:430 corrected in p0-3e6 to cite A53, not D-6/D-5) |
| `getTree remove_child` reading | **DIVERGENCE registered — PENDING-A54** (kept our KEYS reading) | `pipeline/get_tree.dart` projection + `SPEC_.md` entry with the measured discriminator |
| Inline-container splice layout after C6 (was D5) | **DIVERGENCE registered — PENDING-A55** (layout-only, all outputs round-trip) | `mutations.dart` `_appendAfterUnseparated` doc; `docs/grammars.md` §4.6; 16 characterization cases |
| Template brace-depth scan (4th reference class) | **NOT adopted** — explicit scope note | `SPEC_.md` C6 bullet; pinned as a non-goal in `json5_grammar_c6_test.dart`; `parser.dart` still ends the token at the first `}` |

**Verification state of the P0 close.** At `67bd3f6` (post-commit, tree clean):
core `dart analyze` → `No issues found!`; full `dart test` (baseline unset) → **+2385 ~1,
0 failures** (the `~1` is the sanctioned no-clone skip); with
`AISET_PYTHON_BASELINE` → **+2386, 0 failures, 0 "bytes differ"**;
`dart test test/functional` → **+764**; `repository_hygiene_test` → **+8** (re-run after
my `TEST.md`/`DOCUMENTS.md` prose edits). These are my own runs, not a subagent's
report; after the p0-3e6 tail they are **+2388 ~1** / **+2389** (0 "bytes differ") /
**+767**, with `dart analyze` and `repository_hygiene_test` re-run green. Flutter was not re-run in this tail (nothing here touches a flutter file).

**Residual, deliberately carried past P0:** the A52/A53/A54/A55 shapes remain outside the
corpus by design (each entry says so) — A52 is now pinned by unit tests instead
(`PENDING-A52` group, `A52-1..3`, added in p0-3e6 together with the corrected
`authorization.dart` attributions; my `SPEC_.md` A52 entry records the pin and the
mutation proof); the `read_only`/`secret` value-vs-byte basis (A53) has exactly ONE
discriminating pin in the tree — the merge "relaxation stays LOCAL" spelling case, which p0-3e6
measured and named while correcting my own over-broad citation;
`docs/grammars.md` §2.4's Web-decode gap is documented, not closed (a parser change + a
Web-compiled regression test); `nodes.dart`'s former `TODO(S1-G)` markers are gone (D-2 landed).

### P1 result + coordinator rulings (2026-12-16; coder `p1-source-seam`, verified from disk by me)

Status: **implemented, reviewed (p1-review) and COMMITTED in `298bb30`** — the two dirty P2 files in the current tree carry its post-review LIB-04 / test-strengthening follow-ups.
Tree: `candidate.dart` +249/−0 (**a single insertion-only hunk** — no existing line modified),
`aiset_core.dart` +4/−1 (the −1 is `validateResolved;`→`validateResolved,` re-termination only),
new `test/functional/source_seam_test.dart` (20 cases). `fixtures`/`tool` porcelain **0**.

My own runs (serialization gate 0 before each; flutter NOT run — see the budget note):
`dart analyze` **No issues found!**; isolated `source_seam_test` **+20**; full default `dart test`
**+2408 ~1, 0 failures** (= 2388 + 20); oracle-ON **+2409, 0 failures, 0 "bytes differ"**.
After the p1-fix review round (comment-only + 9 additive tests) MY re-runs at
`3a36cbb9`/`3f4aa072`: analyze 0, `source_seam_test` **+29**, full default
**+2417 ~1, 0 failures**, oracle-ON **+2418, 0 "bytes differ"**, `test/functional` **+796**,
hygiene+package_rules **+11**; flutter files byte-identical to `8f7b139` (budget intact).

Flutter-budget: `git diff 8f7b139 HEAD -- packages/aiset_flutter` is **EMPTY** (every flutter
file is byte-identical to the revision where I measured flutter **+720** / analyze **26** / ARB **261**);
combined with the suite's proven determinism this closes the question without a concurrent (forbidden)
flutter run. `l10n` porcelain clean; both `app_localizations*.dart` present.

Findings and my rulings (all four are the coder reporting honestly, not guessing):

* **P1-F1 — the throwing storage stub.** RULING: **accept; do NOT widen the public surface to observe it**
  (reviewer CONCURS and STRENGTHENS). Precise statement (tightened from my earlier
  "dead code", which was too self-deprecating and could invite deletion): **no test distinguishes a
  writable stub from a throwing stub TODAY** (reviewer reproduced mutation S5 — stub→writable
  `AisetMemoryStorage` — SURVIVES 20/20, because `buildCandidate` has 0 `registration.storage` refs),
  **while ANY future synchronous reach into `registration.storage` is caught by construction** — the
  reviewer measured the mutation that matters (add `registration.storage.read()` in `editSource`): **rc=1,
  all 20 seam cases RED**, with the diagnostic naming the seam. So it is a live tripwire for the realistic
  regression, not inert decoration. A storage-free registration TYPE would require changing
  `buildCandidate`'s parameter or duplicating the engine (breaks "one engine") or making `storage`
  nullable (a SILENT absence — strictly worse than a throwing port). The stub is right for P1.
* **P1-F2 — the seam gates on `AisetPermission.validate`, not `write`.** RULING: **confirm `validate`.**
  The seam never persists; `editSource` mirrors `applyOperations(dryRun:true)` and `validateSource` mirrors
  `validateDocumentSource`, both of which gate on `validate`. Gating a pure computation on `write` would
  demand a permission whose subject (a store) the seam structurally lacks. The host that saves the returned text
  does so OUTSIDE the library under its own authority — that boundary is stated in the dartdoc and is the correct
  security posture for A-P1 ("the host owns persistence").
* **P1-F3 — `editSource` with an EMPTY batch returns the identity candidate, where the SERVICE
  answers `BAD_REQUEST`.** RULING: **keep engine-faithful (no new seam rule).** The service's
  empty-batch rejection is a service-level input check that precedes the engine; making the seam reject
  would invent a rule P1 forbids. Pinned as "identity, not a refusal".
* **P1-F4 — `buildCandidate` THROWS `Json5ParseException` on an unparseable BASE source** (measured); `editSource`
  inherits the throw, `validateSource` is the non-throwing entry (one `parse` issue, mirroring
  `service.dart:1007-1015`). RULING: **record, no behavior change** — both contracts documented in dartdoc.
  **Coverage correction (reviewer R-P1-10): I had recorded "pinned by T-B" on the coder's word and
  it is FALSE** — T-B pins `validateSource`'s NON-throw; nothing pinned `editSource`'s throw (reviewer's
  mutation X1 — `editSource` catching the parse error into a `parse` issue instead of throwing — SURVIVED
  20/20). `editSource`'s throw is now pinned by a new case (added in the p1-fix round),
  citing the concrete `Json5ParseException` (the documented contract, exported). This is a rule-43
  miss of mine — the finding's VALUE is that it was checked.

Coder's "premise audit" self-note (that `CandidateOutcome` has one more field than my proposal's
"six") is **incorrect and harmless**: I recounted — the class has exactly **six** `final` fields
(`candidateDocument` is one of them) plus two derived getters. No proposal change needed.

### P3 design (draft) — scope MEASURED-DOWN, not implemented blind

A-P6/A-P4 sensitive-source text (`spec_aiset_extensions.md` D4:276-284). I measured what Dart
already does vs what the proposal row (line ~131, written at planning time)
assumed was missing. Result: **most of the row is already satisfied by Dart's stricter
posture**, so P3 shrinks to one small hardening + a recorded note. (This is the D-4
pattern again: Dart strict where the reference is lenient.)

Measured (coordinator, `1d4f4da` + working tree):
* **"a redacted source is explicitly read-only and never saveable as an original" — ALREADY TRUE.**
  Dart has NO redacted-STRING surface at all: `grep REDACTED packages/aiset_core/lib` = **0 files**;
  `AisetSnapshot.sourceText` **REFUSES** (`SECRET_ACCESS_DENIED`, `principal.dart:224-229`) rather than
  returning a redacted copy — so there is nothing to "mark read-only" and structurally no redacted
  text that could be re-saved as an original. The requirement's DANGER
  (redacted bytes leaking back as source) cannot occur on this architecture.
  → RECORD as an invariant (ARCHITECTURE §3.3 + a SPEC_.md note), do NOT invent a redaction string.
* **"writes reject `REDACTED` in key fields" — VALID, small, defense-in-depth.** Even though the
  library never emits `REDACTED`, a HOST/client could paste a leaked redacted marker into
  a key, then persist it as a real key. Add one authorization rung rejecting the sentinel in object-key
  positions (`add`/`rename`/`set`-key), incl. template fallbacks + resolved values (resolver
  `resolve.dart:202` `:-` fallback path). This closes the host-side hole.
* **"encrypted values displayable without decrypting" — COVERED by P2**: opaque `readBytes`
  returns the raw encrypted blob undecrypted. No new surface.
* **"server-generated keys admin disclosure flow"** — this is the P4/P5 **EXCLUDED** model
  (host-layer, not core; user decision 2026-12-05). The core's analog is governed `secret` nodes,
  which already have `SECRET_ACCESS_DENIED`. Nothing to build.

**P3 measurement FROZEN by the coordinator (2026-12-16, this turn,
  after a design session died with an empty report — I did the remaining
  reads myself rather than re-dispatch a designer):**
* `REDACTED` exists in the reference ONLY in **`hosted.py`** (`_contains_marker` :309-316,
  `_redact_keys` :492-501) — i.e. the very host layer the user excluded
  (P4/P5). BUT the exclusion ruling in `SPEC_.md` **carves sensitive-source back IN**
  verbatim: "every other item … (the source-only JSON5 seam, opaque/byte storage …, and the
  **sensitive-source policy**) remains in scope". So P3 stays — it is NOT excluded.
* The three D4 clauses map as follows (each verified):
  - *"redacted source … never saveable as an original"* → **already satisfied by
    refusal-by-design** (see [i] above: no redacted-string surface; `AisetSnapshot.sourceText`
    THROWS `SECRET_ACCESS_DENIED`, principal.dart:223-232). Record as invariant.
    **Invariant-proof method correction (P3-F1):** my earlier "`grep REDACTED` in core lib = 0 files" proof is FALSE after P3 — the private const `_redactionMarker` + its dartdoc now live in `authorization.dart`. The invariant is proven BY SURFACE instead (verified by me at the batch gate): the marker appears in NO read/view/export path (`views.dart`/`get_tree.dart`/`export_document.dart`/`import_document.dart`/`service.dart` = 0 hits) and the const is private (not in the barrel).
  - *"encrypted values displayable without decrypting"* → **covered by P2**
    (opaque `readBytes` returns the raw encrypted blob undecrypted). No new core surface.
  - *"Writes reject `REDACTED` in key fields"* → **the only real core work**, with a **registered POSITION difference (P3-F2, verified by me at `hosted.py:946-955` + `_contains_marker:303-316`)**: the reference scans the VALUES under the host's registered server-key paths (never a key NAME) and raises `Forbidden` from the HOST layer; the Dart core has no host layer / key-path registry (the excluded P4/P5 model), so it refuses the sentinel as a CREATED KEY NAME via `AisetVeto`. Both stop the marker persisting as real data; the mechanism differs, and the code doc states that rather than claiming "matches hosted.py". Measured
    landing site: `authorization.dart` already has **8 secret-rung sites** (my list omitted the `_authorizeMove` `item.secret` rung; the P3 coder corrected this and I re-counted 8 at the batch gate)
    (:164, :357, :605, :728, :766, :798, :814, :856 — the 8 re-counted at `298bb30`+dirty) that check `node.secret &&
    !principal.has(editSecret)` while holding the submitted `valueText` — the marker
    check rides that existing shape rather than adding a new gate.
    Template fallbacks ARE inspectable in the CST (`TemplateRef.defaultText`,
    nodes.dart:310), matching the reference's own `value.default == "REDACTED"` test.
* Scope guard the coder MUST respect: this is **hostile-input rejection**, NOT a
  redaction feature. Do NOT introduce a `REDACTED` string into any read/view
  path — that would *create* the redacted-source surface this design records as
  deliberately absent (and would break the R-P1-04 posture discussion).
* **R5-01 (p23-review, MEDIUM, verified by me): the import
  `importDocument` write surface is a SEPARATE DOOR that does
  not call `_applyAuthorized` (and therefore the D4 marker rung).
  Consequence: `importDocument(mode:merge)` or `(mode:replaceDocument)`
  with a blob containing a new `"REDACTED"` key **STORES** it, while `set`/
  `add`/`rename` of the same blob refuse. Reviewer reproduced this; the
  frozen-scope bullet above does not mention import, so
  this was a gap in the design. **The class is RECURRING and this
  is the third instance:** SEC-01 R2-01/02/03 (2026-11-14,
  candidateText/confirmApplied/root-secret surfaces skipped the shared
  gate); **R-P1-01 (2026-12-01 reviewer note, SAME Import door): Import
  skipped the read_only gate** — LATER FIXED, `_firstReadOnlyChange` now
  runs at the same commit-only site; and now R5-01 (D4
  marker gate skipped the same Import door again). RULING: close, do NOT defer — the
  precedent proves the pattern recurs whenever a NEW write gate
  is added, and the fix (add the gate + tests) is cheap.
  **RULING: close it (option a, reviewer-preferred):**
  extend the P3 marker rung to the import candidate-gates
  (`_firstReadOnlyChange`, `_firstConstDeletion`) and add
  2-3 new cases to the P3 suite (import-merge,
  import-replace, and a mutation-kill proof). `importDocument` is the
  primary §12 write surface and the P3 rationale (a host
  pasting back a redacted representation) is strongest
  exactly here. The frozen-scope paragraph above remains
  accurate (it says `add`/`set`/`rename` and template fallback;
  it doesn't claim import is covered); this is an
  ADDITIVE close, not a scope change.
* **RULING (coordinator, 2026-12-17): option (a) — implemented.**
  The created-key-name rung shipped in P3 (`authorization.dart`), the import door was added
  after p23-review R5-01 (`service.dart` `_firstNewMarkerKey`, commit-only, both modes), and
  the two already-satisfied clauses are recorded as invariants (ARCHITECTURE §3.3). The user's
  2026-12-16 batch go-ahead covers this choice; the position difference vs `hosted.py`
  (key NAME here vs VALUE scan there, P3-F2) is registered in the code doc, and
  BT-08 (a hostile DESCRIPTOR may declare the marker name) is recorded as out of scope —
  the rung guards created key names, not descriptor-authored ones.

→ **P3 NET SCOPE: one `REDACTED`-in-key-field authorization rung (add/rename/set-key +
template fallback), its tests, and a recorded invariant that the "never saveable as original"
clause is satisfied by refusal-by-design.** Downgrade the proposal P3 row from "medium,
security-relevant" to "small" with this evidence. Flag to the user at the batch gate
(a scope shrink is a plan change, even a favorable one).

Sequencing rules. P0 → P1 → P2 → P3 is the core-parity spine; P4/P5 are **out of scope**
(user decision 2026-12-05, recorded in `SPEC_.md`) and are not implemented in Dart. Each
remaining phase runs the full standard loop (coder → reviewer → tester → documenter → gate)
on its own revision and ends at a **stable version**: the coordinator freezes and reports, then STOPS for the user to commit, and only continues on the user's
go-ahead. P0 is independent and is the cheapest way to make the whole gate honest.
P6 depends on P2/P3 and on the crypto and convention answers, and needs its own approval.

(**Batch gate, coordinator-measured 2026-12-16 22:5xZ, tree = `298bb30` +
4 dirty + 1 untracked:** core analyze 0, io analyze 0, full core default
**+2495 ~1** 0 fail, oracle-ON **+2496** 0 "bytes differ", `test/functional` **+874**,
P3 file isolated +27, source_seam +29, io full +111, siblings functional 92 / io 111 /
web 73 / host 50 / remote 141; `fixtures`/`tool` clean; flutter NOT run —
`git diff 8f7b139 -- packages/aiset_flutter examples` is EMPTY so the +720/analyze-26/ARB-261
budget holds by byte-identity). **Numbers move again after `bt-fix`** (engine guard + io copy fix +
  ~8-10 new cases); the FINAL gate is re-measured by the coordinator after bt-fix and the
  documenter syncs TEST.md from it — this checkpoint records the pre-bt-fix state. ⚠ The batch commit MUST include the 2 dirty P2 files
(`service.dart`, `opaque_document_test.dart` — they carry the LIB-04 fix that makes
`298bb30` green again) and `git add` the 2 untracked test files (`source_seam_test.dart`,
`redaction_marker_p3_test.dart`), or the phase acceptance silently vanishes.

## Acceptance and verification

- Existing Dart tests and integrations remain green.
- Source edits preserve unrelated JSON5 text and refuse invalid or unauthorized
  changes; composed results are never mistaken for original source.
- Different tenants remain isolated; admin target selection is authorized.
- Private paths and values, including metadata and notifications, never reach
  ordinary clients. Keys remain hidden until explicit confirmed disclosure;
  redacted source and markers cannot be persisted as real keys.
- Independent layer revisions, snapshot races and mixed-layer rejection behave
  as specified, with no partial layer write.
- Opaque random bytes round-trip exactly and are reported as unvalidated.
- If approved, Dart-specific tests cover encryption without plaintext/key
  disclosure, two-phase partial-save reporting and retry, secret-free exports,
  token omission and one re-login trigger per session.
