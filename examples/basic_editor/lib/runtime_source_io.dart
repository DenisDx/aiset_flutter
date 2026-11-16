/// The native implementation of `examples/basic_editor`'s runtime
/// seam (stage-3 slice 3f): the `aiset_storage_io`
/// `local`/native-file adapter over a per-app runtime directory
/// (`SPEC.md` amendments 10 and 11, acceptance STO-04).
///
/// Compiled only where `dart:io` exists — mobile, desktop and CLI
/// Flutter builds — via the conditional export in
/// `runtime_source.dart`; a browser build gets the
/// `web_local_storage` variant instead. This is the ONE file in
/// the example that imports `dart:io` and `aiset_storage_io`.
library;

import 'dart:io';

import 'package:aiset_storage_io/aiset_storage_io.dart';

import 'runtime_types.dart';

/// Opens the native-file adapter for the example's document.
///
/// The runtime directory resolves in the documented order:
///
///  1. the compile-time `--dart-define=AISET_RUNTIME_DIR=/abs/path`
///     value when non-empty;
///  2. otherwise an `aiset_runtime/` directory under the process's
///     current working directory.
///
/// No location plugin (`path_provider` and friends) is pulled in —
/// the example stays a zero-extra-dependency connection story, the
/// README spells both locations, and resetting the state is deleting
/// the directory. The parent directory need not exist: the adapter
/// creates it on the first committed write, so a first run on a fresh
/// machine needs no manual `mkdir`.
RuntimeSource openRuntimeSource() {
  const configured = String.fromEnvironment('AISET_RUNTIME_DIR');
  final directory = configured.isNotEmpty
      ? configured
      : '${Directory.current.path}/aiset_runtime';
  final documentPath = '$directory/settings.json5';
  // The shipped defaults (backup depth 5, the baseline-parity
  // chain): the example demonstrates the real adapter, and the
  // capabilities it declares are the STO-04 note the app
  // prints at startup.
  return RuntimeFileSource(
    storage: AisetNativeFileStorage(documentPath),
    path: documentPath,
  );
}
