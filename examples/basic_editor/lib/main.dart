/// `basic_editor` — the REAL-HOST example of `SPEC.md`
/// amendments 16 and 24a (stage-3 slices 3f/3g; LIB-01, LIB-02),
/// showing the day/night shell of `SPEC_.md` amendment 48.2
/// (stage-4 slice S4k / T-91d2a).
///
/// The host integration is: connect via
/// `settings_connection.dart`, build the headless
/// [AisetEditorController] over the session, and embed the
/// library's [AisetSettingsPage] in the host's OWN
/// [MaterialApp]/[Scaffold]/[AppBar] — the amendment-16
/// "embedded under any Scaffold" contract. (The library's
/// opt-in `AisetSettingsApp` stays a valid standalone
/// alternative; this example shows the embedding host instead.)
/// No copied library source, no custom editor widget, no
/// builder; no Python, no AI. Persistence and DEM-01 are the
/// bootstrap's and the adapter's, not this file's. The native
/// build connects the `aiset_storage_io` native-file adapter;
/// the Web build connects the `aiset_storage_web`
/// `web_local_storage` adapter over the browser's own
/// localStorage — see `runtime_source*.dart`.
///
/// On top of the embedded page the host adds its own two
/// appearance duties:
///
///  * the amendment-47 visual style: the two style inputs —
///    `assets/style.json5` and the settings `theme` section —
///    resolve into the LIGHT and DARK theme variants
///    (amendment 48.2's brightness rule lives in `style.dart`),
///    re-derived whenever a successful Apply moves the snapshot;
///  * the amendment-48.2 day/night toggle in the app bar: it
///    CYCLES `/appearance/mode` system → light → dark → system and
///    PERSISTS the choice through a real write round trip on the
///    same service the editor writes through, see
///    [_cycleAppearanceMode].
library;

import 'dart:async' show unawaited;

import 'package:aiset_core/aiset_core.dart'
    show AisetErrorCode, AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import 'appearance.dart';
import 'settings_connection.dart';
import 'style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final connection = await connectSettings();
  _logConnection(connection); // STO-04 backend guarantees.
  // Input 1 of amendment 47: the host's style document, over
  // the SAME `rootBundle` route the seed assets take, so
  // the native and the Web build read identical bytes.
  runApp(
    BasicEditorApp(connection: connection, style: await readStyleDocument()),
  );
}

/// Owns the controller for the app lifetime (the host owns
/// it, amendment 18), installs its own Material app with the two
/// resolved theme variants and the stored day/night mode,
/// embeds the library page in its own scaffold, or —
/// when the build has no session (an unsupported target, or a
/// failed connection) — shows an honest information screen
/// instead of a fake editor.
class BasicEditorApp extends StatefulWidget {
  const BasicEditorApp({
    super.key,
    required this.connection,
    this.style = const StyleDocument(),
  });

  final RuntimeConnection connection;

  /// The host's style token document (amendment 47's first input).
  /// The default carries no text and no problem: no
  /// style document at all, which is a legal host choice and
  /// resolves to the library defaults plus the user's
  /// `theme` settings section.
  final StyleDocument style;

  @override
  State<BasicEditorApp> createState() => _BasicEditorAppState();
}

class _BasicEditorAppState extends State<BasicEditorApp> {
  AisetEditorController? _controller;

  /// The LIGHT theme resolved from amendment 47's two inputs.
  /// The shipped defaults stand until the first resolution,
  /// which happens in [initState] for any connected session.
  AisetTheme _theme = AisetTheme.fallback;

  /// The DARK theme variant (amendment 48.2): the shipped dark
  /// palette carrying the brightness-neutral tokens of both style
  /// inputs — rule D5 of `style.dart`.
  AisetTheme _darkTheme = AisetTheme.defaultDark;

  /// The user's stored day/night choice, kept beside the themes so
  /// a mode change that moves no color (system → light under a
  /// light platform) still repaints.
  String _mode = kAppearanceModeDefault;

  /// Guards the toggle against a second tap while the first
  /// cycle's write is still in flight.
  bool _appearanceWritePending = false;

  /// The diagnostic lines already printed, so a
  /// re-derivation repeats nothing it said before.
  final Set<String> _reported = {};

  @override
  void initState() {
    super.initState();
    final session = widget.connection.session;
    if (session != null) {
      _controller = AisetEditorController.fromBootstrap(session);
      _applyStyle();
      // Lightweight reactivity: the controller notifies on every
      // successful Apply, every reload and every adopted external
      // write, which is exactly when the user's `theme` section or
      // `appearance.mode` can have changed. No debouncing, no
      // theme-preview machinery, no extra plumbing.
      _controller!.addListener(_onControllerChanged);
      // Amendment 14's `load → controller` entry: the bootstrap
      // snapshot the session hands over can be older than the
      // service's current state (a previous app instance
      // committed through the same service). Adopting the current
      // authorized snapshot is what makes a restart open on the
      // PERSISTED mode and style; the controller load is
      // idempotent because the service caches its state. A failed
      // load leaves the bootstrap snapshot standing —
      // the same fail-closed rule the controller's own
      // commands answer with.
      unawaited(_controller!.load().then((_) {
        if (mounted) _onControllerChanged();
      }).catchError((Object failure) {
        if (kDebugMode) {
          // The stable failure object of the pipeline;
          // nothing here echoes a value.
          debugPrint('basic_editor: the current state could not be '
              'adopted: $failure');
        }
      }));
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    super.dispose();
  }

  /// A controller change can only mean the settings view moved,
  /// so re-resolve and repaint when the answer differs.
  void _onControllerChanged() {
    _applyStyle();
  }

  /// Runs amendment 47's resolution over the host style document
  /// and the controller's CURRENT snapshot, reports everything that
  /// was not applied, and repaints when either theme variant or the
  /// stored day/night mode moved.
  void _applyStyle() {
    final resolution = resolveStyle(
      styleText: widget.style.text,
      snapshot: _controller?.snapshot,
    );
    _reportStyle(resolution);
    final mode = readAppearanceMode(_controller?.snapshot);
    if (!mounted) return;
    if (resolution.theme != _theme ||
        resolution.dark != _darkTheme ||
        mode != _mode) {
      setState(() {
        _theme = resolution.theme;
        _darkTheme = resolution.dark;
        _mode = mode;
      });
    }
  }

  /// Amendment 47's "honest in failure": the token parser prints
  /// nothing on its own, so the caller says it. Each new line is
  /// logged once, including the reason a style document could not
  /// be read at all.
  void _reportStyle(StyleResolution resolution) {
    final documentProblem = widget.style.problem;
    for (final line in <String>[
      if (documentProblem.isNotEmpty) documentProblem,
      ...resolution.diagnostics,
    ]) {
      if (_reported.add(line)) {
        debugPrint('basic_editor: style: $line');
      }
    }
  }

  /// The app-bar toggle's command (amendment 48.2, design
  /// decision D3): cycle `/appearance/mode` and persist it through
  /// a REAL write round trip exactly as an ordinary host writes a
  /// setting it owns — a fresh revision pair from the controller's
  /// CURRENT snapshot, then `AisetService.applyOperations` on
  /// the session's own service, the controller's document id and
  /// the bootstrap's demo principal. The write goes
  /// through the same full pipeline as an editor Apply, so the
  /// stored document — not only the UI — carries the choice.
  ///
  /// On success the editor adopts the committed state through
  /// [AisetEditorController.load]: the chrome shows the stored
  /// mode, the revision the next Apply presents is current, and
  /// the listener re-resolves the themes. A REFUSED write
  /// changes nothing; a `REVISION_CONFLICT` additionally re-reads
  /// the authoritative state, because amendment 8's answer to a
  /// stale base is the re-read, and the user's next tap
  /// then cycles from the fresh value. Failures are reported,
  /// never swallowed.
  Future<void> _cycleAppearanceMode() async {
    final controller = _controller;
    final snapshot = controller?.snapshot;
    if (controller == null || snapshot == null) return;
    if (_appearanceWritePending) return;
    _appearanceWritePending = true;
    try {
      final next = nextMode(readAppearanceMode(snapshot));
      final write = await controller.service.applyOperations(
        controller.documentId,
        [
          AisetOperation(
            kind: AisetOperationKind.set,
            path: kAppearanceModePointer,
            valueText: '"$next"',
          ),
        ],
        expected: snapshot.revisionPair,
        principal: controller.principal,
      );
      if (!write.stored) {
        if (kDebugMode) {
          debugPrint('basic_editor: appearance: the mode write was '
              'refused; the stored document is unchanged ($write)');
        }
        if (write.failure?.code == AisetErrorCode.revisionConflict) {
          // Amendment 8: the base moved under the app, so
          // RE-READ and paint the external truth. The next tap
          // presents the fresh revision pair.
          await controller.load();
        }
        return;
      }
      await controller.load();
    } on Object catch (failure) {
      // A caller error out of the service. The stable failure codes
      // carry no values; the UI keeps painting the stored truth.
      if (kDebugMode) {
        debugPrint('basic_editor: appearance: the mode write threw: '
            '$failure');
      }
    } finally {
      _appearanceWritePending = false;
    }
  }

  /// The day/night toggle (amendment 48.2, design decision D6):
  /// visible ALWAYS — it is the demo's showcase, and amendment
  /// 48.2's platform rules are satisfied by the `mode: system`
  /// default following the platform brightness where
  /// meaningful. The icon names the CURRENT mode and the tooltip
  /// is the semantic label. A real host localizes its own chrome
  /// through its own resources; the example's host prose is plain
  /// English on purpose (the LIBRARY's chrome strings are ARB
  /// resources).
  Widget _appearanceToggle() {
    return IconButton(
      key: const ValueKey<String>('appearance-toggle'),
      icon: Icon(_appearanceModeIcon(_mode)),
      onPressed: _cycleAppearanceMode,
      tooltip: 'Theme mode: $_mode. Tap to cycle system, light, dark.',
    );
  }

  /// The icon naming the current mode: auto for the
  /// platform-following default, the sun and the moon for the
  /// forced variants. (The SDK names them `light_mode` and
  /// `dark_mode`; there is no `brightness_light`/`brightness_dark`
  /// icon in this Flutter version.)
  static IconData _appearanceModeIcon(String mode) {
    switch (mode) {
      case 'light':
        return Icons.light_mode;
      case 'dark':
        return Icons.dark_mode;
      default:
        return Icons.brightness_auto;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      // The REAL-host integration of amendment 16, the shape a
      // settings page inside an existing application takes: the
      // host's OWN [MaterialApp] carries the two resolved theme
      // variants and the stored mode, the host's OWN
      // [Scaffold] and [AppBar] carry the host's chrome — including
      // the day/night toggle — and [AisetSettingsPage] embeds
      // under it. The page creates no MaterialApp, router or
      // global theme of its own; its conditional `ensureHostBasics`
      // injection is a no-op under this tree.
      //
      // [AisetTheme.toThemeData] projects a variant into a standard
      // Material 3 [ThemeData] (color scheme and text theme)
      // and registers it as the extension, so the painted UI and
      // the token layer move in lockstep. The brightness rule
      // (D5): the light variant carries the style file's and the
      // user's colors; the dark variant keeps only the
      // brightness-neutral tokens over the shipped dark palette.
      return MaterialApp(
        key: const ValueKey<String>('basic-editor-app'),
        title: 'basic_editor',
        theme: _theme.toThemeData(),
        darkTheme: _darkTheme.toThemeData(),
        themeMode: themeModeForMode(_mode),
        home: Scaffold(
          appBar: AppBar(
            title: const Text('basic_editor'),
            actions: <Widget>[_appearanceToggle()],
          ),
          body: AisetSettingsPage(controller: controller),
        ),
        // No router, no observers, no custom builder, and no
        // localization delegates beyond MaterialApp's defaults:
        // the editor's chrome scope injects itself conditionally
        // for the embedded page (`ensureHostBasics`).
      );
    }
    // Host prose, not library chrome, so a plain string (all the
    // shell's own UI strings are ARB resources in aiset_flutter).
    return MaterialApp(
      title: 'basic_editor',
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              widget.connection.detail.isEmpty
                  ? 'The settings document could not be opened.'
                  : widget.connection.detail,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

/// Prints the adapter's declared capabilities (the STO-04 backend
/// guarantees) and the runtime document location to the dev
/// console. The default shell has no About-panel slot yet, so the
/// host surfaces them here — which is what amendment 11 asks of
/// the host. The location is host-facing; the bootstrap's own
/// summary never names one.
void _logConnection(RuntimeConnection connection) {
  final capabilities = connection.capabilities;
  if (capabilities == null) {
    debugPrint('basic_editor: ${connection.status.name} — '
        '${connection.detail}');
    return;
  }
  debugPrint('basic_editor: connected "${connection.documentId}"');
  debugPrint('  backend guarantees: persistent=${capabilities.persistent} '
      'conditionalWrite=${capabilities.conditionalWrite} '
      'crossContextConcurrency=${capabilities.crossContextConcurrency} '
      'sourcePreservation=${capabilities.sourcePreservation} '
      'backup=${capabilities.backup} loadLkg=${capabilities.loadLkg} '
      'changeNotifications=${capabilities.changeNotifications}');
  debugPrint('  adapter note: ${capabilities.note}');
  debugPrint('  runtime location: ${connection.runtimeDescription}');
}
