// Shared fixtures for the slice-3b widget tests: a
// NON-TRIVIAL two-level descriptor exercising the indicator set
// (required / read-only / const / secret), the enum and bool
// scalar types, an object with a DEFAULTED child, a
// dynamic-keyed object, a string array, plus the SIX
// leaf states of `SPEC.md` amendment 2 (absent / explicit null /
// false / 0 / "" / default-applied) all in ONE document.
//
// The secret marker is `Vkk…` and no open value shares
// its first characters, so the widget-level no-leak scan
// (SEC-01) derives its prefixes from it: a hidden principal must
// see neither the marker nor any 3+ character prefix of it
// in the rendered text, while the open values stay.
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';

/// The widget-scenario descriptor.
const String kRenderDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-s3b",
  config_version: "1",
  root: {
    type: "object",
    children: {
      ui: {
        type: "object",
        title: "Interface",
        children: {
          volume: { type: "int", default: 5, minimum: 0, maximum: 10, apply: "live",
            title: { default: "en", text: { en: "Volume", ru: "Gromkost" } } },
          voice: { type: "string", nullable: true, title: "Voice",
            description: "Which voice speaks" },
          mode: { type: "string", title: "Mode", enum: ["eco", "sport"], default: "eco" },
          sound: { type: "bool", title: "Sound" },
        },
      },
      api: {
        type: "object",
        title: "Connection",
        children: {
          token: { type: "string", secret: true, title: "Token" },
          host: { type: "string", title: "Host", default: "localhost" },
        },
      },
      pinned: { type: "string", const: "fixed", title: "Pinned" },
      locked: { type: "string", read_only: true, title: "Locked" },
      must: { type: "int", required: true, title: "Must" },
      tags: { type: "array", title: "Tags", children: { type: "string" } },
      profiles: { type: "object", key_pattern: "^p.*", additional_children: { type: "int" } },
      extra: { type: "string", title: "Extra" },
    },
  }
}
''';

/// A document [kRenderDescriptor] accepts. The six leaf
/// states, each at its own pointer:
///  * absent          — /extra (declared, not stored here)
///  * explicit null   — /ui/voice
///  * false           — /ui/sound
///  * 0               — /ui/volume
///  * ""              — /api/host
///  * default-applied — /ui/mode (the document has no `mode`
///    key at all; the effective view materializes the descriptor's
///    default, so the row shows the DEFAULT marker,
///    a treatment distinct from the stored 0/""/null/false/absent
///    rows above)
const String kSixLeafDocument = '''
{
  // the loudness knob
  ui: {
    volume: 0,
    voice: null,
    sound: false,
  },
  api: { token: "VkkTopSecret9", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha"],
  profiles: { p1: 2 },
}
''';

/// The secret value of [kSixLeafDocument]; the no-leak scans
/// derive their prefixes from it.
const String kRenderSecretMarker = 'VkkTopSecret9';

/// The controller over a FRESH memory store seeded with
/// [kSixLeafDocument], as [principal] (fully permitted by
/// default). The caller's [store] is kept so a scenario can read or
/// externally rewrite the stored bytes.
Future<AisetEditorController> openRenderController({
  Principal? principal,
  String? locale,
  AisetMemoryStorage? store,
}) async {
  final storage = store ?? AisetMemoryStorage(initialText: kSixLeafDocument);
  final result = await AisetBootstrap(
    source: AisetBootstrapSourceMemory(storage),
    documentId: 'cfg',
    principal: principal ?? Principal.demo(),
    descriptorSource: kRenderDescriptor,
  ).run();
  final session = result.session;
  if (session == null) {
    throw StateError(
        'bootstrap failed: ${result.outcome.label} ${result.failure?.code ?? ''}');
  }
  return AisetEditorController.fromBootstrap(session, locale: locale);
}

/// The prefixes of [value] of length 3 to length-1: the scan shape
/// the suite family uses, so a value clipped into a label still
/// fails the check.
List<String> markerPrefixes(String value) => [
      for (var length = 3; length < value.length; length++) value.substring(0, length),
    ];
