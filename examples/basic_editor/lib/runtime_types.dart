/// The neutral types of `examples/basic_editor`'s runtime seam
/// (stage-3 slices 3f and 3g).
///
/// `main.dart` and `settings_connection.dart` reach `dart:io`,
/// `dart:js_interop` and the two storage packages only through the
/// conditional export in `runtime_source.dart`; all of its
/// implementations return one of these web-safe
/// values, so the SAME source compiles for a native device and for a
/// browser bundle. The only library type here is
/// `aiset_core`'s [AisetStorage] — pure Dart (`SPEC.md` LIB-03) —
/// never the `dart:io` or the browser adapter class.
library;

import 'package:aiset_core/aiset_core.dart';

/// The example's own document id. A user-facing identifier, never a
/// path (`SPEC.md` amendment 2's allowlist rule); where the bytes
/// physically live is the chosen adapter's business.
const String kSettingsDocumentId = 'basic_editor.settings';

/// What the platform seam had to offer: a `local` storage adapter, or
/// an honest decline. The union is closed (a target with
/// neither a native file nor a browser localStorage gets the
/// decline).
sealed class RuntimeSource {
  /// All variants are constructed by the seam.
  const RuntimeSource();
}

/// A constructed [storage] adapter plus where its document physically
/// lives.
///
/// [storage] is typed as the web-safe [AisetStorage] port,
/// not the concrete `AisetNativeFileStorage`, so the shared code needs
/// no `dart:io` import. [path] is host-facing (the startup note
/// and the README's reset instruction show it); it is deliberately not part of
/// any values-free audit surface — the bootstrap's own summary never
/// names a path (`SPEC.md` amendments 26 and 36).
final class RuntimeFileSource extends RuntimeSource {
  /// Pairs the constructed [storage] with its document [path].
  const RuntimeFileSource({required this.storage, required this.path});

  /// The `local` storage adapter (concretely
  /// `AisetNativeFileStorage`, here as the web-safe port).
  final AisetStorage storage;

  /// The runtime document file path inside the resolved runtime
  /// directory.
  final String path;
}

/// The browser's `local`/`web_local_storage`
/// adapter: a constructed [storage] plus the host-facing
/// [locationDescription] of where the document lives (the
/// platform storage, never a path — a browser has none).
///
/// Like [RuntimeFileSource.storage], [storage] is the web-safe
/// [AisetStorage] port, so the shared code imports neither
/// `dart:io` nor the storage package. Being this variant is the
/// signal that the host must register the document with the
/// pipeline's explicitly limited single-writer mode
/// (`allowSingleWriterStorage`, `SPEC.md` amendment 10): the
/// localStorage adapter honestly declares `conditionalWrite:
/// false`, so the pipeline would refuse every write through
/// it without the host's explicit acceptance of that
/// documented limit — one browsing context per document only.
final class RuntimeWebSource extends RuntimeSource {
  /// Pairs the constructed [storage] with its [locationDescription].
  const RuntimeWebSource({required this.storage, required this.locationDescription});

  /// The `local` storage adapter (concretely
  /// `AisetWebLocalStorageStorage`, here as the web-safe port).
  final AisetStorage storage;

  /// A human line naming the browser storage for the
  /// startup note and the README's reset instruction. Host-facing,
  /// like [RuntimeFileSource.path], and never part of a values-free
  /// audit surface.
  final String locationDescription;
}

/// This build has no local storage this example demonstrates
/// to offer (a target with neither `dart:io` nor a browser): the
/// example says so instead of faking persistence.
final class RuntimeUnavailable extends RuntimeSource {
  /// Declines with the [reason] the information screen shows.
  const RuntimeUnavailable({required this.reason});

  /// The honest explanation for the information screen.
  final String reason;
}
