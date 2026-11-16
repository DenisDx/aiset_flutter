/// `basic_editor` — the ZERO-override quick-start example of
/// `SPEC.md` amendments 16 and 24a (stage-3 slices 3f/3g;
/// LIB-01, LIB-02, DEM-01).
///
/// A host's whole standard integration: connect via
/// `settings_connection.dart`, build the headless
/// [AisetEditorController] over the session, render the library's
/// [AisetSettingsApp]. No copied source, no custom widget, no
/// theme override, no builder; no Python, no AI. Persistence and
/// DEM-01 are the bootstrap's and the adapter's, not this file's.
/// The native build connects the `aiset_storage_io`
/// native-file adapter; the Web build connects the
/// `aiset_storage_web` `web_local_storage` adapter over the
/// browser's own localStorage — see `runtime_source*.dart`.
library;

import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';

import 'settings_connection.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final connection = await connectSettings();
  _logConnection(connection); // STO-04 backend guarantees.
  runApp(BasicEditorApp(connection: connection));
}

/// Owns the controller for the app lifetime (the host owns it,
/// amendment 18) and renders the library shell, or — when the build
/// has no session (an unsupported target, or a failed connection) —
/// an honest information screen instead of a fake editor.
class BasicEditorApp extends StatefulWidget {
  const BasicEditorApp({super.key, required this.connection});

  final RuntimeConnection connection;

  @override
  State<BasicEditorApp> createState() => _BasicEditorAppState();
}

class _BasicEditorAppState extends State<BasicEditorApp> {
  AisetEditorController? _controller;

  @override
  void initState() {
    super.initState();
    final session = widget.connection.session;
    if (session != null) {
      _controller = AisetEditorController.fromBootstrap(session);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      // The amendment-16 opt-in shell: the library's ONE MaterialApp,
      // chrome localization and default theme wired. This line IS the
      // whole integration.
      return AisetSettingsApp(
        key: const ValueKey<String>('basic-editor-app'),
        controller: controller,
        title: 'basic_editor',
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
/// host surfaces them here — which is what amendment 11 asks of the
/// host. The location is host-facing; the bootstrap's own summary
/// never names one.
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
