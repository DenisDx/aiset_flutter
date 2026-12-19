/// The key-derivation seam: the KDF allow-list, its enforcement points, and
/// the scrypt implementation behind them.
part of 'vault_codec.dart';

/// The KDF cost triple an envelope may ask for.
///
/// A plain immutable value object, so the allow-list is a set
/// of these and a host can build its own set from a measured cost
/// budget.
final class AisetVaultKdfParams {
  /// Creates one cost triple.
  const AisetVaultKdfParams({required this.n, required this.r, required this.p});

  /// scrypt's CPU/memory cost parameter `N`: must be a power of two greater
  /// than 1 (RFC 7914 §2).
  final int n;

  /// scrypt's block-size parameter `r`.
  final int r;

  /// scrypt's parallelization parameter `p`.
  final int p;

  /// The reference's shipped default triple
  /// (`spec_aiset_extensions.md` A-F2: `n: 32768, r: 8, p: 1`).
  static const AisetVaultKdfParams referenceDefault =
      AisetVaultKdfParams(n: 32768, r: 8, p: 1);

  /// The cost triple this package's own suite runs on: a real scrypt
  /// parameter set, about 25× cheaper than
  /// [referenceDefault].
  ///
  /// Measured on the host this was developed on: `n = 16384, r = 8,
  /// p = 1` derives in ~130 ms against ~321 ms for the shipped
  /// default on the Dart VM. A suite that runs dozens of cases
  /// must use this; one case pins the shipped default.
  static const AisetVaultKdfParams testDefault = AisetVaultKdfParams(n: 16384, r: 8, p: 1);

  /// scrypt's work memory for this triple, in bytes: ROMix holds a full
  /// `128 · r · N`-byte lookup table per parallel block, so
  /// `128 · r · N · p` overall (RFC 7914 §5-§6).
  ///
  /// This is the figure an allow-list entry implies for the
  /// process, which is exactly why an entry is a concrete triple and not a
  /// range.
  int get memoryBytes => 128 * r * n * p;

  @override
  bool operator ==(Object other) =>
      other is AisetVaultKdfParams && other.n == n && other.r == r && other.p == p;

  @override
  int get hashCode => Object.hash(n, r, p);

  @override
  String toString() => 'scrypt(n=$n, r=$r, p=$p)';
}

/// The closed set of KDF cost triples this codec will derive a key for.
///
/// WHY AN ALLOW-LIST AND NOT A RANGE CHECK: RFC 7914 §14 says a system
/// "should protect against a denial-of-service attack resulting from
/// attackers presenting unreasonably large parameters", and a storage
/// codec's input is precisely that — bytes a hostile or broken peer
/// wrote. A range check would accept the largest permitted triple and
/// derive it happily, which turns the ceiling itself into the denial of
/// service. A closed set makes the worst accepted derive readable straight
/// out of the configuration, as [maxMemoryBytes].
///
/// The shipped default [AisetVaultCodec.allowList] is
/// [AisetVaultKdfAllowList.standard]: the reference triple plus the cheap
/// triple the suite runs on. A production host should use
/// [AisetVaultKdfAllowList.referenceOnly].
final class AisetVaultKdfAllowList {
  /// Creates an allow-list from [allowed].
  ///
  /// An empty list is refused at construction: it could accept no
  /// envelope, so it is a configuration bug rather than a policy.
  factory AisetVaultKdfAllowList(Set<AisetVaultKdfParams> allowed) {
    if (allowed.isEmpty) {
      throw ArgumentError.value(allowed, 'allowed', 'an empty allow-list could accept no envelope');
    }
    return AisetVaultKdfAllowList._(Set<AisetVaultKdfParams>.unmodifiable(allowed));
  }

  const AisetVaultKdfAllowList._(this._allowed);

  final Set<AisetVaultKdfParams> _allowed;

  /// The reference triple, plus [AisetVaultKdfParams.testDefault] so the
  /// suite and the shipped default share one policy object.
  static final AisetVaultKdfAllowList standard = AisetVaultKdfAllowList({
    AisetVaultKdfParams.referenceDefault,
    AisetVaultKdfParams.testDefault,
  });

  /// A list accepting nothing but the reference's shipped triple:
  /// what a production host should build.
  static final AisetVaultKdfAllowList referenceOnly =
      AisetVaultKdfAllowList({AisetVaultKdfParams.referenceDefault});

  /// The triples this list accepts.
  Set<AisetVaultKdfParams> get allowed => _allowed;

  /// Whether [params] may be derived.
  bool contains(AisetVaultKdfParams params) => _allowed.contains(params);

  /// The largest scrypt work memory any member can ask for, in bytes: this
  /// policy's worst-case derive, readable by inspection.
  int get maxMemoryBytes =>
      _allowed.map((params) => params.memoryBytes).reduce((a, b) => a > b ? a : b);

  @override
  String toString() => 'AisetVaultKdfAllowList(${_allowed.length} triples, '
      'max $maxMemoryBytes bytes of KDF work memory)';
}

/// Derives the envelope's AES key from the host's key material.
///
/// This is the codec's TEST SEAM for the ordering guarantee
/// "shape and allow-list are refused before anything is
/// derived": [AisetVaultCodec.decode] checks the allow-list itself and
/// calls here ONLY afterwards, so a test injects a counting implementation
/// and asserts a call count of ZERO for every rejected envelope. A pin
/// that only asserted "the failure is typed" would equally pass an
/// implementation that derived the key and then complained about it.
///
/// The production implementation is [AisetVaultKeyDerivator.scrypt].
/// Unlike [AisetVaultCipher] it does not need to be public for
/// the known-answer test: the raw scrypt call is exposed separately as
/// [aisetVaultScrypt], which is what the shipped derivator itself
/// uses.
///
/// Contract of an implementation:
///
/// * return a fresh [Uint8List] of exactly [aisetVaultKeyLength] bytes —
///   the CALLER owns it and wipes it in a `finally`;
/// * never retain [hostKey], [salt] or the result in a field: a derivator
///   that cached a key would defeat the codec's wipe contract;
/// * refuse by throwing [AisetVaultFailure] of kind
///   [AisetVaultFailureKind.envelopeShape]. A library exception
///   (pointycastle's `ArgumentError` for an unrepresentable `N`) MUST
///   NOT escape: every refusal this package makes is typed, and an
///   escaping `ArgumentError` would additionally carry a parameter value
///   in its message.
abstract interface class AisetVaultKeyDerivator {
  /// Derives the AES-256 key for [hostKey] under [params] and [salt].
  List<int> derive({
    required List<int> hostKey,
    required AisetVaultKdfParams params,
    required List<int> salt,
  });

  /// The production derivator: pointycastle's scrypt.
  ///
  /// It carries no policy of its own — the allow-list is enforced by the
  /// codec before this is reached and re-checked inside it — because a
  /// policy hidden inside the seam would be invisible to the
  /// call-count proof.
  static AisetVaultKeyDerivator scrypt() => const _ScryptDerivator();
}

/// The real scrypt.
final class _ScryptDerivator implements AisetVaultKeyDerivator {
  const _ScryptDerivator();

  @override
  List<int> derive({
    required List<int> hostKey,
    required AisetVaultKdfParams params,
    required List<int> salt,
  }) {
    // No policy lives here on purpose: the codec enforced the HOST's
    // configured allow-list before it asked for a key,
    // and a second, hardcoded set inside the seam would silently refuse
    // a legitimately narrower or wider host policy. This class is the
    // primitive route; [aisetVaultScrypt] converts anything the dependency
    // itself refuses into a typed failure.
    return aisetVaultScrypt(
      password: hostKey,
      salt: salt,
      params: params,
    );
  }
}

/// Derives [desiredKeyLength] bytes with scrypt.
///
/// The raw call the shipped [AisetVaultKeyDerivator] makes.
/// It is exposed for one reason: the RFC 7914 §12 known-answer test must
/// drive THE PRODUCTION DERIVATION PATH, with the standard's own
/// parameters, rather than a copy of it written in the test file. A
/// golden generated by the code under test proves nothing.
///
/// No allow-list, no policy: this is the primitive. Every
/// policy-bearing route into scrypt is
/// [AisetVaultKeyDerivator.scrypt], and the codec's
/// order of operations guarantees a key is never requested before the
/// allow-list has spoken.
///
/// Throws [AisetVaultFailure] of kind
/// [AisetVaultFailureKind.envelopeShape] when the dependency refuses
/// the triple (see [aisetVaultScryptCeiling]); never a raw
/// library exception.
Uint8List aisetVaultScrypt({
  required List<int> password,
  required List<int> salt,
  required AisetVaultKdfParams params,
  int desiredKeyLength = aisetVaultKeyLength,
}) {
  final derived = Uint8List(desiredKeyLength);
  try {
    final derivator = Scrypt()
      ..init(ScryptParameters(
        params.n,
        params.r,
        params.p,
        desiredKeyLength,
        Uint8List.fromList(salt),
      ));
    derivator.deriveKey(Uint8List.fromList(password), 0, derived, 0);
    return derived;
  } on Object {
    // Refused by the dependency itself. The derived
    // buffer may already hold partial key material at this
    // point, so it is wiped before the failure leaves.
    wipeVaultBuffer(derived);
    throw _shape(
      'The envelope\'s key-derivation parameters were refused by the '
      'KDF; no key was derived.',
      detail: 'kdf cost ${params.n}/${params.r}/${params.p} is not '
          'representable by this build\'s key-derivation function',
    );
  }
}

/// The `N` ceiling this build enforces, for a given `r`:
/// pointycastle's scrypt validates `N <= 0x7fffffff ~/ 128 ~/ r`.
///
/// At `r = 8` that is 2 097 151, and because `N` must be a power
/// of two, **`N = 2^20` is the highest work factor this dependency can
/// express at `r = 8`** (`N = 2^20` derives; `N = 2^21` is
/// refused). The reference's shipped `n: 32768` sits far inside
/// the ceiling, so the specified parameter set is feasible and the
/// envelope needed no change.
///
/// The ceiling is a property of the DEPENDENCY, not of the
/// format, so a host that widened its allow-list would find
/// values above it refused with a typed
/// [AisetVaultFailureKind.envelopeShape] rather than an
/// `ArgumentError` from inside the KDF.
int aisetVaultScryptCeiling(int r) => 0x7fffffff ~/ 128 ~/ r;

