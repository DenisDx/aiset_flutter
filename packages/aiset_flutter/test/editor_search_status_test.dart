import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';

import 'test_utils/render_fixtures.dart';

// The slice-3d surfaces of the default editor: the search field and its
// live results panel, the reveal flow (from a result row and from a
// diagnostics row), the diagnostics list and the status chips
// (`SPEC.md` amendment 15 "search … reveal/focus … errors with path",
// `SPEC_.md` amendments 42 and 44, SEC-01 with the accepted T2C-SECR-02
// pointer-is-not-a-value reading).
//
// Conventions copied from the 3b/3c suites: a memory-backed REAL
// service + bootstrap, the editor pumped BARE (no MaterialApp), the
// interim-l10n chrome asserted through the `AisetEditorStrings`
// constants, and tap-then-type on every field (the S3C-FOCUS-01
// caveat: the search field owns a dedicated FocusNode in
// `_SearchPanelState`, so it is NOT affected, but tap-then-type is both
// what a user does and the shape the 3c suite pins).
//
// Pinned as implemented (coordinator to rule, same pattern as
// S3C-REVERT-BANNER):
//  * S3D-SEARCH-POINTER-01 — for a principal WITHOUT readSecret a
//    hidden secret has NO search row at all (not even a value-free pointer
//    row): the engine walks the authorized `storedTree`, from
//    which the service projection removed the subtree. The brief's
//    "pointer row without value" wording still holds at the
//    SURFACE level: the pointer IS disclosed — by the snapshot's own
//    `secret_redacted` diagnostics row — and the value never is.
//  * S3D-STALE-01 — the stale-validation chip cannot be produced by
//    STAGING after a validate: `stageOperations` clears the remembered
//    answer outright (controller contract), so no stale notice exists.
//    The chip is the widget's honest answer for the surviving case the
//    contract leaves: the revision stamp moved underneath the answer
//    (`load()` refreshes the snapshot without clearing `lastValidation`).
//  * `loadedFrom` is never 'file' in this suite family: AisetMemoryStorage
//    reports the honest adapter token 'memory' (prior 3d finding), and the
//    loadedFrom note renders it.
//
// One test FAILS DELIBERATELY: S3D-LASTAPPLY-01, a real lib bug (see
// `_AisetEditorState._apply`: the refused outcome is never stored
// into `_lastApply`, so the diagnostics list goes empty exactly when a
// refused Apply's reason matters — the behavior `editor_status.dart`
// and the field's own doc comment promise). The lib is NOT
// fixed here (tests-only scope).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final noSecretRead =
      Principal.demo().withoutPermissions([AisetPermission.readSecret]);

  // -- fixtures for the withheld-root guard -------------------------------

  /// A descriptor whose ROOT itself is declared `secret`: a reader
  /// without `settings_read_secret` gets the fully-withheld snapshot
  /// (`AisetService._withheld`: absent trees + one root `secret_redacted`
  /// report), so the search engine — which walks the authorized
  /// `storedTree` — must find nothing under that subtree.
  const String kRootSecretDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-s3d",
  config_version: "1",
  root: {
    type: "object",
    secret: true,
    children: {
      user: { type: "object", title: "Account", children: {
        name: { type: "string", title: "Name", description: "Who signs in" },
        pin: { type: "int", title: "PIN" },
      } },
      note: { type: "string", title: "Note" },
    },
  }
}
''';

  /// The document for [kRootSecretDescriptor]; its values are the leak
  /// needles of the withheld-root guard.
  const String kRootSecretDocument = '{ user: { name: "Greta", pin: 4711 }, note: "hello" }';

  Future<AisetEditorController> openRootSecretController(Principal principal) async {
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kRootSecretDocument)),
      documentId: 'cfg',
      principal: principal,
      descriptorSource: kRootSecretDescriptor,
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError(
          'bootstrap failed: ${result.outcome.label} ${result.failure?.code ?? ''}');
    }
    return AisetEditorController.fromBootstrap(session);
  }

  // -- helpers ---------------------------------------------------------------

  /// The editor over a render fixture, pumped BARE; the surface is grown
  /// so every row is on-stage for taps (3b/3c convention).
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    AisetMemoryStorage? store,
  }) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
      principal: principal ?? Principal.demo(),
      store: store,
    );
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  /// The editor over the root-secret fixture; [controller] is built first so
  /// the test can read the snapshot the bootstrap projected.
  Future<void> pumpRootSecret(WidgetTester tester, Principal principal) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRootSecretController(principal);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
  }

  /// A settled editor: toolbar commands run async through the
  /// service; repeated pumps drain the microtasks without a full
  /// `pumpAndSettle` (3c convention).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// Advances past the reveal highlight's 1200 ms timer so no test ends
  /// with a live timer.
  Future<void> settleHighlight(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1300));
    await settle(tester);
  }

  Finder key(String name) => find.byKey(ValueKey<String>(name), skipOffstage: false);
  Finder affordance(String keyName) => key(keyName);

  /// Every rendered Text in the tree (offstage included) — the surface the
  /// SEC-01 scans read (the 3b helper shape).
  String renderedText(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final element in find.byType(Text).evaluate()) {
      buffer.writeln((element.widget as Text).data ?? '');
    }
    return buffer.toString();
  }

  /// Types [query] into the search field through the IME path
  /// tap-then-type, the live-as-you-type re-run fires on `onChanged`.
  Future<void> typeQuery(WidgetTester tester, String query) async {
    await tester.tap(key('search-field'), warnIfMissed: false);
    await tester.pump();
    await tester.enterText(key('search-field'), query);
    await settle(tester);
  }

  Future<void> tapKey(WidgetTester tester, String keyName) async {
    await tester.tap(affordance(keyName), warnIfMissed: false);
    await settle(tester);
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  String semanticsLabel(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.label!;

  /// The Text inside a `_TapArea` (whose key sits on the inner
  /// KeyedSubtree, not on a Semantics) — the label of the
  /// search-row value reveal.
  String descendantText(WidgetTester tester, String keyName) => tester
      .widget<Text>(find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  // -- 1. live search results and the matched-field chips ------------------

  group('live search results', () {
    testWidgets('a key query renders the row with its match chips and the '
        'header count mirrors controller.search', (tester) async {
      final controller = await pumpEditor(tester);
      await typeQuery(tester, 'volume');

      // The controller contract first: the authorized answer the
      // UI must mirror. 'volume' matches path, key AND title of /ui/volume.
      final hits = controller.search('volume').hits;
      expect(hits.map((hit) => hit.path), ['/ui/volume']);
      expect(hits.single.matchedOn,
          {AisetSearchField.path, AisetSearchField.key, AisetSearchField.title});

      // The panel mirrors it: one row, the count in the header, the
      // path/key/title/value cells and exactly the three match chips.
      expect(find.textContaining('${AisetEditorStrings.searchResultsTitle} (1)'),
          findsOneWidget);
      expect(affordance('search-row-tap:/ui/volume'), findsOneWidget);
      expect(textOf(tester, 'search-path:/ui/volume'), '/ui/volume');
      expect(textOf(tester, 'search-key:/ui/volume'), 'volume');
      expect(textOf(tester, 'search-title:/ui/volume'), 'Volume');
      expect(textOf(tester, 'search-value:/ui/volume'), '0',
          reason: 'the stored value text rides the row');
      for (final field in ['path', 'key', 'title']) {
        expect(affordance('search-match-$field:/ui/volume'), findsOneWidget,
            reason: 'the $field chip shows because the controller says it matched');
      }
      expect(affordance('search-match-value:/ui/volume'), findsNothing);
      expect(affordance('search-match-description:/ui/volume'), findsNothing);
      expect(semanticsLabel(tester, 'search-match-key:/ui/volume'),
          AisetEditorStrings.matchOnKey);
    });

    testWidgets('title, description, value and the root token each '
        'return their documented row; the visible chrome label is not searchable',
        (tester) async {
      await pumpEditor(tester);

      // Title-only match: the container /api has no stored value,
      // so no value cell renders.
      await typeQuery(tester, 'Connection');
      expect(affordance('search-row-tap:/api'), findsOneWidget);
      expect(affordance('search-match-title:/api'), findsOneWidget);
      expect(affordance('search-match-key:/api'), findsNothing);
      expect(affordance('search-value:/api'), findsNothing,
          reason: 'a container answers null value text and renders no cell');

      // Description match; the value cell shows the ENGINE's stored-text rendering
      // ('null' for a stored explicit null), not the tree row's 'explicit null' chrome.
      await typeQuery(tester, 'Which voice speaks');
      expect(affordance('search-row-tap:/ui/voice'), findsOneWidget);
      expect(affordance('search-match-description:/ui/voice'), findsOneWidget);
      expect(textOf(tester, 'search-value:/ui/voice'), 'null');

      // Value match: the quoted JSON5 text is the haystack.
      await typeQuery(tester, 'alpha');
      expect(affordance('search-row-tap:/tags/0'), findsOneWidget);
      expect(affordance('search-match-value:/tags/0'), findsOneWidget);
      expect(textOf(tester, 'search-value:/tags/0'), '"alpha"');

      // The root row is addressable by the engine's '<root>' probe token
      // for BOTH path and key, and renders the labelRoot text.
      await typeQuery(tester, '<root>');
      expect(affordance('search-row-tap:'), findsOneWidget, reason: 'the root hit');
      expect(affordance('search-match-path:'), findsOneWidget);
      expect(affordance('search-match-key:'), findsOneWidget);
      expect(textOf(tester, 'search-path:'), AisetEditorStrings.labelRoot);

      // …but the rendered chrome label is NOT the searchable text:
      // searching it finds nothing (pinned as implemented).
      await typeQuery(tester, 'configuration');
      expect(affordance('search-empty'), findsOneWidget);
      expect(textOf(tester, 'search-empty'), AisetEditorStrings.searchNoResults);
    });
  });

  // -- 2. the empty-query and clear behavior -------------------------------------

  group('query hygiene', () {
    testWidgets('a whitespace-only query hides the results panel entirely; the '
        'toggle collapses the rows but keeps the header; Clear empties the '
        'field and hides the panel', (tester) async {
      await pumpEditor(tester);

      expect(find.text(AisetEditorStrings.searchHint), findsOneWidget);
      await typeQuery(tester, 'volume');
      expect(affordance('search-results-title'), findsOneWidget);

      // Collapse: the header and its count stay, the rows leave.
      await tapKey(tester, 'search-results-toggle');
      expect(affordance('search-results-title'), findsOneWidget);
      expect(affordance('search-row-tap:/ui/volume'), findsNothing);
      await tapKey(tester, 'search-results-toggle');
      expect(affordance('search-row-tap:/ui/volume'), findsOneWidget,
          reason: 'collapsing is presentation only');

      // Whitespace: implemented behavior is FULL hiding — no results
      // header, no 'Nothing found' line, no Clear button (pinned as implemented).
      await typeQuery(tester, '   ');
      expect(affordance('search-results-title'), findsNothing);
      expect(affordance('search-empty'), findsNothing);
      expect(affordance('search-clear'), findsNothing);

      // The Clear button empties the buffer itself.
      await typeQuery(tester, 'volume');
      expect(affordance('search-clear'), findsOneWidget);
      await tapKey(tester, 'search-clear');
      expect(affordance('search-results-title'), findsNothing);
      expect(tester.widget<EditableText>(key('search-field')).controller.text, '');
    });
  });

  // -- 3. the no-readSecret principal (SEC-01 at the search surface) --------------

  group('SEC-01 at the search surface', () {
    testWidgets('a query EQUAL to the secret value returns NO row and the value '
        'or a prefix of it renders nowhere; open values stay findable',
        (tester) async {
      final controller = await pumpEditor(tester, principal: noSecretRead);

      // The controller contract: the projection removed the
      // subtree, so the engine never even sees it.
      expect(controller.search(kRenderSecretMarker).hits, isEmpty);

      await typeQuery(tester, kRenderSecretMarker);
      expect(find.textContaining('${AisetEditorStrings.searchResultsTitle} (0)'),
          findsOneWidget);
      expect(textOf(tester, 'search-empty'), AisetEditorStrings.searchNoResults);
      expect(affordance('search-row-tap:/api/token'), findsNothing);
      // The whole rendered surface stays value-free (the 3b scan shape).
      final rendered = renderedText(tester);
      for (final needle in [kRenderSecretMarker, ...markerPrefixes(kRenderSecretMarker)]) {
        expect(rendered, isNot(contains(needle)),
            reason: 'the secret value or a prefix rendered: $needle');
      }
      // Non-vacuity: the OPEN values of the same document are still found.
      await typeQuery(tester, 'alpha');
      expect(affordance('search-row-tap:/tags/0'), findsOneWidget);
      expect(renderedText(tester), contains('alpha'));
    });

    testWidgets('a key/label query yields NO search row at all for a hidden secret '
        '(S3D-SEARCH-POINTER-01, pinned as implemented) — the pointer is disclosed '
        'only by the secret_redacted diagnostics row, and its REVEAL answers with '
        'the honest reason plus the pointer, never a value', (tester) async {
      final controller = await pumpEditor(tester, principal: noSecretRead);

      // As implemented: not even a value-free pointer row. 'token', 'Token' and 'api'
      // (the container path survives) are checked against the controller;
      // only the SURVIVING container /api rows, never /api/token.
      expect(controller.search('token').hits, isEmpty);
      await typeQuery(tester, 'token');
      expect(affordance('search-row-tap:/api/token'), findsNothing);
      expect(affordance('search-empty'), findsOneWidget);
      await typeQuery(tester, 'api');
      final rendered = renderedText(tester);
      expect(rendered, isNot(contains(kRenderSecretMarker)),
          reason: 'the surviving container row must not smuggle the value');
      expect(affordance('search-row-tap:/api/token'), findsNothing);

      // The pointer IS disclosed — by the service's own report, rendered as a
      // document-origin diagnostics row (the accepted T2C-SECR-02 line).
      expect(textOf(tester, 'diagnostics-text:doc:0'), contains('/api/token'),
          reason: 'the secret_redacted report names the pointer');
      expect(renderedText(tester), contains('A secret subtree is not available to this principal'),
          reason: 'the core message, values-free');

      // REVEAL on that row: the honest reason + the pointer, no expansion to
      // anything holding a value, and no value in the message.
      await tapKey(tester, 'diagnostics-reveal:doc:0');
      final message = textOf(tester, 'reveal-message');
      expect(message, contains(AisetEditorStrings.reasonSecretHidden),
          reason: 'the redacted-secret reason maps to the existing chrome string');
      expect(message, contains('/api/token'), reason: 'a pointer is not a value');
      expect(message, isNot(contains(kRenderSecretMarker)));
      expect(affordance('search-row-tap:/api/token'), findsNothing);
    });
  });

  // -- 4. the permitted principal: mirror + mask + shared reveal ----------

  group('permitted principal', () {
    testWidgets('the panel mirrors the controller hit set verbatim; a secret row '
        'renders amendment 44 mask, and the value reveal flips ONE shared pointer '
        'set — search row and tree row always agree', (tester) async {
      final controller = await pumpEditor(tester);
      await typeQuery(tester, 'Vkk');

      // Mirror: the UI shows exactly what controller.search answers —
      // one rendered row per hit, and the same paths.
      final hits = controller.search('Vkk').hits;
      expect(hits.map((hit) => hit.path), contains('/api/token'));
      expect(hits.single.secret, isTrue, reason: 'the mask cue comes from the hit itself');
      expect(find.textContaining('${AisetEditorStrings.searchResultsTitle} '
          '(${hits.length})'), findsOneWidget);
      final rowKeys = <String>[];
      for (final element in find.byWidgetPredicate((w) {
        final k = w.key;
        return k is ValueKey<String> && k.value.startsWith('search-row-tap:');
      }).evaluate()) {
        rowKeys.add((element.widget.key! as ValueKey<String>).value);
      }
      expect(rowKeys.toSet(),
          hits.map((hit) => 'search-row-tap:${hit.path}').toSet(),
          reason: 'the panel renders the controller hit set verbatim — no second filtering');

      // Masked by default (never the value), with the secret chip and the
      // reveal affordance — a principal without readSecret got NO such row.
      expect(textOf(tester, 'search-value:/api/token'), AisetEditorStrings.hiddenSecretMask);
      expect(affordance('search-chip-secret:/api/token'), findsOneWidget);
      expect(affordance('search-reveal-value:/api/token'), findsOneWidget);
      expect(renderedText(tester), isNot(contains(kRenderSecretMarker)),
          reason: 'the mask never shows the value or its length');

      // Reveal from the SEARCH row opens the SHARED set: the tree row flips too.
      await tapKey(tester, 'search-reveal-value:/api/token');
      expect(textOf(tester, 'search-value:/api/token'), '"$kRenderSecretMarker"');
      expect(textOf(tester, 'row-value:/api/token'), '"$kRenderSecretMarker"',
          reason: 'the two surfaces share the one revealed-pointer set');
      expect(descendantText(tester, 'search-reveal-value:/api/token'),
          AisetEditorStrings.actionHide);

      // Reveal from the TREE row flips the search row back (hide direction,
      // same shared set).
      await tapKey(tester, 'row-reveal:/api/token');
      expect(textOf(tester, 'search-value:/api/token'), AisetEditorStrings.hiddenSecretMask);
      expect(textOf(tester, 'row-value:/api/token'), AisetEditorStrings.hiddenSecretMask);
    });
  });

  // -- 5. reveal from a result row ----------------------------------

  group('reveal from search', () {
    testWidgets('tapping a result expands the collapsed ancestor section and the '
        'target row is present; after collapseAll the whole ancestor chain opens',
        (tester) async {
      await pumpEditor(tester);

      // Fold /ui, then find /ui/volume by search and reveal it.
      await tapKey(tester, 'row-toggle:/ui');
      expect(key('node-row:/ui/volume'), findsNothing, reason: 'collapsed away');
      await typeQuery(tester, 'volume');
      await tapKey(tester, 'search-row-tap:/ui/volume');
      await settleHighlight(tester);
      expect(key('node-row:/ui/volume'), findsOneWidget,
          reason: 'the reveal expanded the ancestor section and mounted the target row');
      expect(affordance('reveal-message'), findsNothing,
          reason: 'a found reveal says nothing — the row IS the answer');

      // The collapseAll mode: the same reveal opens the whole chain at once.
      final collapsed = await pumpEditor(tester);
      collapsed.collapseAll();
      await settle(tester);
      expect(key('node-row:/ui/volume'), findsNothing);
      await typeQuery(tester, 'volume');
      await tapKey(tester, 'search-row-tap:/ui/volume');
      await settleHighlight(tester);
      expect(key('node-row:/ui'), findsOneWidget, reason: 'the ancestor chain opened');
      expect(key('node-row:/ui/volume'), findsOneWidget);
      expect(affordance('reveal-message'), findsNothing);
    });
  });

  // -- 6. diagnostics: the validation list and its reveal -------

  group('diagnostics', () {
    testWidgets('a staged minimum violation → Validate → the list names origin, '
        'severity, path and the core message with a source position, and REVEAL '
        'targets a row hidden under a collapsed section', (tester) async {
      final controller = await pumpEditor(tester);

      // Fold the target away FIRST, so the reveal has real work to do.
      await tapKey(tester, 'row-toggle:/ui');
      expect(key('node-row:/ui/volume'), findsNothing);

      // Stage through the public controller (the amendment-18 seam), check
      // through the toolbar's Validate — the SERVICE's answer (HUI-09).
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '-5'));
      await settle(tester);
      await tapKey(tester, 'toolbar-validate');
      expect(textOf(tester, 'toolbar-status'),
          '${AisetEditorStrings.actionValidate}: 1 issue(s)');

      expect(find.textContaining('${AisetEditorStrings.diagnosticsTitle} (1)'), findsOneWidget);
      final entry = textOf(tester, 'diagnostics-text:draft:0');
      expect(entry, startsWith('${AisetEditorStrings.diagnosticsOriginDraft}: /ui/volume'),
          reason: 'the draft origin label plus the issue path');
      expect(entry, contains('Must be at least 0'), reason: 'the CORE message, rule-named');
      expect(descendantText(tester, 'diagnostics-kind:draft:0'),
          AisetEditorStrings.severityError);
      expect(textOf(tester, 'diagnostics-position:draft:0'),
          startsWith(AisetEditorStrings.issuePositionLabel),
          reason: 'the raw source IS visible to this principal, so the line rides along');

      // REVEAL: the row appears; no feedback line because the target was found.
      await tapKey(tester, 'diagnostics-reveal:draft:0');
      await settleHighlight(tester);
      expect(key('node-row:/ui/volume'), findsOneWidget);
      expect(affordance('reveal-message'), findsNothing);
    });
  });

  // -- 7. the status chips matrix ----------------------------------------------------

  group('status chips', () {
    testWidgets('Validate does not announce a result after the host reverts the draft',
        (tester) async {
      final controller = await pumpEditor(tester);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '6'));
      controller.addListener(() {
        if (controller.lastValidation != null) controller.revert();
      });
      await settle(tester);
      await tapKey(tester, 'toolbar-validate');
      expect(controller.isDirty, isFalse);
      expect(find.text('${AisetEditorStrings.actionValidate}: ok'), findsNothing);
    });

    testWidgets('the dirty fact keeps its ONE toolbar owner; the conflict chip '
        'survives the banner dismissal and re-surfaces the banner; a remembered '
        'validation whose revision moved under a load() is announced '
        'STALE (S3D-STALE-01, pinned as implemented: staging clears the answer '
        'instead of marking it stale)', (tester) async {
      // Conflict chip ↔ banner link, plus the dirty non-duplication.
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester, store: store);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      expect(find.text(AisetEditorStrings.toolbarDirty), findsOneWidget,
          reason: '_StatusChips deliberately does NOT repeat the 3c toolbar-dirty chip');
      expect(affordance('status-chip-conflict'), findsNothing);

      store.writeExternally(kSixLeafDocument.replaceFirst('voice: null', 'voice: "finn"'));
      await tapKey(tester, 'toolbar-apply');
      expect(controller.conflict, isNotNull);
      expect(affordance('conflict-title'), findsOneWidget);
      expect(affordance('status-chip-conflict'), findsOneWidget);

      // Keep-draft dismisses the BANNER; the chip is the honest reminder that the
      // document state stands, and tapping it re-surfaces the notice.
      await tapKey(tester, 'conflict-keep');
      expect(affordance('conflict-title'), findsNothing);
      expect(affordance('status-chip-conflict'), findsOneWidget);
      await tapKey(tester, 'status-chip-conflict');
      expect(affordance('conflict-title'), findsOneWidget,
          reason: 'the chip links to the banner (amendment 8 reminder reachable)');

      // The stale notice. The reachable shape: Validate is current, an external
      // commit moves the revision, and controller.load() adopts it while
      // the remembered answer SURVIVES the refresh (the controller contract:
      // stage/reload CLEAR it — that is why "stage after validate" produces no
      // stale chip at all, pinned here as implemented).
      final fresh = await pumpEditor(tester);
      await fresh.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '6'));
      await settle(tester);
      await tapKey(tester, 'toolbar-validate');
      expect(textOf(tester, 'toolbar-status'), '${AisetEditorStrings.actionValidate}: ok');
      expect(affordance('status-chip-stale'), findsNothing, reason: 'the answer is current');

      await fresh.service.applyOperations(
        'cfg',
        const [AisetOperation(kind: AisetOperationKind.set, path: '/ui/voice', valueText: '"finn"')],
        expected: fresh.snapshot!.revisionPair,
        principal: Principal.demo(id: 'external-writer'),
      );
      await fresh.load();
      await settle(tester);
      expect(affordance('status-chip-stale'), findsOneWidget);
      expect(renderedText(tester), contains(AisetEditorStrings.statusValidationStale));
      expect(affordance('diagnostics-panel'), findsNothing,
          reason: 'a stale answer is REPLACED by the stale chip, not rendered as current');

      // Staging now clears the remembered validation outright (controller
      // contract) — the stale chip goes with it, never a stale badge on a new draft.
      await fresh.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      expect(affordance('status-chip-stale'), findsNothing);
    });

    testWidgets('the loadedFrom surfaces: the honest memory token on every '
        'fixture, the startedEmpty placeholder note with NO banner/invalid chip/'
        'diagnostics, and the invalid-on-disk fact owned EXACTLY ONCE by the '
        'banner while the chip stays off', (tester) async {
      // (a) The ordinary memory-backed fixture: the non-file note renders with the core's
      // token verbatim beside the localized note.
      await pumpEditor(tester);
      expect(affordance('status-note-loaded'), findsOneWidget);
      expect(semanticsLabel(tester, 'status-note-loaded'), '${AisetEditorStrings.statusLoadedFrom}: memory');
      expect(affordance('aiset-editor-banner'), findsNothing);
      expect(affordance('status-chip-invalid'), findsNothing);

      // (b) Confirmed-absent source → the startedEmpty placeholder: the 'empty' note
      // owns the surface; an absent document is NOT an invalid one (R2-08), so no banner,
      // no invalid chip, and no diagnostics panel (the validity reports are suppressed).
      final emptyStore = AisetMemoryStorage(absent: true);
      final empty = await pumpEditor(tester, store: emptyStore);
      expect(empty.snapshot!.loadedFrom, 'empty');
      expect(affordance('status-note-loaded'), findsOneWidget);
      expect(find.text(AisetEditorStrings.noteLoadedFromEmpty), findsOneWidget);
      expect(affordance('aiset-editor-banner'), findsNothing);
      expect(affordance('status-chip-invalid'), findsNothing);
      expect(affordance('diagnostics-panel'), findsNothing);

      // (c) An invalid-on-disk snapshot — unreachable through AisetBootstrap by design
      // (3b finding F2), so built over the public register→load→controller wiring.
      // loadedFrom 'invalid' + invalidReason → the BANNER owns the fact exactly once; the
      // status chip stays off; the loadedFrom note still reports the token; the
      // core issue also rides the diagnostics list as a document-origin row.
      final badStore =
          AisetMemoryStorage(initialText: kSixLeafDocument.replaceFirst('must: 1,', ''));
      final service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: badStore,
        descriptorSource: kRenderDescriptor,
      ));
      final invalid = AisetEditorController(
        service: service,
        documentId: 'cfg',
        principal: Principal.demo(),
        snapshot: await service.load('cfg', principal: Principal.demo()),
      );
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: invalid));
      await tester.pump();
      expect(affordance('aiset-editor-banner'), findsOneWidget);
      expect(textOf(tester, 'aiset-editor-banner'), contains('required at /must'),
          reason: 'the snapshot invalidReason: rule + pointer, never a value');
      expect(affordance('status-chip-invalid'), findsNothing,
          reason: 'the banner already says it — the chip ownership is suppressed');
      expect(semanticsLabel(tester, 'status-note-loaded'),
          '${AisetEditorStrings.statusLoadedFrom}: invalid');
      expect(find.text(AisetEditorStrings.noteLoadedFromInvalid), findsOneWidget);
      expect(textOf(tester, 'diagnostics-text:doc:0'), contains('/must'));
    });
  });

  // -- 8. the staged removal stays findable (integration) ------------------------

  group('staged removal and search', () {
    testWidgets('a staged REMOVE badges the tree row (3c) and the key stays '
        'findable via search until the batch lands', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      await pumpEditor(tester, store: store);

      await tapKey(tester, 'row-action-remove:/profiles/p1');
      expect(affordance('chip-pending:/profiles/p1'), findsOneWidget, reason: 'the 3c badge');
      expect(store.text, contains('p1'), reason: 'staging wrote nothing');

      await typeQuery(tester, 'p1');
      expect(affordance('search-row-tap:/profiles/p1'), findsOneWidget,
          reason: 'the draft is not the document: search answers on the loaded snapshot');
      // Revealing it still targets the live tree row.
      await tapKey(tester, 'search-row-tap:/profiles/p1');
      await settleHighlight(tester);
      expect(key('node-row:/profiles/p1'), findsOneWidget);
      expect(affordance('reveal-message'), findsNothing);
    });
  });

  // -- 9. the withheld secret ROOT -----------------------------------------

  group('withheld secret root', () {
    testWidgets('a reader without readSecret finds NO row anywhere under a secret '
        'root — values, keys and labels all answer empty and no value '
        'renders — and the root REVEAL answers with the honest withheld '
        'reason; the permitted reader gets its (masked) rows', (tester) async {
      await pumpRootSecret(tester, noSecretRead);

      // Nothing about the subtree surfaces through search: value text,
      // keys, titles and descriptions all answer zero rows.
      for (final query in ['Greta', 'hello', '4711', 'name', 'user', 'Account', 'Who signs in']) {
        await typeQuery(tester, query);
        expect(find.textContaining('${AisetEditorStrings.searchResultsTitle} (0)'),
            findsOneWidget, reason: 'the withheld view lists no rows: $query');
      }
      final rendered = renderedText(tester);
      for (final needle in ['Greta', 'hello', '4711']) {
        expect(rendered, isNot(contains(needle)),
            reason: 'a withheld value rendered: $needle');
      }
      expect(affordance('search-row-tap:/user/name'), findsNothing);

      // The disclosure is the root secret_redacted report — a pointer row
      // in the diagnostics list, rendered with the labelRoot text because the
      // withheld report addresses ''.
      expect(textOf(tester, 'diagnostics-text:doc:0'),
          contains(AisetEditorStrings.labelRoot));
      // REVEAL: the honest withheld reason + the root pointer; nothing expands
      // inside the withheld document.
      await tapKey(tester, 'diagnostics-reveal:doc:0');
      final message = textOf(tester, 'reveal-message');
      expect(message, contains(AisetEditorStrings.revealReasonWithheld));
      expect(message, contains(AisetEditorStrings.labelRoot));
      expect(renderedText(tester), isNot(contains('Greta')));

      // Control (the permitted principal): the same document DOES answer rows —
      // every value masked by amendment 44.
      await pumpRootSecret(tester, Principal.demo());
      await typeQuery(tester, 'Greta');
      expect(affordance('search-row-tap:/user/name'), findsOneWidget);
      expect(textOf(tester, 'search-value:/user/name'), AisetEditorStrings.hiddenSecretMask,
          reason: 'an inherited-secret subtree masks at the search surface too');
    });
  });

  // -- 10. S3D-LASTAPPLY-01 regression barrier (green; pins the fix) -----

  testWidgets('S3D-LASTAPPLY-01 (regression barrier): a refused Apply keeps its issues '
      'in the diagnostics panel with the apply origin', (tester) async {
    // History: this case was filed as a real lib bug (S3D-LASTAPPLY-01)
    // when `_apply()` computed `outcome` but never stored it into `_lastApply`, so after a
    // Refused (VALIDATION_ERROR) apply the diagnostics panel went empty exactly when the reason
    // mattered. The fix (wired in `_apply` storing the non-`applied` outcome into
    // `_lastApply`) landed before HEAD 3984310; this test is the barrier that keeps it green.
    // The contract the lib documents in two places:
    //  * `aiset_editor.dart` _lastApply's own doc: "the issues of the LAST
    //    refused/failed Apply … without keeping this result the diagnostics panel
    //    would go empty exactly when the reason matters";
    //  * `editor_status.dart` _diagnosticsOf: the third list renders the apply origin,
    //    "what keeps an apply refusal visible".
    final store = AisetMemoryStorage(initialText: kSixLeafDocument);
    final controller = await pumpEditor(tester, store: store);
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '-5'));
    await settle(tester);
    await tapKey(tester, 'toolbar-validate');
    expect(affordance('diagnostics-panel'), findsOneWidget,
        reason: 'before the apply the draft-origin issue is listed');

    await tapKey(tester, 'toolbar-apply');
    expect(textOf(tester, 'toolbar-status'),
        '${AisetEditorStrings.statusRefused} (${AisetErrorCode.validationError})');
    expect(controller.lastValidation, isNull, reason: 'the controller cleared the stamp');
    expect(controller.stagedOperations.length, 1, reason: 'the draft survives the refusal');

    // The promised contract, asserted as the lib itself documents it: the
    // refused batch keeps its issue visible with the apply origin.
    expect(affordance('diagnostics-panel'), findsOneWidget,
        reason: 'S3D-LASTAPPLY-01: the refused Apply issues must stay listed');
    expect(textOf(tester, 'diagnostics-text:apply:0'),
        contains('${AisetEditorStrings.diagnosticsOriginApply}: /ui/volume'));
  });
}
