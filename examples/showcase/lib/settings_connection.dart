/// The connection glue of `examples/showcase` (stage-4 slice 4g,
/// `SPEC.md` amendment 27, acceptance **APP-01**).
///
/// This is the amendment-11 bootstrap sequence in platform-neutral
/// code — the same shape `basic_editor` runs — PLUS the host wires
/// this example exists to demonstrate (LIB-01, LIB-02):
///
///  1. read the two tracked seed assets ([readSeedAssets], the
///     `rootBundle` route the running app takes),
///  2. take the resolved [RuntimeSource] from the conditional seam
///     (`runtime_source.dart`) — the native-file adapter on
///     VM/desktop/mobile, the `web_local_storage` one in a browser
///     build, or the stub's honest decline on an unknown target,
///  3. run [AisetBootstrap] once, with the adapter's REAL
///     last-known-good chain when it has one — the seam rides
///     the [RuntimeFileSource] and is non-null exactly because
///     the native variant's `AisetNativeFileStorage` implements
///     `aiset_storage_io`'s `AisetBackupChain`. The browser adapter
///     declares `load_lkg: false`, gets no seam, and the LKG panel
///     honestly reports `unavailable` (`SPEC.md` amendment 11's
///     capability honesty, D-06 platform honesty — never a faked
///     chain),
///  4. install the demo's [demoApplicationCallback] on the
///     session's own service, so the APP-01 `applyFailed` pair is
///     produced by the real pipeline and never imitated in the UI,
///  5. build the PRIMARY + EXTERNAL controller pair over the ONE
///     service — the amendment-8 multi-window shape whose live
///     change-event path the example demonstrates (slice 4f).
///
/// Nothing here imports `dart:io`, `dart:js_interop` or a storage
/// package binding: the seam returns the neutral [RuntimeSource] of
/// `runtime_types.dart`, so this file compiles for every platform
/// (an unsupported target gets [RuntimeUnavailable] and an honest
/// unavailable answer, never a fake session).
library;

import 'dart:async' show FutureOr;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

import 'runtime_source.dart';

// NOTE: this shared file must NOT import `aiset_storage_io`
// (it pulls `dart:io`, so `flutter build web` would fail). The
// `AisetBackupChain` question is answered in the
// NATIVE seam variant only; here the loader simply rides the
// [RuntimeFileSource] and is read as-is.

/// The demonstration SENTINEL: the one `player.volume` value the
/// demo's "Demonstrate a failed apply" control writes, and the only
/// value the installed [demoApplicationCallback] throws on.
///
/// It is deliberately a value the descriptor ACCEPTS: the leaf is
/// bounded `0..10`, so the write VALIDATES, the pipeline genuinely
/// REACHES the host application step, and what the pipeline then
/// reports is its own `ApplicationState.applyFailed` with
/// `stored: true` — the honest APP-01 pair produced by the real
/// callback contract (`SPEC.md` amendment 8), never a faked failure.
const int kDemoSentinelVolume = 0;

/// What the connection produced: a usable session with the
/// controller pair and the host wires beside it, or the honest
/// reason there is none.
final class ShowcaseRuntime {
  const ShowcaseRuntime._({
    required this.result,
    required this.storage,
    required this.exportTarget,
    required this.lastKnownGood,
    required this.runtimeDescription,
    required this.declineReason,
    this.primary,
    this.external,
  });

  /// The connected shape. The demo's `onApplication` callback is
  /// installed HERE, on the session's own service, so every APP-01
  /// observation the app (and its tests) makes runs through exactly
  /// the callback the shipped example wires — and it is installed
  /// BEFORE the first write, which is what keeps the
  /// pipeline's registry-revision recheck stable.
  factory ShowcaseRuntime.connected(
    AisetBootstrapResult result, {
    required AisetStorage storage,
    required ExportTarget exportTarget,
    required AisetLastKnownGoodLoader? lastKnownGood,
    required String runtimeDescription,
  }) {
    final session = result.session!;
    // Step 4: the host's domain application (`SPEC.md` amendment 9),
    // installed once on the service the bootstrap registered the
    // document in.
    session.service.onApplication(demoApplicationCallback);
    // Step 5: ONE runtime, TWO windows. The primary drives the
    // embedded editor; the external controller is the "other window"
    // whose commits the primary adopts through its live subscription
    // (`SPEC.md` amendment 8 / REV-01, slice 4f). The editor
    // disposes neither — the host owns its controllers (amendment
    // 18); `ShowcaseApp`'s State does.
    return ShowcaseRuntime._(
      result: result,
      storage: storage,
      exportTarget: exportTarget,
      lastKnownGood: lastKnownGood,
      runtimeDescription: runtimeDescription,
      declineReason: '',
      primary: AisetEditorController.fromBootstrap(session),
      external: AisetEditorController.fromBootstrap(session),
    );
  }

  /// The platform seam declined or the bootstrap produced no usable
  /// session; [reason] is the honest line the information screen
  /// shows — for a failed run it quotes the bootstrap's own
  /// values-free summary (`SPEC.md` amendments 26 and 36).
  factory ShowcaseRuntime.declined(String reason) => ShowcaseRuntime._(
        result: null,
        storage: null,
        exportTarget: null,
        lastKnownGood: null,
        runtimeDescription: '',
        declineReason: reason,
      );

  /// The bootstrap's own result (`null` only when the platform seam
  /// declined before any run).
  final AisetBootstrapResult? result;

  /// The chosen adapter — the object whose declared
  /// capabilities the startup note prints (STO-04).
  final AisetStorage? storage;

  /// The seam the example's real `AisetExportSink` writes to: a
  /// file beside the document on native, a SEPARATE localStorage
  /// key in the browser (Save-As semantics: the working document is
  /// never the export target, `SPEC.md` amendment 27). `null` when
  /// not connected.
  final ExportTarget? exportTarget;

  /// The last-known-good loader of `SPEC.md` amendment 11, non-null
  /// ONLY when the resolved adapter implements the storage
  /// package's backup chain. The browser `web_local_storage` adapter
  /// declares `load_lkg: false`, so on the web this is `null` and
  /// the LKG panel honestly reports `unavailable`.
  final AisetLastKnownGoodLoader? lastKnownGood;

  /// Where the runtime document lives (the native file path or the
  /// browser storage key), for the startup note and the README's
  /// reset instruction. Host-facing prose; the bootstrap's own
  /// summary never names a location.
  final String runtimeDescription;

  /// The honest explanation of a declined or failed connection.
  final String declineReason;

  /// The editor's controller; set only when connected.
  final AisetEditorController? primary;

  /// The second controller over the SAME service — the example's
  /// "other window" of the live change-event demo; set only when
  /// connected.
  final AisetEditorController? external;

  /// The example's real export sink over the platform target — what
  /// `AisetEditor.exportSink` receives. `null` when not connected,
  /// which leaves the Export command in §D0's honest disabled
  /// state.
  AisetExportSink? get exportSink =>
      exportTarget == null ? null : buildExportSink(exportTarget!);
}

/// Reads the two tracked seed assets through the host's bundle.
/// They are TRACKED and read-only for the app's whole lifetime: the
/// bootstrap copies the seed into the runtime document ONLY through
/// `createIfAbsent` over a confirmed absence, and nothing writes the
/// asset back (DEM-01).
Future<({String settings, String descriptor})> readSeedAssets() async {
  return (
    settings: await rootBundle.loadString('assets/settings.json5'),
    descriptor: await rootBundle.loadString('assets/settings_descriptor.json5'),
  );
}

/// The production entry: resolves the platform seam and runs the
/// whole connection. `main.dart` calls exactly this after
/// `WidgetsFlutterBinding.ensureInitialized()`.
Future<ShowcaseRuntime> connectShowcase() async {
  final assets = await readSeedAssets();
  return connectShowcaseRuntime(
    openRuntimeSource(),
    settingsText: assets.settings,
    descriptorText: assets.descriptor,
  );
}

/// The amendment-11 sequence over a given seam answer, exactly as
/// the running example performs it. [connectShowcase] is the
/// production caller; a test drives the SAME builder over a
/// substitute adapter and substitute seed TEXT — the widget
/// and the connection code stay identical, only the adapter and
/// the asset route are the test's (the 4g brief's allowed
/// test-side divergence).
Future<ShowcaseRuntime> connectShowcaseRuntime(
  FutureOr<RuntimeSource> source, {
  required String settingsText,
  required String descriptorText,
}) async {
  final resolved = await source;

  // The single-writer gate of `SPEC.md` amendment 10: the
  // web_local_storage adapter honestly declares
  // `conditionalWrite: false` (the HTML spec tells authors to assume
  // no locking between same-origin contexts), and the pipeline
  // refuses every write through such an adapter unless the host
  // explicitly accepts the limited mode. The example accepts it
  // deliberately: this demo runs ONE browsing context per document
  // (the single-writer rule of the adapter's class doc; for a
  // multi-tab document the transaction-capable Web backend is
  // `web_indexed_db`). The accepted limitation is not hidden — the
  // adapter's capabilities note, printed at startup by `main.dart`,
  // states it on every surface. The native-file adapter declares a
  // real cross-process CAS, so it keeps the default gate.
  final AisetStorage storage;
  final bool allowSingleWriterStorage;
  final AisetLastKnownGoodLoader? lastKnownGood;
  final ExportTarget exportTarget;
  final String runtimeDescription;
  switch (resolved) {
    case RuntimeFileSource():
      storage = resolved.storage;
      allowSingleWriterStorage = false;
      // THE LKG RULE (`SPEC.md` amendment 11): the seam is wired
      // ONLY when the resolved adapter really owns a backup
      // chain — decided in `runtime_source_io.dart`, the one
      // file that names the concrete `AisetNativeFileStorage`. A
      // `local` adapter without a chain gets `null` and the LKG
      // panel's honest `unavailable` line, never an imitation.
      lastKnownGood = resolved.lastKnownGood;
      exportTarget = resolved.exportTarget;
      runtimeDescription = resolved.path;
    case RuntimeWebSource():
      storage = resolved.storage;
      allowSingleWriterStorage = true;
      // The `web_local_storage` adapter declares
      // `load_lkg: false`: there is NO seam to wire on this
      // variant, and the panel reports `unavailable` — the honest
      // capability answer, never a faked backup chain.
      lastKnownGood = null;
      exportTarget = resolved.exportTarget;
      runtimeDescription = resolved.locationDescription;
    case RuntimeMemorySource():
      // The ephemeral adapter of `SPEC.md` amendment 10's `memory`
      // mode — what a host TEST and a temporary document deliver.
      // The example's own suite connects through it
      // (`test/smoke_test.dart`'s header names the reason); the
      // running app never does.
      storage = resolved.storage;
      allowSingleWriterStorage = false;
      lastKnownGood = null; // the memory store declares no chain
      exportTarget = resolved.exportTarget;
      runtimeDescription = resolved.locationDescription;
    case RuntimeUnavailable():
      return ShowcaseRuntime.declined(resolved.reason);
  }

  // One [AisetBootstrap] call decides the source from PARAMETERS,
  // reads, registers, loads, and seeds ONLY on a confirmed absence.
  // The seed is passed as DATA; this file never writes a file
  // itself. On the web variant the same rule holds over the
  // platform's vocabulary: the confirmed absence is `getItem`
  // answering `null` (the adapter's `NOT_FOUND`), a blocked or
  // failed read is a reported storage error and NEVER an absence,
  // and the seed lands through the adapter's `createIfAbsent`
  // (DEM-01).
  //
  // The bootstrap source variant NAMES the mode the
  // delivered adapter DECLARES (`SPEC.md` amendment 10: the
  // bootstrap cross-checks the two and refuses a mismatch — the
  // memory mode of a host test is addressed AS memory, never
  // smuggled in as `local`).
  final result = await AisetBootstrap(
    source: _bootstrapSourceFor(storage),
    documentId: kSettingsDocumentId,
    principal: Principal.demo(), // the single-user local demo principal
    descriptorSource: descriptorText,
    seedText: settingsText,
    allowSingleWriterStorage: allowSingleWriterStorage,
    lastKnownGood: lastKnownGood,
  ).run();

  if (result.session == null) {
    return ShowcaseRuntime.declined(result.summary);
  }
  return ShowcaseRuntime.connected(
    result,
    storage: storage,
    exportTarget: exportTarget,
    lastKnownGood: lastKnownGood,
    runtimeDescription: runtimeDescription,
  );
}

/// The bootstrap source that names the adapter's declared mode
/// (see the call site's amendment-10 rule).
AisetBootstrapSource _bootstrapSourceFor(AisetStorage storage) {
  if (storage.capabilities.mode == StorageMode.memory) {
    return AisetBootstrapSourceMemory(storage);
  }
  return AisetBootstrapSourceLocal(storage);
}

/// The demo's `onApplication` handler (`SPEC.md` amendment 9's host
/// application step): it applies every ordinary change silently and
/// throws ONLY on a transition INTO the demonstration sentinel
/// [kDemoSentinelVolume].
///
/// Why a sentinel TRANSITION and not a plain value check: throwing
/// on every read of a stored `0` would leave the runtime
/// permanently broken and would hide the point. Throwing exactly on
/// the edge INTO the sentinel keeps the demo controllable and
/// repeatable — the benign cycle applies cleanly, the sentinel apply
/// reports `stored: true` AND `apply_failed`, and the NEXT clean
/// write applies again. That is APP-01 in both directions: a
/// callback error does not hide the commit, and a stored
/// commit does not hide the callback error.
///
/// The throw is a VALUE to the pipeline, never a crash: the core's
/// `CallbackRunner` catches it, the write result carries
/// `applyFailed` with `stored: true`, and the audit line is written
/// (`SPEC.md` amendment 8, `service.dart`'s apply step).
/// `player.volume` is declared `live`, so the callback genuinely
/// runs for this change.
void demoApplicationCallback(
  Object? previous,
  Object? current,
  List<String> changedPaths,
) {
  if (!changedPaths.contains('/player/volume')) return;
  if (_volumeOf(current) != kDemoSentinelVolume) return;
  if (_volumeOf(previous) == kDemoSentinelVolume) return;
  // The ONLY artificial failure in this example. The demo panel's
  // on-screen line labels it: this callback throws so the APP-01
  // surface is real.
  throw StateError('showcase demonstration: the host application step '
      'failed on the sentinel volume (SPEC.md amendment 8 / APP-01); the '
      'document IS stored and must be reported as stored');
}

/// Reads the `player.volume` leaf out of a callback tree. The
/// callback hands over the immutable plain maps/lists
/// (`SPEC.md` amendment 9), so a local lookup is the whole job; a
/// shape the tree does not carry is not the sentinel.
int? _volumeOf(Object? tree) {
  if (tree is! Map) return null;
  final player = tree['player'];
  if (player is! Map) return null;
  final volume = player['volume'];
  return volume is num ? volume.toInt() : null;
}

/// The example's real `AisetImportSourceReader` (§D1): the host
/// returns the bytes of the tracked sample asset and names
/// it. The reader's CONTRACT is "the host supplies source
/// text" — a fixed bundled sample is a valid host answer on EVERY
/// platform. This MVP ships NO native file picker (that needs a
/// plugin, a permission and platform code — out of scope for the
/// narrow 4g) and no browser file input, so on a real Android,
/// desktop or Web build the "reader" is the shipped
/// `assets/import_sample.json5`. README.md says so plainly.
///
/// The reader never returns a path and never resolves one:
/// [AisetImportSourceResult.displayName] is a painted label and
/// nothing else. A host read FAILURE THROWS: the panel's §D0
/// refusal channel paints it, and a throw is never a fake cancel
/// (an IO-06 `null` would claim the user backed out).
Future<AisetImportSourceResult?> showcaseImportReader() async {
  final text = await rootBundle.loadString('assets/import_sample.json5');
  // Naming what was served keeps the demonstration auditable in a
  // debug console: the review shows the sample's real bytes.
  debugPrint('showcase: the import reader served "import_sample.json5" '
      '(${text.length} characters)');
  return AisetImportSourceResult(
    text: text,
    displayName: 'import_sample.json5',
  );
}

/// The example's real `AisetExportSink` (§D2) over the platform
/// [target]: it writes the request's bytes where the platform
/// genuinely stores and always answers with the typed outcome.
///
/// THE WRITE IS THE CONTRACT: the sink writes whatever
/// [AisetExportRequest.text] carries and re-decides nothing.
/// [AisetExportRequest.secretStripped] and
/// [AisetExportRequest.verbatimWithSecrets] are the core's
/// amendment-45 label of the copy; the sink logs them so the host's
/// act is auditable, and the copy keeps ONE stable name
/// (`exported.json5` natively, the export key on the web) because
/// the copy's nature travels with the request, not with a file name
/// the user must infer. The editor's own Export panel owns the
/// confirmation ladder and the export-secrets ON-confirm (§D2); this
/// sink is only the destination.
///
/// `null` would be the IO-06 USER CANCEL — this host has no cancel
/// path of its own, so the sink always answers. A failed platform
/// write is converted into the typed refusal whose
/// [AisetSinkOutcome.failureCode] names the exception's type:
/// §D2 says the panel paints the HOST's code VERBATIM, which lets a
/// user tell a host-side write failure apart from a core refusal.
AisetExportSink buildExportSink(ExportTarget target) {
  return (AisetExportRequest request) async {
    try {
      await target.write(request.text);
      debugPrint('showcase: exported ${request.text.length} characters to '
          '${target.description}; secretStripped=${request.secretStripped} '
          'verbatimWithSecrets=${request.verbatimWithSecrets} '
          '(suggested name "${request.suggestedName ?? 'none'}")');
      return const AisetSinkOutcome(success: true);
    } on Object catch (failure) {
      debugPrint('showcase: the export sink could not write the copy: '
          '$failure');
      return AisetSinkOutcome(
        success: false,
        failureCode: 'EXPORT_WRITE_FAILED_${failure.runtimeType}',
      );
    }
  };
}
