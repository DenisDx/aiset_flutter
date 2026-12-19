/// Remote storage adapters for the Aiset pipeline
/// (`SPEC.md` amendments 10, 11 and 22, slice 2E-c1): the two
/// `remote_api` profiles, implemented against the
/// Python `aiset` backend's executed HTTP contract.
///
/// The package is pure Dart (`SPEC.md` LIB-03, like
/// `aiset_core`, `aiset_storage_io` and `aiset_storage_web`): no
/// Flutter import, no third-party HTTP package. Requests go
/// through the one-method [RemoteTransport] seam; the
/// `dart:io` `HttpClient` transport ships behind a
/// conditional export (`createAisetHttpTransport`) so a
/// browser build still compiles and a host on any platform can
/// inject its own transport — the same pattern
/// `aiset_storage_web` uses for its browser bindings.
///
/// Two profiles, deliberately DIFFERENT (`SPEC.md`
/// amendment 10):
///
/// * [AisetRemoteServiceStorage] — the `aiset_service`
///   profile: the SERVER executes operations, validation,
///   revisions and apply. A whole-document CAS is
///   expressed as a `POST /operations` batch the
///   client plans from the stored root slice;
///   timeouts after the command are UNCERTAIN, never
///   refusals; and `createIfAbsent` is an honest
///   `UNSUPPORTED_CAPABILITY` refusal because the
///   executed baseline HTTP API CANNOT create a document
///   (see the class doc — the finding the bootstrap of
///   slice 2E-c2 depends on).
/// * [AisetRemoteDocumentApiStorage] — the `document_api`
///   profile: the server is a dumb byte store over OUR OWN
///   documented wire shape (GET/PUT + `ETag` + `If-Match` /
///   `If-None-Match: *`; the Python baseline has no
///   counterpart, so `SPEC.md` amendment 22's
///   "existing endpoints" bind the OTHER profile only);
///   validation and batching happen CLIENT-side
///   through `aiset_core`.
///
/// Both share the amendment-26 envelope codec
/// ([decodeEnvelope], [encodeErrorEnvelope], the
/// stable-code set [kRemoteUncertainWriteCodes] and the
/// status/code table check [envelopeStatusMatchesCode]),
/// the configuration record [AisetRemoteConfig], and the
/// [AisetFakeTransport] test host shipped in `lib/` so a
/// host integration test can fake the backend the same way.
///
/// What is NOT here: the `host_api` bridge and the
/// bootstrap source selection (slice 2E-c2), and any
/// Dart-side HTTP SERVER (`SPEC.md` amendment 22 puts it out of
/// scope). Auth/TLS/CORS/CSRF belong to the transport
/// integration (amendment 22): a host
/// authenticates through [AisetRemoteConfig.headers], through
/// [TokenRemoteAdapter] (reference A-F3: a bearer token supplied per
/// request plus the once-per-session unauthorized flow — the adapter
/// holds no credential of its own), or through its own
/// [RemoteTransport] implementation.
library;

export 'src/config.dart' show AisetRemoteConfig, RemoteCaller;
export 'src/document_profile_storage.dart'
    show
        AisetRemoteDocumentApiStorage,
        RawAnswer,
        RawOk,
        RawAbsent,
        RawPreconditionFailed,
        RawFailure,
        RawUncertain,
        RawMalformed,
        classifyRaw,
        decodeDocumentBytes;
export 'src/envelope_codec.dart'
    show
        RemoteAnswer,
        RemoteAnswerOk,
        RemoteAnswerError,
        RemoteAnswerMalformed,
        decodeEnvelope,
        envelopeStatusMatchesCode,
        encodeErrorEnvelope,
        kRemoteUncertainWriteCodes;
export 'src/fake_transport.dart' show AisetFakeTransport, FakeRoute, HangControl;
export 'src/http_transport.dart' show createAisetHttpTransport;
export 'src/operations_planner.dart'
    show OperationsPlan, OperationsBatch, OperationsUnsupported, planOperations;
export 'src/remote_transport.dart'
    show
        RemoteRequest,
        RemoteResponse,
        RemoteTransport,
        kRemoteResponseTooLarge;
export 'src/service_profile_storage.dart' show AisetRemoteServiceStorage;
export 'src/token_remote_adapter.dart'
    show
        RemoteTokenProvider,
        RemoteUnauthorizedHandler,
        TokenRemoteAdapter,
        kRemoteAuthorizationHeader,
        kRemoteUnauthorizedStatus;
