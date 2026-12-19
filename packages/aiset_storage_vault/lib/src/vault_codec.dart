/// The `aiset_vault_v1` envelope codec: plaintext source text in, armored
/// envelope text out, and the way back.
///
/// This is the pure TEXT transform of `spec_aiset_extensions.md` A-F2.
/// It knows nothing about adapters, revisions, capability flags or
/// document ids: it turns plaintext source text into one line of armored
/// envelope text and back, and every policy that decision involves lives
/// here, so the `AisetStorage` decorator that wraps it can be thin
/// plumbing. The public entry point is [AisetVaultCodec];
/// [AisetVaultFailure] is the only exception type it throws.
///
/// ## The envelope
///
/// ```text
/// {
///   format: "aiset_vault_v1",
///   kdf:    { id: "scrypt", n: 32768, r: 8, p: 1, salt: "<base64>" },
///   cipher: { id: "aes-256-gcm", nonce: "<base64>", ciphertext: "<base64>" },
/// }
/// ```
///
/// scrypt over the host's key material and the stored salt derives the
/// 256-bit AES key. AES-256-GCM with a 96-bit nonce and a 128-bit tag
/// encrypts the plaintext and authenticates the envelope's own framing;
/// the `ciphertext` field carries `ciphertext || tag`,
/// which is what the store holds.
///
/// ## The host owns the key, completely
///
/// Key bytes arrive through an [AisetVaultKeyRequest] callback at
/// the moment they are needed and are held in no field of this
/// package, before or after. Nothing is persisted, cached or memoized.
/// The honest limits of that (what a GC'd runtime can and cannot
/// erase) are stated on [AisetVaultCodec] rather than glossed over.
///
/// ## What is verified against what
///
/// The Python reference engine implements neither `aiset_vault_v1` nor any
/// equivalent envelope, so the compatibility claim of this codec is
/// conformance to the DOCUMENTED ENVELOPE SHAPE, checked against the
/// public standard vectors of the primitives that shape names. It is NOT
/// byte-parity with the reference engine, and no test in this package
/// could support such a statement. The package README separates the
/// claims and names the evidence for each.
library;

import 'dart:async' show FutureOr;
import 'dart:convert' show base64, utf8;
import 'dart:math' show Random;
import 'dart:typed_data';

// The error-code vocabulary of the pipeline: a vault refusal carries one
// of `SPEC.md` amendment 26's stable codes, exactly as `AisetFailure`
// does, so a host's error handling does not grow a second
// taxonomy for encrypted documents.
import 'package:aiset_core/aiset_core.dart' show AisetErrorCode;

// `aiset_core`'s JSON5 parser is the envelope's parser. The
// stored text is JSON5 like every other document the pipeline handles, so
// reusing the engine's dialect guarantees the envelope is read exactly as
// the rest of the system reads text — duplicate-key refusal,
// template-placeholder detection, `BigInt`/`double` distinction for
// numbers — instead of approximately.
import 'package:aiset_core/aiset_core.dart'
    show
        ArrayNode,
        BooleanNode,
        Json5Document,
        Json5ParseException,
        NullNode,
        NumberNode,
        ObjectNode,
        StringNode,
        TemplateNode,
        ValueNode;

// The approved dependency (proposal_aiset_p6_vault.md D1): pure Dart,
// no FFI, so the same code compiles into a browser build.
import 'package:pointycastle/export.dart'
    show
        AEADParameters,
        AESEngine,
        GCMBlockCipher,
        KeyParameter,
        Scrypt,
        ScryptParameters;

part 'aead.dart';
part 'codec.dart';
part 'envelope.dart';
part 'failure.dart';
part 'format.dart';
part 'kdf.dart';
part 'random_source.dart';
