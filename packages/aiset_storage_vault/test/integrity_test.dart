// P6b-INTEGRITY — tampering detection, wrong key, and SEC-01
// (a vault refusal never carries content).
//
// The AAD framing contract itself is pinned in
// `aad_framing_test.dart`; the published-standard
// conformance of scrypt and AES-256-GCM in the two
// `*_vectors_test.dart` files. This file is the
// behaviour of the codec when its input is hostile or wrong.
//
// Cases:
//   R01-R07  round trip and its properties, including the NON-REUSE
//            pin that a round-trip-only suite cannot see;
//   K01-K06  the key seam: "no key" vs "wrong key" vs "host threw";
//   I01-I12  tampering: every authenticated field, every
//            framing-bearing shape change, and a
//            KDF-cost downgrade;
//   N01-N04  SEC-01: no failure path
//            carries plaintext, key, or stored content.
import 'dart:async';
import 'dart:typed_data';

import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart';

void main() {
  group('round-trip properties', () {
    test('R01 plaintext round-trips byte-exactly: comments, unicode, '
        'placeholder syntax, whitespace', () async {
      final codec = testCodec();
      final sources = [
        '{a: 1}',
        '// leading\n{a: 1, /* inline */ b: "two"}\n// trailing',
        '{"emoji":"x","cyrillic":"настройки"}',
        '  {a: 1}  \n\n',
        '{"tpl": "before \${VAR} after"}',
        '{"nested":{"deep":{"deeper":[1,2,3]}}}',
      ];
      for (final source in sources) {
        final envelope = await codec.encode(source, key: availableKey);
        expect(await codec.decode(envelope, key: availableKey), source,
            reason: 'source preservation must be byte-exact');
      }
    });

    test('R02 two encodes of the SAME plaintext under the SAME key differ in the '
        'stored text: salt, nonce and payload all move', () async {
      // The non-reuse requirement, and the reason a
      // round-trip-only suite would not catch a hard-coded
      // salt: such an implementation round-trips perfectly.
      final codec = testCodec(); // CSPRNG default, not a scripted source
      final first = await codec.encode('{a: 1}', key: availableKey);
      final second = await codec.encode('{a: 1}', key: availableKey);
      expect(first, isNot(second));
      expect(textField(first, 'salt'), isNot(textField(second, 'salt')),
          reason: 'a fresh salt per encode');
      expect(textField(first, 'nonce'), isNot(textField(second, 'nonce')),
          reason: 'a fresh nonce per encode');
      expect(textField(first, 'ciphertext'), isNot(textField(second, 'ciphertext')),
          reason: 'different key AND different nonce');
      expect(await codec.decode(first, key: availableKey), '{a: 1}');
      expect(await codec.decode(second, key: availableKey), '{a: 1}');
    });

    test('R02b a scripted repeating salt and nonce is exactly the implementation '
        'R02 must reject, and it DOES round-trip: which is why R02 exists', () async {
      // This is the test that proves R02 is load-bearing.
      // A codec that hard-coded its randomness would pass every
      // round-trip test in this file and still be
      // catastrophically broken.
      final codec = testCodec(
        random: ScriptedRandom.repeating(
            List<int>.filled(aisetVaultSaltLength, 7),
            List<int>.filled(aisetVaultNonceLength, 9)),
      );
      final first = await codec.encode('{a: 1}', key: availableKey);
      final second = await codec.encode('{a: 1}', key: availableKey);
      expect(first, second, reason: 'a pinned salt+nonce reproduces the text');
      expect(await codec.decode(first, key: availableKey), '{a: 1}');
      expect(await codec.decode(second, key: availableKey), '{a: 1}');
    });

    test('R03 the same salt and nonce reproduce identical text: the difference in '
        'R02 is the randomness and nothing else', () async {
      Future<String> once() => testCodec(
        random: ScriptedRandom.repeating(List<int>.filled(16, 7), List<int>.filled(12, 11)),
      ).encode('{a: 1}', key: availableKey);
      expect(await once(), await once());
    });

    test('R04 eight encodes of one document yield eight distinct texts of the same '
        'length: revision over stored text moves every write', () async {
      // Half 2's decorator computes a revision over the stored text,
      // so the vault must produce a different revision per write
      // even when the document is unchanged.
      final codec = testCodec();
      final texts = [
        for (var i = 0; i < 8; i++) await codec.encode('{a: 1}', key: availableKey),
      ];
      expect(texts.toSet().length, texts.length);
      expect(texts.map((t) => t.length).toSet(), hasLength(1),
          reason: 'the framing width is fixed; only random content varies');
    });

    test('R05 with a PINNED nonce, one changed plaintext byte changes exactly one '
        'ciphertext byte and the whole tag: which is why the nonce must be fresh',
        () async {
      // AES-GCM encrypts with a CTR keystream, so a fixed
      // (key, nonce) pair makes the ciphertext an XOR of the
      // plaintext with a constant stream. The consequences,
      // all of them true of the shipped shape:
      //
      // * one changed byte moves exactly one ciphertext byte
      //   (so a stored-diff attacker CAN localise an edit — which is
      //   why the tag, not the ciphertext, is the integrity
      //   boundary);
      // * the tag moves completely, so the edit
      //   cannot pass;
      // * and if the nonce were ever reused in anger, two ciphertexts
      //   would XOR to the XOR of their plaintexts — the reason
      //   R02/R03 exist.
      final codec = testCodec(
        random: ScriptedRandom.repeating(
            List<int>.filled(aisetVaultSaltLength, 4),
            List<int>.filled(aisetVaultNonceLength, 9)),
      );
      final first = decodeVaultBase64(
          textField(await codec.encode('{"a":1}', key: availableKey), 'ciphertext'))!;
      final second = decodeVaultBase64(
          textField(await codec.encode('{"a":2}', key: availableKey), 'ciphertext'))!;
      expect(first.length, second.length);

      final ctLength = first.length - aisetVaultTagLength;
      final movedInBody = <int>[
        for (var i = 0; i < ctLength; i++)
          if (first[i] != second[i]) i,
      ];
      expect(movedInBody, [5], reason: 'one plaintext byte moved, one '
          'ciphertext byte moved: the keystream was reused');

      final movedInTag = <int>[
        for (var i = ctLength; i < first.length; i++)
          if (first[i] != second[i]) i,
      ];
      expect(movedInTag.length, greaterThan(aisetVaultTagLength ~/ 2),
          reason: 'the tag moved essentially completely');

      // The honest consequence of a PINNED nonce: B's payload
      // swapped into A's envelope OPENS, and yields B's plaintext.
      // That is precisely the attack a fresh nonce forecloses, so this
      // assertion is pinned in the direction reality goes — and R02 is
      // the case that says the shipped codec never pins a nonce.
      final original = await codec.encode('{"a":1}', key: availableKey);
      final swapped = replaceField(original, 'ciphertext', '"${b64(second)}"');
      expect(await codec.decode(swapped, key: availableKey), '{"a":2}',
          reason: 'a reused nonce makes an old ciphertext replayable');
      // And with the CSPRNG default the same swap
      // is refused, because the nonces differ.
      final fresh = testCodec();
      final x = await fresh.encode('{"a":1}', key: availableKey);
      final y = await fresh.encode('{"a":2}', key: availableKey);
      final refused = await expectVaultFailureAsync(
          () => fresh.decode(replaceField(x, 'ciphertext', '"${textField(y, 'ciphertext')}"'),
              key: availableKey));
      expect(refused.kind, AisetVaultFailureKind.integrity,
          reason: 'fresh nonces are what make the swap fail');
    });

    test('R06 a large document round-trips', () async {
      final codec = testCodec();
      final big = '{"data":"${List.filled(4096, 'z').join()}"}';
      final envelope = await codec.encode(big, key: availableKey);
      expect(await codec.decode(envelope, key: availableKey), big);
    });

    test('R07b a randomness source that returns a wrong-width salt or nonce is '
        'refused, never padded or truncated to fit', () async {
      // The seam's contract is a promise the HOST
      // makes, and the codec must hold it to the letter:
      // a 15-byte salt would produce an envelope whose
      // framing, width and stored text all
      // disagree with the format, and a 16-byte nonce
      // would silently move the cipher off the 96-bit
      // shape this package documents.
      for (final width in [0, 15, 17, 32]) {
        final codec = testCodec(random: WrongWidthRandom(saltWidth: width));
        final failure =
            await expectVaultFailureAsync(() => codec.encode('{a: 1}', key: availableKey),
                reason: 'salt of $width bytes');
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: 'salt $width');
        expect(failure.detail, contains('salt'), reason: 'salt $width');
      }
      // The positive control: the CORRECT width is accepted,
      // so the refusals above are the width check and
      // not a broken fixture.
      final good = testCodec(random: WrongWidthRandom());
      expect(await good.decode(await good.encode('{a: 1}', key: availableKey), key: availableKey),
          '{a: 1}');
      for (final width in [8, 11, 13, 16]) {
        final codec = testCodec(random: WrongWidthRandom(nonceWidth: width));
        final failure =
            await expectVaultFailureAsync(() => codec.encode('{a: 1}', key: availableKey),
                reason: 'nonce of $width bytes');
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: 'nonce $width');
        expect(failure.detail, contains('nonce'), reason: 'nonce $width');
      }
    });

    test('R07 an empty plaintext is refused on write: the store must not hold an '
        'envelope indistinguishable from a truncated one', () async {
      final codec = testCodec();
      final failure = await expectVaultFailureAsync(() => codec.encode('', key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('empty'));
    });
  });

  group('the key seam', () {
    test('K01 a null answer is keyUnavailable, distinguishable from an integrity failure '
        'and from absence', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final failure = await expectVaultFailureAsync(() => codec.decode(envelope, key: noKey));
      expect(failure.kind, AisetVaultFailureKind.keyUnavailable);
      expect(failure.code, 'STORAGE_ERROR', reason: 'a missing credential is not a bad document');
      expect(failure.code, isNot('NOT_FOUND'), reason: 'absence is a different answer');
    });

    test('K02 a wrong key is integrity, NOT keyUnavailable and NOT absence', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final failure = await expectVaultFailureAsync(
        () => codec.decode(envelope, key: (c) => 'wrong passphrase'.codeUnits),
      );
      expect(failure.kind, AisetVaultFailureKind.integrity);
      expect(failure.code, 'VALIDATION_ERROR');
      expect(failure.code, isNot('NOT_FOUND'),
          reason: 'a stored-but-unopenable document is not absent');
      expect(failure.code, isNot('STORAGE_ERROR'),
          reason: 'the store answered; the document did not authenticate');
    });

    test('K03 one bit of the host key is enough: the derived key differs in most '
        'bytes and the envelope refuses', () async {
      final salt = Uint8List.fromList(List<int>.filled(16, 4));
      final base = aisetVaultScrypt(
        password: secretPassphrase.codeUnits,
        salt: salt,
        params: cheapKdf,
      );
      final near = secretPassphrase.codeUnits.toList();
      near[near.length - 1] ^= 1;
      final nearKey = aisetVaultScrypt(password: near, salt: salt, params: cheapKdf);
      expect(base, hasLength(aisetVaultKeyLength));
      final differing = <int>[
        for (var i = 0; i < base.length; i++)
          if (base[i] != nearKey[i]) i,
      ];
      expect(differing.length, greaterThan(base.length * 3 ~/ 4),
          reason: 'one bit in, and most of the key is different');

      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      await expectVaultFailureAsync(() => codec.decode(envelope, key: (c) => near))
          .then((f) => expect(f.kind, AisetVaultFailureKind.integrity));
    });

    test('K04 a codec holds no key material in any field: three operations ask the '
        'host three times', () async {
      // The observable form of zero credential ownership:
      // if the derived or host key were memoized, a later
      // operation would not need the callback.
      final codec = testCodec();
      var asks = 0;
      FutureOr<List<int>?> counting(AisetVaultKeyChallenge c) {
        asks++;
        return availableKey(c);
      }

      final first = await codec.encode('{a: 1}', key: counting);
      await codec.encode('{a: 2}', key: counting);
      await codec.decode(first, key: counting);
      expect(asks, 3);
    });

    test('K05 the challenge carries envelope metadata only and is safe to print',
        () async {
      final codec = testCodec();
      final seen = <AisetVaultKeyChallenge>[];
      const plaintext = '{"secret":"hunter2"}';
      await codec.encode(plaintext, key: (c) {
        seen.add(c);
        return availableKey(c);
      });
      expect(seen.single.purpose, AisetVaultKeyPurpose.encode);
      expect(seen.single.kdf, cheapKdf);
      expect(seen.single.salt, hasLength(aisetVaultSaltLength));
      expect(seen.single.toString(), isNot(contains('hunter2')));
      expect(seen.single.toString(), isNot(contains(secretPassphrase)));
    });

    test('K06 a host callback that throws is wrapped, typed, and does not echo '
        'the host exception message', () async {
      final codec = testCodec();
      final failure = await expectVaultFailureAsync(
        () => codec.encode('{a: 1}', key: (c) => throw StateError('keychain locked')),
      );
      expect(failure.kind, AisetVaultFailureKind.keyUnavailable);
      expect(failure.detail, contains('StateError'));
      expect(failure.causeType, 'StateError');
      expect(failure.toString(), isNot(contains('keychain locked')));
    });
  });

  group('tampering is detected, per authenticated field', () {
    late AisetVaultCodec codec;
    late String envelope;
    late String marker;

    setUp(() async {
      codec = testCodec();
      marker = '{"marker":"original-content"}';
      envelope = await codec.encode(marker, key: availableKey);
    });

    /// Asserts that [text] refuses to open, and never yields
    /// [marker] or a mutated form of it.
    Future<void> expectIntegrity(String label, String text, {String? code}) async {
      final failure = await expectVaultFailureAsync(
        () => codec.decode(text, key: availableKey),
        reason: label,
      );
      expect(failure.kind, AisetVaultFailureKind.integrity, reason: label);
      if (code != null) {
        expect(failure.code, code, reason: label);
      }
    }

    test('I00 the edit helper is scoped, so a wrong-scope tamper '
        'cannot masquerade as a right-scope one', () {
      // `id` occurs TWICE in an envelope. An unscoped
      // replacement always hits `kdf.id`, and an
      // assertion about `cipher.id` would then be a
      // true statement about a different field — the exact
      // failure mode this family is meant to rule out.
      const sample = '{"format":"aiset_vault_v1","kdf":{"id":"scrypt","n":1,'
          '"r":1,"p":1,"salt":"AAAAAAAAAAAAAAAAAAAAAA=="},'
          '"cipher":{"id":"aes-256-gcm","nonce":"AAAAAAAAAAAAAAAA",'
          '"ciphertext":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}}';
      // The scoped edit changes ONE block and leaves the other
      // exactly as it was — which is the whole point of
      // scoping: a tamper that touches two fields tests
      // two things at once and localises nothing.
      expect(replaceField(sample, 'id', '"x"', within: 'kdf'), contains('"kdf":{"id":"x"'));
      expect(replaceField(sample, 'id', '"x"', within: 'kdf'), contains('"cipher":{"id":"aes-256-gcm"'));
      expect(replaceField(sample, 'id', '"x"', within: 'cipher'), contains('"cipher":{"id":"x"'));
      expect(replaceField(sample, 'id', '"x"', within: 'cipher'), contains('"kdf":{"id":"scrypt"'));
      // And the unscoped form really does hit kdf first,
      // which is the bug the `within` parameter exists to avoid.
      expect(replaceField(sample, 'id', '"x"'), contains('"kdf":{"id":"x"'));
    });

    test('I01 one bit of the ciphertext', () async {
      final payload = decodeVaultBase64(textField(envelope, 'ciphertext'))!;
      payload[4] ^= 0x01;
      await expectIntegrity(
        'ct bit',
        replaceField(envelope, 'ciphertext', '"${b64(payload)}"'),
      );
    });

    test('I02 one bit of the tag', () async {
      final payload = decodeVaultBase64(textField(envelope, 'ciphertext'))!;
      payload[payload.length - 1] ^= 0x80;
      await expectIntegrity(
        'tag bit',
        replaceField(envelope, 'ciphertext', '"${b64(payload)}"'),
      );
    });

    test('I03 the ciphertext is extended by one block', () async {
      final payload = decodeVaultBase64(textField(envelope, 'ciphertext'))!;
      final longer = Uint8List.fromList([...payload, ...List<int>.filled(16, 0xAB)]);
      await expectIntegrity('ct longer', replaceField(envelope, 'ciphertext', '"${b64(longer)}"'));
    });

    test('I04 the ciphertext is truncated by one byte', () async {
      final payload = decodeVaultBase64(textField(envelope, 'ciphertext'))!;
      await expectIntegrity(
        'ct shorter',
        replaceField(envelope, 'ciphertext', '"${b64(payload.sublist(0, payload.length - 1))}"'),
      );
    });

    test('I05 the payload is exactly one tag: a zero-length plaintext '
        'cannot round-trip because the format refuses to store one', () async {
      // The envelope format has NO empty-ciphertext
      // case: the shape check refuses a payload of
      // `aisetVaultTagLength` bytes or fewer. That is stricter
      // than GCM itself (GCM accepts an empty plaintext,
      // and the cipher seam implements GCM faithfully — see
      // V01/V04 in the vectors file). The strictness
      // is a FORMAT policy, and it exists because a
      // storage port cannot distinguish "document is
      // empty" from "envelope lost its body".
      final tagOnly = b64(Uint8List(aisetVaultTagLength));
      final failure = await expectVaultFailureAsync(
        () => codec.decode(replaceField(envelope, 'ciphertext', '"$tagOnly"'), key: availableKey),
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape,
          reason: 'the format has no empty-payload case');
      expect(failure.detail, contains('cipher.ciphertext'));
    });

    test('I06 the nonce is replaced by a different random one', () async {
      await expectIntegrity(
        'nonce swap',
        replaceField(envelope, 'nonce', '"${b64(Uint8List.fromList(List<int>.generate(12, (i) => i + 1)))}"'),
      );
    });

    test('I07 the salt is replaced: the tag check fails because a different key is '
        'derived AND the framing moved', () async {
      await expectIntegrity(
        'salt swap',
        replaceField(envelope, 'salt', '"${b64(Uint8List.fromList(List<int>.filled(16, 99)))}"'),
      );
    });

    test('I08 the format id is rewritten inside a still-parseable envelope', () async {
      // A format change cannot be tested by editing the
      // `format` field, because the shape check refuses an
      // unknown format before the tag is reached. That
      // refusal IS the security property for
      // this case, so it is pinned here under its real name.
      final failure = await expectVaultFailureAsync(
        () => codec.decode(replaceField(envelope, 'format', '"aiset_vault_v0"'), key: availableKey),
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('format'));
    });

    test('I09 the cipher id is renamed to a weaker one, inside the cipher block',
        () async {
      // The edit is SCOPED. `id` appears twice in an
      // envelope, and an unscoped edit would silently hit
      // `kdf.id` while claiming to test `cipher.id`.
      final failure = await expectVaultFailureAsync(
        () => codec.decode(
            replaceField(envelope, 'id', '"aes-128-cbc"', within: 'cipher'), key: availableKey),
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('cipher.id'));
    });

    test('I10 the kdf id is renamed, inside the kdf block', () async {
      final failure = await expectVaultFailureAsync(
        () => codec.decode(
            replaceField(envelope, 'id', '"pbkdf2"', within: 'kdf'), key: availableKey),
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('kdf.id'));
    });

    test('I10b an unknown salt/nonce width is refused as that field, '
        'not as a base64 error', () async {
      // A 12-byte salt is valid base64 of the wrong width;
      // the detail must name the field so a host can tell
      // "your envelope is corrupt" from "your envelope is hostile".
      for (final (field, width, block) in [
        ('salt', 12, 'kdf'),
        ('salt', 32, 'kdf'),
        ('nonce', 8, 'cipher'),
        ('nonce', 16, 'cipher'),
      ]) {
        final tampered = replaceField(envelope, field, '"${b64(Uint8List(width))}"', within: block);
        final failure = await expectVaultFailureAsync(
            () => codec.decode(tampered, key: availableKey), reason: '$field width $width');
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: '$field $width');
        expect(failure.detail, contains('$block.$field'), reason: '$field $width');
      }
    });

    test('I11 a KDF-cost downgrade to a cheaper allowed triple is detected by the tag, '
        'not by the allow-list', () async {
      // This is the case the AAD's coverage of n/r/p earns.
      // An attacker who can rewrite stored text
      // could make a future unlock cheaper (and so weaker against
      // an offline search) by lowering N; if the framing did not
      // cover the cost, the document would open happily at the
      // reduced cost and nobody would notice.
      final cheapCost = const AisetVaultKdfParams(n: 16, r: 1, p: 1);
      final expensiveCost = const AisetVaultKdfParams(n: 64, r: 1, p: 1);
      final writer = testCodec(
        kdf: expensiveCost,
        allowList: AisetVaultKdfAllowList({cheapCost, expensiveCost}),
      );
      final sealed = await writer.encode(marker, key: availableKey);
      expect(numberField(sealed, 'n'), expensiveCost.n);

      // The attacker lowers N, leaving everything else intact.
      final downgraded = replaceField(sealed, 'n', '${cheapCost.n}');
      final failure = await expectVaultFailureAsync(
        () => writer.decode(downgraded, key: availableKey),
        reason: 'a cheaper cost must not open the same ciphertext',
      );
      expect(failure.kind, AisetVaultFailureKind.integrity,
          reason: 'the allow-list accepted both, so the tag is what refused');
      expect(numberField(downgraded, 'n'), cheapCost.n,
          reason: 'the downgrade is inside the allow-list on purpose');
    });

    test('I12 two envelopes of one document cannot be swapped field by field',
        () async {
      // Taking the payload of envelope B and the salt/nonce of
      // envelope A must fail, because the framing
      // covers A's salt and nonce and B's payload was
      // sealed under B's.
      final a = await codec.encode(marker, key: availableKey);
      final b = await codec.encode(marker, key: availableKey);
      expect(a, isNot(b));
      final hybrid = replaceField(
        replaceField(a, 'ciphertext', '"${textField(b, 'ciphertext')}"'),
        'nonce',
        '"${textField(b, 'nonce')}"',
      );
      await expectIntegrity('hybrid', hybrid);
    });
  });

  group('SEC-01 over the vault: a refusal never carries content', () {
    test('N01 every failure path yields a message, detail and envelope free of the '
        'plaintext, the passphrase and the stored payload', () async {
      final codec = testCodec();
      const plaintext = '{"password":"S3cr3t-Plaintext-Marker"}';
      final envelope = await codec.encode(plaintext, key: availableKey);
      final payload = textField(envelope, 'ciphertext');

      Future<void> check(String label, Future<void> Function() body) async {
        try {
          await body();
          fail('$label: expected a refusal');
        } on AisetVaultFailure catch (failure) {
          final printed = '$failure ${failure.toEnvelope()}';
          expect(printed, isNot(contains('S3cr3t-Plaintext-Marker')), reason: label);
          expect(printed, isNot(contains('password')), reason: label);
          expect(printed, isNot(contains(plaintext)), reason: label);
          expect(printed, isNot(contains(secretPassphrase)), reason: label);
          expect(printed, isNot(contains(payload.substring(0, 24))), reason: label);
          expect(printed, isNot(contains(textField(envelope, 'salt'))), reason: label);
          expect(printed, isNot(contains(textField(envelope, 'nonce'))), reason: label);
        }
      }

      await check('wrong key', () => codec.decode(envelope, key: (c) => 'nope'.codeUnits));
      await check('tampered ct',
          () => codec.decode(
              replaceField(envelope, 'ciphertext', '"${List.filled(payload.length, 'A').join()}"'),
              key: availableKey));
      await check('bad format', () => codec.decode('{"format":"nope"}', key: availableKey));
      await check('huge cost', () => codec.decode(replaceField(envelope, 'n', '2147483648'), key: availableKey));
      await check('no key', () => codec.decode(envelope, key: noKey));
      await check('empty plaintext', () => codec.encode('', key: availableKey));
      await check('oversized read', () => testCodec(maxEnvelopeTextBytes: 64).decode(envelope, key: availableKey));
      await check('oversized write', () => testCodec(maxEnvelopeTextBytes: 128).encode(padded('a', 'x', 512), key: availableKey));
      await check('unparseable', () => codec.decode('{', key: availableKey));
    });

    test('N02 a refused decode returns NOTHING: no partial plaintext, no '
        'plaintext-shaped result', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{"top":"secret-value"}', key: availableKey);
      final payload = textField(envelope, 'ciphertext');
      final broken = replaceField(envelope, 'ciphertext',
          '"${payload.substring(0, payload.length - 4)}AAAA"');
      String? completed;
      try {
        completed = await codec.decode(broken, key: availableKey);
      } on AisetVaultFailure {
        completed = null; // the refusal is the whole answer
      }
      expect(completed, isNull, reason: 'a refused decode returns no plaintext at all');
    });

    test('N03 the codec throws ONLY AisetVaultFailure: no raw library, core or '
        'dart:convert exception escapes', () async {
      final codec = testCodec();
      final cases = <Future<void> Function()>[
        () => codec.decode('not json5 at all', key: availableKey),
        () => codec.decode('{', key: availableKey),
        () => codec.decode('{"a":[1,', key: availableKey),
        () => codec.decode('null', key: availableKey),
        () => codec.decode('"just a string"', key: availableKey),
        () => codec.decode('{"format":123}', key: availableKey),
        () => codec.decode('', key: availableKey),
        () => codec.encode('', key: availableKey),
        () => codec.decode('{"kdf":{"n":1}}', key: availableKey),
      ];
      for (final body in cases) {
        await expectLater(body(), throwsA(isA<AisetVaultFailure>()),
            reason: 'every refusal is typed and catchable as one type');
      }
      // A FormatException from the base64 layer must not
      // escape either: the shape check converts it.
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      await expectLater(
        codec.decode(replaceField(envelope, 'salt', '"!!!!"'), key: availableKey),
        throwsA(isA<AisetVaultFailure>()),
      );
    });

    test('N04 a random-source failure is a typed refusal and stores nothing: the codec '
        'does not fall back to weaker randomness', () async {
      final codec = testCodec(random: ThrowingRandom());
      final failure = await expectVaultFailureAsync(() => codec.encode('{a: 1}', key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, 'STORAGE_ERROR');
      expect(failure.detail, contains('randomness source'));
    });
  });

  group('the wipe contract', () {
    test('W01 the codec copies the host key rather than wiping the '
        'caller\'s own buffer', () async {
      // The wipe contract says THIS LAYER zeroes what THIS LAYER
      // allocated. Zeroing the host's array instead would be a
      // surprise and could break a host that reuses the
      // buffer legitimately.
      final codec = testCodec();
      final hostKey = secretPassphrase.codeUnits.toList();
      final envelope = await codec.encode('{a: 1}', key: (c) => hostKey);
      expect(await codec.decode(envelope, key: (c) => hostKey), '{a: 1}');
      expect(hostKey, secretPassphrase.codeUnits,
          reason: 'the caller keeps its own buffer intact');
    });

    test('W02 wipeVaultBuffer zeroes a filled buffer and tolerates '
        'null', () {
      final buffer = Uint8List.fromList(List<int>.filled(32, 0xff));
      wipeVaultBuffer(buffer);
      expect(buffer, everyElement(0));
      wipeVaultBuffer(null); // a null buffer is a no-op, not a crash
    });

    test('W03 the codec class has no field that could hold key material, and '
        'the wipe helper really zeroes', () {
      // A structural pin, read from the library's own surface: the
      // policy is that key material never lives in a field, so
      // the test that matters is that no field could.
      //
      // (There is no supported way to enumerate an instance's private
      // fields from a test. The honest
      // shape of this pin is: the public API
      // exposes no key-typed member, and the only
      // key-typed values in the library are locals inside
      // `encode`/`decode`. The grep that enforces
      // that lives in the package README's verification
      // section, not in a runtime assertion here,
      // because pretending otherwise would be a fake pin.)
      expect(AisetVaultCodec().kdf, isA<AisetVaultKdfParams>());
      expect(AisetVaultCodec().cipher, isA<AisetVaultCipher>());
      expect(AisetVaultCodec().derivator, isA<AisetVaultKeyDerivator>());
      // And the wipe primitive is idempotent and total.
      final buffer = Uint8List.fromList(List<int>.filled(8, 0xaa));
      wipeVaultBuffer(buffer);
      wipeVaultBuffer(buffer);
      expect(buffer, List<int>.filled(8, 0));
    });
  });
}

/// A payload document of [count] copies of [fill] under key `a`.
String padded(String name, String fill, int count) =>
    '{"$name":"${List.filled(count, fill).join()}"}';
