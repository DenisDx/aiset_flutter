# aiset_storage_host

The `host_api` storage mode of `SPEC.md` amendment 10: the
document lives in a place the host owns — its database, its
key-value service, its document vault — and Aiset reads and saves it
through an API the host implements. Pure Dart, one
dependency (`aiset_core`), no `dart:io`, no Flutter import.

Two pieces:

- **`AisetHostStorage`** — the interface the host implements. Three
  mandatory members (`capabilities`, `read`,
  `compareAndSwap`, `createIfAbsent`) —
  a host without an atomic create composes in the
  `AisetHostOptionalCreate` mixin and gets the honest
  refusal. The answers are sealed result unions, not
  nullable documents: `read` distinguishes
  **present / absent / invalid / forbidden / failure** because
  amendment 11 makes them four different results and only a
  CONFIRMED absence may ever license a first-run seed
  (acceptance STO-05).
- **`AisetHostBridgeStorage`** — the `AisetStorage` port the pipeline
  consumes. It opens no files, caches nothing as authoritative,
  invents no revisions (the host's tokens are opaque), and
  copies the host's capability flags verbatim: a host claiming no
  conditional write is NOT upgraded, and the pipeline's
  single-writer gate then applies to it exactly as it does to the
  `web_local_storage` adapter.

## Using it

The host implements the interface over its own storage:

```dart
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';

/// A host document place with a real atomic conditional write.
/// `AisetHostOptionalCreate` supplies the honest refusal of the
/// initial create; a host with an atomic create overrides
/// `createIfAbsent` instead.
class MyHostVault extends Object
    with AisetHostOptionalCreate
    implements AisetHostStorage {
  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.hostApi,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        note: 'host vault: the host owns durability and CAS atomicity',
      );

  @override
  Future<AisetHostReadResult> read() async {
    // The host reads ITS place. The four honest
    // answers — and a host that cannot tell absence from a fault says
    // `AisetHostReadFailure`, never `Absent`.
    return switch (vault.tryFetch(documentKey)) {
      FoundDoc(:final text, :final etag) =>
        AisetHostReadPresent(text: text, revision: etag),
      NotStored() => const AisetHostReadAbsent(),
      UnreadableDoc(:final why) => AisetHostReadFailure(reason: why),
    };
  }

  @override
  Future<AisetHostCommitOutcome> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      // One atomic condition-and-write at the host's level, or the
      // host must declare `conditionalWrite: false` instead.
      vault.replaceIfMatches(documentKey, expectedRevision, sourceText)
          ? Future.value(const AisetHostCommitCommitted(revision: '…'))
          : Future.value(const AisetHostCommitConflict());

  // `createIfAbsent` comes from the mixin: the honest refusal.
}
```

The app then hands the object to the pipeline as the
document's storage — directly in a registration, or through the
bootstrap's `host_api` source:

```dart
final storage = AisetHostBridgeStorage(MyHostVault());
// ... AisetBootstrap(source: AisetBootstrapSourceHostApi(storage), ...)
```

## Rules the bridge enforces

- **Capability honesty.** Every flag comes from the host; the
  bridge adds no promise. A host with `conditionalWrite: false`
  gets the pipeline's explicit single-writer registration requirement
  (`allowSingleWriterStorage`), never a quiet upgrade.
- **Absent vs unavailable.** `AisetHostReadAbsent` becomes the
  port's `NOT_FOUND`; `Invalid`, `Failure` and a throwing read become
  `STORAGE_ERROR`; `Forbidden` becomes `FORBIDDEN`. A failed read never
  authorizes a seed overwrite (`SPEC.md` amendment 11).
- **Uncertain writes.** A host write that throws, or reports
  `uncertain`, maps to `AisetCommitStatus.uncertain`: the caller re-reads
  the state, the library never repeats the write (amendment 8).
- **First-run creates.** The create runs only when the host confirms the
  absence; an uncertain or unsupported host answer is surfaced as a
  refusal and no blind write follows.
