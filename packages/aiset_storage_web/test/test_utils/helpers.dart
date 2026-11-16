/// Shared helpers for the Web adapter tests.
///
/// Everything runs on the VM against the fakes
/// (`fake_local_storage.dart`, `fake_indexed_db.dart`): no
/// browser exists in this environment and none is needed — the
/// fakes model the declared backend semantics and the
/// adapter logic is pure Dart. The real browser layer is covered
/// by the `dart compile js` proof (`web/compile_smoke.dart`).
///
/// A test plants a "foreign tab write" in exactly two ways:
/// through a SECOND adapter instance over the same
/// fake backend (the honest path — it goes through the real
/// codec), or, for corruption cases, by writing a raw
/// string into the fake's shared map directly (the
/// store holding something this codec cannot read).
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

/// The revision of [text]'s UTF-8 bytes, spelled once for the tests —
/// the very function the adapters use, so a test that recomputes a
/// revision proves the SAME equality the production path asserts (and
/// pins the rule for both Web adapters).
String revisionOf(String text) => sourceRevisionOfText(text);

/// The UTF-8 bytes of [text], for readable deep equality in
/// expectations.
List<int> utf8ListOf(String text) => utf8.encode(text);

/// The minimal descriptor the pipeline tests register:
/// one integer `/a` and one string `/name`, the same shape
/// `aiset_storage_io` uses.
const String testDescriptorSource = '''
{ descriptor_version: "1.0", project: "storage-web", config_version: "1",
  root: {
    type: "object",
    children: {
      // The integer the tests edit.
      a: { type: "int", minimum: 0, maximum: 100, apply: "reload" },
      name: { type: "string", apply: "live" },
    },
  },
}
''';

/// A small config with a comment, for the pipeline tests.
const String testConfigSource = '''
{
  // the integer
  a: 1,
  name: "demo",
}
''';

/// The error a future throws, or `null` when it completes —
/// the same helper `aiset_storage_io` uses for its outcome-class
/// assertions.
Future<Object?> captureError(Future<Object?> future) =>
    future.then<Object?>((_) => null, onError: (Object e) => e);
