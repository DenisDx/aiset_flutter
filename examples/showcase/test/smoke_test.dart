// The showcase example's own smoke suite (stage-4 slice 4g,
// `SPEC.md` amendment 27, acceptance **APP-01**).
//
// It does NOT re-verify the library (`aiset_flutter`'s suite does
// that); it proves the EXAMPLE's own wiring — the four
// stage-4 surfaces this app exists to host:
//
//  * 4g-01: the shipped seed/descriptor reach a usable session
//    through the example's REAL connection glue
//    (`connectShowcaseRuntime`), the app hosts `AisetEditor`
//    under the amendment-16 `MaterialApp` (chrome delegates +
//    supported locales), and the wired host seams ENABLE the
//    two §D0 commands (`operations-import` /
//    `operations-export` live, not disabled);
//  * 4g-02: the amendment-8/REV-01 live path at the EXAMPLE level —
//    tapping the app's "Simulate external change" button writes
//    through the EXTERNAL controller over the SAME service, and the
//    PRIMARY editor adopts the commit with no Reload tap (counter
//    moves, status line paints the `Reload` chrome);
//  * 4g-03: the Import panel over a host reader — the overflow opens
//    the review, the preview settles, the commit lands and the
//    working store gains the import SAMPLE's unique marker
//    (never present in the seed);
//  * 4g-04: the honest APP-01 pair over the example's REAL
//    `onApplication` callback (the one `connectShowcaseRuntime`
//    installs): the sentinel commit is `applyFailed` with
//    `write.stored == true` BOTH, the store really carries the
//    sentinel value, and a clean write on the SAME runtime applies
//    normally afterwards ("a callback error does not hide the
//    commit").
//
// WHY THE MEMORY RUNTIME, AND WHY `dart:io` FOR THE
// ASSETS (both the brief's allowance and
// `basic_editor/test/smoke_test.dart`'s settled reasons):
// `flutter test` runs on the desktop VM in a
// fake-async zone, where a cold `rootBundle` load behind a
// second test starves the real IO reply; the tracked files
// under `assets/` are byte-for-byte what `rootBundle` ships, so
// reading them directly is the stronger deterministic check of the
// example's CONTENT. The SUBSTITUTION is only the bootstrap
// SOURCE (memory storage through the
// connection glue's `RuntimeMemorySource` variant) and the
// import reader's ASSET ROUTE; the
// WIDGET is the real `ShowcaseApp`, the connection
// code is the real `connectShowcaseRuntime`, the controller
// PAIR is the real primary/external pair, and the
// `onApplication` callback is the real `demoApplicationCallback`
// the connection installs. The platform seam itself (the
// conditional `openRuntimeSource`, the `AisetBackupChain`-gated
// LKG, the file/localStorage export writers, the
// `rootBundle` reader) is compile-proven by `flutter analyze` +
// `flutter build web` and behavior-proven by the README's
// manual run; a VM widget test cannot open browser bindings,
// and the native `.back` rotation is `aiset_storage_io`'s
// own suite's contract, not this example's.
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:showcase/main.dart';
import 'package:showcase/runtime_types.dart';
import 'package:showcase/settings_connection.dart';

/// The example's tracked asset, read from the package root
/// (`flutter test` runs with the package directory as the working
/// directory).
String asset(String name) => File('assets/$name').readAsStringSync();

/// The import sample's unique value: `gamma` is in the SAMPLE's
/// `tags` and in NO seed, so a store that gains it proves a
/// real committed import (4g-03).
const String kSampleMarker = 'gamma';

/// The test-side [ExportTarget]: a no-op capture the sink
// tests could read; the four cases here assert the seam is
/// WIRED (the §D0 enablement), while the WRITE itself is
/// platform-side and proven by the build gate + the
/// README's manual run.
ExportTarget captureExportTarget(List<String> captured) => ExportTarget(
      write: (String text) async {
        captured.add(text);
      },
      description: 'test capture (memory://showcase-smoke)',
    );

/// The seam's menu key for the `Tools…` presentation (§7), and the
/// toolbar control that owns it: the seam's own documented
/// `chrome-*` names, restated here because a test util of another
/// package cannot be imported (see the note inside `main`).
const String kToolsButtonKey = 'toolbar-tools';
const String _toolsMenuName = 'toolbar-tools';

/// The seam's list key inside that presentation: asserting it is
/// what makes the enablement checks below about an OPEN menu
/// rather than about nothing at all.
const String kToolsMenuKey = 'chrome-menu:toolbar-tools';

/// The seam's STABLE row key for one `Tools…` command
/// (`chrome-menu-item:<menu>:name:<item.keyName>`).
String toolsEntryKey(String commandKeyName) =>
    'chrome-menu-item:$_toolsMenuName:name:$commandKeyName';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The status line the editor owns (the `toolbar-status`
  /// `Text`), or `null` when the editor shows no message.
  String? statusLineText(WidgetTester tester) {
    final finder = key('toolbar-status');
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<Text>(finder).data;
  }

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  /// The drain idiom of the 4f/UI-4a suites: the live refresh is
  /// deferred off the delivery stack, and an import commit chains
  /// `importDocument` + the fire-and-forget controller reload on top
  /// of the read chain. A BOUNDED pump loop (never `pumpAndSettle`)
  /// drains them — the editor's reveal-highlight timer would keep a
  /// settle loop alive; there is no periodic timer in this app.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  // -- the `Tools…` popup address (ui-r2b, `proposal_ui_update1.md` §7) ----
  //
  // WHY THESE LINES ARE INLINED HERE AND NOT IMPORTED. The library's
  // own suites reach the same address through
  // `packages/aiset_flutter/test/test_utils/tools_menu.dart`, but this example
  // is a SEPARATE package with its own pubspec: another package's
  // `test/` is not importable, so the constants above ([toolsEntryKey],
  // [kToolsButtonKey]) are restated here. They are the seam's OWN
  // documented key names (`chrome_presentation.dart`'s key table), which is
  // what makes the restatement safe rather than a copy of a private detail.
  //
  // §7 moved the two document transfers out of the retired
  // `toolbar-operations` inline overflow and into the `Tools…` popup, so an
  // entry exists ONLY while the menu is open and is addressed by its
  // STABLE key (`toolsEntryKey`) — i.e. by the command's own name, exactly
  // as the package's helper now does.

  /// Opens the `Tools…` popup and drains the seam's one-frame mount
  /// deferral plus its 200 ms transition ([settle] covers both).
  Future<void> openTools(WidgetTester tester) async {
    await tester.tap(key(kToolsButtonKey), warnIfMissed: false);
    await settle(tester);
  }

  /// Opens the popup and taps the entry that runs [commandKeyName].
  Future<void> openToolsAndTap(
      WidgetTester tester, String commandKeyName) async {
    await openTools(tester);
    await tester.tap(key(toolsEntryKey(commandKeyName)), warnIfMissed: false);
    await settle(tester);
  }

  /// The example's runtime over the connection glue's
  /// `memory` variant: the SAME [connectShowcaseRuntime] the app runs,
  /// over an `AisetMemoryStorage` substitute and the REAL tracked
  /// assets (see the file header for why the
  /// adapter is substituted and what stays production-real).
  Future<({ShowcaseRuntime runtime, AisetMemoryStorage store})>
      importRuntime() async {
    final store = AisetMemoryStorage(absent: true);
    final runtime = await connectShowcaseRuntime(
      RuntimeMemorySource(
        storage: store,
        exportTarget: captureExportTarget(<String>[]),
        locationDescription: 'memory://showcase-smoke',
      ),
      settingsText: asset('settings.json5'),
      descriptorText: asset('settings_descriptor.json5'),
    );
    return (runtime: runtime, store: store);
  }

  /// The TEST reader seam: the synthetic host the brief
  /// prescribes for 4g-03 — the Import reader is a HOST seam, so
  /// replacing it in a test is what §D1's contract is FOR. It answers the
  /// SAME `assets/import_sample.json5` bytes the shipped
  /// `showcaseImportReader` serves via `rootBundle` (the real
  /// reader cannot cold-load `rootBundle` in the fake-async zone —
  /// the file header's reason).
  Future<AisetImportSourceResult?> sampleReader() async =>
      AisetImportSourceResult(
        text: asset('import_sample.json5'),
        displayName: 'import_sample.json5',
      );

  /// Pumps the real [ShowcaseApp] widget. The tall
  /// stage is the editor suites' idiom so the whole tree
  /// (toolbar, panels, demo controls) is laid out and
  /// tappable; the editor owns no `MaterialApp` of its own, so
  /// the app's is the one on screen.
  Future<void> pumpApp(WidgetTester tester, ShowcaseApp app) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app);
    await settle(tester);
  }

  group('the showcase example (4g §D, amendment 27)', () {
    testWidgets(
        '4g-01: the app boots over the real connection glue, hosts '
        'AisetEditor under the amendment-16 MaterialApp, and the wired '
        'seams ENABLE both operations commands', (tester) async {
      final (:runtime, :store) = await importRuntime();
      expect(runtime.result?.outcome, AisetBootstrapOutcome.seeded,
          reason: 'precondition: the tracked seed lands on the confirmed '
              'absence through the real bootstrap (${runtime.declineReason})');
      expect(store.text, isNotNull,
          reason: 'precondition: the memory store now holds the seed');

      await pumpApp(tester, ShowcaseApp(runtime: runtime, importReader: sampleReader));

      // The example IS the canonical amendment-16 host: its own
      // MaterialApp declares the chrome delegates and the
      // supported-locale list, verbatim the shape `AisetSettingsApp` builds.
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.localizationsDelegates,
          equals(AppLocalizations.localizationsDelegates),
          reason: 'the host wires the library chrome delegates');
      expect(app.supportedLocales, equals(AppLocalizations.supportedLocales),
          reason: 'the host wires the shipped locale list');
      expect(find.byType(AisetEditor), findsOneWidget,
          reason: 'the example embeds the DEFAULT editor (not the shells — '
              'the seams are why)');
      expect(key('row-title:/player/volume'), findsOneWidget,
          reason: 'the tree renders the descriptor-backed volume row');
      expect(tester.widget<Text>(key('row-title:/player/volume')).data,
          'Volume');

      // THE STAGE-4 DIFFERENCE FROM basic_editor: with the host
      // seams wired, §D0 turns the two commands LIVE (with no seam
      // they are disabled entries — UI-1/UI-5 pin that posture; here
      // the same read proves THIS app wires them).
      // ui-r2b (§7): the two document transfers moved from the retired
      // inline `toolbar-operations` overflow into the `Tools…` popup. The
      // example's CLAIM is unchanged — with the host seams wired, §D0 turns
      // the two commands LIVE — only the address of the command moved,
      // to the seam's stable per-item key.
      await openTools(tester);
      expect(key(kToolsMenuKey), findsOneWidget,
          reason: 'precondition: the `Tools…` popup is open');
      expect(semanticsEnabled(tester, toolsEntryKey('operations-import')), isTrue,
          reason: 'a wired AisetImportSourceReader enables the command');
      expect(semanticsEnabled(tester, toolsEntryKey('operations-export')), isTrue,
          reason: 'a wired AisetExportSink enables the command');

      // The example's own demo panel (host chrome, host prose).
      expect(key('showcase-demo-panel'), findsOneWidget);
      expect(find.textContaining('Aiset showcase'), findsOneWidget);
      // Visual review row 3 (proposal_1.md): the panel is
      // labelled as a Demo tools section, and its simulation
      // controls carry equal (low) emphasis.
      expect(key('showcase-demo-heading'), findsOneWidget,
          reason: 'the demo panel has its own section heading');
      expect(tester.widget<Text>(key('showcase-demo-heading')).data,
          'Demo tools');
      expect(tester.widget<TextButton>(key('showcase-simulate')),
          isNotNull,
          reason: 'the demo controls are TextButton, so neither '
              'carries FilledButton emphasis');
      expect(tester.widget<TextButton>(key('showcase-demo-fail')),
          isNotNull,
          reason: 'both demo controls share the same emphasis class');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '4g-02: the demo button writes through the EXTERNAL controller and the '
        'PRIMARY editor live-refreshes over the ONE shared service, no Reload tap '
        '(subscription, amendment 8 / REV-01)', (tester) async {
      final (:runtime, :store) = await importRuntime();
      await pumpApp(tester, ShowcaseApp(runtime: runtime, importReader: sampleReader));

      // THE PAIR PRECONDITION: both controllers share ONE
      // service — the change-event subscription lives on the
      // service, so the live path this test proves is exactly the
      // runtime the example builds (amendment 18: the host owns
      // it; here the host is `ShowcaseRuntime`).
      expect(
          identical(runtime.primary!.service, runtime.external!.service), isTrue,
          reason: 'the two windows edit ONE document through ONE runtime');

      final countBefore = runtime.primary!.externalRefreshCount;
      final revisionBefore = runtime.primary!.snapshot!.sourceRevision;
      expect(statusLineText(tester), isNull,
          reason: 'precondition: a freshly mounted editor shows no status message, '
              'so the line asserted below can only come from the live event');

      await tester.tap(key('showcase-simulate'), warnIfMissed: false);
      await settle(tester);

      // The demo's benign write is the FIRST in-range
      // value the seed does not hold (the seed is `5`, the cycle
      // skips the sentinel `0`): volume 1. Pinning the
      // exact value proves the button's real write
      // path ran — a no-op or a random-value button both
      // fail here.
      expect(store.text, contains('volume: 1'),
          reason: 'the button committed the benign cycle value');
      expect(runtime.primary!.externalRefreshCount,
          greaterThan(countBefore),
          reason: 'the primary adopted the external commit through its LIVE '
              'subscription, not a Reload tap');
      expect(runtime.primary!.snapshot!.sourceRevision, isNot(revisionBefore),
          reason: 'the primary re-read the authoritative state');
      expect(runtime.primary!.snapshot!.sourceRevision,
          runtime.external!.snapshot!.sourceRevision,
          reason: 'the primary adopted EXACTLY the external post-write revision');
      expect(
          runtime.primary!.snapshot!.effectiveAtPointer('/player/volume'), 1);
      // The editor reports the adopted refresh on its status
      // line, reusing the `actionReload` chrome (4f; no new ARB key).
      expect(statusLineText(tester), 'Reload',
          reason: 'the live adoption is painted on the editor status line');
      expect(tester.takeException(), isNull, reason: 'the listener never threw');
    });

    testWidgets(
        '4g-03: import through the host seam — the review opens from the real '
        'overflow, the preview settles, the commit lands, and the working store '
        'gains the sample\'s unique marker (§D1 / IO-01)', (tester) async {
      final (:runtime, :store) = await importRuntime();
      expect(store.text, isNot(contains(kSampleMarker)),
          reason: 'precondition: the seed never contains the sample marker '
              '(`gamma` is unique to assets/import_sample.json5)');

      await pumpApp(tester, ShowcaseApp(runtime: runtime, importReader: sampleReader));

      // Open the overflow → `operations-import` → the §D1 review.
      // ui-r2b (§7): the entry now lives in the `Tools…` popup
      // addressed by its stable `:name:` key; the review it
      // opens and the commit it makes are unchanged.
      await openToolsAndTap(tester, 'operations-import');
      expect(key('import-panel'), findsOneWidget,
          reason: 'the wired reader mounted the panel (§D0)');
      expect(key('import-previewing'), findsNothing,
          reason: 'the reader served the sample and the dry-run preview settled');
      expect(key('import-source'), findsOneWidget,
          reason: 'the reader shared a display name, so the source row paints');

      // The panel's default is `preference: base` — a base
      // merge KEEPS the stored `tags`, so the marker would not land.
      // Choosing `update` is the user's genuine §D1 act; the flip
      // re-runs the dry run (UI4a-02's pinned behavior).
      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'),
          warnIfMissed: false);
      await settle(tester);
      expect(key('import-previewing'), findsNothing,
          reason: 'the re-preview for the new flag set settled');
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'a valid preview + write permission arms the commit (§D1)');

      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settle(tester);

      // The commit is REAL: the working store now carries the
      // sample's marker, and the panel says so.
      expect(key('import-done'), findsOneWidget,
          reason: 'the panel reports the committed import');
      expect(store.text, contains(kSampleMarker),
          reason: 'the merged candidate reached storage — the import sample\'s '
              '`gamma` tag is now in the working document');
      // The example's OWN primary controller adopts the
      // import through its live path (the §D1 commit and the
      // 4f subscription are the same runtime).
      expect(store.text, isNot(contains('alpha')),
          reason: '`update` + `replace` took the incoming array whole: the '
              'stored tags are gone — a real merge decision, not an append');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '4g-04: the APP-01 honest pair over the example\'s REAL onApplication '
        'callback — the sentinel commit is STORED and reports applyFailed '
        'BOTH, and a clean commit still works after the callback threw once',
        (tester) async {
      final (:runtime, :store) = await importRuntime();
      await pumpApp(tester, ShowcaseApp(runtime: runtime, importReader: sampleReader));

      // The callback is installed by the connection glue
      // itself (`connectShowcaseRuntime` → step 4) — this test asserts
      // against the SAME callback the shipped app registers, on the
      // SAME service, through the SAME external controller the demo
      // button drives. The sentinel edge is 5 (the seed)
      // → 0 (`kDemoSentinelVolume`), which the bounded leaf
      // VALIDATES — so the failure the pair shows is the
      // application step's, never a validation refusal wearing
      // the costume.
      final external = runtime.external!;
      await external.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/player/volume',
          valueText: '0'));
      final sentinel = await external.applyPending();

      // BOTH halves of the honest pair (pinning one
      // alone is the vacuous version of this test):
      expect(sentinel.status, AisetApplyStatus.applyFailed,
          reason: 'the host application step FAILED — the real '
              'ApplicationState.applyFailed of the pipeline '
              '(${sentinel.failure ?? sentinel.write?.failure ?? ''})');
      expect(sentinel.write?.stored, isTrue,
          reason: 'APP-01 half 1: the document IS stored; a failed apply never '
              'hides the commit');
      expect(store.text, contains('volume: 0'),
          reason: 'the stored bytes really carry the sentinel value');

      // APP-01 half 2 ("a callback error does not hide the
      // commit", in the other direction): a CLEAN write on the
      // SAME runtime and SAME controller now applies normally — the
      // throw was a one-shot on the sentinel edge, not a poisoned
      // registry.
      await external.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set,
          path: '/player/volume',
          valueText: '3'));
      final clean = await external.applyPending();
      expect(clean.status, AisetApplyStatus.applied,
          reason: 'the runtime is healthy after the demonstrated failure '
              '(${clean.failure ?? clean.write?.failure ?? ''})');
      expect(clean.write?.applicationState, ApplicationState.applied);
      expect(store.text, contains('volume: 3'));

      expect(tester.takeException(), isNull,
          reason: 'the failure is the pipeline\'s VALUE, never a crash '
              'into the widget tree');
    });
  });
}
