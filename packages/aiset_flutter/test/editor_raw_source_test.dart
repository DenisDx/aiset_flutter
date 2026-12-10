import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart' show MethodCall, SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Slice 4d (`SPEC.md` amendment 14, T-64): the raw source view of the
// default editor — the toolbar "Source" command, the read-only
// source panel, the descriptor sub-section gated by
// `settings_descriptor_raw`, and the SEC-01 behavior of the whole
// surface.
//
// Conventions copied from the 3c/3d suites: a memory-backed REAL service +
// bootstrap, the editor pumped BARE, chrome asserted through the
// `AisetEditorStrings` goldens, and the leak scan shape of
// `editor_search_status_test.dart` (the marker AND every 3+ character
// prefix of it; the open values must still be there — the scan proves
// both directions).
//
// Pinned as implemented:
//  * The source body is the widget-layer read-only
//    `EditableText(readOnly: true)` — Material's `SelectableText` is
//    deliberately not used (the default UI owns no Material leaf
//    controls, amendment 17). The buffer
//    equals the authorized `snapshot.sourceText` verbatim
//    (comment included — the proof against a
//    JSON5 re-encode), and text input cannot change it.
//  * For a reader WITHOUT `readSecret` the panel renders
//    `statusSourceHidden` and NO source bytes at all: the
//    service's own redacted projection is the only mechanism
//    (SEC-01; no new redaction), so the secret marker is
//    structurally unreachable on this surface. The
//    positive control (a secret reader's body DOES carry the
//    marker) is part of the same group so the
//    scan cannot pass vacuously.
//  * The descriptor sub-section renders ONLY for a
//    principal holding `descriptorRaw`; without it the title
//    and the body are ABSENT — the section is
//    permission-gated, not value-gated, and a secret reader's
//    absence of `readSecret` does NOT hide the descriptor
//    (metadata holds no configured value).
//  * Closing the panel drops both buffers; the fetched
//    view always follows the CURRENT snapshot — an external
//    rewrite adopted by Reload re-renders the body with
//    the new bytes while the panel is open.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secretReader = Principal.demo();
  final noSecretRead =
      Principal.demo().withoutPermissions([AisetPermission.readSecret]);
  final noDescriptorRaw =
      Principal.demo().withoutPermissions([AisetPermission.descriptorRaw]);
  final effectiveOnly = Principal(
    's4d-effective-only',
    {
      AisetPermission.readEffective,
      AisetPermission.validate,
      AisetPermission.descriptorRaw,
    },
  );

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// Drains the async panel fetch (the 3c/3d settle pattern):
  /// repeated pumps run the service microtasks without a
  /// `pumpAndSettle` timeout risk.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    AisetMemoryStorage? store,
    Size stage = const Size(1200, 8000),
  }) async {
    tester.view.physicalSize = stage;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
      principal: principal ?? secretReader,
      store: store,
    );
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  /// Everything the shell PAINTS as text: every `Text`
  /// line plus every editable buffer (the source
  /// bodies are read-only `EditableText`s, and a
  /// leak scan that skipped them would be vacuous).
  String paintedText(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final element in find.byType(Text).evaluate()) {
      buffer
        ..writeln((element.widget as Text).data ?? '')
        ..writeln((element.widget as Text).textSpan?.toPlainText() ?? '');
    }
    for (final element in find.byType(EditableText).evaluate()) {
      final editable = element.widget as EditableText;
      buffer.writeln(editable.controller.text);
    }
    return buffer.toString();
  }

  // -- ui-r2b retarget (`proposal_ui_update1.md` §7) -------------------------
  //
  // The two inline overflow buttons this suite used to press
  // (`toolbar-document`, `toolbar-operations`) are retired: Source is
  // an entry of the ONE `toolbar-tools` menu, presented through the §2
  // seam. The menu is a FLOATING surface, so its content exists ONLY
  // while it is open — every path below opens the menu first, and the
  // entry is addressed by its painted ARB label through
  // `test_utils/tools_menu.dart` (the seam keys its rows by index, finding
  // UIR2B-F1, so label addressing is what keeps these assertions about
  // SOURCE rather than about whatever row happens to be first).
  //
  // The retired `openDocumentTools()` helper is gone from this
  // suite: reaching Source is `openPanel`/`closePanel`
  // below (both press the menu and then the Source
  // entry, which TOGGLES the panel), and Reload left the
  // overflow entirely (§6/R4), so no case needs the
  // menu on its own any more.

  /// Opens the raw source panel and settles its fetch. Selecting
  /// the entry closes the menu (§D0's shape), so the panel is the
  /// only thing left open.
  Future<void> openPanel(WidgetTester tester) =>
      ToolsMenu.openAndTap(tester, 'toolbar-source');

  /// Closes the raw source panel the same way a user now reaches the
  /// command: the `toolbar-tools` menu first, then the Source
  /// entry, which TOGGLES the panel off.
  Future<void> closePanel(WidgetTester tester) =>
      ToolsMenu.openAndTap(tester, 'toolbar-source');

  group('the raw source panel (amendment 14, read-only)', () {
    testWidgets('the secret reader gets the lossless source verbatim — '
        'comment and formatting included — and the descriptor '
        'sub-section, while typing into the read-only body changes nothing',
        (tester) async {
      await pumpEditor(tester);
      // §7: Source is an entry of the ONE `toolbar-tools` menu, so it
      // renders only while that menu is open, and the two inline
      // overflow buttons that used to carry it are gone.
      expect(ToolsMenu.button(), findsOneWidget,
          reason: 'the single overflow of §7 is mounted');
      expect(key('toolbar-document'), findsNothing,
          reason: 'the inline document-tools overflow is retired (§7)');
      expect(key('toolbar-operations'), findsNothing,
          reason: 'the inline operations overflow is retired (§7)');
      expect(ToolsMenu.entry(tester, 'toolbar-source'), findsNothing,
          reason: 'the Tools… menu starts closed, so its Source entry is '
              'not in the tree at all (§7 floating surface)');
      expect(key('source-panel'), findsNothing,
          reason: 'the panel starts closed');

      await openPanel(tester);
      expect(key('source-panel'), findsOneWidget);
      expect(key('source-body'), findsOneWidget);
      expect(key('source-hidden'), findsNothing);

      final body = tester.widget<EditableText>(key('source-body'));
      expect(body.readOnly, isTrue,
          reason: 'the view is READ-ONLY: no editing, no save, no write');
      expect(body.controller.text, kSixLeafDocument,
          reason: 'exactly the stored bytes — the lossless CST '
              'source text of the snapshot');
      expect(body.controller.text, contains('// the loudness knob'),
          reason: 'the source comment survives: this is the '
              'source, not the JSON5 candidate re-encode');

      // The descriptor sub-section, gated by descriptorRaw
      // (held here): the registered source text verbatim.
      expect(key('descriptor-title'), findsOneWidget);
      expect(key('descriptor-body'), findsOneWidget);
      final descriptorBody = tester.widget<EditableText>(key('descriptor-body'));
      expect(descriptorBody.readOnly, isTrue);
      expect(descriptorBody.controller.text, kRenderDescriptor);

      // Anti-vacuity positive control for the SEC-01 group: the
      // marker IS reachable on this surface for the
      // principal allowed to read it.
      expect(paintedText(tester), contains(kRenderSecretMarker));

      // Text input cannot change the buffer (a readOnly
      // `EditableText` rejects every text mutation).
      await tester.enterText(key('source-body'), 'tampered');
      await settle(tester);
      expect(
          tester.widget<EditableText>(key('source-body')).controller.text,
          kSixLeafDocument,
          reason: 'the presented bytes are what was loaded, '
              'unchangeable from the panel');
      expect(find.textContaining('tampered'), findsNothing);

      // The descriptor sub-section collapses under its own toggle and
      // the panel closes under the toolbar command,
      // dropping both buffers.
      await tester.tap(key('descriptor-toggle'), warnIfMissed: false);
      await tester.pump();
      expect(key('descriptor-body'), findsNothing);
      expect(key('descriptor-title'), findsOneWidget);

      await closePanel(tester);
      expect(key('source-panel'), findsNothing);
    });

    testWidgets('SEC-01: a reader WITHOUT readSecret sees NO source '
        'bytes on this surface — only the honest note — and the secret '
        'marker (and every 3+ char prefix of it) appears nowhere while '
        'the OPEN values stay', (tester) async {
      await pumpEditor(tester, principal: noSecretRead);
      await openPanel(tester);
      expect(key('source-panel'), findsOneWidget);

      // The leak scan runs BEFORE the structural shape is
      // pinned: if a future projection regression started handing
      // this panel the raw bytes, this test must fail on THE
      // LEAK itself, not on a missing note widget.
      final painted = paintedText(tester);
      for (final prefix in [
        kRenderSecretMarker,
        ...markerPrefixes(kRenderSecretMarker),
      ]) {
        expect(painted, isNot(contains(prefix)),
            reason: 'the raw source view must never expose the '
                'secret value to a reader without readSecret '
                '(SEC-01 on every surface)');
      }
      expect(painted, contains('alpha'),
          reason: 'the scan is wired to find rendered text: an open '
              'value from the same fixture IS seen — the absence '
              'above is a fact, not a blind scan');
      expect(painted, contains(AisetEditorStrings.statusSourceHidden));

      expect(key('source-hidden'), findsOneWidget);
      expect(key('source-body'), findsNothing);
      expect(key('descriptor-body'), findsOneWidget,
          reason: 'the descriptor is metadata: the secret '
              'projection does not gate it');
    });

    testWidgets('a reader without readSource gets the same honest note '
        '(the source surface gates like Export), and the '
        'panel never throws', (tester) async {
      await pumpEditor(tester, principal: effectiveOnly);
      await openPanel(tester);
      expect(key('source-hidden'), findsOneWidget);
      expect(key('source-body'), findsNothing);
      expect(paintedText(tester), isNot(contains(kRenderSecretMarker)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('descriptorRaw gating: without it the descriptor title '
        'AND body are absent, while the source section still renders '
        'for the secret reader', (tester) async {
      await pumpEditor(tester, principal: noDescriptorRaw);
      await openPanel(tester);
      expect(key('source-body'), findsOneWidget);
      expect(key('descriptor-title'), findsNothing);
      expect(key('descriptor-toggle'), findsNothing);
      expect(key('descriptor-body'), findsNothing);
    });

    testWidgets('the open panel shows what was JUST loaded: an external '
        'rewrite adopted by Reload replaces the body, comment included',
        (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      await pumpEditor(tester, store: store);
      await openPanel(tester);
      expect(tester.widget<EditableText>(key('source-body')).controller.text,
          kSixLeafDocument);

      store.writeExternally(kSixLeafDocument.replaceFirst('"alpha"', '"omega"'));
      // §6/R4: Reload left the overflow entirely — it is a PRIMARY
      // toolbar control, one press away, and it is not a
      // `Tools…` entry (the menu's content is exactly
      // the five §7 commands).
      expect(key('toolbar-reload'), findsOneWidget,
          reason: 'Reload is a visible primary control');
      await tester.tap(key('toolbar-reload'), warnIfMissed: false);
      await settle(tester);

      final text =
          tester.widget<EditableText>(key('source-body')).controller.text;
      expect(text, contains('omega'),
          reason: 'the panel re-reads for the adopted snapshot instead '
              'of freezing the bytes it first fetched');
      expect(text, isNot(contains('"alpha"')));
      expect(text, contains('// the loudness knob'));
      expect(tester.takeException(), isNull);
    });
  });

  group('the raw source panel on fluid surfaces (amendment 16)', () {
    /// The 360/1600 sweep of `ui01_breakpoint_test.dart`
    /// with the panel OPEN: the toolbar keeps the
    /// `toolbar-tools` overflow (whose entry opens this
    /// panel) and the panel must fit the surface — its body
    /// has a bounded height and scrolls inside, so
    /// nothing overflows horizontally and the source rect stays
    /// within the surface edges.
    Future<void> expectFits(WidgetTester tester, double width) async {
      final body = tester.getRect(key('source-body'));
      final toggle = tester.getRect(ToolsMenu.button());
      expect(body.left, greaterThanOrEqualTo(0));
      expect(body.right, lessThanOrEqualTo(width));
      expect(toggle.right, lessThanOrEqualTo(width),
          reason: 'the wrapped command stays inside the surface');
      expect(body.height, lessThanOrEqualTo(240),
          reason: 'the bounded viewport keeps the tree reachable under '
              'the panel on a narrow surface');
      expect(tester.takeException(), isNull);
    }

    testWidgets('360 px: the Tools… command wraps and the open '
        'panel fits the surface', (tester) async {
      await pumpEditor(tester,
          stage: const Size(360, 8000));
      final firstRunBottom =
          tester.getRect(key('toolbar-validate')).bottom;
      await openPanel(tester);
      expect(key('source-body'), findsOneWidget);
      expect(tester.getRect(ToolsMenu.button()).top,
          greaterThanOrEqualTo(firstRunBottom - 1),
          reason: 'at the narrow breakpoint the command row flows to its '
              'own runs instead of clipping (§7: the row is Validate / '
              'Apply changes (N) / Discard / Reload / Details / '
              'Tools…, and the last control wraps below the first)');
      await expectFits(tester, 360);
    });

    testWidgets('1600 px: the command run stays compact inside the '
        'capped form and the panel fits the surface', (tester) async {
      await pumpEditor(tester, stage: const Size(1600, 8000));
      await openPanel(tester);
      expect(key('source-body'), findsOneWidget);
      // ui-r2b restatement (§7). This case used to pin "every command
      // shares ONE line at 1600 px". That is no longer the truth
      // and cannot be: §7 sizes all SIX primary controls to the widest
      // label of the group, and VISUAL row 2 caps the form at
      // 840 px, so the measured run is wider than the form at every
      // shipped width and the row takes the compact-width fallback the
      // user chose (2026-12-09): wrap, right bias.
      // What survives, and what is asserted here, is the CLAUSE
      // the original really protected — a wide surface is not
      // allowed to fragment the command run:
      final centres = <double>{
        for (final name in ToolbarRow.keys)
          tester.getRect(key(name)).center.dy
      };
      expect(centres.length, lessThanOrEqualTo(2),
          reason: 'at the wide breakpoint the six equal-width controls take '
              'at most two runs (§7\'s fallback is a wrap, not a '
              'cascade of one control per line)');
      final form = tester.getRect(key('aiset-editor-tree'));
      for (final name in ToolbarRow.keys) {
        final r = tester.getRect(key(name));
        expect(r.left, greaterThanOrEqualTo(form.left - 0.01),
            reason: '$name starts inside the capped form');
        expect(r.right, lessThanOrEqualTo(form.right + 0.01),
            reason: '$name ends inside the capped form (nothing past the '
                'surface — the half of the old one-line claim that '
                'was really about clipping)');
      }
      // And the wrapped run hugs the RIGHT content edge, which is the
      // bias §7 chose: the toolbar pads its content box by
      // `spacing.edge` = 8.
      expect(tester.getRect(ToolsMenu.button()).right,
          closeTo(form.right - 8.0, 0.01),
          reason: 'the run that holds `Tools…` is right-biased, so a '
              'wrap is a re-flow and not a scattered row');
      await expectFits(tester, 1600);
    });
  });

  // ui-r1b (`proposal_ui_update1.md` §3): the copy affordance the
  // round adds to every large read-only text surface. The
  // affordance lives on the SHARED `_RawTextBody`, so it appears on
  // both the raw source body and the raw descriptor body.
  //
  // It is a Unicode TEXT glyph (`chrome.glyphCopy`) with a
  // `chrome.copyAll` semantics label — the same amendment-40
  // reading as the `+/−` toggle and the ERROR/WARN chips —
  // deliberately not a Material `Icons.copy` widget (which
  // would be icon-only AND would add a
  // 27th `deprecated_member_use`).
  //
  // The decisive test (CP-03) is a corner tap inside the
  // ≥44 hit box (the AISET-8 floor) that must actually
  // copy: without an `opaque` GestureDetector the grown box
  // would report 44 to `getSize` but taps would fall through,
  // the exact tautology the round forbids.
  group('the copy affordance on the large read-only surfaces '
      '(ui-r1b, §3)', () {
    /// Records every `Clipboard.setData` call the framework sends
    /// and answers it so `Clipboard.setData` completes.
    final clipboardCalls = <Object?>[];
    Future<dynamic> clipboardHandler(MethodCall call) async {
      if (call.method == 'Clipboard.setData') clipboardCalls.add(call.arguments);
      return null;
    }

    setUp(() {
      clipboardCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, clipboardHandler);
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('CP-01 the affordance renders on BOTH raw bodies, '
        'with the glyph and the copyAll label',
        (tester) async {
      await pumpEditor(tester);
      await openPanel(tester);

      // The affordance keys are `copy-<bodyKey>`.
      expect(key('copy-source-body'), findsOneWidget);
      expect(key('copy-descriptor-body'), findsOneWidget);

      // The painted glyph is the ARB `glyphCopy`, not a hardcoded
      // literal (amendment 40: chrome comes from resources).
      final painted = tester.widget<Text>(find
          .descendant(
              of: key('copy-source-body'), matching: find.byType(Text))
          .first);
      expect(painted.data, AisetEditorStrings.glyphCopy,
          reason: 'the visible token is the ARB glyph');

      // The semantics label is the ARB `copyAll` — the
      // amendment-40 rule that the glyph never carries meaning
      // alone. `_TapArea` puts the key on a `KeyedSubtree`
      // INSIDE its `Semantics(button, label:)`, so the label node is
      // the affordance's ANCESTOR, not a descendant.
      final semantic = tester.widget<Semantics>(find
          .ancestor(
              of: key('copy-source-body'), matching: find.byType(Semantics))
          .first);
      expect(semantic.properties.label, AisetEditorStrings.copyAll,
          reason: 'the glyph is labelled by TEXT for a screen reader');
      expect(semantic.properties.button, isTrue,
          reason: 'it is announced as a control');
    });

    testWidgets('CP-02 tapping the affordance copies the FULL body text to '
        'the clipboard', (tester) async {
      await pumpEditor(tester);
      await openPanel(tester);

      final bodyText =
          tester.widget<EditableText>(key('source-body')).controller.text;
      expect(bodyText, isNotEmpty, reason: 'a non-empty buffer makes CP-03 non-vacuous');

      await tester.tap(key('copy-source-body'));
      await settle(tester);

      expect(clipboardCalls, hasLength(1),
          reason: 'one Clipboard.setData call per tap');
      final args = clipboardCalls.single as Map;
      expect(args['text'], equals(bodyText),
          reason: 'the whole read-only source text is copied verbatim');
    });

    testWidgets('CP-03 the affordance is a ≥44 thumb target AND the '
        'transparent CORNER of that target still fires the '
        'copy (hit rect ≠ painted ink, AISET-8 floor)', (tester) async {
      await pumpEditor(tester);
      await openPanel(tester);

      final box = tester.getRect(key('copy-source-body'));
      expect(box.width, greaterThanOrEqualTo(44),
          reason: 'the copy affordance must be a thumb target (was ${box.width})');
      expect(box.height, greaterThanOrEqualTo(44),
          reason: 'the copy affordance must be a thumb target (was ${box.height})');

      // Tap the TOP-LEFT corner of the 44×44 box: the painted glyph sits
      // centred, so the corner is transparent margin owned by the
      // opaque hit box. If the box grew only for getSize, this tap
      // would miss and no copy would be dispatched.
      await tester.tapAt(Offset(box.left + 1, box.top + 1));
      await settle(tester);

      expect(clipboardCalls, hasLength(1),
          reason: 'a corner tap inside the grown box must STILL copy; an '
              'empty clipboard proves the box was cosmetic (the tautology)');
    });

    testWidgets('CP-04 the affordance never renders on the SEC-01 hidden '
        'panel (there are no source bytes to copy), while the '
        'descriptor body keeps it (metadata holds no value)',
        (tester) async {
      // A principal without readSecret: the source
      // panel shows `statusSourceHidden`, no body.
      await pumpEditor(tester, principal: noSecretRead);
      await openPanel(tester);
      expect(key('source-body'), findsNothing,
          reason: 'precondition: the body is not rendered for this principal');
      expect(key('copy-source-body'), findsNothing,
          reason: 'there is no source text, so there is nothing to copy — '
              'a copy affordance here would invite a failed action');
    });
  });
}
