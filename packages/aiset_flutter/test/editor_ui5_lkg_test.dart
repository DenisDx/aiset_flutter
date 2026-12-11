import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/lkg_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice UI-5 (`proposal_stage4_service_operations.md` §D4,
// `SPEC.md` amendments 11 + 14, acceptance LKG-01): the Last-known-good
// panel — the five honest outcomes, the strictly READ-ONLY posture, the
// `storageError` Retry, and the ONE acted affordance that hands a recovered
// copy to the §D1 merged-Import review.
//
// HOW THE PANEL IS REACHED — the UI-3/UI-4a posture: UI5-01..03 pump the
// `LkgPanel` widget itself under `ensureHostBasics` (the package's own
// production bare-tree scaffold, amendment 16, NO `MaterialApp`); UI5-04 pumps
// a FULL `AisetEditor` so the real toolbar entry → body-slot mount → Import
// hand-off wiring runs end to end.
//
// THE FIXTURE CORE is `_LkgStorage`, a local counting wrapper over the core's
// own `AisetMemoryStorage`, plus the registration's `lastKnownGood:` seam. That
// reproduces `packages/aiset_core/test/functional/load_lkg_test.dart`'s
// seam→outcome mapping at the widget level: a seam returning a valid
// `AisetStoredDocument` = `recovered`; a seam throwing `AisetErrorCode.notFound`
// (`NOT_FOUND`) = `absent`; `AisetErrorCode.noValidBackup` (`NO_VALID_BACKUP`) =
// `allBackupsInvalid`; any other failure = `storageError`;
// `capabilities.loadLkg == false` = `unavailable`. A principal without
// `settings_load_lkg` gets NO outcome at all: `loadLkg` THROWS `FORBIDDEN`
// first, and the panel renders the refusal (UI5-04 block B).
//
// Conventions copied from the UI-4a suite: the 6-pump `settle`, the
// amendment-14 `register → load → controller` fixture, the `Semantics`-key
// enablement read, and idiom UI4A-F3 — a `const SizedBox()` pump between two
// panels in ONE test, because a second `pumpWidget` of a same-type keyless panel
// at the same slot REUSES the old `State` (its `_phase` frozen at the previous
// outcome) instead of re-running `initState`.
//
// NO NEW L10N KEY IS NEEDED: the 14 UI-5 `lkg*` resources are already plumbed
// (ARB == getters == goldens == 228) and the refusal rung reuses
// `statusRefused`, exactly as the Doctor panel does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The 6-pump drain of the suite family (UI-4a's `settle`).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// The presentation `ui-r4b` gives the body.
  ///
  /// DERIVATION (`proposal_ui_update1.md` §9/§10, ruling `UIR4-F1`): §10 says
  /// the LKG panel is PRESENTED through the §2 seam, so `LkgPanel` is now the
  /// BODY and the scaffold (title, bounded scroll, `panelClose` affordance)
  /// belongs to the presenter. The seam's INLINE path
  /// (`chrome_presentation.dart:903`) is literally
  /// `AisetEditorPanel(titleText, hintText, body, onClose)` with the SAME
  /// arguments the panel used to pass itself, so a direct-pump suite is the
  /// presenter and this is that same call: every `panel-title` and
  /// `panel-close` assertion below is unchanged in what it proves.
  Widget present(Widget body, {required VoidCallback onClose}) =>
      AisetEditorPanel(
        titleText: AisetEditorStrings.lkgTitle,
        visible: true,
        body: body,
        onClose: onClose,
      );

  /// Disposes any panel pumped earlier in the SAME test first (idiom
  /// UI4A-F3), then mounts [panel]. Without the `SizedBox` the second pump
  /// would silently re-render the PREVIOUS scenario's settled state and
  /// every outcome pin below would go vacuous.
  Future<void> pumpPanel(WidgetTester tester, Widget panel) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel);
    await tester.pump();
  }

  /// The FULL editor over [controller], pumped BARE — the
  /// `editor_ui1_scaffold_test.dart` shape, so the real toolbar entry, the
  /// real body slot and the real panel mount/hand-off wiring all run.
  Future<void> pumpEditor(WidgetTester tester, AisetEditorController c) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AisetEditor(controller: c));
    await tester.pump();
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  /// The merged-candidate buffer the Import review shows read-only.
  String candidateText(WidgetTester tester) =>
      tester.widget<EditableText>(key('import-candidate-body')).controller.text;

  /// Everything the tree paints: `Text` data and spans, plus every editable
  /// buffer (the suite family's no-leak read shape).
  String paintedText(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final element in find.byType(Text).evaluate()) {
      final text = element.widget as Text;
      buffer
        ..writeln(text.data ?? '')
        ..writeln(text.textSpan?.toPlainText() ?? '');
    }
    for (final element in find.byType(EditableText).evaluate()) {
      buffer.writeln((element.widget as EditableText).controller.text);
    }
    return buffer.toString();
  }

  /// The stable keys of the widgets inside the settled panel body
  /// — the exhaustive read §D4's "nothing else is offered" rule
  /// needs, because a list of expected lines cannot notice an
  /// UNEXPECTED affordance (e.g. an invented rollback button).
  Set<String> panelKeyNames(WidgetTester tester) => find
      .descendant(
          of: key('lkg-panel'),
          matching: find.byWidgetPredicate((w) => w.key is ValueKey<String>),
          matchRoot: true,
          skipOffstage: false)
      .evaluate()
      .map((e) => (e.widget.key! as ValueKey<String>).value)
      .toSet();

  final harness = _Harness();

  /// Mounts [LkgPanel] over a freshly built store/seam pair and
  /// settles the live `loadLkg` query.
  Future<void> openPanel(
    WidgetTester tester, {
    Future<AisetStoredDocument> Function()? seam,
    bool plainStore = false,
  }) async {
    await harness.reset(seam: seam, plainStore: plainStore);
    await pumpPanel(tester, ensureHostBasics(present(
      LkgPanel(controller: harness.controller, onUseAsImport: (_) {}),
      onClose: () {},
    )));
    await settle(tester);
    expect(key('lkg-panel'), findsOneWidget,
        reason: 'precondition: the settled panel body is up');
    expect(key('lkg-loading'), findsNothing,
        reason: 'precondition: the live query has answered');
  }

  /// The §D0/LKG-01 read-only posture of a settled scenario: the seam was
  /// consulted exactly [seamCalls] times, and the CURRENT source gained not
  /// one `read()` beyond the fixture's own initial `service.load`
  /// (recorded as [h.readsAtMount]), zero `compareAndSwap()` and zero
  /// `createIfAbsent()` on the counting wrapper, and the stored bytes stayed
  /// verbatim.
  void expectReadOnlyPosture(_Harness h, {int seamCalls = 1}) {
    expect(h.seamCalls, seamCalls,
        reason: 'opening the panel IS the command: exactly one seam call per '
            'live query');
    expect(h.store.reads, h.readsAtMount,
        reason: 'LKG-01: the query neither read nor rewrote the '
            'current source');
    expect(h.store.casCalls, 0,
        reason: '§D4: nothing a user can click in this panel commits');
    expect(h.store.createCalls, 0, reason: 'and nothing creates');
    expect(h.store.text, kCurrentDoc,
        reason: 'the stored bytes are exactly what they were');
  }

  group('the LKG panel (UI-5 §D4)', () {
    testWidgets('UI5-01: a recovered copy settles into the honest summary — '
        'outcome line, framing note, the revision token VERBATIM and the ONE '
        'acted affordance — with the busy line gone, the "untouched" line '
        'present, no exception, and a strictly READ-ONLY store',
        (tester) async {
      await openPanel(tester, seam: recoveredSeam);

      // The scaffold (§D0) and the `recovered` outcome line with its honest
      // framing note: what the chain holds NOW, validated against the CURRENT
      // descriptor at read time.
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.lkgTitle);
      expect(textUnder(tester, 'panel-close'), AisetEditorStrings.panelClose);
      expect(
          textOf(tester, 'lkg-recovered'), AisetEditorStrings.lkgOutcomeRecovered);
      expect(textOf(tester, 'lkg-recovered-note'),
          AisetEditorStrings.lkgRecoveredNote);

      // The adapter's revision token, VERBATIM — a hash, values-free by
      // construction, and the only identity §D4 shows for the copy.
      expect(
          textOf(tester, 'lkg-revision'),
          '${AisetEditorStrings.lkgRevisionLabel}: $kRevisionToken',
          reason: 'the full `lkgRevision` token renders verbatim (§D4)');

      // The ONE acted affordance: the demo principal may read the copy's
      // source and the owner takes the hand-off, so it is offered and ENABLED.
      expect(key('lkg-use-as-import'), findsOneWidget);
      expect(semanticsEnabled(tester, 'lkg-use-as-import'), isTrue);
      expect(textUnder(tester, 'lkg-use-as-import'),
          AisetEditorStrings.lkgUseAsImport);

      // The honest "nothing was changed" line — present in EVERY settled
      // outcome, recovered included, because this panel writes nothing.
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);

      // EXHAUSTIVE §D4 shape of a recovered view: the header repeat of the
      // "currently on a recovered copy" evidence is CONDITIONAL (this session
      // loaded from the store, not from the bootstrap fallback), Retry belongs
      // to `storageError` alone, and there is NO
      // "Restore from LKG" affordance anywhere — 4e-core-rollback is
      // unapproved and a third `_commit` site is out of scope, so a
      // rollback button here would be either a fake or a violation.
      expect(
          panelKeyNames(tester),
          {
            'lkg-panel',
            'lkg-recovered',
            'lkg-recovered-note',
            'lkg-revision',
            'lkg-use-as-import',
            'lkg-untouched',
          },
          reason: 'the recovered view is EXACTLY §D4\'s rows and the one '
              'acted affordance — no invented restore/rollback '
              'command, no stray line');

      // The other four outcome lines and both refusal rungs stay out of a
      // successful read (amendment 11's classes are mutually exclusive).
      expect(key('lkg-absent'), findsNothing);
      expect(key('lkg-unavailable'), findsNothing);
      expect(key('lkg-all-invalid'), findsNothing);
      expect(key('lkg-storage-error'), findsNothing);
      expect(key('lkg-refused'), findsNothing);
      expect(key('lkg-retry'), findsNothing,
          reason: 'Retry belongs to `storageError` alone (§D4)');

      // LKG-01, measured at the storage port rather than inferred.
      expectReadOnlyPosture(harness);
      expect(tester.takeException(), isNull,
          reason: 'the whole ladder stays inside the widget tree (§D0)');
    });

    testWidgets('UI5-02: outcome honesty — `absent` (the seam threw NOT_FOUND) '
        'paints its own line and offers NOTHING to act on; a backend that '
        'declares no `load_lkg` paints `unavailable`; and the two outcome texts '
        'are DIFFERENT strings (amendment 11: the classes never collapse)',
        (tester) async {
      // -- Block 1: `absent`. The seam threw NOT_FOUND — the chain literally
      // holds no slots, which is NOT "slots exist, none validates".
      await openPanel(tester, seam: absentSeam);
      expect(
          textOf(tester, 'lkg-absent'),
          '${AisetEditorStrings.lkgOutcomeAbsent} — $kAbsentDetail',
          reason: 'the absent line plus the adapter\'s pointer-only `detail` '
              'diagnostic, verbatim (§D4: core data, so no ARB key)');
      expect(key('lkg-all-invalid'), findsNothing,
          reason: '`absent` is never shown as `allBackupsInvalid`');
      expect(key('lkg-recovered'), findsNothing);
      expect(key('lkg-unavailable'), findsNothing);
      expect(key('lkg-revision'), findsNothing,
          reason: 'there is no copy, so there is no revision to quote');
      expect(key('lkg-use-as-import'), findsNothing,
          reason: 'nothing exists to hand to the Import review');
      expect(key('lkg-retry'), findsNothing,
          reason: 'Retry is `storageError`\'s alone (§D4)');
      expect(key('lkg-refused'), findsNothing,
          reason: 'a NOT_FOUND from the SEAM is an outcome VALUE, not the '
              'caller-error refusal rung');
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);
      // EXHAUSTIVE: an `absent` view offers NOTHING — the list of
      // rendered keys, not a set of named absences, is what catches an
      // unexpected affordance (e.g. one emitted for every outcome).
      expect(panelKeyNames(tester), {'lkg-panel', 'lkg-absent', 'lkg-untouched'},
          reason: '§D4 gives the non-recovered outcomes their line and '
              'nothing else');
      expectReadOnlyPosture(harness);
      final absentLine = textOf(tester, 'lkg-absent');
      expect(tester.takeException(), isNull);

      // -- Block 2: `unavailable`. A DIFFERENT fixture: the adapter declares
      // `loadLkg: false`. SPEC 11 capability honesty — a missing
      // capability is surfaced as missing, never imitated by an empty success
      // and never folded into `absent`.
      await openPanel(tester, plainStore: true);
      expect(
          textOf(tester, 'lkg-unavailable'),
          startsWith(AisetEditorStrings.lkgOutcomeUnavailable),
          reason: 'the unavailable line, with the core\'s own reason naming '
              'which half is missing');
      expect(key('lkg-absent'), findsNothing,
          reason: '"this backend cannot do it" is a different fact from '
              '"the chain is empty"');
      expect(key('lkg-recovered'), findsNothing,
          reason: 'a missing capability is never an empty success (SPEC 11)');
      expect(key('lkg-revision'), findsNothing);
      expect(key('lkg-use-as-import'), findsNothing);
      expect(key('lkg-retry'), findsNothing);
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);
      // The seam is not even consulted when the capability says there is no
      // chain to consult, and the store stays untouched.
      expect(harness.seamCalls, 0,
          reason: 'capabilities.loadLkg == false → the seam is never called');
      expect(harness.store.reads, harness.readsAtMount);
      expect(harness.store.casCalls, 0);
      expect(harness.store.text, kCurrentDoc);

      // -- The honesty claim itself, read off the two RENDERED rows: the
      // `absent` and `unavailable` texts are different strings.
      expect(absentLine, isNot(textOf(tester, 'lkg-unavailable')),
          reason: 'the user can tell "no saved copies yet" from "this backend '
              'has no last-known-good" (§D4)');
      expect(AisetEditorStrings.lkgOutcomeAbsent,
          isNot(AisetEditorStrings.lkgOutcomeUnavailable));
    });

    testWidgets('UI5-03: the two refusal channels — `allBackupsInvalid` carries '
        'the NO_VALID_BACKUP code and offers NO bytes for importing; '
        '`storageError` carries its code and offers the one thing §D4 allows, a '
        'Retry that RE-ISSUES the read (seam calls 1 → 2) and settles into the '
        'recovered view', (tester) async {
      // -- Block 1: `allBackupsInvalid`. The seam threw NO_VALID_BACKUP: slots
      // exist and none of them validates against the current descriptor.
      await openPanel(tester, seam: allInvalidSeam);
      expect(
          textOf(tester, 'lkg-all-invalid'),
          '${AisetEditorStrings.lkgOutcomeAllInvalid} '
          '(${AisetErrorCode.noValidBackup})',
          reason: 'the line reports the carried failure BY CODE (amendment 26), '
              'spelled exactly as `AisetErrorCode` names it');
      expect(key('lkg-use-as-import'), findsNothing,
          reason: 'LKG-01: invalid bytes are NEVER offered for viewing or '
              'importing — not as a button, not as a preview');
      expect(key('lkg-revision'), findsNothing,
          reason: 'no validated copy means no revision to quote');
      expect(key('lkg-recovered'), findsNothing);
      expect(key('lkg-storage-error'), findsNothing,
          reason: '"consulted, none valid" is not "could not consult"');
      expect(key('lkg-retry'), findsNothing,
          reason: '§D4 gives Retry to `storageError` only');
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);
      expect(panelKeyNames(tester),
          {'lkg-panel', 'lkg-all-invalid', 'lkg-untouched'},
          reason: 'the refusal shows the code and NOTHING else (§D4: no '
              'view, no import, no restore of invalid bytes)');
      expectReadOnlyPosture(harness);
      expect(paintedText(tester), isNot(contains(kLkgMarker)),
          reason: 'the view leaks no candidate bytes of a copy it refused to '
              'offer');
      expect(tester.takeException(), isNull);

      // -- Block 2: `storageError` + the working Retry. A fresh fixture whose
      // seam FAILS on call #1 and ANSWERS VALID afterwards, so a settled
      // `recovered` view can only mean the query was RE-ISSUED (the
      // anti-vacuity witness for `_retry()`).
      await harness.reset(seam: recoveredSeam);
      harness.failFirst = true;
      await pumpPanel(tester, ensureHostBasics(present(
        LkgPanel(controller: harness.controller, onUseAsImport: (_) {}),
        onClose: () {},
      )));
      await settle(tester);

      expect(key('lkg-panel'), findsOneWidget);
      expect(key('lkg-loading'), findsNothing);
      expect(
          textOf(tester, 'lkg-storage-error'),
          '${AisetEditorStrings.lkgOutcomeStorageError} '
          '(${AisetErrorCode.storageError})',
          reason: 'the chain could not be consulted, named by the adapter\'s '
              'own stable code');
      expect(key('lkg-all-invalid'), findsNothing,
          reason: 'amendment 11 keeps "could not consult" apart from '
              '"consulted, nothing valid"');
      expect(key('lkg-recovered'), findsNothing);
      expect(key('lkg-use-as-import'), findsNothing,
          reason: 'an unreadable chain offers no copy and no shortcut');
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);
      // §D4: Retry and nothing else.
      expect(
          panelKeyNames(tester), {'lkg-panel', 'lkg-storage-error', 'lkg-retry', 'lkg-untouched'},
          reason: 'the storageError view is its line, the Retry '
              'command, and the untouched line');
      expect(harness.seamCalls, 1, reason: 'the failed query is call #1');
      expect(harness.store.casCalls, 0, reason: 'and it wrote nothing');
      expect(harness.store.text, kCurrentDoc);
      expect(tester.takeException(), isNull,
          reason: 'a failure VALUE never escapes into the tree (§D0)');

      // §D4's single action for this outcome: re-issue the read.
      await tester.tap(key('lkg-retry'), warnIfMissed: false);
      await settle(tester);

      expect(harness.seamCalls, 2,
          reason: 'Retry RE-ISSUED the read-only query, 1 → 2. A Retry that '
              'merely re-painted the cached failure would be exactly the fake '
              'affordance §D0 forbids');
      expect(key('lkg-storage-error'), findsNothing,
          reason: 'the failed answer went with the fetch it belonged to');
      expect(key('lkg-retry'), findsNothing, reason: 'and so did its command');
      expect(key('lkg-recovered'), findsOneWidget,
          reason: 'the retry settled into the recovered view');
      expect(textOf(tester, 'lkg-revision'),
          '${AisetEditorStrings.lkgRevisionLabel}: $kRevisionToken',
          reason: 'the copy shown is the one the seam answered with');
      expect(key('lkg-use-as-import'), findsOneWidget,
          reason: 'a recovered copy offers the one acted affordance');
      expect(textOf(tester, 'lkg-untouched'),
          AisetEditorStrings.lkgCurrentUntouched);
      expect(harness.store.casCalls, 0,
          reason: 'even a SUCCESSFUL retry committed nothing (LKG-01)');
      expect(harness.store.createCalls, 0);
      expect(harness.store.text, kCurrentDoc,
          reason: 'the current source stands byte-identical through the whole '
              'failure-and-retry cycle');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI5-04: through the REAL editor — the live `operations-lkg` '
        'entry closes the overflow and settles the panel; "Use the recovered '
        'copy as Import source" swaps in the §D1 review with the '
        '`last-known-good abcd1234` label, the recovered copy in the candidate '
        'and the commit ARMED (never tapped — that path is UI-4a\'s); and a '
        'principal WITHOUT `settings_load_lkg` still gets the ENABLED entry, '
        'whose panel paints `Refused (FORBIDDEN)`', (tester) async {
      // §D4's label is built by `lkgShortRevision`: the tail after the first
      // `:`, bounded to the LAST 8 characters, so the hash algorithm prefix
      // drops out and two copies stay distinguishable. Pinned first, because
      // the source row below asserts the exact string it produces.
      expect(lkgShortRevision(kRevisionToken), 'abcd1234');

      // -- Block A: the demo principal, the full wiring. NO `importReader`
      // seam is passed on purpose: §D4's escape hatch is that the hand-off
      // ALONE opens the review for a host without a picker, and the editor's
      // mount condition is exactly
      // `widget.importReader != null || _lkgImportSource != null`.
      await harness.reset(seam: recoveredSeam);
      await pumpEditor(tester, harness.controller);
      expect(key('lkg-panel'), findsNothing, reason: 'closed by default');

      // ui-r2b (`proposal_ui_update1.md` §7): the inline
      // `toolbar-operations` overflow is retired and its entries
      // live in the ONE `toolbar-tools` menu, presented through the
      // §2 seam. The menu is floating, so its content exists
      // only while open, and each entry is addressed by its painted
      // label rather than by a positional key.
      await ToolsMenu.open(tester);
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'precondition: the menu is open');
      expect(ToolsMenu.entryEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'UI-5 made the entry a real command');
      await ToolsMenu.tapEntry(tester, 'operations-lkg');
      await settle(tester);

      // §D0 ordering: an enabled entry CLOSES the list and then opens its
      // panel — the list must never stay open under the panel.
      expect(ToolsMenu.list(), findsNothing,
          reason: 'selecting LKG closed the menu (§7: a floating surface '
              'keeps no content once dismissed)');
      expect(key('lkg-panel'), findsOneWidget,
          reason: 'the body slot mounted the panel, which ran the query');
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.lkgTitle);
      expect(key('lkg-loading'), findsNothing);
      expect(key('lkg-recovered'), findsOneWidget);
      expect(key('lkg-use-as-import'), findsOneWidget);
      expect(harness.seamCalls, 1, reason: 'the open IS the one live query');
      expect(harness.store.text, kCurrentDoc);
      expect(tester.takeException(), isNull);

      // The ONE acted affordance: hand the recovered copy to the §D1 review.
      await tester.tap(key('lkg-use-as-import'), warnIfMissed: false);
      await settle(tester);

      expect(key('lkg-panel'), findsNothing,
          reason: 'the hand-off closed LKG — one transition, so no frame shows '
              'neither panel');
      expect(key('import-panel'), findsOneWidget,
          reason: 'and opened the §D1 review with NO host reader seam');
      expect(
          textOf(tester, 'import-source'),
          '${AisetEditorStrings.importSourceLabel}: last-known-good '
          '${lkgShortRevision(kRevisionToken)}',
          reason: 'the source row names the copy honestly as a last-known-good '
              'with its SHORT revision (§D4)');
      expect(textOf(tester, 'import-source'),
          'Selected source: last-known-good abcd1234',
          reason: 'the same row spelled out: the exact string '
              '`_useAsImport()` + `lkgShortRevision` + the ARB label produce');

      // The candidate is the RECOVERED COPY going through the merge review,
      // not the current document: `kLkgMarker` exists only in [kLkgDoc].
      expect(key('import-previewing'), findsNothing,
          reason: 'the review ran its own dry-run preview to completion');
      // `proposal_1.md` row 3 collapses the raw JSON behind
      // **Show details**, so the candidate read below is made on
      // the REVEALED section — the same coverage, via the new control.
      expect(key('import-candidate-body'), findsNothing,
          reason: 'the review opens with the raw candidate collapsed (row 3)');
      await tester.ensureVisible(key('import-show-details-toggle'));
      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-candidate-hidden'), findsNothing,
          reason: 'the permitted demo actor reads the candidate back');
      expect(candidateText(tester), contains('"$kLkgMarker"'),
          reason: 'the merged candidate carries the recovered copy\'s '
              'distinctive value — the hand-off really fed §D1');

      // §D4's whole point: this is NOT a restore. The copy faces the same
      // confirmation ladder as any picked file, so the ordinary commit offer is
      // ARMED and stays untouched (the §D1 commit path is UI-4a's to pin).
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'a valid preview + a write-permitted actor ⇒ the ordinary '
              'import offer, nothing automatic');
      expect(key('lkg-recovered'), findsNothing,
          reason: 'the LKG body is really gone, not hidden behind the review');
      expect(harness.store.casCalls, 0,
          reason: 'the hand-off wrote NOTHING: no auto-import, no third '
              '`_commit` site, no rollback (LKG-01)');
      expect(harness.store.createCalls, 0);
      expect(harness.store.text, kCurrentDoc,
          reason: 'the current source is still exactly what it was');
      expect(tester.takeException(), isNull);

      // §D0's buffer rule at the editor boundary: closing the review drops the
      // handed recovered copy with it, so the next open is back on the
      // host seam (here: none, so the entry is disabled again).
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-panel'), findsNothing,
          reason: 'the shared scaffold close still works on a handed-off '
              'review');
      await ToolsMenu.open(tester);
      expect(ToolsMenu.entryEnabled(tester, 'operations-import'), isFalse,
          reason: 'and the host still has no reader seam: the entry is '
              'disabled again, never left acting on a dropped copy (§D0)');
      expect(key('import-panel'), findsNothing);
      await ToolsMenu.dismiss(tester);

      // -- Block B: the same command for a principal WITHOUT
      // `settings_load_lkg`. UI1-OVR-05's fact pinned BEHAVIOURALLY: the entry
      // is ENABLED, the panel opens, and the `FORBIDDEN` that
      // `loadLkg` THROWS before any outcome exists is RENDERED INSIDE the panel
      // instead of escaping into the tree.
      const noLkg = Principal('ui5-no-lkg', {AisetPermission.readEffective});
      expect(noLkg.has(AisetPermission.loadLkg), isFalse,
          reason: 'fixture: this actor really lacks settings_load_lkg');
      await harness.reset(seam: recoveredSeam, actor: noLkg);
      await pumpEditor(tester, harness.controller);
      await ToolsMenu.open(tester);
      expect(ToolsMenu.entryEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'the command is never greyed for a missing permission: the '
              'gate lives in the core and the panel paints its answer (§D0)');
      await ToolsMenu.tapEntry(tester, 'operations-lkg');
      await settle(tester);

      expect(key('lkg-panel'), findsOneWidget);
      expect(key('lkg-loading'), findsNothing, reason: 'the refusal settled it');
      expect(
          textOf(tester, 'lkg-refused'),
          '${AisetEditorStrings.statusRefused} (${AisetErrorCode.forbidden})',
          reason: 'the thrown caller error renders as `Refused (FORBIDDEN)`, '
              'the Doctor precedent line (§D0: no new key for core data)');
      expect(key('lkg-recovered'), findsNothing,
          reason: 'a refusal presents no copy');
      expect(key('lkg-revision'), findsNothing);
      expect(key('lkg-use-as-import'), findsNothing, reason: 'and offers no action');
      expect(key('import-panel'), findsNothing,
          reason: 'the refusal never hands anything to the Import review');
      expect(panelKeyNames(tester), {'lkg-panel', 'lkg-refused'},
          reason: 'the refusal rung is the refusal line alone: not even '
              'the "untouched" row is claimed for an answer that never '
              'settled into an outcome (§D4 lists it for the five '
              'outcomes)');
      expect(paintedText(tester), isNot(contains(kLkgMarker)),
          reason: 'the refusal leaks no bytes of the copy it never read');
      expect(harness.seamCalls, 0,
          reason: 'the permission gate answers BEFORE the seam is consulted');
      expect(harness.store.reads, harness.readsAtMount);
      expect(harness.store.casCalls, 0);
      expect(harness.store.createCalls, 0);
      expect(harness.store.text, kCurrentDoc);
      expect(tester.takeException(), isNull,
          reason: 'and the FORBIDDEN never reaches the widget tree (§D0)');
    });
  });
}

// -- fixtures ----------------------------------------------------------------

/// The document the store holds: [kSixLeafDocument] minus `/tags`, so a
/// `preference: base` merge of a copy that HAS `tags` reports `/tags` as an
/// ADDED pointer and therefore paints a non-empty diff (probe-verified against
/// the live core). Every leaf stays valid for [kRenderDescriptor] and `/pinned`
/// keeps its declared const value.
const String kCurrentDoc = '''
{
  // the loudness knob
  ui: {
    volume: 0,
    voice: null,
    sound: false,
  },
  api: { token: "VkkTopSecret9", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  profiles: { p1: 2 },
}
''';

/// The backup copy the seam answers with: [kCurrentDoc] plus `/tags` and the
/// distinctive `extra` value — i.e. `kSixLeafDocument` with one value
/// SWAPPED, so UI5-04 can pin the recovered copy inside the Import candidate.
/// [kRenderDescriptor] declares `extra` (`type: string`), so the copy VALIDATES
/// and the load reaches `recovered`; bytes the descriptor REJECTS would answer
/// `allBackupsInvalid` and leave no text affordance to pin at all.
const String kLkgDoc = '''
{
  // the loudness knob
  ui: {
    volume: 0,
    voice: null,
    sound: false,
  },
  api: { token: "VkkTopSecret9", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha"],
  profiles: { p1: 2 },
  extra: "lkg-marker-7z",
}
''';

/// The adapter's revision token for [kLkgDoc]: a hash, values-free by
/// construction, quoted verbatim on the revision row and short-form in the
/// Import label.
const String kRevisionToken = 'sha256:lkg-token-abcd1234';

/// The one distinctive value of [kLkgDoc] — the witness that what
/// reached the Import review is the recovered copy and not the current
/// document.
const String kLkgMarker = 'lkg-marker-7z';

/// The `absent` seam's pointer-only diagnostic text, which §D4 says the panel
/// shows verbatim beside the outcome line (adapter data, so no ARB key).
const String kAbsentDetail = 'no slots';

/// The seam of the `recovered` answer: valid bytes for [kRenderDescriptor].
Future<AisetStoredDocument> recoveredSeam() async => const AisetStoredDocument(
    sourceText: kLkgDoc, revision: kRevisionToken, loadedFrom: 'lkg');

/// The seam of the `absent` answer: the chain has no slots at all
/// (`AisetErrorCode.notFound` == `NOT_FOUND`).
Future<AisetStoredDocument> absentSeam() =>
    throw AisetFailure(AisetErrorCode.notFound, kAbsentDetail);

/// The seam of the `allBackupsInvalid` answer
/// (`AisetErrorCode.noValidBackup` == `NO_VALID_BACKUP`).
Future<AisetStoredDocument> allInvalidSeam() =>
    throw AisetFailure(
        AisetErrorCode.noValidBackup, 'Every backup slot failed validity');

/// The counting fake storage of this suite: delegates EVERY call to a real
/// [AisetMemoryStorage] and only tallies them, so the read-only posture is
/// measured at the storage port instead of inferred from the bytes.
///
/// Its [capabilities] copy `AisetMemoryStorage`'s argument list and change
/// only [AisetStorageCapabilities.loadLkg] (with `backup` and the `note`) —
/// the adapter must genuinely PROMISE a last-known-good chain or `loadLkg`
/// answers `unavailable` before the seam is ever consulted (UI5-02's second
/// block). Everything else, `persistent` included, stays exactly what
/// the delegate actually is. The `note` stays honest: the
/// wrapper keeps no slots of its own, it is only the mount for the host seam
/// whose answers the core maps onto the five outcomes.
final class _LkgStorage implements AisetStorage {
  /// Wraps [inner], declaring a last-known-good chain unless [loadLkg] is
  /// false.
  _LkgStorage(this.inner, {this.loadLkg = true});

  /// The real store every call is delegated to.
  final AisetMemoryStorage inner;

  /// Whether this adapter promises a last-known-good chain.
  final bool loadLkg;

  /// How many times the current source was read.
  int reads = 0;

  /// How many conditional writes were attempted.
  int casCalls = 0;

  /// How many creates were attempted.
  int createCalls = 0;

  /// The stored bytes right now (the delegate's own view).
  String? get text => inner.text;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: true,
        history: false,
        loadLkg: loadLkg,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'test wrapper: a host seam is wired; the wrapper itself keeps '
            'no slots',
      );

  @override
  Future<AisetStoredDocument> read() async {
    reads++;
    return inner.read();
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    casCalls++;
    return inner
        .compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    createCalls++;
    return inner.createIfAbsent(sourceText);
  }
}

/// The live fixture: the counting store, the seam (with its call counter), the
/// service registered over them, and the controller whose `service` /
/// `documentId` / `principal` the panel reads verbatim.
///
/// [failFirst] makes the seam answer `STORAGE_ERROR` on its first call and the
/// recovered copy on every later one — the shape UI5-03 uses to prove that a
/// settled `recovered` view after a failure can only have come from a
/// RE-ISSUED query.
class _Harness {
  /// The counting store of the current scenario.
  late _LkgStorage store;

  /// The seam body of the current scenario; `null` registers no seam at all.
  Future<AisetStoredDocument> Function()? seamBody;

  /// When true, the next seam call throws `STORAGE_ERROR` instead of running
  /// [seamBody] (and the flag clears, so a later call succeeds).
  bool failFirst = false;

  /// How many times the seam was consulted (the anti-vacuity witness).
  int seamCalls = 0;

  /// The [store]'s `read()` tally RIGHT AFTER the fixture's own initial
  /// `service.load`, i.e. the baseline every read-only posture pin compares
  /// against (the panel must not add a single read of its own).
  int readsAtMount = 0;

  /// The controller under test.
  late AisetEditorController controller;

  /// Rebuilds the whole triple for a fresh scenario.
  ///
  /// The initial snapshot is loaded as the fully-permitted demo actor (the
  /// suite family's convention — the snapshot's provenance is not a
  /// permission), except in UI5-04 block B where [actor] is the principal the
  /// EDITOR acts as: it is the controller's own principal that `loadLkg` gates
  /// on.
  Future<void> reset({
    Future<AisetStoredDocument> Function()? seam,
    bool plainStore = false,
    Principal? actor,
  }) async {
    final inner = AisetMemoryStorage(initialText: kCurrentDoc);
    store = _LkgStorage(inner, loadLkg: !plainStore);
    seamBody = seam;
    seamCalls = 0;
    failFirst = false;
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kRenderDescriptor,
        lastKnownGood: seam == null ? null : _seam,
      ));
    controller = AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: actor ?? Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
    readsAtMount = store.reads;
  }

  /// The counting wrapper around the scenario's seam body.
  Future<AisetStoredDocument> _seam() async {
    seamCalls++;
    if (failFirst) {
      failFirst = false;
      throw AisetFailure(
          AisetErrorCode.storageError, 'The backup chain could not be read');
    }
    return seamBody!();
  }
}
