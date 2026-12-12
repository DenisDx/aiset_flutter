/// The compile-smoke entrypoint of `aiset_flutter`'s web IO layer.
///
/// This file exists to be COMPILED, not run from the VM:
/// `dart compile js web/compile_smoke.dart` builds the browser branch of the
/// conditional import against the REAL `package:web` bindings, which is
/// this slice's proof that the web default Export sink and Import reader
/// are type-correct in a container with no browser.
///
/// IMPORTANT, and easy to get wrong: this package depends on Flutter, so
/// the PLAIN `dart compile js` is not the right command — without the
/// Flutter web platform it resolves `dart:ui` to the VM stub and fails
/// inside the SDK rather than inside this package. The proof command is
/// the shape `flutter_tools` itself uses for a web build:
///
/// ```
/// dart compile js \
///   --platform-binaries=/opt/flutter/bin/cache/flutter_web_sdk/kernel \
///   --no-source-maps web/compile_smoke.dart -o /tmp/aiset_r4a_smoke.js
/// ```
///
/// The entrypoint instantiates both defaults and issues one call on each
/// seam surface, so the compiler must type-check the whole binding path:
/// the `Blob` + `URL.createObjectURL` + `<a download>` click, the
/// deferred `setTimeout` release, the hidden `<input type="file">` with its
/// `onchange`/`oncancel` handlers, and the `File.text()` read. The DOM
/// calls themselves are only reached when a browser runs a
/// command; compiling is what proves they are correct.
library;

import 'package:aiset_flutter/aiset_flutter.dart'
    show
        AisetExportRequest,
        AisetExportSink,
        AisetImportSourceReader,
        AisetImportSourceResult,
        AisetSinkOutcome;
// The facade is deliberately NOT exported from the barrel (see
// `lib/src/io/web_io_facade.dart`), so the smoke names it by
// path: this file is an entrypoint OF the package, not a consumer of
// an implementation detail.
import 'package:aiset_flutter/src/io/web_io_facade.dart'
    show createWebExportSink, createWebImportReader;

Future<void> main() async {
  // The export path: one request in, one typed answer out, and the
  // suggested label forwarded to the browser.
  final AisetExportSink sink = createWebExportSink();
  final AisetSinkOutcome? outcome = await sink(
    const AisetExportRequest(
      text: '{ ui: { volume: 1 } } // compiled',
      suggestedName: 'cfg.json5',
      secretStripped: false,
      verbatimWithSecrets: false,
    ),
  );

  // The import path: `null` is the IO-06 cancel; a chosen
  // file carries its own name as the review label.
  final AisetImportSourceReader reader = createWebImportReader();
  final AisetImportSourceResult? picked = await reader();

  print('aiset_flutter web IO compile smoke: ${outcome?.success} '
      '${outcome?.failureCode} ${picked?.displayName} '
      '${picked?.text.length}');
}
