/// The `host_api` storage mode of `SPEC.md` amendment 10
/// (slice 2E-c2): the document lives in a host-defined place, read and
/// saved by the host through an API it implements.
///
/// The package is pure Dart (`SPEC.md` LIB-03, like
/// `aiset_core`, `aiset_storage_io`, `aiset_storage_web` and
/// `aiset_remote`): no Flutter import, no `dart:io`, no third-party
/// dependency — the bridge only ever calls the host
/// object it was handed, and its logic tests on the VM against a
/// scripted fake.
///
/// Two pieces:
///
/// * [AisetHostStorage] — the interface the HOST implements, with the
///   sealed answer unions ([AisetHostReadResult],
///   [AisetHostCommitOutcome], [AisetHostCreateOutcome]) that keep the
///   amendment-11 outcome separation EXPLICIT: absent, invalid,
///   forbidden and unavailable are four different results and no bare
///   `null` conflates any of them.
/// * [AisetHostBridgeStorage] — the thin [AisetStorage] port
///   adapter the pipeline uses: one port call is one host call,
///   the host's capability flags are read from the host and never
///   upgraded, revisions are the host's opaque tokens and
///   are never invented, and nothing is cached as authoritative.
///
/// What the bridge does with a confused host (amendments 8, 10, 11):
/// a failed READ throws `STORAGE_ERROR` and is never an absent document;
/// an exception around a WRITE is `uncertain` and never a silent
/// success or a repeated write; a host without an atomic create refuses
/// `createIfAbsent` honestly (the [AisetHostStorage.createIfAbsent]
/// default) and the refusal is surfaced, never
/// emulated with a blind write — the A45 lesson of the
/// `aiset_service` profile, applied to host mode.
library;

export 'src/host_bridge_storage.dart' show AisetHostBridgeStorage;
export 'src/host_storage.dart'
    show
        AisetHostCommitCommitted,
        AisetHostCommitConflict,
        AisetHostCommitOutcome,
        AisetHostCommitRejected,
        AisetHostCommitUncertain,
        AisetHostCreateAlreadyExists,
        AisetHostCreateCommitted,
        AisetHostCreateOutcome,
        AisetHostCreateRejected,
        AisetHostCreateUncertain,
        AisetHostCreateUnsupported,
        AisetHostOptionalCreate,
        AisetHostReadAbsent,
        AisetHostReadFailure,
        AisetHostReadForbidden,
        AisetHostReadInvalid,
        AisetHostReadPresent,
        AisetHostReadResult,
        AisetHostStorage;
