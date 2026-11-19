/// The native implementation of `examples/basic_editor`'s runtime
/// seam (stage-3 slice 3f; the writable default is T-91d2d): the
/// `aiset_storage_io` `local`/native-file adapter over a per-app
/// runtime directory (`SPEC.md` amendments 10 and 11, acceptance
/// STO-04, `SPEC_.md` amendment 48.3).
///
/// Compiled only where `dart:io` exists — mobile, desktop and CLI
/// Flutter builds — via the conditional export in
/// `runtime_source.dart`; a browser build gets the
/// `web_local_storage` variant instead. This is the ONE file in
/// the example that imports `dart:io`, `aiset_storage_io` and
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
/// `MissingPluginException` under `flutter test` on the VM, the
/// platform channel can throw `PlatformException` on a device, and an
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
/// [resolver] is the test seam of the platform tier; production
/// passes nothing and gets `path_provider`. The directory that
/// actually won is observable three ways: it is printed
/// together with the tier that produced it, it is the returned
/// [RuntimeFileSource.path], and it is what the startup
/// note of `main.dart` shows as the runtime location.
///
/// Like the web and stub variants of this seam, this one
/// never throws for a location: a platform that answers
/// nothing gets the working-directory fallback and an honest
/// path, never a fake persistence claim.
Future<RuntimeSource> openRuntimeSource({
  DocumentsDirResolver? resolver,
}) async {
  final (directory, resolvedBy) = await resolveRuntimeDirectory(
    configured: const String.fromEnvironment('AISET_RUNTIME_DIR'),
    resolver: resolver ?? _documentsDirectory,
    fallbackDirectory: Directory.current.path,
  );
  final documentPath = '$directory/settings.json5';
  debugPrint('basic_editor: runtime directory '
      '[$resolvedBy] -> $directory');
  // The shipped defaults (backup depth 5, the baseline-parity
  // chain): the example demonstrates the real adapter, and the
  // capabilities it declares are the STO-04 note the app
  // prints at startup.
  return RuntimeFileSource(
    storage: AisetNativeFileStorage(documentPath),
    path: documentPath,
  );
}

/// The runtime-directory resolution order of [openRuntimeSource],
/// without the adapter: the chosen runtime directory plus the name
/// of the tier that answered.
///
///  1. `configured` — the compile-time
///     `--dart-define=AISET_RUNTIME_DIR=/abs/path` value when non-empty.
///     The explicit host override wins over the platform, exactly as it
///     did before T-91d2d;
///  2. `aiset_runtime` under the directory [resolver]
///     reports — in a real build the app's own documents
///     directory from `path_provider`, which is writable on Android
///     (and iOS and the desktops). This is the new default
///     tier that lets an Android build run with no
///     `--dart-define`;
///  3. `aiset_runtime` under [fallbackDirectory] — the
///     process working directory. The last resort for a
///     target where the plugin answers nothing, which is
///     what a `flutter test` run on the VM sees.
///
/// Every input is explicit so a test can pin the two tiers
/// the plugin does not decide: [configured] is the define
/// value (empty when the build defines none), [resolver] the platform
/// tier and [fallbackDirectory] the working directory of tier
/// three. [openRuntimeSource] is the production caller and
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
