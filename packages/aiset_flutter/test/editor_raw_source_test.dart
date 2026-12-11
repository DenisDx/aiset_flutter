import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
/// A counting adapter over [AisetMemoryStorage]: the one way to prove
/// a raw save is a CONDITIONAL write (exactly one `compareAndSwap`,
/// carrying an expected revision) without reaching into the service's
/// private state. Mirrors the shipped `_RecordingStore` idiom
/// (`controller_apply_retire_multiplicity_test.dart`).
final class _CountingStorage implements AisetStorage {
  _CountingStorage(this.inner);

  final AisetMemoryStorage inner;

  /// The `expectedRevision` of each `compareAndSwap`, in order.
  final List<String?> casCalls = <String?>[];

  @override
  AisetStorageCapabilities get capabilities => inner.capabilities;

  @override
  Future<AisetStoredDocument> read() => inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap(
      {required String expectedRevision, required String sourceText}) async {
    final result = await inner.compareAndSwap(
        expectedRevision: expectedRevision, sourceText: sourceText);
    casCalls.add(expectedRevision);
    return result;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      inner.createIfAbsent(sourceText);
}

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

  // ---------------------------------------------------------------------------
  // ui-r3 (`proposal_ui_update1.md` §8, `SPEC_.md` "Raw-save of
  // the editable source reuses the existing import commit pipeline"): the SAME
  // panel that slice 4d ships as a read view becomes an editor behind the
  // `source-edit` header command, and its `Save` is the whole-document
  // IMPORT pipeline and nothing else.
  //
  // WHAT EACH CASE PINS, and the authority it comes from:
  //  * R3-01 DEFAULT READ-ONLY. The three 4d pins above
  //    (`body.readOnly isTrue`, the descriptor body, and
  //    `enterText` changing nothing) are the shipped contract and they are
  //    untouched here; this case adds only that `source-edit`
  //    EXISTS in the panel header and that it is the one and only route to
  //    an editable body. §8 R3: "the current panel being read-only is
  //    a gap … It becomes editable" — an affordance, not a new default.
  //  * R3-04/05 SAVE = THE PIPELINE. `SPEC_.md` #12: the save goes
  //    through "validation, the review/confirmation the pipeline requires,
  //    the conditional write (compare-and-swap against the current
  //    stored revision)", and "MUST NOT add a new engine commit site".
  //    The proof is a counting storage adapter: a raw save must land
  //    EXACTLY ONE `compareAndSwap` and it must carry an
  //    `expectedRevision` — i.e. the normal conditional write, never a
  //    blind store.
  //  * R3-05 THE CAS ACTUALLY BITES. A document that moved between the
  //    review and the commit is REFUSED and the edited buffer SURVIVES
  //    (`SPEC.md` §17 "a snapshot refresh MUST NOT destroy input"). The
  //    base is adopted before the commit on purpose: with the cache still
  //    stale, `AisetService._commit`'s own stale-read check refuses first
  //    and the case would pass even with no review token at all. Adopting
  //    first is the only shape where the REVIEW TOKEN is
  //    the discriminator, so it is the shape this case uses
  //    (and the shape mutation (i) kills).
  //  * R3-07 THE DIRTY GUARD. §8: a raw save replaces the whole document, so
  //    staged operations would be silently discarded by the
  //    command that saved the text; the editor therefore refuses to
  //    OPEN. The assertion is the pair: the message is
  //    presented AND the body is still read-only — no half-open editor.
  //  * R3-09 §40 HELP on the three new commands, measured the round's own
  //    way: bubble text == the control's published `Semantics` label == the
  //    ARB golden. NO tip is attached to the editable field itself —
  //    that is `TODO.md` T-118, an open user decision (finding UIR2C-F1).
  //
  // DELIBERATELY NOT ASSERTED: no pixel width and no "N controls on one
  // line". Ahem advances every glyph, spaces included, at
  // exactly `fontSize`, so such a number would be a test-font artifact; the
  // §8 row is a right-biased `Wrap` and only order/containment are properties.
  group('the editable raw source (ui-r3, §8)', () {
    /// The editor over a counting store, so a case can count the
    /// writes AND rewrite the bytes from outside.
    Future<(_CountingStorage, AisetEditorController)> pumpCounting(
      WidgetTester tester, {
      Principal? principal,
    }) async {
      final counting = _CountingStorage(
          AisetMemoryStorage(initialText: kSixLeafDocument));
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: counting,
          descriptorSource: kRenderDescriptor,
        ));
      final controller = AisetEditorController(
        service: service,
        documentId: 'cfg',
        principal: principal ?? Principal.demo(),
        snapshot: await service.load('cfg',
            principal: principal ?? Principal.demo()),
      );
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      await settle(tester);
      return (counting, controller);
    }

    /// Opens the panel, then the editor, and returns the body.
    Future<void> openEditor(WidgetTester tester) async {
      await openPanel(tester);
      await tester.tap(key('source-edit'), warnIfMissed: false);
      await settle(tester);
    }

    /// The text currently in the `source-body` buffer.
    String buffer(WidgetTester tester) =>
        tester.widget<EditableText>(key('source-body')).controller.text;

    testWidgets('R3-01 the body is READ-ONLY by default and `source-edit` is '
        'the only route to the editor; after it the SAME body '
        'accepts input', (tester) async {
      await pumpEditor(tester);
      await openPanel(tester);

      // The default state at the moment the panel opens. This is the
      // load-bearing pin for mutation (iii).
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue,
          reason: 'the panel OPENS as the 4d read view (§8: the '
              'editor is reached through a command, never by default)');
      expect(key('source-edit'), findsOneWidget,
          reason: 'the header command exists (§8 R3 closes the read-only gap)');
      expect(key('source-validate'), findsNothing,
          reason: 'the editor actions belong to the EDITOR, not the read view');

      await tester.tap(key('source-edit'), warnIfMissed: false);
      await settle(tester);

      expect(tester.widget<EditableText>(key('source-body')).readOnly, isFalse,
          reason: 'the SAME panel is now the editor');
      expect(key('source-validate'), findsOneWidget);
      expect(key('source-save'), findsOneWidget);
      expect(key('source-cancel'), findsOneWidget);

      // Input now reaches the buffer (the exact inverse of the 4d
      // `enterText` changes nothing` pin).
      await tester.enterText(key('source-body'), 'typed-in');
      await settle(tester);
      expect(buffer(tester), 'typed-in',
          reason: 'the body is writable, so §8\'s editor is real and not '
              'a readOnly body wearing new chrome');
    });

    testWidgets('R3-02 `Validate` on a CLEAN edited draft paints the '
        'existing `doctorValid` status and writes nothing', (tester) async {
      final (counting, _) = await pumpCounting(tester);
      await openEditor(tester);
      await tester.enterText(
          key('source-body'), kSixLeafDocument.replaceFirst('must: 1', 'must: 4'));
      await settle(tester);

      await tester.ensureVisible(key('source-validate'));
      await tester.tap(key('source-validate'), warnIfMissed: false);
      await settle(tester);

      expect(buffer(tester), contains('must: 4'),
          reason: 'validating never touches the user\'s buffer');
      expect(counting.casCalls, isEmpty,
          reason: 'a dry run writes nothing (§D1/IO-01)');
      final status = tester.widget<Text>(key('source-status'));
      expect(status.data, AisetEditorStrings.doctorValid,
          reason: 'a clean answer reuses the shipped all-clear line (§1d): '
              'no new ARB key, and a silent pass is impossible');
      expect(key('source-problems'), findsNothing);
    });

    testWidgets('R3-03 `Validate` on a BROKEN edited draft lists the problems '
        'instead of saying nothing (no silent success)', (tester) async {
      final (counting, _) = await pumpCounting(tester);
      await openEditor(tester);
      // `volume` is declared `int` with maximum 10.
      await tester.enterText(
          key('source-body'), kSixLeafDocument.replaceFirst('volume: 0', 'volume: "not-an-int"'));
      await settle(tester);

      await tester.ensureVisible(key('source-validate'));
      await tester.tap(key('source-validate'), warnIfMissed: false);
      await settle(tester);

      expect(key('source-problems'), findsOneWidget,
          reason: 'a dirty answer MUST render its list — the failure mode '
              'this case exists to catch is a Validate that paints nothing');
      final painted = tester
          .widgetList<Text>(find.descendant(
              of: key('source-problems'), matching: find.byType(Text)))
          .map((t) => t.data ?? '')
          .join('\n');
      expect(painted, isNotEmpty);
      expect(painted, isNot(contains('VkkTopSecret9')),
          reason: 'the problem lines are rule + POINTER + the core\'s own '
              'message: amendment 26 forbids a configured value on this '
              'surface, and the fixture\'s secret is right there in '
              'the text being validated');
      expect(tester.widget<Text>(key('source-status')).data,
          AisetEditorStrings.doctorInvalid);
      expect(counting.casCalls, isEmpty, reason: 'a refused validation writes nothing');
    });

    testWidgets('R3-04 `Save` of a CLEAN edit commits through the '
        'normal conditional write — exactly ONE compare-and-swap, with an '
        'expected revision — and the stored bytes change', (tester) async {
      final (counting, controller) = await pumpCounting(tester);
      final before = controller.snapshot!.sourceRevision;
      await openEditor(tester);
      await tester.enterText(
          key('source-body'), kSixLeafDocument.replaceFirst('must: 1', 'must: 4'));
      await settle(tester);

      await tester.ensureVisible(key('source-save'));
      await tester.tap(key('source-save'), warnIfMissed: false);
      await settle(tester);

      expect(counting.casCalls, hasLength(1),
          reason: 'a raw save is ONE commit through the existing '
              'pipeline (`SPEC_.md` #12), not a direct write and not two');
      expect(counting.casCalls.single, isNotNull,
          reason: 'and it is a CONDITIONAL write: a null expected '
              'revision would mean the CAS was bypassed');
      expect(counting.inner.text, contains('must: 4'),
          reason: 'the edited bytes are what the store holds');
      expect(counting.inner.text, contains('// the loudness knob'),
          reason: 'the source is replaced verbatim — the comment survives, so '
              'this is the raw document and not a re-encode');
      expect(controller.snapshot!.sourceRevision, isNot(before),
          reason: 'the editor adopted the committed revision');
      expect(key('source-edit'), findsOneWidget,
          reason: 'a stored save drops back to the read view (§8)');
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue);
    });

    testWidgets('R3-05 `Save` whose reviewed base MOVED is REFUSED, the other '
        'write stands, and the edited text SURVIVES on screen (§17)',
        (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller =
          await openRenderController(principal: Principal.demo(), store: store);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      await settle(tester);
      await openPanel(tester);
      await tester.tap(key('source-edit'), warnIfMissed: false);
      await settle(tester);
      await tester.enterText(
          key('source-body'), kSixLeafDocument.replaceFirst('must: 1', 'must: 4'));
      await settle(tester);

      // Review THIS text at the CURRENT base — this is what
      // holds the token the commit must replay.
      await tester.ensureVisible(key('source-validate'));
      await tester.tap(key('source-validate'), warnIfMissed: false);
      await settle(tester);
      expect(tester.widget<Text>(key('source-status')).data,
          AisetEditorStrings.doctorValid,
          reason: 'precondition: the draft is reviewed and clean');

      // The document moves UNDER the review, and the editor
      // ADOPTS the new base. Adopting is what makes this the shape
      // where the review token is the ONLY thing that can refuse:
      // with a stale cache the service\'s own stale-read check would
      // answer first and a tokenless commit would pass this case too.
      store.writeExternally(kSixLeafDocument.replaceFirst('"alpha"', '"rivals"'));
      await controller.reload();
      await settle(tester);
      final adopted = store.revision;
      expect(store.text, contains('"rivals"'), reason: 'fixture: the external write is head');

      await tester.ensureVisible(key('source-save'));
      await tester.tap(key('source-save'), warnIfMissed: false);
      await settle(tester);

      expect(store.text, contains('"rivals"'),
          reason: 'the write that landed during the review window stands '
              'byte-for-byte (`proposal_1.md` item 1 via the replayed review)');
      expect(store.text, isNot(contains('must: 4')),
          reason: 'the refused raw save stored NOTHING');
      expect(tester.widget<Text>(key('source-status')).data,
          allOf(contains(AisetEditorStrings.importRefused),
              contains(AisetErrorCode.revisionConflict)),
          reason: 'the refusal names the core\'s stable code (amendment 26)');
      expect(buffer(tester), contains('must: 4'),
          reason: 'SPEC.md §17: a refused save and an adopted refresh MUST NOT '
              'destroy the input the user typed');
      expect(tester.widget<EditableText>(key('source-body')).readOnly,
          isFalse, reason: 'the editor stays open so the user can re-review');
      expect(adopted, isNotNull);
    });

    testWidgets('R3-06 `Cancel` discards the edited text and returns the SAME '
        'panel to the stored read view', (tester) async {
      final (counting, _) = await pumpCounting(tester);
      await openEditor(tester);
      await tester.enterText(key('source-body'), 'throwaway garbage {{{');
      await settle(tester);
      expect(buffer(tester), 'throwaway garbage {{{');

      await tester.ensureVisible(key('source-cancel'));
      await tester.tap(key('source-cancel'), warnIfMissed: false);
      await settle(tester);

      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue,
          reason: 'Cancel returns the panel to the READ view (pinned choice: '
              'it does not close the panel — the `Tools…` Source entry owns that)');
      expect(buffer(tester), kSixLeafDocument,
          reason: 'the stored bytes come back; the discarded draft is gone');
      expect(key('source-save'), findsNothing);
      expect(counting.casCalls, isEmpty, reason: 'a cancel never writes');
    });

    testWidgets('R3-07 the §8 dirty guard: with a staged draft `source-edit` '
        'shows the guard message through the seam AND the body stays read-only',
        (tester) async {
      final controller =
          await openRenderController(principal: Principal.demo());
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      await settle(tester);
      await openPanel(tester);

      // Stage one operation: the draft is no longer empty.
      await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/ui/volume',
        valueText: '3',
      ));
      await settle(tester);
      expect(controller.isDirty, isTrue, reason: 'precondition: a staged draft exists');
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue);

      await tester.tap(key('source-edit'), warnIfMissed: false);
      await settle(tester);

      // The message is presented, and it is the ARB string.
      expect(find.text(AisetEditorStrings.sourceDirtyGuard), findsOneWidget,
          reason: '§8: the attempt shows the localized reason');
      expect(key('source-dirty-guard-message'), findsOneWidget,
          reason: 'through the §2 seam body slot, so a host with '
              'Material gets the host dialog and a bare host the inline fallback');
      // THE PAIR: no half-open editor.
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue,
          reason: 'the editor never opened, so there is nothing to recover from');
      expect(key('source-save'), findsNothing);
      expect(controller.isDirty, isTrue,
          reason: 'the guard refuses to OPEN, it never discards the draft');
    });

    testWidgets('R3-08 a principal WITHOUT `settings_write`: `source-edit` '
        'is present, inert, and says why', (tester) async {
      await pumpEditor(
          tester,
          principal:
              Principal.demo().withoutPermissions([AisetPermission.write]));
      await openPanel(tester);

      final semantic = tester.widget<Semantics>(key('source-edit'));
      expect(semantic.properties.enabled, isFalse,
          reason: '§D0: a command the actor cannot perform is DISABLED and '
              'present, never hidden and never a fake');
      expect(semantic.properties.label, AisetEditorStrings.hintEditDisabled,
          reason: 'the published reason names the missing permission');
      expect(key('source-validate'), findsNothing,
          reason: 'precondition: the editor is not open');

      await tester.tap(key('source-edit'), warnIfMissed: false);
      await settle(tester);
      expect(key('source-validate'), findsNothing,
          reason: 'the inert control opens nothing');
      expect(tester.widget<EditableText>(key('source-body')).readOnly, isTrue);
    });

    testWidgets('R3-09 §40: each editor command shows the bubble that IS its '
        'published semantics label IS the ARB golden', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      await openEditor(tester);

      // ONE pointer for the whole test (harness fact: MouseTracker
      // annotations are per-device and TestPointer shares one id).
      final pointer =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(pointer.removePointer);
      await pointer.addPointer(location: const Offset(2, 2));
      await tester.pump();

      final bubble = find.byKey(const ValueKey<String>('chrome-tip'));
      Future<void> hover(String keyName, String golden) async {
        await pointer.moveTo(tester.getCenter(key(keyName)));
        await tester.pump();
        // Past the reveal dwell (100 ms at the shipped token value).
        await tester.pump(const Duration(milliseconds: 300));
        expect(bubble, findsOneWidget,
            reason: '$keyName must present help at all (§40)');
        final shown = tester
            .widget<Text>(
                find.descendant(of: bubble, matching: find.byType(Text)).first)
            .data;
        expect(shown, tester.widget<Semantics>(key(keyName)).properties.label,
            reason: '$keyName: the bubble reads the SAME live value '
                'the control publishes to semantics');
        expect(shown, golden,
            reason: '$keyName: and that value is the ARB resource, not a copy');
        // Take the bubble down before the next control (one bubble
        // per pointer).
        await pointer.moveTo(const Offset(2, 2));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await hover('source-validate', AisetEditorStrings.hintSourceValidate);
      await hover('source-save', AisetEditorStrings.hintSave);
      await hover('source-cancel', AisetEditorStrings.hintSourceCancel);

      // The editable field itself carries NO tip: that
      // is `TODO.md` T-118, a user decision this round must
      // not take silently. The tip trigger is the library's
      // only `onLongPress` widget, so counting that shape
      // over the body's ancestors against zero is non-vacuous.
      expect(
          find.ancestor(
              of: key('source-body'),
              matching: find.byWidgetPredicate((w) =>
                  w is GestureDetector && w.onLongPress != null)),
          findsNothing,
          reason: 'T-118 stays open: no tip was added to the editable input');
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });
}
