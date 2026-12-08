// Shared fixtures for the stage-3a controller tests: one descriptor
// with localized text, a secret member, a
// const/read-only/required trio, a dynamic-key object and a string
// array, plus the document that is valid for it, and a bootstrap
// helper.
//
// The secret marker is `Vkk…` and no open value shares its first
// characters, so a no-leak scan over the marker prefixes proves
// both directions: the marker nowhere, the open values still present
// (the functional suites' scan shape).
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';

/// The descriptor of the controller scenarios.
const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-s3a",
  config_version: "1",
  root: {
    type: "object",
    children: {
      volume: {
        type: "int", default: 5, minimum: 0, maximum: 10, apply: "live",
        title: "Volume",
        description: { default: "en", text: { en: "Playback volume", ru: "Gromkost" } },
      },
      voice: { type: "string", title: "Voice", description: "Which voice speaks" },
      api: {
        type: "object",
        children: {
          token: { type: "string", secret: true },
          endpoint: { type: "string", default: "https://inside.invalid" },
        },
      },
      pinned: { type: "string", const: "fixed-value" },
      locked: { type: "string", read_only: true },
      must: { type: "int", required: true },
      tags: { type: "array", title: "Tags", children: { type: "string" } },
      profiles: { type: "object", key_pattern: "^p.*", additional_children: { type: "int" } },
      extra: { type: "string" },
    },
  }
}
''';

/// A document [kDescriptor] accepts.
const String kDocument = '''
{
  // the loudness knob
  volume: 3,
  voice: "amy",
  api: { token: "VkkTopSecret9", endpoint: "https://inside.invalid" },
  pinned: "fixed-value",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha", "beta"],
  profiles: { p1: 2 },
}
''';

/// The secret value of [kDocument]; the no-leak scans derive their
/// prefixes from it.
const String kSecretMarker = 'VkkTopSecret9';

/// The paths the permission tests walk.
const List<String> kAllPaths = [
  '', '/volume', '/voice', '/api', '/api/token', '/pinned', '/locked',
  '/must', '/tags', '/tags/0', '/profiles', '/profiles/p1',
];

/// The controller over a FRESH memory store seeded with [kDocument],
/// as [principal] (fully permitted by default). The caller's
/// [store] is kept so a scenario can read or externally rewrite the
/// stored bytes. [service] bootstraps the document into an
/// EXISTING service — how a second "window" shares one runtime.
Future<AisetEditorController> openController({
  Principal? principal,
  String? locale,
  AisetSearchLanguageMode languageMode = AisetSearchLanguageMode.localeAndDefault,
  AisetMemoryStorage? store,
  AisetService? service,
}) async {
  final storage = store ?? AisetMemoryStorage(initialText: kDocument);
  final result = await AisetBootstrap(
    source: AisetBootstrapSourceMemory(storage),
    documentId: 'cfg',
    principal: principal ?? Principal.demo(),
    descriptorSource: kDescriptor,
    service: service,
  ).run();
  final session = result.session;
  if (session == null) {
    throw StateError(
        'bootstrap failed: ${result.outcome.label} ${result.failure?.code ?? ''}');
  }
  return AisetEditorController.fromBootstrap(
    session,
    locale: locale,
    searchLanguageMode: languageMode,
  );
}

/// Every serialized field of [results], for the no-leak scans.
String renderSearchRows(AisetSearchResults results) {
  final out = StringBuffer();
  for (final hit in results.hits) {
    out
      ..writeln(hit.path)
      ..writeln(hit.key)
      ..writeln(hit.title)
      ..writeln(hit.description)
      ..writeln(hit.valueText)
      ..writeln(hit.matchedOn.join(','));
  }
  return out.toString();
}

/// The prefixes of [value] of length 3 to length-1: the scan shape
/// the functional suites use, so a value clipped into a message
/// still fails the check.
List<String> markerPrefixes(String value) => [
      for (var length = 3; length < value.length; length++) value.substring(0, length),
    ];
