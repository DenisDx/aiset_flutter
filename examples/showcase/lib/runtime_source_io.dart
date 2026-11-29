/// The native implementation of `examples/showcase`'s runtime
/// seam (stage-4 slice 4g; the T-91d2d resolution order; the real
/// `.back` backup chain and the file export target of `SPEC.md`
/// amendments 11 and 27).
///
/// Compiled only where `dart:io` exists — mobile, desktop and CLI
/// Flutter builds — via the conditional export in
/// `runtime_source.dart`; a browser build gets the
/// `web_local_storage` variant instead. This is the ONE file in the
/// example that imports `dart:io`, `aiset_storage_io` and
/// `path_provider`.
library;

import 'dart:io';

import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';

import 'runtime_types.dart';

/// Asks the platform for this app's own documents directory, or
/// answers `null` when it cannot be had.
///
/// This is the seam [openRuntimeSource] takes so the
/// platform-plugin tier is testable on the VM, where the plugin has no
/// implementation at all.
typedef DocumentsDirResolver = Future<String?> Function();

/// The production [DocumentsDirResolver]: `path_provider`'s documents
/// directory of this app.
///
/// The `catch` is deliberately broad. The plugin throws
/// `MissingPluginException` under `flutter test` on the VM, the platform
/// channel can throw `PlatformException` on a device, and an
/// unsupported desktop simply has no implementation — all of
/// them mean the same thing here: no platform default, so the caller
/// falls through to the working directory. A failing plugin must
/// never break the demo.
Future<String?> _documentsDirectory() async {
  try {
    return (await getApplicationDocumentsDirectory()).path;
  } on Object catch (_) {
    return null;
  }
}

/// Resolves the runtime directory and opens the native-file adapter
/// for the example's document. See
/// [resolveRuntimeDirectory] for the order it applies.
///
/// The answer is a [Future] because the platform tier is a
/// plugin call; `settings_connection.dart` awaits it through
/// its `FutureOr` seam parameter, which is why the web and stub
/// variants of this seam may keep answering synchronously.
///
/// Like the web and stub variants of this seam, this one never throws
/// for a location: a platform that answers nothing gets the
/// working-directory fallback and an honest path, never a fake
/// persistence claim.
///
/// The stage-4 difference from `basic_editor` is
/// what this variant ATTACHES to the [RuntimeFileSource]:
///  * the [ExportTarget] — the example's real `AisetExportSink` writes a
///    SEPARATE file beside the document (Save-As semantics,
///    `SPEC.md` amendment 27); the working file is never the target, so
///    an export cannot clobber live state;
///  * the last-known-good seam — `AisetNativeFileStorage` implements
///    `aiset_storage_io`'s `AisetBackupChain`, so the chain's
///    `loadLkg` is wired as [RuntimeFileSource.lastKnownGood]
///    and the LKG panel genuinely recovers on this platform (the bootstrap
///    consults it only because the adapter declares `loadLkg`).
Future<RuntimeSource> openRuntimeSource({
  DocumentsDirResolver? resolver,
}) async {
  final (directory, resolvedBy) = await resolveRuntimeDirectory(
    configured: const String.fromEnvironment('AISET_RUNTIME_DIR'),
    resolver: resolver ?? _documentsDirectory,
    fallbackDirectory: Directory.current.path,
  );
  final documentPath = '$directory/settings.json5';
  debugPrint('showcase: runtime directory [$resolvedBy] -> $directory');
  // The shipped defaults (backup depth 5, the baseline-parity chain): the
  // example demonstrates the REAL adapter, and the capabilities it declares
  // are the STO-04 note the app prints at startup.
  final storage = AisetNativeFileStorage(documentPath);
  return RuntimeFileSource(
    storage: storage,
    path: documentPath,
    exportTarget: buildExportTarget(directory),
    // The `.back` chain's newest valid backup; `loadLkg()` throws
    // `NO_VALID_BACKUP` when none qualifies. It is READ and reported, never
    // written over the current source (SPEC.md amendment 11).
    lastKnownGood: storage.loadLkg,
  );
}

/// The runtime-directory resolution order of [openRuntimeSource],
/// without the adapter: the chosen runtime directory plus the name of
/// the tier that answered.
///
///  1. `configured` — the compile-time
///     `--dart-define=AISET_RUNTIME_DIR=/abs/path` value when non-empty.
///     The explicit host override wins over the platform, exactly as it
///     did before T-91d2d;
///  2. `aiset_runtime` under the directory [resolver]
///     reports — in a real build the app's own documents
///     directory from `path_provider`, which is writable on Android
///     (and iOS and the desktops). This is the default tier that lets an
///     Android build run with no `--dart-define`;
///  3. `aiset_runtime` under [fallbackDirectory] — the process working
///     directory. The last resort for a target where the plugin answers
///     nothing, which is what a `flutter test` run on the VM sees.
///
/// Every input is explicit so a test can pin the two tiers the plugin does
/// not decide: [configured] is the define value (empty when the build defines
/// none), [resolver] the platform tier and [fallbackDirectory] the working
/// directory of tier three. [openRuntimeSource] is the production caller and
/// passes the real define and the real CWD.
Future<(String directory, String resolvedBy)> resolveRuntimeDirectory({
  required String configured,
  required DocumentsDirResolver resolver,
  required String fallbackDirectory,
}) async {
  if (configured.isNotEmpty) {
    return (configured, 'dart-define AISET_RUNTIME_DIR');
  }
  final documents = await resolver();
  if (documents != null && documents.isNotEmpty) {
    return ('$documents/aiset_runtime', 'path_provider documents directory');
  }
  return ('$fallbackDirectory/aiset_runtime', 'working directory fallback');
}

/// The native export target: writes the exported text into a
/// SEPARATE file (`exported.json5`) inside [directory], never over the
/// working document. The directory is the same runtime directory
/// [openRuntimeSource] resolved, so the copy lives beside the document it
/// copies — the honest on-disk half of the §D2 Save-As contract.
///
/// A failure is NOT swallowed: it throws so `settings_connection.dart`'s
/// `AisetExportSink` converts it into the typed
/// `AisetSinkOutcome(success: false, failureCode: …)` the panel paints (§D2:
/// the host's own code, never a fake success).
ExportTarget buildExportTarget(String directory) {
  return ExportTarget(
    write: (String text) async {
      final file = File('$directory/exported.json5');
      final parent = file.parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
      // The bytes are written verbatim — whatever the seam request's
      // flags chose to include, the host re-encodes nothing.
      await file.writeAsString(text, flush: true);
    },
    description: 'file $directory/exported.json5 (beside the document; '
        'never the working file itself)',
  );
}
