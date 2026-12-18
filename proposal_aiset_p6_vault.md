# aiset-flutter P6 — Part B: vault codec, token adapter, composed AppConfig

Status: draft
<!-- Approval deliberately absent: this phase requires explicit user approval per
     proposal_aiset_flutter_update1.md ("separate approved proposal, then its own loop"). -->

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
  (verification method). Decorator over an `AisetStorage`/
  `AisetOpaqueStorage`: encrypt on write, decrypt on read, key from a
  host-supplied interface that is **never** persisted, logged or sent
  (SEC-01 class; audits record byte counts and revisions,
  never content — the `writeOpaque` audit already sets this shape).
  Envelope fields exactly as the spec's json5 example
  (`format/kdf{n,r,p,salt}/cipher{nonce,ciphertext}`, base64). Source
  preservation stays a plaintext-side property (the vault stores bytes; P2
  guarantees the engine never parses them).
- **P6c — composed `AppConfig` + routed two-phase save (A-F1) and the A-F4
  convention.** Remote branch mounted at `aiui_services` from the service
  document, the rest in the vault; edits route by path; save =
  branch-first/vault-second with an **honest partial-success result** and
  idempotent retry (defines what "retry" re-verifies: each side's CAS revision);
  export/import operate on the composed whole, secrets excluded by
  default. Lands after P6a+P6b; the cross-tenant convention doc is the
  user-mediated step.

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

## Decision points (blocking, user rulings required)

- **D1 — crypto dependency.** Recommend `pointycastle` (pure Dart, offline
  present, scrypt+AES-GCM). Alternative: an FFI/native crypto package
  (rejected pre-emptively: breaks web builds; this library must run on
  Web — `aiset_storage_web` proves the constraint).
- **D2 — verification method for vault-v1, given NO Python implementation exists:**
  - (a) **standard-vector verification (recommended):** RFC 7914 scrypt vectors +
    NIST AES-GCM KAT vectors + envelope property tests
    (round-trip, tamper-detect, key-sensitivity). Self-contained, honest;
    the spec-compatibility claim stays "to the documented envelope shape", not
    "byte-parity with the reference engine" — the proposal and README say exactly this.
  - (b) **python-first:** request the Python team implement `aiset_vault_v1`
    (and the token adapter) first; P6b re-baselines against real
    oracle vectors. Cost: external schedule; matches the project's own Python-first rule.
  - (c) **Dart-only definition:** declare the envelope shape normative from this
    implementation (weakest compatibility posture; needs explicit acceptance of that).
- **D3 — key-supply interface shape** (host callback returning key bytes;
  zero-storage in our layer; whether a `SecretBox`-style wrapper or raw
  callback — recommend raw callback + our own wipe-after-use discipline,
  documented).
- **D4 — partial-save result contract** (what the result reports when the
  branch committed and the vault CAS failed: revisions, which side to
  retry, and that retrying the BRANCH is a no-op safe operation or refused —
  decide, pin).
- **D5 — does P6 run before the queued UI rounds (ui-5 in flight now,
  ui-r1a-T toggle-slot surgery, F-2/F-5, T-118/122/124) or after.** Plan default: spine first,
  UI queue interleaved freely (disjoint files).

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
