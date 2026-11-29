/// The neutral types of `examples/showcase`'s runtime seam
/// (stage-4 slice 4g, `SPEC.md` amendment 27).
///
/// `settings_connection.dart` reaches `dart:io`, `dart:js_interop`
/// and the two storage packages only through the conditional export
/// in `runtime_source.dart`; every implementation returns one of
/// these web-safe values, so the SAME source compiles for a native
/// device and for a browser bundle. The only library type here
/// is `aiset_core`'s [AisetStorage] — pure Dart (`SPEC.md` LIB-03) —
/// never the `dart:io` or the browser adapter class.
///
/// The showcase adds one thing `basic_editor` does not have: each
/// local variant carries the platform's [ExportTarget], because
/// the example's real `AisetExportSink` must write where the platform
/// genuinely stores — a file in the runtime directory
/// natively, a separate localStorage key in the browser.
library;

import 'package:aiset_core/aiset_core.dart';

/// The example's own document id. A user-facing identifier, never a
/// path (`SPEC.md` amendment 2's allowlist rule); where
/// the bytes physically live is the chosen adapter's business.
const String kSettingsDocumentId = 'hk.emertech.showcase.settings';

/// What the platform seam had to offer: a `local` storage adapter
/// plus the platform's export target, or an honest decline. The
/// union is closed (a target with neither a native file nor a
/// browser localStorage gets the decline).
sealed class RuntimeSource {
  /// All variants are constructed by the seam.
  const RuntimeSource();
}

/// One platform's answer to "where does a host write an exported
/// copy?" — the backing store of the showcase's real
/// `AisetExportSink`. It carries only the platform's write and a
/// description, so the shared code names no `dart:io` file and no
/// browser storage object.
final class ExportTarget {
  /// Pairs the platform's [write] with its [description].
  const ExportTarget({required this.write, required this.description});

  /// Writes the exported text. A failure THROWS; the sink converts
  /// it into the honest typed refusal the panel paints (§D2: the
  /// host's own failure code, never a fake success).
  final Future<void> Function(String text) write;

  /// Where the copy goes, for the startup note and the README's
  /// reset instruction. Host-facing prose, never a values-free
  /// audit field.
  final String description;
}

/// A constructed [storage] adapter, where its document physically
/// lives, the platform's [exportTarget], and — when the adapter
/// really owns a backup chain — the last-known-good
/// loader of `SPEC.md` amendment 11.
///
/// [storage] is typed as the web-safe [AisetStorage] port, not the
/// concrete `AisetNativeFileStorage`, so the shared code needs no
/// `dart:io` import. [path] is host-facing (the startup note and the
/// README's reset instruction show it); it is deliberately not part
/// of any values-free audit surface — the bootstrap's own summary
/// never names a path (`SPEC.md` amendments 26 and 36).
///
/// [lastKnownGood] is non-null ONLY when the resolved adapter
/// implements `aiset_storage_io`'s `AisetBackupChain`: the bootstrap
/// consults the seam only when the adapter declares
/// `loadLkg`, so wiring it for an adapter without a chain
/// would be a promise the platform cannot keep. With no chain the
/// field is `null` and the LKG panel honestly reports
/// `unavailable` (`SPEC.md` amendment 11, D-06 platform honesty).
final class RuntimeFileSource extends RuntimeSource {
  /// Pairs the constructed [storage] with its document [path], the
  /// platform's [exportTarget] and the optional [lastKnownGood] seam.
  const RuntimeFileSource({
    required this.storage,
    required this.path,
    required this.exportTarget,
    this.lastKnownGood,
  });

  /// The `local` storage adapter (concretely
  /// `AisetNativeFileStorage`, here as the web-safe port).
  final AisetStorage storage;

  /// The runtime document file path inside the resolved runtime
  /// directory.
  final String path;

  /// The native export target: a file beside the document, never
  /// the document itself (Save-As semantics, §D2).
  final ExportTarget exportTarget;

  /// The backup chain's last-known-good loader, or `null` when
  /// the adapter owns no chain.
  final AisetLastKnownGoodLoader? lastKnownGood;
}

/// The browser's `local`/`web_local_storage` adapter: a constructed
/// [storage] plus the host-facing [locationDescription] of where the
/// document lives (the platform storage, never a path — a browser
/// has none).
///
/// Like [RuntimeFileSource.storage], [storage] is the web-safe
/// [AisetStorage] port, so the shared code imports neither
/// `dart:io` nor the storage package. Being this variant is the
/// signal that the host must register the document with the
/// pipeline's explicitly limited single-writer mode
/// (`allowSingleWriterStorage`, `SPEC.md` amendment 10): the
/// localStorage adapter honestly declares `conditionalWrite:
/// false`, so the pipeline would refuse every write through it
/// without the host's explicit acceptance of that documented
/// limit — one browsing context per document only.
///
/// This variant carries NO last-known-good seam by design: the
/// adapter declares `load_lkg: false`, so on the web the LKG
/// panel reports `unavailable` — the honest capability answer,
/// never a faked chain.
final class RuntimeWebSource extends RuntimeSource {
  /// Pairs the constructed [storage] with its [locationDescription]
  /// and the platform's [exportTarget].
  const RuntimeWebSource({
    required this.storage,
    required this.locationDescription,
    required this.exportTarget,
  });

  /// The `local` storage adapter (concretely
  /// `AisetWebLocalStorageStorage`, here as the web-safe port).
  final AisetStorage storage;

  /// A human line naming the browser storage for the startup note
  /// and the README's reset instruction. Host-facing, like
  /// [RuntimeFileSource.path], and never part of a values-free
  /// audit surface.
  final String locationDescription;

  /// The web export target: a SEPARATE localStorage key, so an
  /// export is a real copy that never overwrites the working
  /// document (Save-As semantics on the web, §D2).
  final ExportTarget exportTarget;
}

/// The ephemeral `memory` adapter (`SPEC.md` amendment 10's
/// `memory` mode: "the ephemeral store, for temporary documents and
/// tests"). The running example never produces this variant —
/// it is what the example's OWN suite hands the
/// connection glue so the SAME widget and the
/// SAME `connectShowcaseRuntime` run over a substitute adapter
/// (the 4g test harness, `test/smoke_test.dart`'s header). The
/// connection function maps it to
/// `AisetBootstrapSourceMemory`, never to a `local` mode the
/// store does not declare.
final class RuntimeMemorySource extends RuntimeSource {
  /// Pairs the constructed [storage] with an [exportTarget] and
  /// the [locationDescription] the startup note shows.
  const RuntimeMemorySource({
    required this.storage,
    required this.exportTarget,
    required this.locationDescription,
  });

  /// The `memory` storage adapter (concretely
  /// `AisetMemoryStorage`, here as the web-safe port).
  final AisetStorage storage;

  /// A no-op export target for the test substitute; the
  /// native and web variants carry the real one.
  final ExportTarget exportTarget;

  /// A host-facing line naming the ephemeral store.
  final String locationDescription;
}

/// This build has no local storage this example demonstrates to
/// offer (a target with neither `dart:io` nor a browser): the
/// example says so instead of faking persistence.
final class RuntimeUnavailable extends RuntimeSource {
  /// Declines with the [reason] the information screen shows.
  const RuntimeUnavailable({required this.reason});

  /// The honest explanation for the information screen.
  final String reason;
}
