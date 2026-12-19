// P6b-VEC-GCM — the shipped AEAD against published AES-256-GCM
// known-answer cases.
//
// NOT a golden file: every expected ciphertext and tag in
// `vectors/standard_vectors.dart` was parsed from the fetched
// public test file and re-computed by Node/OpenSSL before the
// file was written (the generator aborts on any disagreement, and on a
// tag that is not 128 bits or a ciphertext whose length
// does not match its plaintext).
//
// The cases drive [AisetVaultCipher], which is the
// SAME object `AisetVaultCodec` seals and opens with — the cipher
// is a public seam precisely so that a known-answer test
// exercises production code instead of a copy of it.
//
// Cases:
//   GC01..GC04 (one case per vector, plus GC04) the
//            published ciphertext, tag and plaintext are reproduced
//            by the production cipher, the payload layout is
//            `ciphertext || tag`, and the set really includes both
//            edge widths (an empty plaintext, a non-empty AAD);
//   GC05-GC07b a changed AAD, ciphertext byte, tag byte, key
//            byte or nonce is refused;
//   GC08/GC08b a payload too short to carry a tag, and a wrong key
//            or nonce width, are typed refusals rather than
//            encryption attempts;
//   GC09  the widths the format fixes, and the one place the
//            CIPHER is looser than the FORMAT (an empty
//            plaintext: GCM accepts it, the envelope
//            refuses it).
import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart';
import 'vectors/standard_vectors.dart';

void main() {
  final cipher = AisetVaultCipher.aes256Gcm();

  group('AES-256-GCM reproduces the published cases', () {
    for (final vector in aes256GcmVectors) {
      test('GC${vector.id.substring(vector.id.lastIndexOf('-') + 1)} '
          '${vector.id}: seal matches the published ciphertext and tag', () {
        final sealed = cipher.seal(
          key: unhex(vector.keyHex),
          nonce: unhex(vector.nonceHex),
          aad: unhex(vector.aadHex),
          plaintext: unhex(vector.plaintextHex),
        );

        // The payload layout is part of the envelope
        // format, so it is asserted before the content is.
        expect(sealed.length, vector.plaintextHex.length ~/ 2 + aisetVaultTagLength,
            reason: 'payload = ciphertext || tag');
        expect(
          hex(sealed.sublist(0, sealed.length - aisetVaultTagLength)),
          vector.ciphertextHex,
          reason: vector.citation,
        );
        expect(
          hex(sealed.sublist(sealed.length - aisetVaultTagLength)),
          vector.tagHex,
          reason: '${vector.citation} — the tag must be the published one',
        );
      });

      test('GC${vector.id.substring(vector.id.lastIndexOf('-') + 1)}b '
          '${vector.id}: open returns the published plaintext', () {
        final payload = unhex(vector.ciphertextHex + vector.tagHex);
        final opened = cipher.open(
          key: unhex(vector.keyHex),
          nonce: unhex(vector.nonceHex),
          aad: unhex(vector.aadHex),
          payload: payload,
        );
        expect(hex(opened), vector.plaintextHex, reason: vector.citation);
      });
    }

    test('GC04 the case set really includes both edge widths: an empty plaintext and a '
        'non-empty AAD', () {
      // A suite whose cases all had a plaintext and no AAD
      // would not notice an implementation that skipped the GHASH
      // block for absent data.
      expect(aes256GcmVectors.map((v) => v.plaintextHex.length ~/ 2), contains(0),
          reason: 'a case with an empty plaintext');
      expect(aes256GcmVectors.map((v) => v.aadHex.length ~/ 2), contains(20),
          reason: 'a case with a non-empty AAD');
      expect(
        aes256GcmVectors.every((v) => v.keyHex.length == 64),
        isTrue,
        reason: 'every case is AES-256',
      );
      expect(
        aes256GcmVectors.every((v) => v.nonceHex.length == 2 * aisetVaultNonceLength),
        isTrue,
        reason: 'every case uses the 96-bit IV the envelope stores',
      );
      expect(
        aes256GcmVectors.every((v) => v.tagHex.length == 2 * aisetVaultTagLength),
        isTrue,
        reason: 'every case carries a 128-bit tag',
      );
    });
  });

  group('the same cipher refuses a changed input', () {
    late List<int> key;
    late List<int> nonce;
    late List<int> aad;
    late List<int> plaintext;
    late List<int> sealed;

    setUp(() {
      // The 64-byte case of the published set, reused here so
      // the negative cases sit on a known-good answer.
      // The 60-byte-plaintext case with a 20-byte AAD:
      // the negative cases need a
      // NON-empty AAD, or "an AAD change
      // is refused" would be tested against an absent AAD.
      final vector = aes256GcmVectors.firstWhere(
          (v) => v.aadHex.length == 40 && v.plaintextHex.length == 120);
      key = unhex(vector.keyHex);
      nonce = unhex(vector.nonceHex);
      aad = unhex(vector.aadHex);
      plaintext = unhex(vector.plaintextHex);
      sealed = cipher.seal(key: key, nonce: nonce, aad: aad, plaintext: plaintext);
    });

    test('GC05 an AAD change is refused — this is what makes the envelope framing '
        'part of the tag', () {
      for (final edit in <List<int>>[
        [...aad, 0x21], // extended
        aad.sublist(0, aad.length - 1), // truncated
        [for (var i = 0; i < aad.length; i++) i == 0 ? aad[i] ^ 1 : aad[i]], // one bit
        const <int>[], // dropped entirely
      ]) {
        final failure = expectVaultFailure(
          () => cipher.open(key: key, nonce: nonce, aad: edit, payload: sealed),
          reason: 'aad edit of length ${edit.length}',
        );
        expect(failure.kind, AisetVaultFailureKind.integrity);
        expect(failure.code, 'VALIDATION_ERROR');
      }
    });

    test('GC06 a one-bit change of any ciphertext byte is refused', () {
      for (final index in [0, 1, plaintext.length ~/ 2, plaintext.length - 1]) {
        final tampered = List<int>.from(sealed);
        tampered[index] ^= 0x01;
        final failure = expectVaultFailure(
          () => cipher.open(key: key, nonce: nonce, aad: aad, payload: tampered),
          reason: 'ciphertext byte $index',
        );
        expect(failure.kind, AisetVaultFailureKind.integrity,
            reason: 'ciphertext byte $index');
      }
    });

    test('GC06b a one-bit change of the TAG is refused', () {
      for (final offset in [0, 7, 15]) {
        final tampered = List<int>.from(sealed);
        tampered[sealed.length - aisetVaultTagLength + offset] ^= 0x40;
        expect(
          expectVaultFailure(() => cipher.open(key: key, nonce: nonce, aad: aad, payload: tampered))
              .kind,
          AisetVaultFailureKind.integrity,
          reason: 'tag byte $offset',
        );
      }
    });

    test('GC07 a one-bit change of the KEY is refused', () {
      for (final byte in [0, 16, key.length - 1]) {
        final wrong = List<int>.from(key);
        wrong[byte] ^= 0x80;
        expect(
          expectVaultFailure(() => cipher.open(key: wrong, nonce: nonce, aad: aad, payload: sealed))
              .kind,
          AisetVaultFailureKind.integrity,
          reason: 'key byte $byte',
        );
      }
    });

    test('GC07b a changed NONCE is refused, and the refusal never returns '
        'plaintext', () {
      final wrongNonce = List<int>.from(nonce);
      wrongNonce[0] ^= 0x01;
      final failure =
          expectVaultFailure(() => cipher.open(key: key, nonce: wrongNonce, aad: aad, payload: sealed));
      expect(failure.kind, AisetVaultFailureKind.integrity);
      expect('${failure.detail}', isNot(contains(hex(plaintext).substring(0, 16))),
          reason: 'a refusal never carries content');
    });

    test('GC08 a payload too short to carry a tag is refused as an integrity failure, '
        'and no library exception escapes', () {
      for (final length in [0, 1, aisetVaultTagLength - 1]) {
        final failure = expectVaultFailure(
          () => cipher.open(key: key, nonce: nonce, aad: aad, payload: List<int>.filled(length, 7)),
          reason: 'payload of $length bytes',
        );
        expect(failure.kind, AisetVaultFailureKind.integrity, reason: 'payload of $length');
        expect(failure.detail, contains('$length bytes'), reason: 'payload of $length');
      }
    });

    test('GC08b a wrong key or nonce WIDTH is a shape refusal, not an '
        'encryption attempt', () {
      // AES-256 needs 32 bytes and the format needs a
      // 12-byte IV. Truncating either would silently
      // change the cipher, so the seam refuses instead.
      for (final width in [16, 24, 31, 33]) {
        final failure = expectVaultFailure(
          () => cipher.seal(
              key: List<int>.filled(width, 1), nonce: nonce, aad: aad, plaintext: plaintext),
          reason: 'key width $width',
        );
        expect(failure.kind, AisetVaultFailureKind.envelopeShape);
        expect(failure.detail, contains('derived key'), reason: 'key width $width');
      }
      for (final width in [0, 8, 11, 13]) {
        expect(
          expectVaultFailure(
            () => cipher.seal(key: key, nonce: List<int>.filled(width, 1), aad: aad, plaintext: plaintext),
            reason: 'nonce width $width',
          ).detail,
          contains('nonce'),
        );
      }
    });

    test('GC09 the widths the vectors exercise are the widths the envelope '
        'format fixes', () {
      expect(aisetVaultKeyLength, 32);
      expect(aisetVaultNonceLength, 12);
      expect(aisetVaultTagLength, 16);
      // The tag is appended, so the shortest
      // payload the CIPHER can produce is one tag. The
      // FORMAT refuses that (an envelope with no ciphertext
      // is indistinguishable from a truncated one) — see I05 in
      // `integrity_test.dart`. Stating both here keeps the two
      // layers' policies from being confused for one another.
      final empty = cipher.seal(key: key, nonce: nonce, aad: aad, plaintext: const []);
      expect(empty, hasLength(aisetVaultTagLength));
      expect(
        hex(cipher.open(key: key, nonce: nonce, aad: aad, payload: empty)),
        isEmpty,
        reason: 'GCM itself accepts an empty plaintext',
      );
    });
  });
}
