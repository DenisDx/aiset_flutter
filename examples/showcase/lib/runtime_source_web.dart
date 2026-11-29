/// The web implementation of `examples/showcase`'s runtime
/// seam (stage-4 slice 4g): the `aiset_storage_web`
/// `local`/`web_local_storage` adapter over the browser's own
/// localStorage (`SPEC.md` amendment 10's Web option, acceptance
/// STO-04), plus the browser export target of `SPEC.md`
/// amendment 27.
///
/// Compiled where `dart:io` is absent and `dart:js_interop` is
/// present — a `flutter build web` bundle — via the conditional
/// export in `runtime_source.dart`. Like the io variant, this is the
/// ONLY file in the example that imports its storage
/// package (`aiset_storage_web` is pure Dart with the real
/// browser bindings behind the package's own conditional facade, so
/// the import itself is safe; the conditional export keeps the
/// choice of backend explicit).
///
/// Semantics mirror `runtime_source_io.dart` exactly, with
/// the browser's own durable place instead of a file:
///
///  * `dart:define`-free configuration: there is no file system to
///    point at; the localStorage key carries the app namespace plus
///    the document id (`SPEC.md` amendment 10's Web identity rule);
///  * the seed is handled by the bootstrap's `createIfAbsent` over a
///    CONFIRMED absence only (DEM-01): on this backend an absent key is
///    `getItem` returning `null`, which the adapter answers
///    `NOT_FOUND`; a failed or blocked read is a reported storage error,
///    never an absence, so a first-load seed never overwrites and never
///    follows a read error;
///  * persistence is real: localStorage outlives the reload, and it is
///    browser-profile storage a user action clears — export remains the
///    backup path (`SPEC.md` amendment 10: clearing user storage is not
///    impossible data loss).
///
/// The stage-4 differences from `basic_editor`:
///
///  * the export target writes the copy into a SEPARATE localStorage key
///    (`aiset.showcase.export`), so an export is a real durable copy that
///    never overwrites the working document — the web spelling of §D2's
///    Save-As semantics. The README names the key; clearing browser
///    site data clears both;
///  * there is deliberately NO last-known-good seam on this
///    variant: the `web_local_storage` adapter declares
///    `load_lkg: false`, so the LKG panel honestly reports
///    `unavailable` (`SPEC.md` amendment 11's capability-honesty
///    rule). The example does NOT fake a backup chain the
///    platform does not give it.
///
/// The adapter declares `conditionalWrite: false` and
/// `crossContextConcurrency: false`: the check-then-write is
/// uninterrupted only WITHIN this document, and another tab of the
/// same origin can overwrite it. That is why
/// `settings_connection.dart` registers the document with the
/// pipeline's explicitly limited single-writer mode — the honest
/// shape of `SPEC.md` amendment 10, and the adapter's
/// capabilities note, printed at startup, states the limitation on
/// every surface.
library;

import 'dart:async' show FutureOr;

import 'package:aiset_storage_web/aiset_storage_web.dart';

import 'runtime_types.dart';

/// The example's app namespace on the Web: it names the
/// localStorage key segment (`aiset/{namespace}/{documentId}`), so
/// two different apps on one origin do not collide.
const String kSettingsNamespace = 'aiset-showcase';

/// The export copy's own key, deliberately OUTSIDE the
/// `aiset/{namespace}/` document-key layout the adapter
/// owns: the export is a host artifact, not a second
/// document of the pipeline, and its key is stable for the README's
/// reset instruction.
const String kExportStorageKey = 'aiset.showcase.export';

/// Opens the `web_local_storage` adapter for the example's document
/// and attaches the browser export target. The seam answers a
/// [FutureOr] shape shared with the native variant; the web answer
/// needs no platform call, so it is synchronous.
FutureOr<RuntimeSource> openRuntimeSource() {
  // The shipped defaults (`AisetWebLocalStorageSettings` carries the
  // default limits profile): the example demonstrates the real
  // adapter, and the capabilities it declares are the STO-04 note the app
  // prints at startup.
  final storage = AisetWebLocalStorageStorage.forDocument(
    namespace: kSettingsNamespace,
    documentId: kSettingsDocumentId,
  );
  return RuntimeWebSource(
    storage: storage,
    locationDescription: 'browser localStorage '
        '(this browser profile only; the document key is '
        '"${storage.storageKey}")',
    exportTarget: buildExportTarget(storage.backend),
  );
}

/// The browser export target: writes the copy verbatim into the
/// SEPARATE [kExportStorageKey] of the same localStorage the
/// document adapter reads and writes — a real durable copy, never a
/// second write of the working document.
///
/// The backend throws [AisetWebStorageException] for a
/// quota rejection, a blocked context and every other platform
/// failure; the sink in `settings_connection.dart` converts
/// the throw into the honest typed refusal the panel paints (§D2).
ExportTarget buildExportTarget(AisetWebStorageBackend backend) {
  return ExportTarget(
    write: (String text) async {
      backend.setItem(kExportStorageKey, text);
    },
    description: 'browser localStorage key "$kExportStorageKey" '
        '(a separate copy; the working document key is untouched)',
  );
}
