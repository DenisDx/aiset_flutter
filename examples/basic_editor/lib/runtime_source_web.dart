/// The web implementation of `examples/basic_editor`'s runtime
/// seam (stage-3 slice 3g): the `aiset_storage_web`
/// `local`/`web_local_storage` adapter over the browser's own
/// localStorage (`SPEC.md` amendment 10's Web option, acceptance
/// STO-04).
///
/// Compiled where `dart:io` is absent and `dart:js_interop` is
/// present — a `flutter build web` bundle — via the conditional
/// export in `runtime_source.dart`. Like the io variant, this is the
/// ONLY file in the example that imports its storage package
/// (`aiset_storage_web` is pure Dart with the real browser
/// bindings behind the package's own conditional facade, so the
/// import itself is safe; the conditional export keeps the
/// choice of backend explicit).
///
/// Semantics mirror `runtime_source_io.dart` exactly, with the
/// browser's own durable place instead of a file:
///
///  * `dart:define`-free configuration: there is no file
///    system to point at; the localStorage key carries the
///    app namespace plus the document id
///    (`SPEC.md` amendment 10's Web identity rule);
///  * the seed is handled by the bootstrap's `createIfAbsent`
///    over a CONFIRMED absence only (DEM-01): on this
///    backend an absent key is `getItem` returning `null`, which
///    the adapter answers `NOT_FOUND`; a failed or blocked
///    read is a reported storage error, never an absence, so a
///    first-load seed never overwrites and never follows
///    a read error;
///  * persistence is real: localStorage outlives
///    the reload, and it is browser-profile storage a user
///    action clears — export remains the backup path
///    (`SPEC.md` amendment 10: clearing user storage is not
///    impossible data loss).
///
/// The adapter declares `conditionalWrite: false` and
/// `crossContextConcurrency: false`: the check-then-write is
/// uninterrupted only WITHIN this document, and another tab of
/// the same origin can overwrite it. That is why
/// `settings_connection.dart` registers the document with the
/// pipeline's explicitly limited single-writer mode — the honest
/// shape of `SPEC.md` amendment 10 ("a legacy
/// single-writer adapter is allowed only as an explicitly limited
/// mode that must not claim concurrency protection"), and
/// the adapter's capabilities note, printed at startup, states the
/// limitation on every surface.
library;

import 'package:aiset_storage_web/aiset_storage_web.dart';

import 'runtime_types.dart';

/// The example's app namespace on the Web: it names the
/// localStorage key segment (`aiset/{namespace}/{documentId}`),
/// so two different apps on one origin do not collide.
const String kSettingsNamespace = 'basic-editor';

/// Opens the `web_local_storage` adapter for the example's document.
RuntimeSource openRuntimeSource() {
  // The shipped defaults (`AisetWebLocalStorageSettings`
  // carries the default limits profile): the
  // example demonstrates the real adapter, and the capabilities it
  // declares are the STO-04 note the app prints at startup.
  return RuntimeWebSource(
    storage: AisetWebLocalStorageStorage.forDocument(
      namespace: kSettingsNamespace,
      documentId: kSettingsDocumentId,
    ),
    locationDescription: 'browser localStorage '
        '(this browser profile only; the document key is '
        '"aiset/$kSettingsNamespace/$kSettingsDocumentId")',
  );
}
