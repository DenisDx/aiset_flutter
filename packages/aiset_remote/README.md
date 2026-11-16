# aiset_remote

Remote storage adapters for the Aiset pipeline
(`SPEC.md` amendments 10, 11 and 22, slice 2E-c1):
the two `remote_api` profiles, implemented
against the Python `aiset` backend's
executed HTTP contract. Pure Dart — no
Flutter import and no third-party HTTP package (LIB-03) —
so it resolves everywhere and tests on the VM
with no server and no network.

Requests go through ONE injectable seam,
`RemoteTransport.send(RemoteRequest)`; the
`dart:io` `HttpClient` implementation ships behind a
conditional export (`createAisetHttpTransport`)
so a browser build compiles and a host on any platform
may inject its own transport (authentication,
proxying, mocking). Auth, TLS, CORS and CSRF
belong to the transport integration and
the host's headers (`SPEC.md` amendment 22);
the adapters themselves never handle credentials.

## The two profiles

Both implement the `AisetStorage` port of
`aiset_core`, so the same editor, controller and
write pipeline work over either one.

| capability | `aiset_service` | `document_api` |
|---|---|---|
| mode | `remote_api` | `remote_api` |
| persistent | yes — the backend's store is a file | yes — the server stores the source |
| conditional write | yes — the server's revision-pair check + under-lock disk re-compare + atomic replace | yes — `If-Match` / `If-None-Match: *` evaluated atomically by the origin server |
| cross-context concurrency | yes — ALL writers serialize on the SERVER-sidecar lock (a backend that does not share one store file voids it) | yes — the condition is applied by the one server that owns the resource (a sharded deployment voids it) |
| source preservation | yes — the server applies localized CST edits to the stored text | yes — raw bytes in, raw bytes out |
| backup / history | no / no — routes expose none | no / no — not in this wire version |
| load LKG | yes — `POST /load/lkg` (a non-port method: `loadLkg()`) | no — not in this wire version |
| change notifications | no — no event/SSE route exists; an explicit reread adopts external edits | no — same rule |
| validation authority | `descriptor` — the SERVER validates and its acceptance is authoritative | `none` — the CLIENT validates via `aiset_core`; this profile is NOT full `aiset_service` compatibility (`SPEC.md` amendments 10, 22) |

### `AisetRemoteServiceStorage` — the `aiset_service` profile

The backend executes operations, tree, validation, revisions
and apply (`SPEC.md` amendment 10). The adapter
maps the port onto the REAL routes of
the Python service (`POST /load`, `GET /value`,
`GET /descriptor`, `POST /operations`,
`POST /load/lkg`), and a port
`compareAndSwap` is expressed as a
source-preserving `POST /operations` batch
the client plans and VERIFIES locally
(`lib/src/operations_planner.dart`).

**The create-if-absent finding.** The baseline HTTP
API CANNOT create a document: a document exists
only after `Service.register` at a host-chosen path,
there is no create route, every route on an
absent FILE answers `500 STORAGE_ERROR` (the SAME
shape an unreadable file answers), and
`expected_revision: null` means "pair
missing" (`REVISION_REQUIRED`), never "expect
absent". A client cannot distinguish absent from
unreadable, so any "load failed → create" emulation
would seed over an existing-but-unreadable
document — the exact data-loss `SPEC.md`
amendment 11 (STO-05) forbids. The profile therefore
answers `createIfAbsent` with an honest
`UNSUPPORTED_CAPABILITY` refusal (the existing
document still gets the port's `alreadyExists`
convergence). A remote `aiset_service`
document must be seeded out of band, or the
`document_api` profile must be used.

### `AisetRemoteDocumentApiStorage` — the `document_api` profile

The backend is a dumb byte store: the library builds and
validates the candidate locally. The Python
baseline has NO dumb-storage counterpart, so
THIS wire shape is this package's own
documented design (DECISION(profile-wire)),
built from standard HTTP conditionals only:

* `GET  {base}/document` → `200` + raw bytes + `ETag: "<sha256…>"`;
  a clean `404` means ABSENT (this store
  CAN tell absent from corrupt);
* `PUT  {base}/document` + `If-Match` → `2xx` + `ETag`, or `412`
  (revision conflict), or `404` (absent);
* `PUT  {base}/document` + `If-None-Match: *` → `201` when absent —
  an ATOMIC create-if-absent — or `412`
  (maps to the port's `alreadyExists`).

A timed-out or lost WRITE (either profile) answers
`AisetCommitStatus.uncertain`, never a refusal: the
state must be re-read, the write must not be
repeated (`SPEC.md` amendment 8). A timed-out READ
answers `STORAGE_ERROR`, never NOT_FOUND —
an unreachable backend is never an absent
document (amendment 11, STO-05).

## Usage

Service profile (a Python `aiset` backend serving
`{base}/…` routes):

```dart
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';

final transport = createAisetHttpTransport(
  endpoint: 'https://settings.example.internal',
);
final storage = AisetRemoteServiceStorage(AisetRemoteConfig(
  transport: transport,
  base: '/api/settings', // the baseline default mount
  documentId: 'app',
));
final service = AisetService();
service.register(AisetDocumentRegistration(
  documentId: 'app',
  storage: storage,
  descriptorSource: descriptorText,
));
final snapshot = await service.load('app', principal: principal);
// The document must already exist on the server:
// this backend cannot create over HTTP (see the finding).
```

Document profile (any store honoring the conditional shape):

```dart
final transport = createAisetHttpTransport(
  endpoint: 'https://docs.example.internal',
);
final storage = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
  transport: transport,
  base: '/api/v1',
  documentId: 'app',
));
final seeded = await storage.createIfAbsent(initialText);
// committed, or alreadyExists with the existing revision.
final stored = await storage.read();
final saved = await storage.compareAndSwap(
  expectedRevision: stored.revision, sourceText: candidateText);
```

A principal is never implied: the host passes its own
credentials through `AisetRemoteConfig.headers` or its own
`RemoteTransport` (`SPEC.md` amendment 22 —
a demo principal MUST NOT be selected automatically
in production).

## Testing

Everything runs on the VM with no server and no network:

```sh
dart analyze
dart test
```

The tests drive both profiles through
`AisetFakeTransport` (exported from `lib/` so host
integration tests can reuse it) against fakes whose
every behavior cites the baseline source
(`test/test_utils/`) — envelope shapes,
status codes, absent-file semantics, batch all-or-nothing
behavior — confirmed by executing the Python service
in-process at the pinned commit.
