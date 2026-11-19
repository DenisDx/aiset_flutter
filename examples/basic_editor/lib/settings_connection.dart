/// The connection glue of `examples/basic_editor`
/// (stage-3 slices 3f and 3g).
///
/// The whole `SPEC.md` amendment 11 sequence in
/// platform-neutral code — this is the entire "connection" a
/// zero-override host writes (LIB-01, LIB-02):
///
///  1. read the two tracked seed assets,
///  2. get a `local` storage adapter from the conditional seam
///     (`runtime_source.dart`) — the native-file one on
///     VM/desktop/mobile, the `web_local_storage` one in a
///     browser build — or take the stub's honest decline on an
///     unknown target,
///  3. run [AisetBootstrap] once,
///  4. answer with a [RuntimeConnection] the widget tree renders.
///
/// Nothing here imports `dart:io`, `dart:js_interop`,
/// `aiset_storage_io` or `aiset_storage_web`: the seam returns the
/// neutral [RuntimeSource] from `runtime_types.dart`, so this
/// file compiles for every platform (an unsupported target
/// gets [RuntimeUnavailable] and an honest unavailable answer,
/// never a fake session).
library;

import 'dart:async' show FutureOr;

import 'package:aiset_core/aiset_core.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'runtime_source.dart';

/// Whether the runtime connection reached a usable session.
enum RuntimeStatus {
  /// The bootstrap produced a usable session (`loaded`, `seeded` or
  /// `startedEmpty`); [RuntimeConnection.session] is non-null.
  connected,

  /// This build has no local storage this example supports (an
  /// unknown target); the example shows an information screen
  /// instead.
  unavailable,

  /// The attempt ended without a usable session (a rejected
  /// parameter, an unavailable or forbidden source, a first-run the
  /// source cannot create); [RuntimeConnection.detail] carries the
  /// bootstrap's own stable summary.
  failed,
}

/// What [connectSettings] produced: the usable session plus the
/// adapter's declared capabilities, or the honest reason there is
/// none.
final class RuntimeConnection {
  const RuntimeConnection._({
    required this.status,
    required this.documentId,
    required this.detail,
    this.session,
    this.capabilities,
    this.runtimeDescription,
  });

  /// A successful connection over [session], with the adapter's
  /// declared [capabilities] and a [runtimeDescription] naming where
  /// the document lives.
  factory RuntimeConnection.connected(
    AisetBootstrapSession session, {
    required AisetStorageCapabilities capabilities,
    required String runtimeDescription,
  }) =>
      RuntimeConnection._(
        status: RuntimeStatus.connected,
        documentId: session.documentId,
        detail: '',
        session: session,
        capabilities: capabilities,
        runtimeDescription: runtimeDescription,
      );

  /// The platform declined; [reason] is what the info screen shows.
  factory RuntimeConnection.unavailable(String documentId, String reason) =>
      RuntimeConnection._(
        status: RuntimeStatus.unavailable,
        documentId: documentId,
        detail: reason,
      );

  /// The attempt produced no usable session; [detail] is the
  /// bootstrap's stable summary (values-free, `SPEC.md` 26 and 36).
  factory RuntimeConnection.failed(String documentId, String detail) =>
      RuntimeConnection._(
        status: RuntimeStatus.failed,
        documentId: documentId,
        detail: detail,
      );

  /// The outcome class.
  final RuntimeStatus status;

  /// The document id the connection addressed.
  final String documentId;

  /// The usable session, set only for [RuntimeStatus.connected].
  final AisetBootstrapSession? session;

  /// The chosen adapter's declared capabilities — the backend
  /// guarantees STO-04 asks the host to surface; set only when
  /// connected.
  final AisetStorageCapabilities? capabilities;

  /// A human line for the unavailable/failed screens. The failed
  /// case quotes the bootstrap summary, which never names a path,
  /// endpoint or value.
  final String detail;

  /// Where the runtime document lives — the native file path
  /// or the browser storage — for the startup note and the README's
  /// reset instruction. Host-facing UI text, separate from
  /// the values-free [detail] the bootstrap produces.
  final String? runtimeDescription;
}

/// Reads the seed assets, opens the local storage through the
/// platform seam and runs the bootstrap. Never throws for a
/// connection outcome: every amendment 11 class comes back inside
/// the [RuntimeConnection].
Future<RuntimeConnection> connectSettings() async {
  // 1. The tracked seed assets. Read-only for the app's whole
  //    lifetime: the bootstrap copies the seed into the runtime
  //    document (the native file, or the browser's
  //    localStorage key) ONLY through createIfAbsent over a
  //    confirmed absence, and nothing writes the asset back
  //    (`SPEC.md` 24a, DEM-01).
  final settingsText = await rootBundle.loadString('assets/settings.json5');
  final descriptorText =
      await rootBundle.loadString('assets/settings_descriptor.json5');

  // 2. The platform seam, then 3. and 4. below.
  //
  // T91d2d: the call is NOT awaited here. The native
  // variant now answers a [Future] (its writable-directory
  // default is a `path_provider` call) while the web and stub
  // variants still answer synchronously, and `await`ing a plain
  // value is a lint. `connectRuntimeSource` therefore
  // takes `FutureOr<RuntimeSource>` and awaits it once, inside
  // the one place that already runs in an async body.
  return connectRuntimeSource(
    openRuntimeSource(),
    settingsText: settingsText,
    descriptorText: descriptorText,
  );
}

/// The amendment-11 sequence over a given seam answer: the
/// same code the real connection runs. The
/// `examples/basic_editor` web-demo test passes the production
/// `web_local_storage` adapter over its injected fake
/// backend through here, which is how the single-writer wiring of
/// this file is proven on the VM.
///
/// T91d2d: the seam answer may be a [Future] because the native
/// variant's writable-directory default is a plugin call, so this
/// accepts `FutureOr<RuntimeSource>` and awaits it. A
/// synchronous answer — the web variant and the
/// declining stub, which resolve their location without
/// a platform call — stays legal, which is why neither of
/// those files changed.
Future<RuntimeConnection> connectRuntimeSource(
  FutureOr<RuntimeSource> source, {
  required String settingsText,
  required String descriptorText,
}) async {
  final resolved = await source;
  // The single-writer gate of `SPEC.md` amendment 10: the
  // web_local_storage adapter honestly declares
  // `conditionalWrite: false` (the HTML spec tells authors to
  // assume no locking between same-origin contexts), and the
  // pipeline refuses every write through such an adapter unless
  // the host explicitly accepts the limited mode. The example
  // accepts it deliberately: this demo runs ONE browsing context
  // per document (the single-writer rule of the adapter's class
  // doc; for a multi-tab document the transaction-capable Web
  // backend is `web_indexed_db`). The accepted limitation is not
  // hidden — the adapter's capabilities note, printed at startup
  // by `main.dart`, states it on every surface. The native-file
  // adapter declares a real cross-process CAS, so it keeps the
  // default gate.
  final AisetStorage storage;
  final bool allowSingleWriterStorage;
  final String runtimeDescription;
  switch (resolved) {
    case RuntimeFileSource():
      storage = resolved.storage;
      allowSingleWriterStorage = false;
      runtimeDescription = resolved.path;
    case RuntimeWebSource():
      storage = resolved.storage;
      allowSingleWriterStorage = true;
      runtimeDescription = resolved.locationDescription;
    case RuntimeUnavailable():
      return RuntimeConnection.unavailable(kSettingsDocumentId,
          resolved.reason);
  }

  // 3. Amendment 11's order, exactly: one [AisetBootstrap] call
  //    decides the source from PARAMETERS, reads, registers, loads,
  //    and seeds ONLY on a confirmed absence. The seed is passed as
  //    DATA; this file never writes a file itself. On the web
  //    variant the same rule holds over the platform's
  //    vocabulary: the confirmed absence is `getItem` answering
  //    `null` (the adapter's `NOT_FOUND`), a blocked or failed
  //    read is a reported storage error and NEVER an absence, and
  //    the seed lands through the adapter's
  //    `createIfAbsent` — localStorage supports it honestly per
  //    browsing context (DEM-01).
  //    Amendment 6: the HOST delivers placeholder values — this
  //    example injects one override layer from the AISET_DEMO_VAR
  //    define; an empty value stays unset at that layer, so the
  //    seed's `:-anonymous` inline fallback answers.
  const demoVar = String.fromEnvironment('AISET_DEMO_VAR');
  final result = await AisetBootstrap(
    source: AisetBootstrapSourceLocal(storage),
    documentId: kSettingsDocumentId,
    principal: Principal.demo(), // the single-user local demo principal
    descriptorSource: descriptorText,
    seedText: settingsText,
    resolver: const Resolver(overrides: {'AISET_DEMO_VAR': demoVar}),
    allowSingleWriterStorage: allowSingleWriterStorage,
  ).run();

  final session = result.session;
  if (session == null) {
    return RuntimeConnection.failed(kSettingsDocumentId, result.summary);
  }
  // 4. The answer the widget tree renders.
  return RuntimeConnection.connected(
    session,
    capabilities: result.capabilities,
    runtimeDescription: runtimeDescription,
  );
}
