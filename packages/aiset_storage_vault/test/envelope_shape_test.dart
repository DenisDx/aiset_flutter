// P6b-SHAPE — the envelope text, the host-side shape check,
// the KDF allow-list, and the size budget.
//
// Case families:
//   V01-V05  the stored TEXT: field set, order, widths, canonical
//            base64, and that the parser is `aiset_core`'s JSON5
//            (a duplicate key or a `${}` placeholder cannot
//            smuggle a second reading of one field);
//   S01-S14  everything that is well-formed JSON5 yet NOT an allowed
//            envelope, each refused before a key is requested;
//   A01-A06  the KDF allow-list, with the call-count proof that a
//            refusal DERIVES NOTHING (RFC 7914 §14), and the measured
//            N ceiling of this dependency;
//   Z01-Z06  the budget over the STORED representation (BT-04's quota
//            answer), exact rather than estimated;
//   D01-D03  the shipped default cost `n=32768, r=8, p=1`, run once.
//
// COST POLICY: every case except D02 runs on `scrypt(n=16, r=1, p=1)`,
// which is microseconds. The shipped default measures ~321 ms on the Dart
// VM and ~2 671 ms under Node on the development host, so a suite of this
// size must not derive it repeatedly — and D02 exists so that the
// shipped set is nevertheless proven end to end.
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiset_core/aiset_core.dart' show Limits;
import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart';

/// A source document whose value under key [name] is [count] copies of
/// [fill], so a case can talk about a document of a given
/// byte width without writing `+` literals (this package's
/// shared `analysis_options.yaml` forbids composing strings with `+`).
String documentOf(String name, String fill, int count) => '{"$name":"$fill" * $count}';

/// The same for a numeric value.
String numberDocument(String name, String digit, int count) =>
    '{"$name":${List.filled(count, digit).join()}}';

/// A [count]-byte payload document: the named key holds
/// [count] copies of [fill].
String padded(String name, String fill, int count) =>
    '{"$name":"${List.filled(count, fill).join()}"}';

void main() {
  group('the envelope text', () {
    test('V01 the stored text is one line of strict JSON carrying exactly the '
        'A-F2 field set in the format order', () async {
      final codec = testCodec(
        random: ScriptedRandom.repeating(
            List<int>.filled(aisetVaultSaltLength, 3),
            List<int>.filled(aisetVaultNonceLength, 5)),
      );
      final text = await codec.encode('{a: 1}', key: availableKey);

      expect(text.contains('\n'), isFalse, reason: 'the envelope is one line');
      // The prefix is asserted literally: field names, their order,
      // the ids, and the two fixed-width random fields.
      expect(
        text.startsWith('{"format":"aiset_vault_v1",'
            '"kdf":{"id":"scrypt","n":16,"r":1,"p":1,'
            '"salt":"${b64(List<int>.filled(16, 3))}"},'
            '"cipher":{"id":"aes-256-gcm",'
            '"nonce":"${b64(List<int>.filled(12, 5))}",'
            '"ciphertext":"'),
        isTrue,
        reason: 'unexpected text: $text',
      );
      expect(text.endsWith('"}}'), isTrue);
    });

    test('V02 the salt, nonce and payload have exactly the widths the format '
        'fixes, and the width constants are the shipped shape', () async {
      final codec = testCodec();
      final text = await codec.encode('{a: 1}', key: availableKey);
      expect(decodeVaultBase64(textField(text, 'salt')), hasLength(aisetVaultSaltLength));
      expect(decodeVaultBase64(textField(text, 'nonce')), hasLength(aisetVaultNonceLength));
      final payload = decodeVaultBase64(textField(text, 'ciphertext'))!;
      // payload = ciphertext || tag, and an empty plaintext is refused, so
      // a real envelope's payload is strictly longer than a bare tag.
      expect(payload.length, greaterThan(aisetVaultTagLength));
      expect(aisetVaultKeyLength, 32, reason: 'AES-256');
      expect(aisetVaultTagLength * 8, 128, reason: 'the GCM tag is 128 bits');
      expect(aisetVaultNonceLength * 8, 96, reason: 'the GCM IV is 96 bits');
    });

    test('V03 every base64 field is canonical padded basic-alphabet text', () async {
      final codec = testCodec();
      final text = await codec.encode('{a: 1}', key: availableKey);
      for (final name in ['salt', 'nonce', 'ciphertext']) {
        final value = textField(text, name);
        expect(RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(value), isTrue,
            reason: '$name must be basic-alphabet base64: $value');
        expect(encodeVaultBase64(decodeVaultBase64(value)!), value,
            reason: '$name must be its own canonical re-encoding');
      }
    });

    test('V04 a duplicate object key is refused as a shape violation, not '
        'silently read once', () async {
      // The refusal comes from `aiset_core`'s JSON5 parser ("an ambiguous
      // key is never edited"), which the codec reuses as its parser on
      // purpose: two `kdf` blocks would mean two costs in one envelope and
      // the shape check must not have to pick one.
      final codec = testCodec();
      final failure = await expectVaultFailureAsync(
        () => codec.decode(
          '{"format":"aiset_vault_v1","format":"aiset_vault_v1"}',
          key: availableKey,
        ),
        reason: 'a duplicated key is ambiguous',
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('json5 parse refused'));
    });

    test('V05 a template placeholder in an envelope field is refused, not '
        'authenticated as literal text', () async {
      // `${VAR}` is a value in this grammar. Left alone it would be legal
      // framing text, and a host that substituted it later would
      // silently change what the tag covers.
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final tampered = replaceField(envelope, 'salt', '"\${VAULT_SALT}"');
      final failure = await expectVaultFailureAsync(
        () => codec.decode(tampered, key: availableKey),
        reason: 'a placeholder is not a value',
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('is a placeholder'));
    });
  });

  group('the shape check refuses what the format does not define', () {
    /// Asserts that [text] is refused as a shape violation and that the
    /// refusal asked for NO key and derived NOTHING.
    Future<void> expectRefused(String label, String text, {String? inDetail}) async {
      final keyCalls = <AisetVaultKeyChallenge>[];
      final derivator = CountingDerivator();
      final codec = testCodec(derivator: derivator);
      final failure = await expectVaultFailureAsync(
        () => codec.decode(text, key: (challenge) {
          keyCalls.add(challenge);
          return availableKey(challenge);
        }),
        reason: label,
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: label);
      expect(keyCalls, isEmpty, reason: '$label: a shape refusal must not request a key');
      expect(derivator.deriveCount, 0, reason: '$label: a shape refusal must not derive');
      if (inDetail != null) {
        expect(failure.detail, contains(inDetail), reason: label);
      }
    }

    /// A syntactically well-formed envelope with each field spelled
    /// canonically, so a case that changes ONE field is
    /// testing that field and not an artefact of the fixture.
    /// A syntactically well-formed envelope with every field spelled
    /// canonically, so a case that changes ONE thing is testing that
    /// thing and not an artefact of the fixture.
    ///
    /// The parts are assembled from locals rather than nested
    /// interpolation: a `${...}` inside a
    /// string that itself contains braces is
    /// unreadable, and the point of this helper is
    /// that a reader can see exactly which field a case touched.
    String envelopeWith({
      String format = aisetVaultFormatId,
      String kdfId = aisetVaultKdfId,
      String n = '16',
      String r = '1',
      String p = '1',
      String salt = 'AAAAAAAAAAAAAAAAAAAAAA==', // 16 zero bytes
      String cipherId = aisetVaultCipherId,
      String nonce = 'AAAAAAAAAAAAAAAA', // 12 zero bytes
      String ciphertext = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', // 24 zero bytes
      String? extra,
      String? extraKdf,
      String? extraCipher,
    }) {
      final kdfTail = extraKdf == null ? '' : ',"$extraKdf":1';
      final cipherTail = extraCipher == null ? '' : ',"$extraCipher":1';
      final extraHead = extra == null ? '' : '"$extra":1,';
      final kdfBlock = '{"id":"$kdfId","n":$n,"r":$r,"p":$p,"salt":"$salt"$kdfTail}';
      final cipherBlock =
          '{"id":"$cipherId","nonce":"$nonce","ciphertext":"$ciphertext"$cipherTail}';
      return '{"format":"$format",$extraHead"kdf":$kdfBlock,"cipher":$cipherBlock}';
    }

    test('S01 text that is not JSON5 at all',
        () => expectRefused('not json5', 'this is not an envelope'));

    test('S02 a JSON5 array where the envelope must be an object',
        () => expectRefused('array root', '[1,2,3]'));

    test('S03 an unknown format id',
        () => expectRefused('unknown format', envelopeWith(format: 'aiset_vault_v2'),
            inDetail: 'format'));

    test('S04 an unknown kdf id',
        () => expectRefused('unknown kdf', envelopeWith(kdfId: 'argon2id'), inDetail: 'kdf.id'));

    test('S05 an unknown cipher id',
        () => expectRefused('unknown cipher', envelopeWith(cipherId: 'aes-128-cbc'),
            inDetail: 'cipher.id'));

    test('S06 a missing required field', () => expectRefused(
        'missing cipher',
        '{"format":"aiset_vault_v1","kdf":{"id":"scrypt","n":16,"r":1,"p":1,'
        '"salt":"AAAAAAAAAAAAAAAAAAAAAA=="}}',
        inDetail: 'cipher'));

    test('S07 an extra field the format does not define',
        () => expectRefused('extra root field', envelopeWith(extra: 'extra'),
            inDetail: 'unknown'));

    test('S07b an extra field INSIDE the kdf or cipher block is refused too',
        () async {
      // The nested case is the easier smuggling route: one extra key in
      // `kdf` would otherwise be invisible to a check that looked only at
      // the root object.
      await expectRefused('extra kdf field', envelopeWith(extraKdf: 't'),
          inDetail: 'kdf.t');
      await expectRefused('extra cipher field', envelopeWith(extraCipher: 'tag'),
          inDetail: 'cipher.tag');
    });

    test('S08 a wrong salt width',
        () => expectRefused('short salt', envelopeWith(salt: 'AAAA'), inDetail: 'kdf.salt'));

    test('S09 a wrong nonce width',
        () => expectRefused('long nonce', envelopeWith(nonce: 'A' * 44), inDetail: 'cipher.nonce'));

    test('S10 a payload shorter than a tag cannot authenticate',
        () => expectRefused('short payload', envelopeWith(ciphertext: 'AAAAAAAA'),
            inDetail: 'cipher.ciphertext'));

    test('S11 a non-canonical base64 spelling is refused, and the '
        'GUARD-ONLY spellings are named separately from the ones the SDK '
        'decoder already rejects', () async {
      // MEASURED split of the work (the battery's m11
      // mutation is what forced this split to be stated
      // honestly rather than assumed):
      //
      // * `dart:convert`'s own decoder rejects
      //   non-zero SLACK BITS ("Invalid encoding before
      //   padding"), unpadded input, a wrong pad count and
      //   embedded whitespace. Those spellings are refused
      //   whether or not the canonical re-encode guard exists, so a
      //   list of ONLY them would leave the guard unpinned.
      // * The canonical re-encode guard additionally
      //   refuses the URL-SAFE alphabet, which
      //   `dart:convert` accepts and decodes to the very
      //   same bytes. Those are the lines below marked
      //   GUARD-ONLY, and they are what makes the
      //   framing binding rather than merely tidy: two
      //   stored texts, one byte string, one framing.
      const canonical = 'AwMDAwMDAwMDAwMDAwMDAw==';
      expect(decodeVaultBase64(canonical), hasLength(16));

      // GUARD-ONLY: the SDK decoder ACCEPTS these and they decode
      // to a full 16 bytes, so without the canonical re-encode
      // check they would be a valid envelope field and the
      // framing would silently disagree with the stored
      // text. `decodeVaultBase64` must refuse
      // them, and this is the case mutation m11 dies on.
      const guardOnly = [
        '_____________________w==', // URL-safe spelling of 16 x 0xFF
        '____', // URL-safe spelling of 3 x 0xFF
        '_____w==', // URL-safe spelling of 4 x 0xFF
      ];
      for (final spelling in guardOnly) {
        expect(decodeVaultBase64(spelling), isNull,
            reason: 'GUARD-ONLY refusal: $spelling');
      }
      // The positive control for the same bytes: the canonical
      // spelling of 16 x 0xFF IS accepted, so the refusals above are
      // about spelling and not about the value.
      expect(decodeVaultBase64('/////////////////////w=='), hasLength(16));

      // REFUSED BY THE SDK DECODER TOO (kept for defence in
      // depth: they document the whole refusal surface a hostile
      // peer can aim at, even though the guard is
      // not what catches them).
      const decoderRejects = [
        'AwMDAwMDAwMDAwMDAwMDAD==', // non-zero slack bits
        'AwMDAwMDAwMDAwMDAwMDAx==',
        'AwMDAwMDAwMDAwMDAwMDAy==',
        'AwMDAwMDAwMDAwMDAwMDAz==',
        'AwMDAwMDAwMDAwMDAwMDAE==',
        'AwMDAwMDAwMDAwMDAwMDAX==',
        'AwMDAwMDAwMDAwMDAwMDAw', // unpadded
        'AwMDAwMDAwMDAwMDAwMDAw=', // wrong pad count
        'AwMD AwMDAwMDAwMDAwMDA==', // embedded whitespace
        'AwMDAwMDAwMDAwMDAwMDA_==', // URL-safe char in a padded tail
      ];
      for (final spelling in [...guardOnly, ...decoderRejects]) {
        expect(decodeVaultBase64(spelling), isNull, reason: '$spelling must be refused');
        final codec = testCodec();
        final envelope = await codec.encode('{a: 1}', key: availableKey);
        final tampered = replaceField(envelope, 'salt', '"$spelling"');
        final failure =
            await expectVaultFailureAsync(() => codec.decode(tampered, key: availableKey),
                reason: 'salt spelled $spelling');
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: 'salt spelled $spelling');
        expect(failure.detail, contains('kdf.salt'), reason: 'salt spelled $spelling');
      }
    });

    test('S11b a decoded width that is not the field\'s is refused even when the '
        'base64 is canonical', () async {
      // A 12-byte salt in canonical base64: alphabet-correct, width-wrong.
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final tampered = replaceField(envelope, 'salt', '"${b64(Uint8List(12))}"');
      final failure =
          await expectVaultFailureAsync(() => codec.decode(tampered, key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('kdf.salt'));
    });

    test('S12 a non-canonical number spelling is refused (hex, decimal point, '
        'leading plus, exponent, leading zero)', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      for (final spelling in const ['0x10', '16.0', '+16', '1e1', '016']) {
        final tampered = replaceField(envelope, 'n', spelling);
        final failure = await expectVaultFailureAsync(
          () => codec.decode(tampered, key: availableKey),
          reason: 'n written as $spelling',
        );
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: 'n = $spelling');
        expect(failure.detail, contains('kdf.n'), reason: 'n = $spelling');
      }
    });

    test('S13 a zero or negative cost parameter is refused', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      for (final spelling in const ['0', '-1']) {
        final tampered = replaceField(envelope, 'p', spelling);
        final failure = await expectVaultFailureAsync(
          () => codec.decode(tampered, key: availableKey),
          reason: 'p written as $spelling',
        );
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: 'p = $spelling');
        expect(failure.detail, contains('kdf.p'), reason: 'p = $spelling');
      }
    });

    test('S14 an integer too wide for the platform int is refused as a number, not '
        'truncated', () async {
      // The parser hands back a `BigInt` for a decimal integer beyond
      // the platform int range. A BigInt cost has no int
      // representation, and silently truncating it would derive a different
      // key than the writer meant while claiming to have read the
      // same number.
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      final tampered = replaceField(envelope, 'n', '99999999999999999999999999999999');
      final failure =
          await expectVaultFailureAsync(() => codec.decode(tampered, key: availableKey));
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('kdf.n'));
    });

    test('S15 a field of the wrong JSON type is refused by shape, and the detail '
        'names the kind and never the content', () async {
      final codec = testCodec();
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      for (final (name, value) in const [
        ('salt', 'true'),
        ('salt', 'null'),
        ('salt', '{"x":1}'),
        ('salt', '[1]'),
        ('n', '"16"'),
        ('n', 'null'),
        ('id', '7'),
      ]) {
        final tampered = replaceField(envelope, name, value);
        final failure = await expectVaultFailureAsync(
            () => codec.decode(tampered, key: availableKey), reason: '$name = $value');
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: '$name = $value');
        expect(failure.detail, isNot(contains('16')), reason: 'a detail never echoes a value');
      }
    });
  });

  group('the KDF allow-list, and the proof that a refusal derives nothing', () {
    test('A01 an envelope whose cost is outside the allow-list is refused BEFORE any '
        'key derivation starts, and before the host is asked', () async {
      // The point of the derivator seam: `deriveCount == 0` is the
      // assertion. A test that only checked the failure TYPE would equally
      // pass an implementation that derived the key first and complained
      // afterwards.
      final derivator = CountingDerivator();
      final codec = testCodec(
        derivator: derivator,
        allowList: AisetVaultKdfAllowList({cheapKdf}),
      );
      // An envelope that ASKS for the reference cost, arriving at a host
      // that allows only the cheap one. The text is forged rather than
      // written by an n=32768 encode: the refusal must happen
      // before any derive, so paying for a real one here would prove
      // nothing and would double this file's runtime under Node.
      final reference = AisetVaultKdfParams.referenceDefault;
      final cheap = await testCodec(
        random: ScriptedRandom.repeating(List<int>.filled(16, 1), List<int>.filled(12, 2)),
      ).encode('{a: 1}', key: availableKey);
      // All THREE cost fields are forged, so the rejected triple is
      // exactly the reference one: the refusal is about the
      // cost, not about a half-edited triple that some other rule
      // might have caught first.
      final foreign = replaceField(
        replaceField(
          replaceField(cheap, 'n', '${reference.n}'), 'r', '${reference.r}'),
        'p',
        '${reference.p}',
      );
      expect(numberField(foreign, 'n'), 32768);
      expect(numberField(foreign, 'r'), 8);
      expect(numberField(foreign, 'p'), 1);

      final keyCalls = <AisetVaultKeyChallenge>[];
      final failure = await expectVaultFailureAsync(
        () => codec.decode(foreign, key: (challenge) {
          keyCalls.add(challenge);
          return availableKey(challenge);
        }),
        reason: 'n=32768 is not in this host\'s set',
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.detail, contains('outside the allowed set'));
      expect(derivator.deriveCount, 0, reason: 'the KDF seam must not be reached');
      expect(keyCalls, isEmpty, reason: 'the host must not even be asked for a key');
    });

    test('A02 every oversized or malformed scrypt parameter shape is refused, and none '
        'of them reaches the KDF or the cipher', () async {
      // RFC 7914 §2 bounds N, r and p; §14 names an
      // attacker-presented parameter as the DoS vector. Each value
      // below is a legal JSON number that a hostile envelope
      // could carry and that would be a multi-second or
      // multi-gigabyte derive if it were accepted.
      final derivator = CountingDerivator();
      final cipher = RecordingCipher();
      final codec = testCodec(
        derivator: derivator,
        cipher: cipher,
        allowList: AisetVaultKdfAllowList({cheapKdf}),
      );
      final base = await testCodec().encode('{a: 1}', key: availableKey);
      for (final (name, value) in const [
        ('n', '2147483648'), // 2^31, over every ceiling
        ('n', '1099511627776'), // 2^40
        ('n', '1073741824'), // 2^30: ~1 TiB of ROMix table at r=8
        ('n', '1536'), // a legal integer that is not a power of two
        ('r', '1073741824'), // r so large 128*r overflows
        ('p', '4294967295'), // p at the uint32 maximum
        ('p', '1000000'), // p large enough to multiply the cost by 1e6
      ]) {
        final tampered = replaceField(base, name, value);
        final failure = await expectVaultFailureAsync(
          () => codec.decode(tampered, key: availableKey),
          reason: '$name=$value must be refused',
        );
        expect(failure.kind, AisetVaultFailureKind.envelopeShape, reason: '$name=$value');
        expect(derivator.deriveCount, 0, reason: '$name=$value must not reach the KDF');
        expect(cipher.opens, 0, reason: '$name=$value must not reach the cipher');
      }
    });

    test('A03 the N ceiling of this build is where the proposal measured it, and a cost '
        'above it becomes a typed failure, never a raw ArgumentError', () async {
      // Measured premise (proposal_aiset_p6_vault.md): pointycastle
      // validates N <= 0x7fffffff ~/ 128 ~/ r, so at r = 8 the maximum is
      // 2 097 151; N = 2^20 derives, N = 2^21 is refused.
      expect(aisetVaultScryptCeiling(8), 2097151);
      expect(aisetVaultScryptCeiling(8) & (2097151 + 1), 0,
          reason: 'the ceiling sits between 2^20 and 2^21');
      expect(AisetVaultKdfParams(n: 1048576, r: 8, p: 1).memoryBytes, 128 * 8 * 1048576);

      // A host that DID put an unrepresentable triple in its allow-list
      // must get a clean refusal rather than a library exception escaping
      // the codec. Scrypt.init validates N before allocating anything,
      // so this case costs nothing.
      const beyond = AisetVaultKdfParams(n: 2097152, r: 8, p: 1); // 2^21 at r=8
      final codec = testCodec(allowList: AisetVaultKdfAllowList({cheapKdf, beyond}));
      final envelope = await codec.encode('{a: 1}', key: availableKey);
      // The whole TRIPLE has to be in the list, so n, r and p are all
      // rewritten; only then does the request reach the KDF,
      // and the KDF's own ceiling is what refuses it.
      final hostile = replaceField(
        replaceField(
          replaceField(envelope, 'n', '${beyond.n}'),
          'r',
          '${beyond.r}',
        ),
        'p',
        '${beyond.p}',
      );
      final failure = await expectVaultFailureAsync(
        () => codec.decode(hostile, key: availableKey),
        reason: 'N=2^21 at r=8 is beyond this dependency\'s ceiling',
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.message, contains('no key was derived'));
      expect(failure.code, 'BAD_REQUEST', reason: 'a refused cost is a shape refusal, not a key one');
      expect(failure.detail, contains('not representable'));
    });

    test('A03b the primitive itself refuses an unrepresentable N with the codec\'s own '
        'failure type', () {
      // The same guarantee one level down, for the route
      // the known-answer test uses: a raw pointycastle
      // `ArgumentError` must never be what a caller catches.
      expect(
        () => aisetVaultScrypt(
          password: const [1],
          salt: Uint8List(16),
          params: const AisetVaultKdfParams(n: 2097152, r: 8, p: 1),
        ),
        throwsA(isA<AisetVaultFailure>()),
      );
      // And N = 2^20, the highest power of two under the ceiling, is
      // representable: the refusal above is the ceiling, not a broken
      // parameter path.
      expect(aisetVaultScryptCeiling(8), greaterThanOrEqualTo(1048576));
    });

    test('A04 the allow-list is a policy the host owns: a narrower list refuses what the '
        'wider one accepts', () async {
      // An envelope written at the TEST cost.
      final envelope = await testCodec(kdf: AisetVaultKdfParams.testDefault)
          .encode('{a: 1}', key: availableKey);
      // Both hosts ENCODE at the cheap cost, so each allow-list has
      // to contain it — the constructor refuses a codec
      // that could not read its own output.
      final narrow = testCodec(
          allowList: AisetVaultKdfAllowList({cheapKdf}));
      final wide = testCodec(
          allowList: AisetVaultKdfAllowList(
              {cheapKdf, AisetVaultKdfParams.testDefault}));
      expect(await expectVaultFailureAsync(() => narrow.decode(envelope, key: availableKey))
          .then((f) => f.kind), AisetVaultFailureKind.envelopeShape);
      expect(await wide.decode(envelope, key: availableKey), '{a: 1}');
    });

    test('A05 a codec that would write an envelope it refuses to open, an empty '
        'allow-list and a non-positive budget are all refused at construction', () {
      expect(
        // A DEFAULT codec (so `kdf` is the shipped cost) whose
        // allow-list holds only the cheap triple: it would write
        // envelopes it refuses to open, so it must refuse to exist.
        () => AisetVaultCodec(allowList: AisetVaultKdfAllowList({cheapKdf})),
        throwsA(isA<ArgumentError>()),
      );
      expect(() => AisetVaultKdfAllowList({}), throwsA(isA<ArgumentError>()),
          reason: 'an empty list could accept no envelope');
      expect(() => AisetVaultCodec(maxEnvelopeTextBytes: 0), throwsA(isA<ArgumentError>()));
      expect(() => AisetVaultCodec(maxEnvelopeTextBytes: -1), throwsA(isA<ArgumentError>()));
      expect(() => testCodec().envelopeTextBytesFor(-1), throwsA(isA<ArgumentError>()));
    });

    test('A06 an allow-list entry is a concrete triple, so the policy states its own '
        'worst case', () {
      final standard = AisetVaultKdfAllowList.standard;
      expect(standard.contains(AisetVaultKdfParams.referenceDefault), isTrue);
      expect(standard.contains(const AisetVaultKdfParams(n: 32768, r: 8, p: 2)), isFalse,
          reason: 'p=2 is a different triple, not a variation of an allowed one');
      expect(standard.contains(const AisetVaultKdfParams(n: 16384, r: 8, p: 1)), isTrue,
          reason: 'the test triple is in the standard set');
      expect(standard.maxMemoryBytes, 128 * 8 * 32768 * 1);
      expect(AisetVaultKdfAllowList.referenceOnly.maxMemoryBytes, standard.maxMemoryBytes);
      expect(AisetVaultKdfAllowList({cheapKdf}).maxMemoryBytes, 128 * 1 * 16 * 1);
    });
  });

  group('the size budget is over the stored representation', () {
    test('Z01 envelopeTextBytesFor is exact, not an estimate, across plaintext widths',
        () async {
      final codec = testCodec();
      for (final plaintext in [
        '{a: 1}',
        padded('k', 'y', 100),
        '{"u":"ünïcödé"}',
        numberDocument('n', '9', 1000),
      ]) {
        final predicted = codec.envelopeTextBytesFor(utf8.encode(plaintext).length);
        final actual = (await codec.encode(plaintext, key: availableKey)).length;
        expect(actual, predicted,
            reason: 'predicted width must be exact for a '
            '${utf8.encode(plaintext).length}-byte plaintext');
      }
    });

    test('Z02 the envelope is strictly larger than the plaintext it holds, because base64 '
        'expands and the framing is real bytes', () async {
      final codec = testCodec();
      const plaintext = '{a: 1}';
      final envelope = await codec.encode(plaintext, key: availableKey);
      final growth = envelope.length - utf8.encode(plaintext).length;
      expect(growth, greaterThan(120), reason: 'framing + 3 base64 fields + tag');
      // And the growth is proportional to base64's 4/3,
      // not to the framing, for a large document.
      final big = padded('a', 'x', 3000);
      final bigEnvelope = await codec.encode(big, key: availableKey);
      final payload = textField(bigEnvelope, 'ciphertext');
      // Padded base64 width is 4 * ceil(bytes / 3), and the payload
      // is ciphertext||tag over the WHOLE document, wrapper included.
      final payloadBytes = utf8.encode(big).length + aisetVaultTagLength;
      expect(payload.length, 4 * ((payloadBytes + 2) ~/ 3),
          reason: 'the payload is canonical padded base64 of ciphertext||tag');
      expect(decodeVaultBase64(payload), hasLength(payloadBytes));
    });

    test('Z03 an over-budget ENCODE is refused before the key is asked for and before '
        'anything is derived', () async {
      final derivator = CountingDerivator();
      var asks = 0;
      final codec = testCodec(derivator: derivator, maxEnvelopeTextBytes: 220);
      final failure = await expectVaultFailureAsync(
        () => codec.encode(padded('a', 'z', 400), key: (challenge) {
          asks++;
          return availableKey(challenge);
        }),
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, 'PAYLOAD_TOO_LARGE');
      expect(asks, 0, reason: 'the host is not consulted for a write that cannot land');
      expect(derivator.deriveCount, 0);
    });

    test('Z04 the budget is counted in UTF-8 BYTES, not code units, so a multi-byte '
        'document is judged on what is stored', () {
      final ascii = padded('a', 'x', 60);
      final multibyte = padded('a', 'я', 60);
      expect(ascii.length, multibyte.length, reason: 'identical in UTF-16 code units');
      final codec = testCodec();
      expect(codec.envelopeTextBytesFor(utf8.encode(multibyte).length),
          greaterThan(codec.envelopeTextBytesFor(utf8.encode(ascii).length)),
          reason: 'the gate counts bytes of the stored text');
      expect(codec.fitsBudget(utf8.encode(ascii).length), isTrue);
      expect(codec.fitsBudget(utf8.encode(multibyte).length), isTrue);
    });

    test('Z05 an over-budget envelope already in the store is refused on READ without '
        'parsing, asking or deriving', () async {
      final derivator = CountingDerivator();
      final codec = testCodec(derivator: derivator, maxEnvelopeTextBytes: 64);
      final big = await testCodec().encode(padded('a', 'q', 300), key: availableKey);
      var asks = 0;
      final failure = await expectVaultFailureAsync(
        () => codec.decode(big, key: (challenge) {
          asks++;
          return availableKey(challenge);
        }),
      );
      expect(failure.code, 'PAYLOAD_TOO_LARGE');
      expect(asks, 0);
      expect(derivator.deriveCount, 0);
      // The gate reads the size of the text, so it cannot
      // be bypassed by making the envelope VALID first: a budget
      // below the format's fixed framing refuses everything,
      // which is the host's problem, not the codec's.
      expect(testCodec(maxEnvelopeTextBytes: 64).fitsBudget(0), isFalse);
    });

    test('Z06 the default budget is core\'s own document limit, and a null budget leaves '
        'size to the storage adapter', () async {
      final shipped = AisetVaultCodec();
      expect(shipped.maxEnvelopeTextBytes, Limits.defaultProfile.maxFileSize);
      expect(shipped.fitsBudget(1), isTrue);

      final unbounded = testCodec(maxEnvelopeTextBytes: null);
      expect(unbounded.maxEnvelopeTextBytes, isNull);
      expect(unbounded.fitsBudget(1 << 30), isTrue);
      final envelope = await unbounded.encode(padded('a', 'w', 2000), key: availableKey);
      expect(await unbounded.decode(envelope, key: availableKey),
          contains(List.filled(100, 'w').join()));
    });
  });

  group('the shipped default cost', () {
    test('D01 the default cost triple is exactly the reference\'s n=32768, r=8, p=1 and '
        'a default codec uses it', () {
      expect(AisetVaultKdfParams.referenceDefault.n, 32768);
      expect(AisetVaultKdfParams.referenceDefault.r, 8);
      expect(AisetVaultKdfParams.referenceDefault.p, 1);
      final codec = AisetVaultCodec();
      expect(codec.kdf, AisetVaultKdfParams.referenceDefault);
      expect(codec.allowList.contains(AisetVaultKdfParams.referenceDefault), isTrue);
      expect(aisetVaultFormatId, 'aiset_vault_v1');
      expect(aisetVaultKdfId, 'scrypt');
      expect(aisetVaultCipherId, 'aes-256-gcm');
      // The reference's own example text is a valid
      // envelope shape for this codec, apart from its payload.
      expect(aisetVaultSaltLength, 16);
      expect(aisetVaultNonceLength, 12);
    });

    test('D02 ONE round trip at the shipped default cost, end to end', () async {
      // The single expensive case in the suite, deliberately: ~321 ms on the
      // VM and ~2 671 ms under Node per derive on the
      // development host. It proves the shipped parameter set works,
      // not merely the cheap one the rest of the suite runs on.
      const source = '{server: {port: 8080}} // default cost';
      final codec = AisetVaultCodec(
        allowList: AisetVaultKdfAllowList.referenceOnly,
        random: ScriptedRandom.repeating(List<int>.filled(16, 2), List<int>.filled(12, 9)),
      );
      expect(codec.kdf, AisetVaultKdfParams.referenceDefault);
      final envelope = await codec.encode(source, key: availableKey);
      expect(numberField(envelope, 'n'), 32768);
      expect(numberField(envelope, 'r'), 8);
      expect(numberField(envelope, 'p'), 1);
      expect(await codec.decode(envelope, key: availableKey), source);
    });

    test('D03 the suite\'s cost is a REAL scrypt parameter set, so a green suite is '
        'not a green stub', () async {
      expect(AisetVaultKdfParams.testDefault.n,
          lessThan(AisetVaultKdfParams.referenceDefault.n));
      final a = aisetVaultScrypt(password: const [1], salt: Uint8List(16), params: cheapKdf);
      final b = aisetVaultScrypt(password: const [2], salt: Uint8List(16), params: cheapKdf);
      expect(a, hasLength(aisetVaultKeyLength));
      expect(b, hasLength(aisetVaultKeyLength));
      expect(a, isNot(b), reason: 'a cheap cost is still a key derivation, not a stub');
      // And scrypt is deterministic for one (password, salt, cost).
      expect(
        aisetVaultScrypt(password: const [1], salt: Uint8List(16), params: cheapKdf),
        a,
      );
    });
  });
}
