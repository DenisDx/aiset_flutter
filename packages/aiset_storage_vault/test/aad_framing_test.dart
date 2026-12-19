// P6b-AAD — the authenticated framing contract.
//
// The reference specifies the envelope's FIELD LAYOUT and stops
// there, so WHICH BYTES THE GCM AAD COVERS is a decision this package
// makes and must state out loud. It is documented on `_framingFor` in
// the library and in the package README; this file is the machine-checked
// form of the same claim.
//
// Cases:
//   F01-F03  the exact byte layout: label, order, terminators;
//   F04      the layout is INJECTIVE over its covered fields — no value
//            can be re-split, merged or shifted;
//   F05      every covered field moves the framing, and the ciphertext
//            is deliberately absent;
//   F06      the framing is built from the DECODED bytes re-encoded
//            canonically;
//   F07-F09  the framing the encoder sealed under is exactly the framing
//            rebuilt from the stored fields, and it names the cost
//            ACTUALLY WRITTEN;
//   F10      the domain label is first and versioned, so another scheme
//            reusing these names cannot collide;
//   F11-F12  end to end: a cost downgrade inside the allow-list is
//            refused by the framing, and the framing carries no secret.
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart';

void main() {
  final fixtureSalt =
      Uint8List.fromList(List<int>.generate(aisetVaultSaltLength, (i) => i * 7));
  final fixtureNonce =
      Uint8List.fromList(List<int>.generate(aisetVaultNonceLength, (i) => 200 - i));

  /// The framing with the fixture salt and nonce as defaults, so every
  /// case states only the field it edits.
  List<int> framingFor({
    String format = aisetVaultFormatId,
    String kdfId = aisetVaultKdfId,
    int n = 32768,
    int r = 8,
    int p = 1,
    List<int>? salt,
    String cipherId = aisetVaultCipherId,
    List<int>? nonce,
  }) =>
      vaultAadFraming(
        format: format,
        kdfId: kdfId,
        n: n,
        r: r,
        p: p,
        salt: salt ?? fixtureSalt,
        cipherId: cipherId,
        nonce: nonce ?? fixtureNonce,
      );

  group('the framing layout', () {
    test('F01 the framing is the domain label plus exactly eight terminated '
        'name=value lines, in the documented order', () {
      final text = utf8.decode(framingFor());
      final expected = [
        'aiset_vault_v1.aad.v1',
        'format=aiset_vault_v1',
        'kdf.id=scrypt',
        'kdf.n=32768',
        'kdf.r=8',
        'kdf.p=1',
        'kdf.salt=${encodeVaultBase64(fixtureSalt)}',
        'cipher.id=aes-256-gcm',
        'cipher.nonce=${encodeVaultBase64(fixtureNonce)}',
      ].join('\n');
      expect(text, '$expected\n');
      // Nine lines, EACH terminated by \n — a terminator, never a
      // separator — so the split yields ten parts and the last is empty.
      // That is the property F04 rests on.
      expect(text.split('\n'), hasLength(10));
      expect(text.split('\n').last, isEmpty, reason: 'the last line is terminated');
      expect('\n'.allMatches(text).length, 9, reason: 'nine terminated lines');
    });

    test('F02 every covered field appears as a line, and the ciphertext does not '
        'appear at all', () {
      final text = utf8.decode(framingFor());
      for (final line in const [
        'format=aiset_vault_v1',
        'kdf.id=scrypt',
        'kdf.n=32768',
        'kdf.r=8',
        'kdf.p=1',
        'cipher.id=aes-256-gcm',
      ]) {
        expect(text, contains('$line\n'), reason: '$line must be a framing line');
      }
      expect(text, contains('kdf.salt=${encodeVaultBase64(fixtureSalt)}\n'));
      expect(text, contains('cipher.nonce=${encodeVaultBase64(fixtureNonce)}\n'));

      // The ciphertext is NOT a framing line: GCM authenticates it by
      // encrypting it, so covering it here would duplicate that —
      // and would additionally make the base64 SPELLING of the payload
      // load-bearing for the tag on top of the stored text.
      expect(text, isNot(contains('ciphertext')));
    });

    test('F03 the framing is printable ASCII plus newlines only, so the line '
        'structure cannot be confused by a wide encoding', () {
      final bytes = framingFor();
      expect(
        bytes.every((byte) => (byte >= 0x20 && byte <= 0x7e) || byte == 0x0a),
        isTrue,
        reason: 'no NUL, no control character, no non-ASCII',
      );
      expect(bytes.last, 0x0a, reason: 'the framing ends with a terminator');
    });

    test('F04 the framing is INJECTIVE over its covered fields: no value can be '
        're-split into a different field set', () {
      // Line-oriented framing with a TERMINATOR is what buys this: none
      // of the values can contain \n, because the ids are fixed words,
      // the numbers are canonical decimal, and salt/nonce are base64
      // whose alphabet has neither \n nor an interior =.
      final seen = <String>{};
      for (final n in [16, 16384, 32768]) {
        for (final r in [1, 8]) {
          for (final p in [1, 16]) {
            for (final byte in [0, 1, 255]) {
              seen.add(
                  utf8.decode(framingFor(n: n, r: r, p: p, salt: List<int>.filled(16, byte))));
            }
          }
        }
      }
      expect(seen, hasLength(3 * 2 * 2 * 3),
          reason: 'every distinct parameter set gives a distinct framing');

      // A shifted field boundary must produce different bytes rather
      // than one framing describing two documents. `n=1638` is not a
      // legal scrypt cost but it is a legal framing input: the point is
      // the injectivity of the LAYOUT, and a collision between the
      // digits of one field and the next is exactly what a
      // terminator forecloses.
      final shifted = utf8.decode(framingFor(n: 1638, salt: List<int>.filled(16, 128)));
      final real = utf8.decode(framingFor(salt: List<int>.filled(16, 7)));
      expect(shifted, isNot(real));
      expect(
        utf8
            .decode(framingFor())
            .split('\n')
            .where((line) => line.startsWith('kdf.n='))
            .length,
        1,
        reason: 'exactly one kdf.n line, always',
      );
    });

    test('F05 changing ANY covered field changes the framing bytes: this is what '
        'turns a rewrite of stored text into a tag failure', () {
      final base = framingFor();
      for (final (label, edited) in [
        ('format', framingFor(format: 'aiset_vault_v2')),
        ('kdf.id', framingFor(kdfId: 'pbkdf2')),
        ('kdf.n', framingFor(n: 16384)),
        ('kdf.r', framingFor(r: 16)),
        ('kdf.p', framingFor(p: 2)),
        ('kdf.salt', framingFor(salt: List<int>.filled(aisetVaultSaltLength, 99))),
        ('cipher.id', framingFor(cipherId: 'aes-128-gcm')),
        ('cipher.nonce', framingFor(nonce: List<int>.filled(aisetVaultNonceLength, 3))),
      ]) {
        expect(edited, isNot(base), reason: '$label is covered, so it must move the framing');
      }
    });

    test('F06 the framing is built from the DECODED bytes re-encoded canonically, so a '
        'non-canonical spelling cannot redefine it', () {
      final canonical = encodeVaultBase64(fixtureSalt);
      // A canonical value is alphabet characters followed by at most two
      // padding characters AT THE END. An interior `=` would let a
      // value be re-split, which is what would make a framing line
      // ambiguous — and no canonical value can contain a newline.
      expect(RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(canonical), isTrue,
          reason: 'pad only at the tail of $canonical');
      expect(canonical, isNot(contains('\n')));
      final bytes = decodeVaultBase64(canonical)!;
      expect(utf8.decode(framingFor(salt: bytes)), contains('kdf.salt=$canonical\n'));
      // The refusal of every NON-canonical spelling of these same bytes
      // is pinned in S11 of `envelope_shape_test.dart`, including the
      // slack-bit variants that decode to identical bytes. Together the
      // two say: one byte string, one framing.
      expect(decodeVaultBase64(canonical), bytes);
      expect(encodeVaultBase64(bytes), canonical);
    });
    test('F07 the framing rebuilt from the STORED fields is the exact byte string '
        'the payload was sealed under', () async {
      // The behavioural form of "encoder and decoder agree": re-sealing
      // the same plaintext under a framing rebuilt ONLY from what is
      // stored reproduces the stored payload bit for bit, so the
      // decode path cannot be checking a different framing than the
      // encode path wrote.
      final codec = testCodec(
        random: ScriptedRandom.repeating(fixtureSalt, fixtureNonce),
      );
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final storedSalt = decodeVaultBase64(textField(envelope, 'salt'))!;
      final storedNonce = decodeVaultBase64(textField(envelope, 'nonce'))!;
      expect(storedSalt, fixtureSalt);
      expect(storedNonce, fixtureNonce);

      final resealed = AisetVaultCipher.aes256Gcm().seal(
        key: aisetVaultScrypt(
            password: secretPassphrase.codeUnits, salt: storedSalt, params: cheapKdf),
        nonce: storedNonce,
        aad: framingFor(
          n: numberField(envelope, 'n'),
          r: numberField(envelope, 'r'),
          p: numberField(envelope, 'p'),
          salt: storedSalt,
          nonce: storedNonce,
        ),
        plaintext: utf8.encode('{a: 1}'),
      );
      // The envelope stores the payload as base64, so the
      // comparison is done in the SAME encoding: a hex-vs-base64
      // mix-up once reddened this case for a reason that had
      // nothing to do with the framing.
      expect(encodeVaultBase64(resealed), textField(envelope, 'ciphertext'),
          reason: 'the framing rebuilt from the stored fields is the one the '
          'payload was sealed under');
    });

    test('F08 an unauthenticated extra field in the stored text is refused outright, '
        'never silently left out of the framing', () async {
      // The framing is built from the PARSED, width-checked fields. A
      // hostile peer adding a field the codec never validated must be
      // refused: "ignored and still authenticates" would let a stored
      // document carry meaning the tag does not cover.
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final insertAt = envelope.indexOf('"cipher":');
      expect(insertAt, greaterThan(0));
      final withExtra = envelope.replaceRange(insertAt, insertAt, '"z":1,');
      final failure =
          await expectVaultFailureAsync(() => codec.decode(withExtra, key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('unknown'));
    });

    test('F09 the framing names the cost ACTUALLY WRITTEN, not the codec\'s '
        'configured default', () async {
      const writtenAt = AisetVaultKdfParams(n: 1024, r: 8, p: 16);
      final codec = testCodec(
        kdf: writtenAt,
        allowList: AisetVaultKdfAllowList({writtenAt}),
        random: ScriptedRandom.repeating(fixtureSalt, fixtureNonce),
      );
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      expect(numberField(envelope, 'n'), 1024);
      expect(numberField(envelope, 'p'), 16);
      // `r` is left at the helper's default of 8, which is what
      // was written too: the assertion is about n and p.
      final framing = utf8.decode(framingFor(n: 1024, p: 16));
      expect(framing, contains('kdf.n=1024\n'));
      expect(framing, contains('kdf.p=16\n'));
      expect(framing, isNot(contains('kdf.n=32768\n')),
          reason: 'the framing follows the envelope, not the host default');
      expect(await codec.decode(envelope, key: availableKey), '{a: 1}');
    });

    test('F10 the domain label is first and versioned, so another scheme reusing these '
        'names under the same key cannot collide', () {
      final text = utf8.decode(framingFor());
      expect(text.startsWith('aiset_vault_v1.aad.v1\n'), isTrue);
      expect(aisetVaultAadLabel, isNot(aisetVaultFormatId),
          reason: 'the AAD domain is distinct from the format id, so a future '
          'envelope that authenticates its format field some other way cannot '
          'reproduce these bytes');
      // Dropping the label is a DIFFERENT framing, i.e. a different
      // tag: the label is load-bearing, not decoration.
      expect(utf8.encode(text.replaceFirst('aiset_vault_v1.aad.v1\n', '')),
          isNot(framingFor()));
    });
  });

  group('the framing end to end', () {
    test('F11 a cost downgrade that stays INSIDE the allow-list is refused by the '
        'framing, not by the policy', () async {
      // The case that separates the two guarantees: the allow-list
      // bounds WHAT may be derived, the AAD bounds WHO may ask
      // for a particular cost. Both triples are allowed here,
      // so only the framing can refuse the edit.
      const writtenAt = AisetVaultKdfParams(n: 1024, r: 1, p: 1);
      const downTo = AisetVaultKdfParams(n: 16, r: 1, p: 1);
      final policy = AisetVaultKdfAllowList({writtenAt, downTo});
      final writer = testCodec(kdf: writtenAt, allowList: policy);
      final opener = testCodec(kdf: writtenAt, allowList: policy);

      final sealed = await writer.encode('{"port":8080}', key: availableKey);
      final downgraded = replaceField(
        replaceField(replaceField(sealed, 'n', '${downTo.n}'), 'r', '${downTo.r}'),
        'p',
        '${downTo.p}',
      );
      expect(numberField(downgraded, 'n'), downTo.n);
      final failure =
          await expectVaultFailureAsync(() => opener.decode(downgraded, key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.integrity,
          reason: 'both triples are allowed on purpose: only the framing can '
          'refuse this rewrite');
    });

    test('F12 the framing carries no secret: it names only envelope metadata', () async {
      const plaintext = '{"db":{"password":"Do-NOT-Leak"}}';
      final codec = testCodec();
      final envelope = await codec.encode(plaintext, key: availableKey);
      final framing = utf8.decode(framingFor(
        n: numberField(envelope, 'n'),
        r: numberField(envelope, 'r'),
        p: numberField(envelope, 'p'),
        salt: decodeVaultBase64(textField(envelope, 'salt'))!,
        nonce: decodeVaultBase64(textField(envelope, 'nonce'))!,
      ));
      expect(framing, isNot(contains('Do-NOT-Leak')));
      expect(framing, isNot(contains('password')));
      expect(framing, isNot(contains(plaintext)));
      expect(framing, isNot(contains(secretPassphrase)));
      // And it does name the metadata a host may log.
      expect(framing, contains('kdf.n='));
    });
  });
}
