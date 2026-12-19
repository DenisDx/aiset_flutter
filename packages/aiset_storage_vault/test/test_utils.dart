// The test doubles of the vault codec: an enumerable
// randomness source, a counting KDF seam and a counting cipher
// seam, plus the shared key and envelope-editing helpers.
//
// Nothing here is exported from the package. A
// deterministic randomness source is a TEST fixture: putting
// it in the shipped library would offer a host a
// convenient way to reuse a nonce, which is the one failure
// this codec cannot detect after the fact.
import 'dart:async';
import 'dart:typed_data';

import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart' show fail;

/// A scripted salt/nonce source: the values to
/// hand out in order, one pair per encode.
class ScriptedRandom implements AisetVaultRandom {
  ScriptedRandom(this.rounds);

  final List<(List<int>, List<int>)> rounds;
  int _index = 0;

  /// How many draws of each kind have happened.
  int calls = 0;

  @override
  List<int> nextSalt() {
    calls++;
    return rounds[_index].$1;
  }

  @override
  List<int> nextNonce() {
    // The nonce follows the salt within one
    // encode, so the round advances here.
    final round = rounds[_index];
    if (_index < rounds.length - 1) {
      _index++;
    }
    return round.$2;
  }

  /// A source that repeats one pair: the
  /// "hard-coded salt/nonce" implementation a round-trip-only
  /// suite would accept.
  factory ScriptedRandom.repeating(List<int> salt, List<int> nonce) =>
      ScriptedRandom([(salt, nonce)]);
}

/// A source that returns the wrong WIDTH, so the codec's
/// refusal of a host that breaks the seam contract is observable.
class WrongWidthRandom implements AisetVaultRandom {
  WrongWidthRandom({this.saltWidth = aisetVaultSaltLength, this.nonceWidth = aisetVaultNonceLength});

  final int saltWidth;
  final int nonceWidth;

  @override
  List<int> nextSalt() => List<int>.filled(saltWidth, 5);

  @override
  List<int> nextNonce() => List<int>.filled(nonceWidth, 6);
}

/// The failing source: proves the codec refuses
/// rather than inventing randomness.
class ThrowingRandom implements AisetVaultRandom {
  @override
  List<int> nextSalt() => throw StateError('no entropy');

  @override
  List<int> nextNonce() => throw StateError('no entropy');
}

/// A KDF seam that counts calls and delegates, or refuses.
class CountingDerivator implements AisetVaultKeyDerivator {
  CountingDerivator({this.inner, this.throwing});

  /// The real derivator, when this one should still derive.
  final AisetVaultKeyDerivator? inner;

  /// An optional failure to raise instead of deriving: a
  /// cheap stand-in for a slow KDF in a refusal test.
  final Object? throwing;

  /// Every (cost triple, salt) pair this seam was asked to derive.
  final List<(AisetVaultKdfParams, String)> derives = [];

  @override
  List<int> derive({
    required List<int> hostKey,
    required AisetVaultKdfParams params,
    required List<int> salt,
  }) {
    derives.add((params, String.fromCharCodes(salt)));
    if (throwing != null) {
      throw throwing!;
    }
    return (inner ?? AisetVaultKeyDerivator.scrypt()).derive(
      hostKey: hostKey,
      params: params,
      salt: salt,
    );
  }

  /// How many derivations reached the KDF.
  int get deriveCount => derives.length;
}

/// A cipher seam that records the exact AAD each
/// call was sealed or opened under.
class RecordingCipher implements AisetVaultCipher {
  RecordingCipher({this.inner});

  final AisetVaultCipher? inner;

  /// The AAD of every seal/open that reached the cipher.
  final List<String> aads = [];

  /// How many seals and opens reached the cipher.
  int seals = 0;
  int opens = 0;

  AisetVaultCipher get _real => inner ?? AisetVaultCipher.aes256Gcm();

  @override
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
  }) {
    seals++;
    aads.add(String.fromCharCodes(aad));
    return _real.seal(key: key, nonce: nonce, aad: aad, plaintext: plaintext);
  }

  @override
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> payload,
  }) {
    opens++;
    aads.add(String.fromCharCodes(aad));
    return _real.open(key: key, nonce: nonce, aad: aad, payload: payload);
  }
}

/// The three test cost triples, chosen so the shipped
/// default appears exactly once in the whole suite.
const AisetVaultKdfParams cheapKdf = AisetVaultKdfParams(n: 16, r: 1, p: 1);

/// A host key of the right width, spelled as text
/// so a leak scan can find it in a failure message.
const String secretPassphrase = 'correct horse battery staple';

/// The key request a test uses when it wants a key.
FutureOr<List<int>?> availableKey(AisetVaultKeyChallenge challenge) =>
    secretPassphrase.codeUnits;

/// A key request that answers "no key".
FutureOr<List<int>?> noKey(AisetVaultKeyChallenge challenge) => null;

/// A codec configured for the suite: the cheap cost triple, so a
/// suite of this size finishes in seconds rather than
/// minutes.
AisetVaultCodec testCodec({
  AisetVaultRandom? random,
  AisetVaultKeyDerivator? derivator,
  AisetVaultCipher? cipher,
  AisetVaultKdfAllowList? allowList,
  int? maxEnvelopeTextBytes = AisetVaultCodec.defaultMaxEnvelopeTextBytes,
  AisetVaultKdfParams kdf = cheapKdf,
}) =>
    AisetVaultCodec(
      kdf: kdf,
      allowList: allowList ??
          AisetVaultKdfAllowList({kdf, AisetVaultKdfParams.referenceDefault}),
      random: random,
      derivator: derivator,
      cipher: cipher,
      maxEnvelopeTextBytes: maxEnvelopeTextBytes,
    );

/// Replaces the value of one envelope field, leaving the rest of the
/// text byte-identical.
///
/// The edits a shape or integrity test needs are TEXTUAL — a
/// different number, a different id, a resized base64 field — so this
/// works on the stored text rather than on a parsed document: that is
/// exactly what a hostile or corrupt peer produces.
///
/// [within] restricts the edit to the object nested under the named
/// key. Without it, `replaceField(text, 'id', …)` would always hit
/// `kdf.id`, because it is the first `id` in the
/// text — a wrong-scope edit that would silently test
/// one field while claiming to test another.
String replaceField(String envelope, String field, String replacement, {String? within}) {
  final scope = _scopeOf(envelope, within);
  final pattern = RegExp('("$field":)(?:"[^"]*"|[^,}]+)');
  final match = pattern.firstMatch(scope.text);
  if (match == null) {
    throw ArgumentError.value(field, 'field', 'not present in the envelope');
  }
  return envelope.replaceRange(scope.start + match.start, scope.start + match.end,
      '${match.group(1)}$replacement');
}

/// A region of [envelope]: the whole text, or the object under
/// [within].
({int start, String text}) _scopeOf(String envelope, String? within) {
  if (within == null) {
    return (start: 0, text: envelope);
  }
  final open = envelope.indexOf('"$within":{');
  if (open < 0) {
    throw ArgumentError.value(within, 'within', 'no such block in the envelope');
  }
  final brace = open + within.length + 3; // the `{` that opens the block
  var depth = 0;
  for (var i = brace; i < envelope.length; i++) {
    if (envelope[i] == '{') {
      depth++;
    } else if (envelope[i] == '}') {
      depth--;
      if (depth == 0) {
        return (start: brace, text: envelope.substring(brace, i + 1));
      }
    }
  }
  throw ArgumentError.value(within, 'within', 'unbalanced block');
}


/// The decoded value of [field] as text.
String textField(String envelope, String field) {
  final match = RegExp('"$field":"([^"]*)"').firstMatch(envelope);
  if (match == null) {
    throw ArgumentError.value(field, 'field', 'not present in the envelope');
  }
  return match.group(1)!;
}

/// The decoded value of the numeric field [field].
int numberField(String envelope, String field) =>
    int.parse(RegExp('"$field":(\\d+)').firstMatch(envelope)!.group(1)!);

/// The canonical base64 of [bytes], for building edits.
String b64(List<int> bytes) => encodeVaultBase64(bytes);

/// Lowercase hex of [bytes].
String hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

/// The bytes of lowercase [text].
List<int> unhex(String text) => [
      for (var i = 0; i < text.length; i += 2) int.parse(text.substring(i, i + 2), radix: 16),
    ];

/// Runs [body] and returns the [AisetVaultFailure] it
/// threw, failing the test if it threw anything else or nothing.
AisetVaultFailure expectVaultFailure(void Function() body, {String? reason}) {
  try {
    body();
  } on AisetVaultFailure catch (failure) {
    return failure;
  }
  fail('expected an AisetVaultFailure${reason == null ? '' : ' ($reason)'}');
}

/// The async form of [expectVaultFailure].
Future<AisetVaultFailure> expectVaultFailureAsync(
  Future<void> Function() body, {
  String? reason,
}) async {
  try {
    await body();
  } on AisetVaultFailure catch (failure) {
    return failure;
  }
  fail('expected an AisetVaultFailure${reason == null ? '' : ' ($reason)'}');
}
