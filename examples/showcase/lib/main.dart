/// `showcase` — the operational-surface example of
/// `SPEC.md` amendment 27 (stage-4 slice 4g; acceptance **APP-01**),
/// the richer sibling of `basic_editor`'s zero-override quick start.
///
/// The host integration is the amendment-16 canonical shape: a
/// `MaterialApp` declaring the chrome localization delegates and
/// the supported-locale list the way the library's own opt-in shell
/// (`AisetSettingsApp`) does, with the library's DEFAULT editor
/// embedded under it. The example uses `AisetEditor` DIRECTLY
/// (and not `AisetSettingsApp`/`AisetSettingsPage`) because the
/// shells intentionally do not thread the two stage-4 host seams —
/// embedding the editor is what lets a host pass its real
/// `exportSink` and `importReader` (§D0: a missing seam is a
/// disabled command, a wired seam is a live command; this app wires
/// both). No copied library source, no custom editor widget, no
/// Python, no AI. Persistence and DEM-01 are the bootstrap's and the
/// adapter's, not this file's.
///
/// What this app demonstrates that `basic_editor` does not:
///
///  * the REAL host seams: the import reader serves the shipped
///    `assets/import_sample.json5` (a fixed bundled sample is a
///    valid host answer to "the host returns text"; there is
///    deliberately NO native file picker in this MVP — README.md
///    says so), and the export sink writes a real SEPARATE copy —
///    a file beside the runtime document natively, its own
///    localStorage key in the browser;
///  * the amendment-11 LKG seam: wired ONLY when the resolved
///    adapter implements `aiset_storage_io`'s backup chain, so the
///    native build's Last-known-good panel recovers for real and
///    the web build's honestly reports `unavailable` (`SPEC.md`
///    amendment 11's capability honesty);
///  * the amendment-8 / REV-01 live path: TWO controllers over ONE
///    service — the demo's "other window" commits a benign volume
///    write and the open editor adopts it with no Reload tap
///    (the editor's 4f subscription paints the adoption on its
///    status line);
///  * the honest APP-01 pair: the example's `onApplication`
///    callback THROWS on one demonstration sentinel, so a stored
///    commit and its failed application step are BOTH reported,
///    exactly as the core produced them. The demo panel labels the
///    failure as the demonstration it is; nothing in the UI fakes
///    a pipeline state.
library;

import 'dart:async' show unawaited;

import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind, AisetSnapshot;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';

import 'settings_connection.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtime = await connectShowcase();
  _logRuntime(runtime); // STO-04 backend guarantees, host-side.
  runApp(ShowcaseApp(
    runtime: runtime,
  ));
}

/// The example's `MaterialApp` (the amendment-16 canonical host
/// pattern): the chrome delegates and the supported locales are
/// declared the way `AisetSettingsApp` declares them, the
/// forced `locale` is the controller's tag clamped to a shipped
/// resource (WidgetsApp asserts a forced locale is supported), and
/// the `home:` hosts the editor plus the example's own demo panel
/// under it.
///
/// The [importReader] seam is a ctor parameter (defaulting to the
/// shipped-sample reader) because the reader is the HOST seam:
/// the example's own suite replaces it with a synthetic one over the
/// same bytes — which is exactly what §D1's contract is for.
/// The export SINK is not a parameter: it is built from the
/// runtime's platform [ExportTarget], and a test wanting to watch
/// exports substitutes the target on the runtime it constructs, not
/// the widget.
class ShowcaseApp extends StatefulWidget {
  const ShowcaseApp({
    super.key,
    required this.runtime,
    this.importReader = showcaseImportReader,
    this.onDemoWrite,
  });

  /// What the connection produced: the session, the controller pair
  /// and the host wires — or the honest decline.
  final ShowcaseRuntime runtime;

  /// The host's import reader, threaded verbatim into
  /// `AisetEditor.importReader` (a non-null reader is what ENABLES
  /// the `operations-import` command, §D0).
  final AisetImportSourceReader importReader;

  /// The demo-panel tap hook: called with the external
  /// controller after a demo write completed, so the example's own
  /// suite can assert against the controller the BUTTON drove
  /// (anti-vacuity: the test pins the path the UI actually took, not
  /// a parallel one).
  final void Function(AisetEditorController demo)? onDemoWrite;

  @override
  State<ShowcaseApp> createState() => _ShowcaseAppState();
}

class _ShowcaseAppState extends State<ShowcaseApp> {
  /// Guards the demo writes against a second tap while the first is
  /// still in flight (the posture `basic_editor`'s appearance toggle
  /// takes).
  bool _demoWritePending = false;

  /// The benign-cycle cursor into the in-range, non-sentinel volume
  /// values; `-1` means "not advanced yet".
  int _demoCursor = -1;

  @override
  void initState() {
    super.initState();
    // Amendment 14's `load → controller` entry, `basic_editor`'s
    // reason verbatim: the bootstrap snapshot the session hands over
    // can be older than the service's current state (a previous app
    // instance committed through the same service). Adopting the
    // current authorized snapshot is what makes a restart open on the
    // PERSISTED document. The load is idempotent because the service
    // caches its state; a failed load leaves the bootstrap snapshot
    // standing — the same fail-closed rule the controller's own
    // commands answer with.
    final primary = widget.runtime.primary;
    if (primary != null) {
      unawaited(primary.load().then((_) {
        if (mounted) setState(() {});
      }).catchError((Object failure) {
        if (kDebugMode) {
          // The stable failure object of the pipeline; nothing here
          // echoes a configured value.
          debugPrint('showcase: the current state could not be adopted: '
              '$failure');
        }
      }));
    }
  }

  @override
  void dispose() {
    // The host owns its controllers (amendment 18) — and here the
    // host IS this State: both controllers of the pair go when the
    // app goes.
    widget.runtime.primary?.dispose();
    widget.runtime.external?.dispose();
    super.dispose();
  }

  /// Cycles `/player/volume` through the descriptor's own bound,
  /// skipping the demonstration sentinel, or writes the sentinel
  /// when [sentinel] is set. Every NORMAL demo write is
  /// benign and `live`, so the only apply failure the app ever shows
  /// is the DEMONSTRATED one — and a benign write after a failed
  /// apply proves the "a callback error does not hide the
  /// commit" half of APP-01 on the same runtime (the callback throws
  /// only on the edge INTO the sentinel, so it never poisons the
  /// runtime).
  ///
  /// The write goes through the EXTERNAL controller of the pair
  /// over the SAME service: stage + `applyPending` run the full
  /// pipeline, the commit fires the core change event, and
  /// the primary's live subscription (slice 4f) adopts it — the
  /// open editor refreshes with no Reload tap
  /// (`SPEC.md` amendment 8 / REV-01).
  Future<void> _demoSetVolume({required bool sentinel}) async {
    final controller = widget.runtime.external;
    if (controller == null) return;
    if (_demoWritePending) return;
    _demoWritePending = true;
    try {
      final snapshot = controller.snapshot ?? await controller.load();
      final stored = _volumeOf(snapshot);
      final value = sentinel
          ? kDemoSentinelVolume
          : _nextBenignVolume(snapshot, stored);
      await controller.stageOperation(AisetOperation(
        kind: AisetOperationKind.set,
        path: '/player/volume',
        valueText: '$value',
      ));
      await controller.applyPending();
      widget.onDemoWrite?.call(controller);
    } on Object catch (failure) {
      // Failures are reported, never swallowed. The stable codes
      // carry no values.
      if (kDebugMode) {
        debugPrint('showcase: the demo volume write threw: $failure');
      }
    } finally {
      _demoWritePending = false;
    }
  }

  /// The next in-range, non-sentinel volume the document does not
  /// already hold, cycling within the descriptor's declared bound.
  /// The bound is read from the COMPILED descriptor the service
  /// registered, so the demo can never invent an out-of-range write
  /// and turn its own demonstration into a validation refusal.
  int _nextBenignVolume(AisetSnapshot snapshot, int? stored) {
    final descriptor = widget.runtime.primary?.descriptor;
    final maximum =
        (descriptor?.nodeAt('/player/volume')?.maximum as num?)?.toInt() ?? 10;
    final candidates = [
      for (var value = 1; value <= maximum; value++)
        if (value != kDemoSentinelVolume && value != stored) value,
    ];
    if (candidates.isEmpty) return stored ?? 1;
    _demoCursor = (_demoCursor + 1) % candidates.length;
    return candidates[_demoCursor];
  }

  /// The demo panel: the example's OWN host chrome (host prose is
  /// plain English by design — the LIBRARY's chrome strings are ARB
  /// resources, and this example adds no keys). It names the wired
  /// host capabilities and carries the two demo controls of
  /// `SPEC.md` amendment 27 / APP-01.
  ///
  /// Visual review row 3 of `proposal_1.md`: the whole panel is a
  /// clearly labelled **Demo tools** section, not a second app
  /// title. The editor above stays the primary surface, so both demo
  /// controls share ONE low emphasis class, and the implementation
  /// notes sit under the same heading as subordinate detail.
  Widget _demoPanel() {
    final connected = widget.runtime.primary != null;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey<String>('showcase-demo-panel'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Demo tools',
              key: const ValueKey<String>('showcase-demo-heading'),
              style: textTheme.titleSmall),
          // Which host this belongs to, said as a quiet caption rather
          // than by giving the panel a competing title.
          Text(
            'Host chrome of the Aiset showcase example: demonstrations '
            'and implementation notes, not editor commands.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          // DEMO controls, deliberately not primary actions: the
          // editor's own command controls are bordered, so
          // these use the quietest Material class (TextButton,
          // borderless) and share it — no emphasis asymmetry
          // between the two.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                key: const ValueKey<String>('showcase-simulate'),
                onPressed: connected ? () => _demoSetVolume(sentinel: false) : null,
                child: const Text('Simulate external change'),
              ),
              TextButton(
                key: const ValueKey<String>('showcase-demo-fail'),
                onPressed: connected ? () => _demoSetVolume(sentinel: true) : null,
                child: const Text('Demonstrate a failed apply'),
              ),
            ],
          ),
          const Divider(height: 16),
          Text('Implementation notes', style: textTheme.labelSmall),
          // The wired host capabilities, as detail inside the
          // section.
          Text(
            connected
                ? 'Import reader: assets/import_sample.json5 · Export sink: '
                    '${widget.runtime.exportTarget?.description ?? 'none'} · '
                    'Last-known-good: ${widget.runtime.lastKnownGood != null ? 'backup chain wired' : 'no chain on this platform — the panel says so'}'
                : 'Not connected.',
            style: textTheme.bodySmall,
          ),
          // The honest on-screen label the design requires: this
          // failure is a DEMONSTRATION produced by the example's own
          // onApplication callback throwing on one sentinel value —
          // the APP-01 surface (stored + apply failed, BOTH true) is
          // therefore real, never faked. (Chosen over the
          // "code comment + README only" alternative so a manual
          // smoke run cannot mistake the status line for a bug.)
          Text(
            'Demonstration mode: "Demonstrate a failed apply" writes the '
            'sentinel volume 0 and this app\'s onApplication callback throws '
            'on it, so the status shows both halves honestly — the document '
            'IS stored and the apply step FAILED '
            '(SPEC.md amendment 8 / APP-01).',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.runtime.primary;
    return MaterialApp(
      key: const ValueKey<String>('showcase-app'),
      title: 'Aiset showcase',
      // Amendment 16's canonical host wiring, the shape
      // `AisetSettingsApp` builds: the generated chrome delegates,
      // the shipped locale list, and the controller's locale forced
      // only when it names a shipped resource. The editor inherits
      // the resolved Localizations instead of injecting its own
      // scope; the descriptor titles resolve through the same
      // controller locale inside the editor.
      locale: _appLocale(controller?.locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: controller != null
          ? Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    // The editor paints EVERYTHING of the document
                    // surface — toolbar, status, tree, and the
                    // Import/Export/Doctor/LKG panels its overflow
                    // opens. No custom chrome over it.
                    Expanded(
                      child: AisetEditor(
                        controller: controller,
                        exportSink: widget.runtime.exportSink,
                        importReader: widget.importReader,
                      ),
                    ),
                    // The example's own host controls, UNDER the
                    // editor.
                    _demoPanel(),
                  ],
                ),
              ),
            )
          // Host prose, not library chrome, so plain strings (all the
          // editor's own UI strings are ARB resources in
          // aiset_flutter).
          : Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    widget.runtime.declineReason.isEmpty
                        ? 'The settings document could not be opened.'
                        : widget.runtime.declineReason,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
      // No router, no observers, no custom builder: the example
      // hosts one page, exactly like the opt-in shell.
    );
  }

  /// The MaterialApp locale: the controller's tag when it names a
  /// SHIPPED resource, forced; anything else falls through to
  /// WidgetsApp's own platform resolution. This is the host-side
  /// clamp of the same rule the internal
  /// `parseControllerLocale`/`clampToShipped` helpers (library-private
  /// to `aiset_flutter`) apply inside `AisetSettingsApp`:
  /// WidgetsApp asserts a FORCED locale is in `supportedLocales`, so
  /// an unshipped tag must never be forced. An unshipped-but-valid
  /// tag therefore renders the `en` template — the documented
  /// amendment-40 fallback, not a silent substitution.
  Locale? _appLocale(String? tag) {
    if (tag == null) return null;
    // The same minimal language-subtag parse the library's
    // private `parseControllerLocale` runs: split on
    // `-`/`_`, the first part is the language; `und` names nothing.
    final parts = tag.trim().split(RegExp(r'[-_]'));
    final language = parts.isNotEmpty ? parts.first.trim().toLowerCase() : '';
    if (language.isEmpty || language == 'und') return null;
    for (final supported in AppLocalizations.supportedLocales) {
      if (supported.languageCode == language) return supported;
    }
    return null;
  }
}

/// Reads the stored `player.volume` out of a controller snapshot, or
/// `null` when the document does not hold it yet.
int? _volumeOf(AisetSnapshot snapshot) {
  final value = snapshot.effectiveAtPointer('/player/volume');
  return value is num ? value.toInt() : null;
}

/// Prints the adapter's declared capabilities (the STO-04 backend
/// guarantees), the LKG-seam decision, and the runtime location to
/// the dev console — what amendment 11 asks of the host, since the
/// default editor has no About-panel slot. The location is
/// host-facing; the bootstrap's own summary never names one.
void _logRuntime(ShowcaseRuntime runtime) {
  final result = runtime.result;
  final capabilities = result?.capabilities;
  if (result == null || capabilities == null) {
    debugPrint('showcase: not connected — ${runtime.declineReason}');
    return;
  }
  debugPrint('showcase: connected "${result.documentId}" '
      '(${result.outcome.label})');
  debugPrint('  backend guarantees: persistent=${capabilities.persistent} '
      'conditionalWrite=${capabilities.conditionalWrite} '
      'crossContextConcurrency=${capabilities.crossContextConcurrency} '
      'sourcePreservation=${capabilities.sourcePreservation} '
      'backup=${capabilities.backup} loadLkg=${capabilities.loadLkg} '
      'changeNotifications=${capabilities.changeNotifications}');
  debugPrint('  adapter note: ${capabilities.note}');
  debugPrint('  runtime location: ${runtime.runtimeDescription}');
  debugPrint('  last-known-good seam: '
      '${runtime.lastKnownGood == null ? 'none — the adapter declares no '
          'load_lkg, so the LKG panel reports unavailable honestly '
          '(SPEC.md amendment 11)' : 'wired over the native backup chain'}');
}
