// The test doubles of the `AisetVaultStorage` decorator.
//
// Nothing here is exported from the package, and nothing here replaces a
// REAL adapter where one can be used: the decorator's main-suite inner
// store is core's own `AisetMemoryStorage`, and
// `vault_storage_end_to_end_test.dart` drives the native-file adapter and
// the shipped remote `document_api` profile. A fake exists below only for
// a state no shipped adapter can be made to produce on a test's schedule:
// a server-issued revision token, a scripted commit answer, a capability
// set that differs from every shipped one, and a store that fails.
//
// The honesty rule for these doubles is the one the phase states for the
// layer as a whole — a fake must not make a claim come true that the
// production code does not make. Each fake therefore documents WHICH
// property it stands in for, and the load-bearing claims (revision
// opacity, absence versus non-decryptability, envelope-only storage) are
// re-asserted over real adapters in the other two files.
import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_vault/aiset_storage_vault.dart';

/// The document text every decorator case starts from.
///
/// `PLAINTEXT-MARKER` is the distinctive substring the pins grep the
/// inner store for. It cannot survive encryption by accident: an envelope
/// payload is canonical base64, so a marker that appeared in stored text
/// would be the plaintext itself.
const String vaultedDocument = '{ volume: 3, voice: "PLAINTEXT-MARKER" }';

/// A second plaintext, differing from [vaultedDocument] in one
/// integer, for the pins that need two documents the store cannot
/// tell apart by shape.
const String vaultedDocumentB = '{ volume: 4, voice: "PLAINTEXT-MARKER" }';

/// The host passphrase the decorator suite seals and opens under.
const String vaultPassphrase = 'correct horse battery staple';

/// A port adapter whose revision is a SERVER TOKEN rather than a digest of
/// the stored text.
///
/// This is the shape `AisetRemoteDocumentApiStorage` has
/// (`document_profile_storage.dart:339-398`): on read it hashes the
/// response bytes with the ETag as a cross-check, while on write it takes
/// the server's token verbatim, so no locally computed digest reproduces
/// both. The decorator must behave identically here — contract 1's pin
/// (iv) — because if any local hashing were substituted, the revision it
/// reported would stop being the token this store issued, and the
/// next conditional write would conflict against itself.
///
/// The tokens are fixed opaque strings that are not `sha256:…` and cannot
/// be derived from the body by any function available here.
final class ServerTokenStorage implements AisetStorage {
  /// Hands out [tokens] in order on each committed write, cycling.
  ServerTokenStorage({
    this.tokens = const ['srv-AAAA', 'srv-BBBB', 'srv-CCCC', 'srv-DDDD'],
  });

  /// The opaque server tokens, issued in order and cycled.
  final List<String> tokens;

  String? _text;
  String? _token;
  int _issued = 0;

  /// How many reads reached this store.
  int readCalls = 0;

  /// How many conditional writes reached this store.
  int casCalls = 0;

  /// How many creates reached this store.
  int createCalls = 0;

  /// Every `expectedRevision` this store was asked to compare against, in
  /// order — the observable proof that the decorator forwarded the token it
  /// was given rather than one it computed.
  final List<String> expectedRevisions = [];

  /// The text this store physically holds, or `null` when nothing is stored.
  String? get storedText => _text;

  /// The token this store issued for [storedText].
  String? get storedToken => _token;

  /// Seeds the store directly, the way a peer process would: no revision
  /// check, and not through the decorator.
  void seedExternally(String text, String token) {
    _text = text;
    _token = token;
  }

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.remoteApi,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'document_api: scripted server-token store, no digest of the body',
      );

  @override
  Future<AisetStoredDocument> read() async {
    readCalls++;
    final text = _text;
    final token = _token;
    if (text == null || token == null) {
      throw AisetFailure(
        AisetErrorCode.notFound,
        'The document is not stored yet',
        detail: 'no resource at the registered path',
      );
    }
    return AisetStoredDocument(
      sourceText: text,
      revision: token,
      loadedFrom: 'remote',
      metadata: const {'storage': 'document_api'},
    );
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    casCalls++;
    expectedRevisions.add(expectedRevision);
    final current = _token;
    if (current == null) {
      // The durable posture: an absent document has no revision
      // to match, so a conditional write refuses rather than seeding
      // (`AisetOpaqueStorage`'s rule, mirrored here on the text port).
      return const AisetCommitResult(
        AisetCommitStatus.revisionConflict,
        detail: 'nothing is stored yet; the initial create is createIfAbsent',
      );
    }
    if (current != expectedRevision) {
      return AisetCommitResult(AisetCommitStatus.revisionConflict, revision: current);
    }
    return _store(sourceText);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    createCalls++;
    final existing = _token;
    if (existing != null) {
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: existing,
        detail: 'a document is already stored; a create never overwrites it',
      );
    }
    return _store(sourceText);
  }

  /// The one write path: store the text and hand back the next SERVER
  /// token, never a digest of what was written.
  AisetCommitResult _store(String sourceText) {
    final issued = tokens[_issued % tokens.length];
    _issued++;
    _text = sourceText;
    _token = issued;
    return AisetCommitResult(AisetCommitStatus.committed, revision: issued);
  }

  @override
  String toString() => 'ServerTokenStorage(${_token ?? '<absent>'})';
}

/// A store whose commit answers are scripted, so every
/// `AisetCommitStatus` — including the `uncertain` landing no shipped
/// adapter produces without an actual power cut — can be
/// handed to the decorator.
///
/// It counts the calls it receives, which is what makes the forwarding
/// pins non-vacuous: an uncertain outcome this store was asked about twice
/// is a decorator that retried a write, and the port forbids that
/// (`SPEC.md` amendment 8).
final class ScriptedWriteStorage implements AisetStorage {
  /// Answers conditional writes with [casResults] and creates with
  /// [createResults], in order; the last entry of each list repeats once
  /// the list is spent. [initialText] is what the store holds before any
  /// write, under [initialRevision]; `null` starts it absent.
  ScriptedWriteStorage({
    this.casResults = const [],
    this.createResults = const [],
    this.initialText,
    this.initialRevision = 'scripted-1',
    this.loadedFromToken = 'remote',
  }) : revision = initialRevision;

  /// The answers [compareAndSwap] gives, in order.
  final List<AisetCommitResult> casResults;

  /// The answers [createIfAbsent] gives, in order.
  final List<AisetCommitResult> createResults;

  /// The text the store holds before any committed write.
  final String? initialText;

  /// The token the store reports for [initialText].
  final String initialRevision;

  /// The provenance token [read] reports, so a test can put any inner
  /// vocabulary behind the decorator.
  final String loadedFromToken;

  /// The revision the store says it holds now.
  String revision;

  /// Every text handed to a write, in order.
  final List<String> written = [];

  /// How many conditional writes reached this store.
  int casCalls = 0;

  /// How many creates reached this store.
  int createCalls = 0;

  String? _text;

  /// The text this store physically holds.
  String? get storedText => _text ?? initialText;

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'scripted commit answers',
      );

  @override
  Future<AisetStoredDocument> read() async {
    final text = storedText;
    if (text == null) {
      throw AisetFailure(AisetErrorCode.notFound, 'The document is not stored yet');
    }
    return AisetStoredDocument(
      sourceText: text,
      revision: revision,
      loadedFrom: loadedFromToken,
    );
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    casCalls++;
    written.add(sourceText);
    final answer = _pick(casResults, casCalls);
    _apply(answer, sourceText);
    return answer;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    createCalls++;
    written.add(sourceText);
    final answer = _pick(createResults, createCalls);
    _apply(answer, sourceText);
    return answer;
  }

  AisetCommitResult _pick(List<AisetCommitResult> results, int call) {
    if (results.isEmpty) {
      throw StateError('this store needs a scripted commit answer');
    }
    return results[call <= results.length ? call - 1 : results.length - 1];
  }

  /// What the store ends up holding after one scripted answer: a committed
  /// write lands, everything else leaves the bytes alone. `uncertain`
  /// deliberately does NOT move the revision, because the whole meaning of
  /// that status is that the store cannot say what happened.
  void _apply(AisetCommitResult answer, String sourceText) {
    if (answer.status == AisetCommitStatus.committed) {
      _text = sourceText;
      revision = answer.revision ?? revision;
    }
  }

  @override
  String toString() => 'ScriptedWriteStorage($revision)';
}

/// A store that declares every optional capability a decorator might be
/// tempted to inherit, and whose fields differ from every shipped
/// adapter's on purpose.
///
/// This is the fixture contract 5 needs. With an inner that says `true` to
/// `backup`, `history`, `loadLkg`, `changeNotifications` and
/// `supportsOpaque`, `descriptor` validation authority and
/// `sourcePreservation: false`, a blanket-copy implementation and a
/// hand-declared one are distinguishable: the withheld flags are
/// caught by their own pins, while the genuinely inherited flags are caught
/// by the pins that require them to STAY equal to inner.
final class MaximalCapsStorage implements AisetStorage {
  /// Holds [text] under [revisionToken]; a `null` [text] starts absent.
  MaximalCapsStorage({this.text = vaultedDocument, this.revisionToken = 'max-1'});

  /// The stored text; `null` makes the document absent.
  String? text;

  /// The revision token [read] reports.
  String revisionToken;

  /// The capability set this store answers with. Mutable so a test can
  /// pin that the decorator re-reads it rather than snapshotting it at
  /// construction. (`@override` because it implements the port's
  /// member while remaining assignable, which is the whole point of the
  /// fixture.)
  @override
  AisetStorageCapabilities capabilities = const AisetStorageCapabilities(
    mode: StorageMode.local,
    persistent: true,
    conditionalWrite: true,
    crossContextConcurrency: true,
    // Deliberately FALSE: the decorator's own
    // `sourcePreservation: true` must then be a claim it justifies rather
    // than a copy, and the pin that compares the OTHER flags to inner
    // proves the two are not the same mechanism.
    sourcePreservation: false,
    backup: true,
    history: true,
    loadLkg: true,
    changeNotifications: true,
    // The DEFAULT here is already
    // `ValidationAuthority.descriptor` (`storage.dart:59`),
    // i.e. the one authority value the decorator must NOT
    // inherit, so the fixture gets it by default and
    // `VST-CAPS-03` reads it back off the inner store.
    supportsOpaque: true,
    note: 'inner: cross-process CAS; chain of five slots; polls for edits',
  );

  /// Every text handed to a write, in order.
  final List<String> written = [];

  /// How many reads reached this store.
  int readCalls = 0;

  /// How many conditional writes reached this store.
  int casCalls = 0;

  /// How many creates reached this store.
  int createCalls = 0;

  /// The text this store physically holds — named for the pins that assert
  /// what the peer sees.
  String? get storedText => text;

  @override
  Future<AisetStoredDocument> read() async {
    readCalls++;
    final stored = text;
    if (stored == null) {
      throw AisetFailure(AisetErrorCode.notFound, 'The document is not stored yet');
    }
    return AisetStoredDocument(
      sourceText: stored,
      revision: revisionToken,
      loadedFrom: 'web_indexed_db',
      metadata: const {'storage': 'indexed_db', 'schemaVersion': 3},
    );
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    casCalls++;
    written.add(sourceText);
    if (expectedRevision != revisionToken) {
      return AisetCommitResult(AisetCommitStatus.revisionConflict, revision: revisionToken);
    }
    text = sourceText;
    revisionToken = 'max-${written.length}';
    return AisetCommitResult(AisetCommitStatus.committed, revision: revisionToken);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    createCalls++;
    written.add(sourceText);
    if (text != null) {
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: revisionToken,
        detail: 'a document is already stored; a create never overwrites it',
      );
    }
    text = sourceText;
    return AisetCommitResult(AisetCommitStatus.committed, revision: revisionToken);
  }

  @override
  String toString() => 'MaximalCapsStorage($revisionToken)';
}

/// A store that fails every port call with the [failure] a test hands it.
///
/// Contract 4's propagation rule is "whatever the inner adapter throws
/// propagates unchanged", and the honest way to pin it is with objects the
/// decorator has no vocabulary for: an `AisetFailure` carrying
/// `STORAGE_ERROR` (an unreachable backend, which is NOT absence,
/// `STO-05`) and a bare [StateError] from outside the port contract.
final class ThrowingStorage implements AisetStorage {
  /// Fails every call with [failure].
  ThrowingStorage(this.failure);

  /// The object every port member throws.
  final Object failure;

  /// How many reads reached this store.
  int readCalls = 0;

  /// The texts a write was handed before the throw, so a pin can show the
  /// decorator did not turn an inner failure into a successful-looking
  /// write.
  final List<String> written = [];

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'a store that only throws',
      );

  @override
  Future<AisetStoredDocument> read() async {
    readCalls++;
    throw failure;
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    written.add(sourceText);
    throw failure;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    written.add(sourceText);
    throw failure;
  }

  @override
  String toString() => 'ThrowingStorage(${failure.runtimeType})';
}

/// The host key of the decorator suite: it counts, and it can be switched
/// to "wrong key", "no key" or "throwing" between operations, which
/// is what proves this layer caches nothing.
///
/// It hands out ONE array object on purpose ([suppliedArray]), so a test
/// can assert both halves of the host-ownership rule: the decorator does not
/// zero the host's array, and a host that zeroes its own array makes the
/// NEXT operation fail — i.e. no remembered copy is serving reads behind
/// it.
final class CountingKeyHost {
  /// Supplies [key], defaulting to a MUTABLE copy of
  /// [vaultPassphrase]'s code units: a host that hands out an
  /// unmodifiable list cannot demonstrate its own wipe, and
  /// `vaultPassphrase.codeUnits` happens to be unmodifiable, so
  /// the default copies it rather than aliasing it.
  CountingKeyHost({List<int>? key})
      : _key = key ?? List<int>.of(vaultPassphrase.codeUnits);

  List<int> _key;

  /// How many times this host was asked for a key.
  int calls = 0;

  /// An optional failure to raise instead of answering: the host's own
  /// "the keychain threw" path.
  Object? throwing;

  /// When true, answer `null` — "no key available".
  bool unavailable = false;

  /// The array this host hands out, so a test can inspect or destroy it.
  List<int> get suppliedArray => _key;

  /// The purpose of every challenge, as text (`encode`/`decode`) and never
  /// key material, so a pin can say "the store was asked, the
  /// keychain was not".
  final List<String> purposes = [];

  /// Replaces the key material supplied from now on. This is a test's
  /// "wrong key": a stored envelope sealed under the previous
  /// bytes no longer opens. Only observable on a READ: a
  /// write encrypts happily under whatever key the host hands
  /// it, which is why the write-refusal pins use
  /// [unavailable] or [throwing] rather than a different key.
  void useKey(List<int> key) => _key = key;

  /// Zeroes the host's OWN buffer, the host-side half of the
  /// wipe contract: after this, no copy retained by
  /// this package may still be able to open a document.
  void destroySuppliedKey() {
    for (var i = 0; i < _key.length; i++) {
      _key[i] = 0;
    }
  }

  /// The callback the decorator is built with.
  FutureOr<List<int>?> request(AisetVaultKeyChallenge challenge) {
    calls++;
    purposes.add(challenge.purpose.name);
    if (throwing != null) {
      throw throwing!;
    }
    if (unavailable) {
      return null;
    }
    return _key;
  }
}

/// A key host whose passphrase differs from [vaultPassphrase]:
/// the fixture for "this envelope was sealed under a key I do
/// not have", without any test having to fake a cipher failure.
CountingKeyHost foreignKeyHost() =>
    CountingKeyHost(key: List<int>.of('a totally different vault passphrase'.codeUnits));

/// A codec configured for this suite: the cheap cost triple, so a file of
/// this size finishes in seconds rather than minutes.
///
/// [maxEnvelopeTextBytes] defaults to `null` — the codec's own gate
/// switched off — because the decorator's quota pins need to see
/// THIS layer's refusal rather than the codec's. The codec
/// gate is itself pinned, with a tighter budget than the vault's, by
/// `VST-QUOTA-06`.
AisetVaultCodec vaultTestCodec({
  int? maxEnvelopeTextBytes,
  AisetVaultKdfParams kdf = decoratorKdf,
}) =>
    AisetVaultCodec(
      kdf: kdf,
      allowList: AisetVaultKdfAllowList({kdf, AisetVaultKdfParams.referenceDefault}),
      maxEnvelopeTextBytes: maxEnvelopeTextBytes,
    );

/// The cheap KDF triple the decorator suite runs on. Named apart from the
/// half-1 suite's own `cheapKdf` so a file that ever imports both helpers
/// has no ambiguous top level.
const AisetVaultKdfParams decoratorKdf = AisetVaultKdfParams(n: 16, r: 1, p: 1);
