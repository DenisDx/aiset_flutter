# aiset_storage_web

Flutter-Web storage adapters for the Aiset pipeline
(`SPEC.md` amendments 10 and 11): the `local` modes
`web_local_storage` and `web_indexed_db`. Pure Dart — no
Flutter import, no `dart:io`, no `dart:html` — so the
package resolves and its logic tests on the VM; the real
browser layer is `dart:js_interop` + `package:web` behind a
conditional import, compiled only for a Web build.

One adapter is one registered document. The source JSON5 text
is stored verbatim as a string inside a small internal
envelope that carries the text and its revision as
**one value** — localStorage has no multi-key transaction,
so one write always covers one consistent
document + revision pair. The revision is the
core's `sha256:` token over the stored text bytes (BOM
character included), the same token the file
adapter computes, so it means one thing
across the local modes.

The two backends are deliberately **different**, and
each capability flag says only what its backend can
honor:

| | `web_local_storage` | `web_indexed_db` |
|---|---|---|
| persistent (browser profile) | yes | yes |
| conditional write (CAS) | **no** | **yes** — check + write inside one readwrite transaction |
| cross-tab concurrency | **no** — the HTML spec tells authors to assume no locking | **yes** — the backend serializes readwrite transactions per store per origin |
| source preservation | yes | yes |
| backup / history / LKG / change notifications | no | no |
| quota, blocked storage, corruption | reported errors, never a silent success or a false "absent document" | same |

`web_local_storage` is the **documented single-writer
mode** of amendment 10: safe when one browsing context owns
the document (the pipeline only writes through it when the
host registers the document with
`allowSingleWriterStorage: true`). For a document
open in several tabs, choose `web_indexed_db`: its
compare-and-swap is a real transaction and a stale
cross-tab writer is refused while the stored text stays
untouched.

## Usage

```dart
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';

// The transaction-capable Web mode:
final storage = AisetWebIndexedDbStorage.forDocument(
  namespace: 'my-app',
  documentId: 'config',
);
final service = AisetService();
service.register(AisetDocumentRegistration(
  documentId: 'config',
  storage: storage,
  descriptorSource: descriptorText,
));

// First launch: create-if-absent so two
// launches cannot overwrite each other (amendment 11).
await storage.createIfAbsent('{ a: 1 }');

final snapshot = await service.load('config', principal: Principal.demo());
final result = await service.setValue(
  'config', '/server/port', '8080',
  expected: snapshot.revisionPair,
  principal: Principal.demo(),
);
// result.stored == true only after the transaction committed.
```

The localStorage mode is constructed the same way with
`AisetWebLocalStorageStorage.forDocument(...)`; see its class
doc for the single-writer rule and `test/capabilities_test.dart`
for the full table with the evidence behind every flag.

Blocked storage, quota exhaustion and a corrupt container are
distinct reported errors — a storage failure
is never shown as "no document", and a refusal never damages
the previous version.

## Testing and the browser proof

`dart test` runs the whole suite on the VM against
in-memory fakes that model each backend's declared
semantics (including the serialized readwrite
transaction queue that licenses the IndexedDB claims, and
the two-operation localStorage sequence whose
lost-update window the flags must not paper over — see
`test/anti_inflation_test.dart`). No browser is required
for the logic; `test/*` never touches the network.

The real binding layer is proven by compilation:

```
dart compile js web/compile_smoke.dart
```

which resolves the conditional imports to the
`package:web` implementations and type-checks every
browser call the adapters make.
