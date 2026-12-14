// ui-r2c (`SPEC.md` §40 / acceptance LOC-02, `proposal_ui_update1.md` §5 + §2):
// the chrome help bubble — the tooltip §40 has always required "on long press
// and hover" and that this library never rendered.
//
// DERIVATION OF EVERY EXPECTATION (written before measuring, per the
// anti-circularity rule this project holds). Nothing below was read off a
// running build; each expectation names its authority:
//
//  * A BUBBLE EXISTS, ON BOTH CHANNELS. `SPEC.md` §40: "Every interactive
//    control MUST expose a localized platform tooltip on long press and hover
//    and publish its hint to accessibility." The two channels are physically
//    different input paths (a finger has no hover; a pointer's long press is
//    not how anyone asks a button what it does), so HLP-01 (hover) and
//    HLP-02 (touch) are separate cases and neither substitutes for the other.
//  * THE BUBBLE'S TEXT IS THE CONTROL'S HINT RESOURCE, NOT A COPY OF IT.
//    §40 requires the tooltip be "localized" and every library label/hint
//    "comes from resources, not literals"; §42 lists "control hints (§40)" as
//    one of the three help layers. `l10n_goldens.dart` is the
//    test-side golden of that table and is pinned against the ARB by
//    `UI1-ARB-01/02`, so comparing the rendered bubble to an
//    `AisetEditorStrings` constant IS comparing it to the resource. No
//    expectation here retypes a chrome string, and where a live value is
//    available the case compares the bubble to the control's OWN published
//    hint instead of to any constant.
//  * ONE BUBBLE PER POINTER, AND THE OUTER CONTROL'S HINT WINS. Derived from
//    §40's purpose (help describes the control under the pointer) plus the
//    shipped tree shape: a row action is `_TapArea` OUTSIDE `_ChipBox`, and the
//    DESCRIPTIVE `hint*` resource is on the outer control's `Semantics` label
//    while the inner chip carries the bare action word
//    (`actionAddDisabled` = "add"). Two stacked bubbles would place the
//    less informative one over the more informative one, so the
//    expectation is exactly one bubble AND it carries the outer text — asserted
//    positively (equals the outer hint) and negatively (is not
//    the inner one), so a build where the INNER wrapper won cannot
//    pass it.
//  * NO HINT MEANS NO TRIGGER AT ALL. The coordinator's design note forbids "an
//    empty bubble, a placeholder", and a wrapper that mounts and then never
//    presents is indistinguishable from "silently does nothing" from outside
//    the mechanism — so the assertion is about the ABSENCE OF THE WRAPPER
//    (no `MouseRegion`, no long-press `GestureDetector`), not merely of the
//    bubble. This is also the bare-host safety path.
//  * NO GEOMETRY MOVEMENT. A tooltip is by definition a presentation that
//    floats. §2's whole seam argument is that a floating surface must not push
//    content down, and this round's brief names the reserve ladder's 56 px of
//    headroom as the tripwire. So: BYTE equality on every witness rect, closed
//    vs open vs closed-again, plus a NEGATIVE CONTROL that measures the same
//    rects with the presentation moot — geometry must be unaffected either way,
//    which is why that case is expected to survive the "remove
//    the Overlay insertion" mutation.
//  * NO DOUBLE ANNOUNCEMENT. §40 wants the hint published to accessibility;
//    LOC-02 adds "without relying on it as the sole label or state indicator".
//    The bubble is mounted inside `ExcludeSemantics` and its trigger detector
//    carries `excludeFromSemantics: true`, so the chosen proof is that the SET
//    of announced strings (every node's label, value and tooltip) is UNCHANGED
//    with the bubble open and that the hint's occurrence count stays exactly 1.
//    A raw node count is a private-tree fact that legitimately varies with
//    clipping and merge treatment, so it is not used as the property.
//  * A DISABLED CONTROL KEEPS ITS STATE AND ITS HELP. §40 attaches the
//    duty to every interactive control, and amendment 40's disabled rule says
//    the reason must be perceivable. Presenting help must not rewrite `enabled`.
//  * THE BARE HOST MUST NOT CRASH. §17: the library MUST NOT require Material
//    or a host `Overlay`, and shipped suites pump `AisetEditor` with nothing
//    around it. With no theatre reachable the degradation is "nothing
//    installed": never a throw, and the control keeps working.
//  * THE NEW GESTURE MUST NOT STEAL THE POINTER'S WORK. §20 ("usable with
//    mouse, keyboard and touch"), and the row tree's inline `EditableText`s,
//    chip selectors, drag-to-select and the `_tapOutside` dismissal `Listener`
//    must all behave as before. This round adds the library's FIRST
//    `onLongPress`, so there is no shipped precedent to inherit and every one of
//    these properties is pinned here for the first time.
//  * §5's DESCRIPTOR HELP. `proposal_ui_update1.md` §5: "Help/reference on
//    long-press (touch) / hover (web): the `description` text is available;
//    render it through the §2 overlay Tooltip path. This is the
//    previously-deferred HLP-02 tooltip slice." Amendment 41 makes that text the
//    descriptor's OWN localized content ("library ARBs are for chrome"), so it
//    involves no chrome resource and none may be invented for it; the identity
//    asserted is bubble-text == the already-painted `row-description:` line.
//
// DELIBERATELY NOT ASSERTED: no bubble pixel WIDTH, no "N hints fit on one
// line", no row count. The test font (Ahem) advances every glyph, including a
// space, at exactly `fontSize`, so such a number would be a test-font artifact
// and not a product property. Order, containment and absence-of-overflow
// are what is pinned.
//
// THREE HARNESS FACTS THIS SUITE OBEYS, each learned the hard
// way from the SDK source rather than assumed:
//
//  1. `ensureSemantics()` is disposed INLINE at the end of the body,
//     never through `addTearDown`. `_endOfTestVerifications` runs before
//     tearDown callbacks (widget_tester.dart:1064), so a handle parked in a
//     tearDown fails the test with "A SemanticsHandle was active at the end
//     of the test" no matter that it is released. This is the shipped idiom
//     (`editor_form_layout_test.dart`, `editor_search_accessibility_ui1_test.dart`).
//  2. A test gets exactly ONE mouse pointer, moved between controls.
//     `MouseTracker` keys annotations by DEVICE and `TestPointer` defaults every
//     gesture to the same device id, so a second `createGesture()` while
//     the first is still in the scene trips `mouse_tracker.dart:220`.
//  3. A press is `startGesture` (which sends `down`), never
//     `createGesture()` + `addPointer()` (which sends `PointerAddedEvent`, i.e.
//     a pointer that exists but is not down). The latter can never reach a
//     long-press recognizer and its `up()` trips test_pointer's `_isDown` assert.
import 'package:aiset_core/aiset_core.dart'
    show
        AisetBootstrap,
        AisetBootstrapSourceMemory,
        AisetCommitResult,
        AisetErrorCode,
        AisetFailure,
        AisetMemoryStorage,
        AisetStorage,
        AisetStorageCapabilities,
        AisetStoredDocument,
        Principal,
        StorageMode,
        ValidationAuthority;
import 'package:aiset_flutter/aiset_flutter.dart'
    show
        AisetEditor,
        AisetEditorController,
        AisetSinkOutcome,
        AisetTheme;
import 'package:aiset_flutter/src/widgets/import_panel.dart'
    show AisetImportSourceResult;
import 'package:aiset_flutter/src/widgets/chrome_tooltip.dart'
    show AisetChromeTip;
import 'package:flutter/gestures.dart'
    show kLongPressTimeout, PointerDeviceKind;
import 'package:flutter/rendering.dart'
    show HitTestEntry, HitTestResult, PipelineOwner;
import 'package:flutter/semantics.dart' show SemanticsData, SemanticsNode;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

const String _bubble = 'chrome-tip';

Finder _key(String name) =>
    find.byKey(ValueKey<String>(name), skipOffstage: false);

/// The mechanism's single public key. Every statement about the bubble is read
/// through it, so a renamed key fails loudly instead of silently
/// finding nothing.
Finder _bubbleFinder() => find.byKey(const ValueKey<String>(_bubble));

/// The one mouse pointer of a test (see harness fact 2).
class _Hovers {
  _Hovers(this.tester);

  final WidgetTester tester;
  TestGesture? _pointer;

  Future<TestGesture> _acquire() async {
    if (_pointer != null) return _pointer!;
    final TestGesture g =
        await tester.createGesture(kind: PointerDeviceKind.mouse);
    _pointer = g;
    addTearDown(() async {
      await g.removePointer();
      await tester.pump();
    });
    await g.addPointer(location: const Offset(2, 2));
    await tester.pump();
    return g;
  }

  /// Park the pointer on [finder] and drain [wait].
  ///
  /// [wait] defaults to comfortably past the dwell (half of
  /// `motion.revealHighlight`, i.e. 100 ms at the shipped token value). Passing
  /// [Duration.zero] leaves the pointer ENTERED but the bubble not yet due,
  /// which is what makes the dwell assertion non-vacuous.
  Future<void> at(Finder finder,
      {Duration wait = const Duration(milliseconds: 300)}) async {
    final TestGesture g = await _acquire();
    await g.moveTo(tester.getCenter(finder));
    await tester.pump();
    await tester.pump(wait);
  }

  /// Move the pointer off every control and let the exit grace elapse.
  Future<void> away() async {
    final TestGesture g = _pointer!;
    await g.moveTo(const Offset(2, 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// How many tip triggers are installed.
  ///
  /// The mechanism's trigger is the library's ONLY widget with an
  /// `onLongPress` (grep: 0 such callbacks before this round), so counting that
  /// shape counts the tips — which is what lets HLP-03 assert "a
  /// hint-less control added nothing" against a non-zero baseline instead of
  /// against a tree that never had anything to wrap.
  int tipTriggers(WidgetTester tester) => find
      .byWidgetPredicate((Widget widget) =>
          widget is GestureDetector && widget.onLongPress != null)
      .evaluate()
      .length;

  /// Drains the round's settle idiom: one frame for the entry, then the
  /// transitions, with no `pumpAndSettle` timeout risk against a live overlay
  /// entry.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// The bubble's painted text, or `null` when it is not mounted.
  String? bubbleText(WidgetTester tester) {
    final Finder texts =
        find.descendant(of: _bubbleFinder(), matching: find.byType(Text));
    if (texts.evaluate().isEmpty) return null;
    return tester.widget<Text>(texts.first).data;
  }

  /// Every announced string in the tree: each node's label, value and tooltip.
  ///
  /// Reached through the NON-deprecated `RendererBinding.rootPipelineOwner` +
  /// `PipelineOwner.visitChildren` walk — the route `flutter_test`'s own
  /// semantics finders use. `tester.binding.pipelineOwner` and
  /// `SemanticsData.hasFlag` are BOTH deprecated in this SDK and this
  /// package's analyzer budget of 26 forbids either.
  List<String> announcedTexts(WidgetTester tester) {
    final List<String> texts = <String>[];
    void collect(PipelineOwner owner) {
      final SemanticsNode? root = owner.semanticsOwner?.rootSemanticsNode;
      if (root != null) {
        void down(SemanticsNode node) {
          final SemanticsData data = node.getSemanticsData();
          for (final String s in <String>[
            data.label,
            data.value,
            data.tooltip,
          ]) {
            if (s.isNotEmpty) texts.add(s);
          }
          node.visitChildren((SemanticsNode child) {
            down(child);
            return true;
          });
        }

        down(root);
      }
      owner.visitChildren(collect);
    }

    collect(tester.binding.rootPipelineOwner);
    expect(texts, isNotEmpty,
        reason: 'a semantics handle must be active for this to measure '
            'anything — an empty set would make every comparison below vacuous');
    return texts;
  }

  int mentions(WidgetTester tester, String needle) =>
      announcedTexts(tester).where((String text) => text.contains(needle)).length;

  /// The control's OWN published hint, i.e. the `Semantics` WIDGET the shipped
  /// class builds.
  ///
  /// Read off the widget's `properties.label`, NOT off
  /// `tester.getSemantics(...)`: the latter returns the MERGED node, whose
  /// label for a `_ToolbarButton` is the hint plus the visible caption
  /// ("…storage\nReload"). That is a real and correct accessibility fact,
  /// but it is not the string the tip must equal. `tools_menu.dart`'s
  /// `entrySemantics` and `editor_ui1_scaffold_test.dart`'s `semanticsLabel`
  /// read the widget for the same reason.
  ///
  /// The two shipped key placements are BOTH handled, because they
  /// are a deliberate part of the design: `_FlatButton`, `_ToolbarButton` and a
  /// standalone `_ChipBox` put the stable key ON the `Semantics` node, while
  /// `_TapArea` puts it on a `KeyedSubtree` INSIDE
  /// `Semantics(label: …)` so the keyed box is the control's HIT box
  /// (the AISET-8 minimum is applied there). The nearest
  /// `Semantics` at-or-above the keyed element is therefore the label
  /// owner in both shapes.
  String publishedHint(WidgetTester tester, String keyName) {
    final Finder self = _key(keyName);
    expect(self, findsOneWidget,
        reason: 'precondition: `$keyName` is addressed by its stable key');
    final Widget at = tester.widget(self);
    if (at is Semantics) {
      return at.properties.label!;
    }
    return tester
        .widget<Semantics>(
            find.ancestor(of: self, matching: find.byType(Semantics)).first)
        .properties.label!;
  }

  /// A touch press held PAST the long-press deadline (harness fact 3).
  Future<TestGesture> pressHeld(WidgetTester tester, Finder finder) async {
    final TestGesture g = await tester.startGesture(tester.getCenter(finder));
    addTearDown(() async {
      try {
        await g.up();
      } catch (_) {
        // The case lifted it already, which is the normal path.
      }
      await g.removePointer();
      await tester.pump();
    });
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    return g;
  }

  /// The editor over the shared two-level render fixture.
  ///
  /// The `MediaQueryData.fromView` form is mandatory: a bare
  /// `MediaQueryData(textScaler:)` REPLACES the scope, zeroes `MediaQuery.size`
  /// and caps every panel to 0 px, which would measure the artifact and not the
  /// layout.
  ///
  /// [inset] shifts the whole editor away from the window origin, which
  /// moves the library's theatre with it. It exists for the placement
  /// witness HLP-16h: every other case of this file pumps the theatre at
  /// `topLeft == Offset.zero`, where the global↔stage conversion of
  /// `_anchorRect` is a silent no-op (reviewer finding UI6-01). With the
  /// default [EdgeInsets.zero] no box is inserted at all, so the existing cases
  /// measure exactly what they measured before.
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    double width = 1200,
    double height = 1200,
    double scale = 1.0,
    bool details = false,
    bool absent = false,
    EdgeInsets inset = EdgeInsets.zero,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final AisetEditorController controller = await openRenderController();
    final AisetEditor editor = AisetEditor(controller: controller);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: inset == EdgeInsets.zero
          ? editor
          : Padding(padding: inset, child: editor),
    ));
    await tester.pump();
    if (details) {
      await tester.tap(_key('details-technical-toggle'), warnIfMissed: false);
      await tester.pump();
      expect(_key('details-technical-toggle'), findsOneWidget,
          reason: 'precondition: the disclosure exists to be toggled');
    }
    if (absent) {
      // The absent-keys view is OFF by default, so `row-add:/extra`
      // (a hint-bearing disabled `_ChipBox`) only exists once it is on — the
      // same precondition `editor_tree_rendering_test.dart` states for the same
      // affordance.
      controller.showAbsent = true;
      await tester.pump();
    }
    return controller;
  }

  /// The rect map the geometry cases compare.
  ///
  /// `aiset-editor-chrome` / `-body` / `-tree` are the three surfaces §40's
  /// overlay must not disturb; `search-panel` is one of the two uncapped pinned
  /// rows the reserve ladder measures; the three command keys are the hovered
  /// control and its neighbours, so a change inside the command run cannot
  /// hide behind a container-only comparison. Every key must be PRESENT,
  /// or the comparison would silently pass on an empty map.
  Map<String, Rect> witnessRects(WidgetTester tester) {
    const List<String> witnesses = <String>[
      'toolbar-reload',
      'toolbar-validate',
      'toolbar-tools',
      'search-panel',
      'aiset-editor-chrome',
      'aiset-editor-body',
      'aiset-editor-tree',
    ];
    final Map<String, Rect> map = <String, Rect>{};
    for (final String name in witnesses) {
      expect(_key(name), findsOneWidget,
          reason: 'geometry witness `$name` must exist for the closed-vs-open '
              'comparison to mean anything');
      map[name] = tester.getRect(_key(name));
    }
    return map;
  }

  void expectRectsUnmoved(
      WidgetTester tester, Map<String, Rect> before, String when) {
    for (final MapEntry<String, Rect> entry in before.entries) {
      final Rect now = tester.getRect(_key(entry.key));
      expect(now, entry.value,
          reason: 'a tooltip is a presentation: $when must not move '
              '`${entry.key}` by even a fraction of a pixel '
              '(expected ${entry.value}, got $now)');
    }
  }

  /// The disabled state a control publishes, read the shipped way
  /// (`editor_ui1_scaffold_test.dart`'s `semanticsEnabled`): the `Semantics`
  /// WIDGET's own properties.
  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(_key(keyName)).properties.enabled;

  // ---------------------------------------------------------------------
  group('HLP-01 hover presents the hint (pointer)', () {
    testWidgets('a hovered toolbar command shows the bubble after the dwell, '
        'and not before it', (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      expect(_bubbleFinder(), findsNothing,
          reason: 'a tip is transient: closed is the resting state');

      await h.at(_key('toolbar-reload'), wait: Duration.zero);
      expect(_bubbleFinder(), findsNothing,
          reason: 'the dwell is real; an instant bubble on the first pixel of '
              'hover is not the behaviour the mechanism documents');

      await tester.pump(const Duration(milliseconds: 300));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'after the dwell, hover MUST present the hint '
              '(SPEC §40, LOC-02)');
      await h.away();
    });

    testWidgets('leaving the control takes the bubble down again',
        (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');
      await h.away();
      expect(_bubbleFinder(), findsNothing,
          reason: 'a tip that outlived its pointer would be a stuck surface');
    });
  });

  group('HLP-02 long press presents the hint (touch)', () {
    testWidgets('a held long press on a row action shows the bubble with the '
        'descriptive hint', (tester) async {
      await pumpEditor(tester);
      final Finder add = _key('row-action-add:/tags');
      // A tap on an off-screen control is SILENTLY ABSORBED, so the
      // reachability precondition stays explicit.
      await tester.ensureVisible(add);
      await tester.pump();
      expect(_bubbleFinder(), findsNothing,
          reason: 'precondition: nothing is open before the gesture');

      final TestGesture g = await pressHeld(tester, add);
      expect(_bubbleFinder(), findsOneWidget,
          reason: '§40 names LONG PRESS as the touch route to a control '
              'hint, and this is the library\'s first onLongPress');
      expect(bubbleText(tester), AisetEditorStrings.hintAddChild,
          reason: 'and it presents the descriptive hint, not the chip word');
      await g.up();
      await tester.pump();
    });

    testWidgets('a quick tap still FIRES the command and shows no bubble',
        (tester) async {
      await pumpEditor(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'precondition: the Tools… menu is closed');

      await tester.tap(_key('toolbar-tools'));
      await settle(tester);

      // The command RAN: the shipped tap path is intact and the new
      // long-press recognizer neither swallowed nor delayed it.
      ToolsMenu.expectOpen(tester);
      expect(_bubbleFinder(), findsNothing,
          reason: 'a tap is a command, not a request for help');
      await ToolsMenu.dismiss(tester);
      ToolsMenu.expectClosed(tester);
    });
  });

  group('HLP-03 no hint means no trigger at all', () {
    testWidgets('attach(null) and attach("") return the child UNWRAPPED',
        (tester) async {
      // The mechanism's own contract, isolated from any editor so the ABSENCE
      // being asserted cannot be an editor accident. A theatre IS installed
      // here, so only the null/empty branch can decide the outcome (the
      // bare-host gate is HLP-08's job).
      Widget tree(String? tip) => Directionality(
            textDirection: TextDirection.ltr,
            child: Overlay(initialEntries: <OverlayEntry>[
              OverlayEntry(
                builder: (BuildContext context) => Center(
                  child: AisetChromeTip.attach(
                    context,
                    tip: tip,
                    child: const SizedBox(
                        key: ValueKey<String>('bare-child'),
                        width: 30,
                        height: 10),
                  ),
                ),
              ),
            ]),
          );

      for (final String? tip in <String?>[null, '']) {
        final String named = tip == null ? 'null' : 'empty';
        await tester.pumpWidget(tree(tip));
        await tester.pump();
        expect(_key('bare-child'), findsOneWidget);
        expect(find.byType(MouseRegion), findsNothing,
            reason: 'tip=$named: no wrapper, not merely an invisible one');
        expect(tipTriggers(tester), 0,
            reason: 'tip=$named: and specifically no new long-press recognizer '
                'on a widget that has nothing to say');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a readout with no hint installs no trigger while the '
        'hint-bearing chrome around it does', (tester) async {
      await pumpEditor(tester, details: true);
      // `row-type:/pinned` is the technical-details TYPE readout: a
      // `Semantics`+`Text` state label, not an interactive control, and it
      // carries no hint resource. §40's duty attaches to a control that HAS
      // a hint, so the honest behaviour here is "install nothing".
      expect(_key('row-type:/pinned'), findsOneWidget,
          reason: 'precondition: the disclosure really is open, so the readout '
              'is in the tree');
      final int installed = tipTriggers(tester);
      expect(installed, greaterThan(0),
          reason: 'precondition: the wired controls really did install '
              'triggers, so "this one added nothing" is a real measurement');

      final _Hovers h = _Hovers(tester);
      await h.at(_key('row-type:/pinned'));
      expect(_bubbleFinder(), findsNothing,
          reason: 'hovering a hint-less readout must present nothing, and must '
              'not have installed anything to present it');
      expect(tipTriggers(tester), installed,
          reason: 'and the trigger count is unchanged by the hover');
      await h.away();
      expect(tester.takeException(), isNull);
    });
  });

  group('HLP-04 exactly one bubble per pointer (the nesting marker)',
      () {
    testWidgets('a `_TapArea` containing a `_ChipBox` shows ONE bubble, '
        'carrying the OUTER control\'s descriptive hint', (tester) async {
      await pumpEditor(tester);
      final Finder chip = _key('row-action-add:/tags');
      await tester.ensureVisible(chip);
      await tester.pump();

      final _Hovers h = _Hovers(tester);
      await h.at(chip);
      expect(find.byKey(const ValueKey<String>(_bubble)), findsOneWidget,
          reason: 'ONE bubble for one pointer on the shipped nesting '
              '_TapArea(hintAddChild) > _ChipBox("add")');
      expect(bubbleText(tester), AisetEditorStrings.hintAddChild,
          reason: 'and the survivor is the DESCRIPTIVE outer hint');
      expect(bubbleText(tester), isNot(AisetEditorStrings.actionAddDisabled),
          reason: 'explicitly NOT the inner chip\'s bare action word');
      await h.away();
    });

    testWidgets('where the marker is the ONLY thing that decides: '
        'two nested attaches that BOTH carry a hint',
        (tester) async {
      // The case above is the shipped shape, and a first
      // draft of this suite wrongly claimed the
      // MARKER was what produced one bubble there. Measured, it is
      // not: the inner `_ChipBox` of a row action has `hint == null`,
      // so it declines at the null-tip gate long before the marker is
      // consulted. This case therefore drives the shape the
      // nesting rule actually exists for — an
      // inner control with its OWN hint inside an outer
      // control with a hint — through the mechanism's PUBLIC API, so
      // a removed marker is visible here and only
      // here.
      Widget tree() => Directionality(
            textDirection: TextDirection.ltr,
            child: Overlay(initialEntries: <OverlayEntry>[
              OverlayEntry(
                builder: (BuildContext outer) => Center(
                  child: AisetChromeTip.attach(
                    outer,
                    tip: 'OUTER hint',
                    child: Builder(
                      builder: (BuildContext inner) => AisetChromeTip.attach(
                        inner,
                        tip: 'INNER hint',
                        child: const SizedBox(
                            key: ValueKey<String>('deep-box'),
                            width: 40,
                            height: 20),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          );

      await tester.pumpWidget(tree());
      await tester.pump();
      expect(
          find
              .byWidgetPredicate((Widget w) =>
                  w is GestureDetector && w.onLongPress != null)
              .evaluate()
              .length,
          1,
          reason: 'only ONE trigger installs, because the inner wrapper '
              'declines on the ancestor marker');

      final _Hovers h = _Hovers(tester);
      await h.at(_key('deep-box'));
      expect(find.byKey(const ValueKey<String>(_bubble)), findsOneWidget,
          reason: 'one hover, one bubble');
      expect(bubbleText(tester), 'OUTER hint',
          reason: 'and the OUTER hint wins, which is the rule the '
              'marker exists to enforce');
      await h.away();
      expect(tester.takeException(), isNull);
    });

    testWidgets('hovering a second control replaces the first bubble instead '
        'of stacking a second', (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');
      expect(bubbleText(tester), AisetEditorStrings.hintReload);

      await h.at(_key('toolbar-validate'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'two simultaneous tips are two surfaces to read at once');
      expect(bubbleText(tester), AisetEditorStrings.hintValidate,
          reason: 'and the survivor describes the control under the pointer, '
              'not the one the pointer left');
      await h.away();
    });
  });

  group('HLP-05 the hint is announced exactly ONCE with the bubble open', () {
    testWidgets('the announced-text SET is unchanged and the hint still '
        'appears once', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      const String hint = AisetEditorStrings.hintReload;

      final List<String> closed = announcedTexts(tester);
      expect(mentions(tester, hint), 1,
          reason: 'precondition: the control publishes its hint once today, so '
              'a claim about "still once" is non-vacuous');

      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'precondition: the bubble really IS open while the text set '
              'is re-read, or the comparison proves nothing');
      final List<String> open = announcedTexts(tester);
      expect(mentions(tester, hint), 1,
          reason: 'the bubble adds NO second announcement: the hint reaches a '
              'reader once, through the control (§40, LOC-02)');
      expect(open.toSet(), closed.toSet(),
          reason: 'and the announced set is identical, so nothing else '
              'appeared either');
      expect(tester.takeException(), isNull);
      await h.away();
      handle.dispose();
    });

    testWidgets('the trigger adds no gesture action to the control\'s node '
        '(the detector is excludeFromSemantics, and that is '
        'load-bearing)', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      // §40 asks the hint to be PUBLISHED, not for a new
      // accessibility ACTION. A `GestureDetector` whose
      // `excludeFromSemantics` is left at its default false writes
      // `onLongPress` into its `RenderSemanticsGestureHandler`, which
      // surfaces on the control's own merged node — so a screen reader
      // would suddenly be offered a long-press interaction on a
      // button that never had one. The shipped control's tap
      // action must stay, and the long-press action must NOT appear.
      expect(
          tester.getSemantics(_key('toolbar-reload')),
          isSemantics(
            hasTapAction: true,
            hasLongPressAction: false,
            isEnabled: true,
          ),
          reason: 'the tip mechanism must not change the interactions the '
              'control offers');
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the bubble text equals the control\'s OWN published hint',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-validate'));
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');
      // The identity measured against the LIVE control value rather
      // than a constant, so it holds for any locale and cannot be
      // satisfied by a second copy of the English string.
      final String published = publishedHint(tester, 'toolbar-validate');
      expect(published, isNotEmpty);
      expect(bubbleText(tester), published,
          reason: 'what the pointer is shown IS what the reader is told');
      await h.away();
      handle.dispose();
    });
  });

  group('HLP-06 a disabled control keeps its state and its help', () {
    testWidgets('toolbar-apply is disabled on a clean draft, still shows '
        'help, and still reports enabled: false', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      // HUI-09: nothing staged, so Apply is inert.
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse,
          reason: 'precondition: the control really is disabled here');

      await h.at(_key('toolbar-apply'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: '§40 asks a tooltip of every interactive control, and a '
              'disabled one is exactly the control that most needs to say why '
              'it is inert');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse,
          reason: 'presenting help must not rewrite the state it describes '
              '(LOC-02: the hint is never the sole state indicator)');
      // And the help is the SAME resource the enabled state publishes:
      // `editor_toolbar.dart` gives this command ONE hint unconditionally
      // (`hint: chrome.hintApply`), so a split between the enabled and
      // disabled channels fails here.
      expect(bubbleText(tester), AisetEditorStrings.hintApply,
          reason: 'the disabled state does not rewrite the help, so the string '
              'stays translatable exactly once');
      expect(publishedHint(tester, 'toolbar-apply'),
          AisetEditorStrings.hintApply);
      await h.away();
      handle.dispose();
    });
  });

  group('HLP-07 the bubble is an overlay: no existing rect moves', () {
    testWidgets('every chrome witness rect is byte-identical with a bubble '
        'open, and still identical after dismissal', (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Map<String, Rect> before = witnessRects(tester);
      expect(_bubbleFinder(), findsNothing, reason: 'precondition: closed');

      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'precondition: open while the rects are re-read');
      expectRectsUnmoved(tester, before, 'opening help');
      expect(tester.takeException(), isNull);

      await h.away();
      expect(_bubbleFinder(), findsNothing,
          reason: 'precondition: closed again');
      expectRectsUnmoved(tester, before, 'dismissing help');
    });

    testWidgets('NEGATIVE CONTROL: the same rects are the same when the '
        'bubble never mounts', (tester) async {
      // Required by the round's mutation contract: geometry must be unaffected
      // EITHER way, so this case is EXPECTED TO PASS under the "remove the
      // Overlay insertion" mutation. Its purpose is to prove the case above is
      // not accidentally measuring a bubble that was never mounted.
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Map<String, Rect> rest = witnessRects(tester);
      expect(_bubbleFinder(), findsNothing);
      await h.at(_key('toolbar-reload'));
      await h.away();
      expectRectsUnmoved(tester, rest, 'a hover whose presentation is moot');
      expect(_bubbleFinder(), findsNothing);
    });

    testWidgets('the bubble floats over the scroller instead of being clipped '
        'by it, and still moves nothing', (tester) async {
      // The §2 reason the tip goes into the THEATRE rather
      // than into the control's own subtree: a row deep in the tree is
      // inside a clipping viewport, so a bubble built there would be
      // cut off. `chrome-tip` must therefore be an
      // Overlay descendant, not a descendant of the row it describes.
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Finder toggle = _key('row-toggle:/ui');
      await tester.ensureVisible(toggle);
      await tester.pump();
      final Map<String, Rect> before = witnessRects(tester);

      await h.at(toggle);
      expect(_bubbleFinder(), findsOneWidget);
      expect(
          find.ancestor(
              of: _bubbleFinder(), matching: find.byType(Overlay)),
          findsWidgets,
          reason: 'the bubble is mounted in a theatre, which is what stops a '
              'scrollable or a capped panel from clipping it');
      expectRectsUnmoved(tester, before, 'opening help on a tree row');
      await h.away();
    });
  });

  group('HLP-08 bare host: no Overlay, no Navigator, no MaterialApp', () {
    testWidgets('a bare AisetEditor throws nothing on hover or long press, '
        'and its controls still work', (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openRenderController().then((AisetEditorController controller) =>
          tester.pumpWidget(AisetEditor(controller: controller)));
      await tester.pump();
      // NOTHING around the editor: the host adds no ensureHostBasics, no
      // Navigator, no MaterialApp. This is §17's zero-override shape.
      expect(tester.takeException(), isNull,
          reason: 'precondition: the bare editor renders');
      expect(_key('toolbar-reload'), findsOneWidget,
          reason: 'precondition: the chrome is really there to interact with, '
              'or the assertions below are about an empty tree');

      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-reload'));
      expect(tester.takeException(), isNull,
          reason: 'hovering a bare-host control may not throw');
      await h.away();

      final TestGesture press = await pressHeld(tester, _key('toolbar-reload'));
      await press.up();
      await tester.pump();
      expect(tester.takeException(), isNull,
          reason: 'a long press may not throw either');

      // And a control is still a control on the bare host, after both help
      // gestures: `Tools…` runs its command.
      expect(ToolsMenu.list(), findsNothing, reason: 'precondition: closed');
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);
      await ToolsMenu.dismiss(tester);
      ToolsMenu.expectClosed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with genuinely NO theatre reachable, the tip installs '
        'nothing and never throws', (tester) async {
      // The strict §17 shape, built on the mechanism directly: `AisetEditor`
      // always installs its own theatre via `ensureHostBasics`, so only a
      // hand-built theatre-less tree can prove the GATE rather than the
      // editor's accident.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Builder(
            builder: (BuildContext context) {
              expect(Overlay.maybeOf(context), isNull,
                  reason: 'precondition: this really is a theatre-less tree');
              return AisetChromeTip.attach(
                context,
                tip: 'a hint with nowhere to float',
                child: Semantics(
                  key: const ValueKey<String>('no-theatre-control'),
                  label: 'a hint with nowhere to float',
                  button: true,
                  child: const SizedBox(width: 40, height: 20),
                ),
              );
            },
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull,
          reason: 'the gate runs BEFORE any wrapper, so a bare tree '
              'pays no recognizer, no timer and no throw');
      expect(find.byType(MouseRegion), findsNothing,
          reason: 'the chosen degradation is "nothing installed", documented in '
              'the mechanism\'s library doc — not a bubble that cannot paint');
      expect(tipTriggers(tester), 0);
      expect(_key('no-theatre-control'), findsOneWidget,
          reason: 'and the control itself is still there');
    });
  });

  group('HLP-09 the new long-press recognizer does not fight the tree', () {
    testWidgets('a press that becomes a drag scrolls and pops no bubble',
        (tester) async {
      await pumpEditor(tester);
      final Finder chip = _key('row-action-add:/tags');
      await tester.ensureVisible(chip);
      await tester.pump();

      final TestGesture g =
          await tester.startGesture(tester.getCenter(chip));
      addTearDown(() async {
        try {
          await g.up();
        } catch (_) {
          // lifted by the case
        }
        await g.removePointer();
      });
      // Move BEFORE the long-press deadline and then again, past it: the shape
      // of a user who started to scroll.
      await g.moveBy(const Offset(0, -60));
      await tester.pump();
      await g.moveBy(const Offset(0, -60));
      await tester.pump();
      await g.up();
      await tester.pump();

      expect(_bubbleFinder(), findsNothing,
          reason: 'a drag is not a request for help');
      expect(tester.takeException(), isNull,
          reason: 'and the two recognizers must not throw while settling the '
              'arena');
    });

    testWidgets('a scroll of the host viewport takes an open bubble down',
        (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Finder toggle = _key('row-toggle:/ui');
      await tester.ensureVisible(toggle);
      await tester.pump();
      await h.at(toggle);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'precondition: help is open on a row inside the scroller');

      await tester.drag(_key('aiset-editor-tree'), const Offset(0, -120));
      await tester.pump();
      expect(_bubbleFinder(), findsNothing,
          reason: 'a bubble pinned to theatre coordinates while its control '
              'scrolled away would describe something the user cannot see. '
              'NOTE: a `drag` involves a pointer-down, so on this '
              'path the dismissal may be the registry\'s global '
              'pointer route rather than the position listener; the '
              'case below isolates the pointerless path');
      await h.away();
    });

    testWidgets('a POINTERLESS scroll still takes the bubble down '
        '(the position listener, not the pointer route)', (tester) async {
      // The case above cannot tell the two dismissal
      // mechanisms apart. A programmatic `jumpTo` moves the
      // viewport with NO pointer event at all, so it is the only
      // honest way to pin the listener. Measured first: with this
      // mutation off, `open after jumpTo` is
      // false.
      tester.view.physicalSize = const Size(1200, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final AisetEditorController controller = await openRenderController();
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      final Finder toggle = _key('row-toggle:/ui');
      await tester.ensureVisible(toggle);
      await tester.pump();

      // The scroller that actually contains the rows, reached from
      // the row's own context rather than by guessing an
      // index (the editor has three `Scrollable`s).
      final ScrollableState scroller = Scrollable.of(tester.element(toggle));
      expect(scroller.position.maxScrollExtent, greaterThan(0),
          reason: 'precondition: the tree really is scrollable at this stage, '
              'or the jumpTo below moves nothing');

      final _Hovers h = _Hovers(tester);
      await h.at(toggle);
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');

      scroller.position.jumpTo(60);
      await tester.pump();
      expect(_bubbleFinder(), findsNothing,
          reason: 'the position listener must dismiss on motion that '
              'involves no pointer at all (a fling, a '
              'programmatic reveal, a search jump)');
      expect(tester.takeException(), isNull);
      await h.away();
    });

    testWidgets('a press ANYWHERE else takes an open bubble down',
        (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');

      // A press on empty chrome space: not the hovering
      // pointer's own target, and not on the control.
      final TestGesture g = await tester.startGesture(const Offset(5, 1150));
      await g.up();
      await tester.pump();
      expect(_bubbleFinder(), findsNothing,
          reason: 'the user moved on to acting, so the help goes — the same '
              'rule the SDK\'s own tooltip implements');
      await h.away();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Escape closes the bubble', (tester) async {
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(_key('toolbar-reload'));
      expect(_bubbleFinder(), findsOneWidget, reason: 'precondition: open');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_bubbleFinder(), findsNothing,
          reason: 'a keyboard user must be able to dismiss help without hunting '
              'for the pointer. In a bare tree this is the '
              '`HardwareKeyboard` half: `FocusManager.handleKeyMessage` returns '
              'early when `primaryFocus == null`, so an early '
              'key handler alone is never reached — the SDK\'s own '
              '`RawTooltip` registers both for exactly this reason');
      await h.away();
      expect(tester.takeException(), isNull);
    });
  });

  group('HLP-10 §5 descriptor help through the same path', () {
    testWidgets('the row title presents the descriptor description, and the '
        'text is the string the visible description line already paints',
        (tester) async {
      await pumpEditor(tester);
      // `/ui/voice` declares `description: "Which voice speaks"` in
      // `render_fixtures.dart`: descriptor CONTENT resolved through amendments
      // 41/46, never a chrome resource.
      final Finder title = _key('row-title:/ui/voice');
      expect(title, findsOneWidget);
      final _Hovers h = _Hovers(tester);
      await h.at(title);
      expect(_bubbleFinder(), findsOneWidget,
          reason: '§5: "the `description` text is available; render it '
              'through the §2 overlay Tooltip path"');

      // The identity §5 exists to create: bubble text == the already-painted
      // `row-description:` line, read FROM THE TREE rather than restated, so a
      // second localized copy cannot be introduced unnoticed.
      final Finder line = _key('row-description:/ui/voice');
      expect(line, findsOneWidget,
          reason: 'precondition: the description line is visible, so '
              'the comparison has two sides');
      final String painted = tester.widget<Text>(line).data!;
      expect(painted, isNotEmpty);
      expect(bubbleText(tester), painted,
          reason: '§5 help and the visible description must be ONE resolved '
              'string');
      expect(tester.takeException(), isNull);
      await h.away();
    });

    testWidgets('a row whose node declares NO description gets no bubble',
        (tester) async {
      await pumpEditor(tester);
      // `/pinned` is `{ type: "string", const: "fixed", title: "Pinned" }`: a
      // title and no description.
      expect(_key('row-title:/pinned'), findsOneWidget);
      expect(_key('row-description:/pinned'), findsNothing,
          reason: 'precondition: this node declares no description');
      final _Hovers h = _Hovers(tester);
      await h.at(_key('row-title:/pinned'));
      expect(_bubbleFinder(), findsNothing,
          reason: 'nothing to present means no bubble, and never an empty one');
      await h.away();
    });

    testWidgets('a section header keeps its landmark and its name while help '
        'is available', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      // `/ui` is the top-level container §5 made the single header. Its
      // title node carries the `header` landmark plus the resolved descriptor
      // title, and that must survive the help wrapper — which is why the
      // wrapper goes OUTSIDE the landmark, never inside it. `'Interface'` is
      // descriptor CONTENT from `render_fixtures.dart`, not
      // a chrome string, so naming it here is fixture data (the same literal
      // `editor_form_layout_test.dart` uses).
      final Finder header = _key('row-title:/ui');
      expect(header, findsOneWidget);
      expect(tester.getSemantics(header),
          isSemantics(isHeader: true, label: 'Interface'),
          reason: 'the §5 landmark and accessible name are untouched by the '
              'help wrapper');
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('HLP-11 the seam\'s own rows present their hint', () {
    testWidgets('hovering a `Tools…` entry shows that command\'s hint, read '
        'through the shipped helper', (tester) async {
      await pumpEditor(tester);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);

      final _Hovers h = _Hovers(tester);
      await h.at(ToolsMenu.entry(tester, 'toolbar-source'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'the seam\'s rows are chrome controls too (§40 "every '
              'interactive control") and `_AisetChromeAction` wires the same '
              'mechanism');
      expect(bubbleText(tester),
          ToolsMenu.entrySemantics(tester, 'toolbar-source'),
          reason: 'the bubble text IS the semantics label the row publishes, '
              'read through the helper — never retyped');
      expect(bubbleText(tester), AisetEditorStrings.hintSourceToggle,
          reason: 'and that label is the ARB resource');
      await h.away();

      await ToolsMenu.dismiss(tester);
      ToolsMenu.expectClosed(tester);
      expect(_bubbleFinder(), findsNothing,
          reason: 'dismissing the menu must not strand a tip either');
      expect(tester.takeException(), isNull);
    });
  });

  group('HLP-12 text identity across the control families', () {
    testWidgets('three toolbar commands: bubble text == the ARB golden == the '
        'control\'s own published hint', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      // The `_ToolbarButton` family.
      const Map<String, String> cases = <String, String>{
        'toolbar-reload': AisetEditorStrings.hintReload,
        'toolbar-validate': AisetEditorStrings.hintValidate,
        'toolbar-tools': AisetEditorStrings.hintOperations,
      };
      for (final MapEntry<String, String> entry in cases.entries) {
        await h.at(_key(entry.key));
        expect(_bubbleFinder(), findsOneWidget,
            reason: '${entry.key} must present help at all');
        expect(bubbleText(tester), entry.value,
            reason: '${entry.key}: the bubble renders the SAME resource its '
                'Semantics label publishes, so a translation or a rename cannot '
                'split the two channels');
        expect(bubbleText(tester), publishedHint(tester, entry.key),
            reason: '${entry.key}: the two channels agree on the live value');
        await h.away();
      }
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the `_TapArea` family (row action) and the `_FlatButton` '
        'family (search clear)', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);

      final Finder add = _key('row-action-add:/tags');
      await tester.ensureVisible(add);
      await tester.pump();
      await h.at(add);
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.hintAddChild,
          reason: 'a row action chip presents its descriptive hint');
      expect(bubbleText(tester), publishedHint(tester, 'row-action-add:/tags'),
          reason: 'and the hint of the `_TapArea` that owns this pointer');
      await h.away();

      // A `_FlatButton`: the search field's CLEAR command, which exists only
      // once a query is in the field.
      await tester.tap(_key('search-field'));
      await tester.pump();
      await tester.enterText(_key('search-field'), 'a');
      await settle(tester);
      expect(_key('search-clear'), findsOneWidget,
          reason: 'precondition: a query makes the clear button exist');
      await h.at(_key('search-clear'));
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.hintSearchClear,
          reason: 'and its bubble says exactly what its label says');
      expect(publishedHint(tester, 'search-clear'),
          AisetEditorStrings.hintSearchClear);
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the search FIELD presents the hint that names it',
        (tester) async {
      // The field is its own wiring site in
      // `editor_search.dart`, attached to the field's
      // `Semantics` subtree and deliberately NOT to the surrounding
      // bar (a bar-level tip would own the pointer through
      // the nesting marker and cost the `search-clear` button
      // its own hint). Nothing else in this file hovers
      // the field, so without this case the field's wiring
      // line is unpinned.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final Finder field = _key('search-field');
      expect(field, findsOneWidget);
      final _Hovers h = _Hovers(tester);
      await h.at(field);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'a text input is an interactive control (§40)');
      expect(bubbleText(tester), AisetEditorStrings.searchHint,
          reason: 'and it presents the ARB resource that NAMES the field — '
              'the same string its `Semantics` ancestor publishes');
      expect(
          tester
              .widget<Semantics>(find
                  .ancestor(of: field, matching: find.byType(Semantics))
                  .first)
              .properties
              .label,
          AisetEditorStrings.searchHint,
          reason: 'identity: the tip and the accessible name are one '
              'resource');
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the absent-key create affordance, which the '
        'demo principal can ACT on', (tester) async {
      // Measured, not assumed: with `showAbsent` on and the full-access
      // demo principal, `row-add:/extra` renders the ENABLED
      // branch (`row-add-label:/extra` is present too), so the key
      // addresses the `_TapArea`'s `KeyedSubtree` and the
      // hint comes from the `_TapArea`'s `Semantics` ancestor.
      // That is a real identity case for the
      // `_TapArea` family; the claim that it exercised a
      // DISABLED standalone `_ChipBox` was wrong, which is why
      // the next case exists.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester, absent: true);
      final Finder chip = _key('row-add:/extra');
      expect(chip, findsOneWidget,
          reason: 'the fixture stores no `extra`, so the absent-key row '
              'renders once the view is on');
      final _Hovers h = _Hovers(tester);
      await h.at(chip);
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.hintCreate);
      expect(publishedHint(tester, 'row-add:/extra'),
          AisetEditorStrings.hintCreate,
          reason: 'identity holds, read through the ancestor shape');
      await h.away();
      handle.dispose();
    });

    testWidgets('a STANDALONE `_ChipBox` that carries its own hint installs '
        'its own trigger', (tester) async {
      // The `_ChipBox` branch of the wiring
      // (`tip: hint`, so a chip with NO hint stays a silent
      // state readout) needs a witness that is NOT inside another
      // tip: `status-note-loaded` is the "loaded from …"
      // chip, a `_ChipBox` whose key sits ON its own
      // `Semantics` node, standing alone in the status line.
      // Hovering a chip that IS nested would only prove the
      // ANCESTOR works, which is the mistake this
      // case replaces.
      final handle = tester.ensureSemantics();
      await pumpEditor(tester);
      final Finder chip = _key('status-note-loaded');
      expect(chip, findsOneWidget,
          reason: 'precondition: the loaded-from note renders on this '
              'fixture');
      final int before = tipTriggers(tester);
      final _Hovers h = _Hovers(tester);
      await h.at(chip);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'the standalone chip installed its own trigger');
      // Identity against the LIVE published value: the
      // chip's hint is a COMPOSED string (`statusLoadedFrom` +
      // the core's own `loadedFrom` token), so the
      // resource half is named and the composition is read from the
      // control rather than retyped.
      final String published = publishedHint(tester, 'status-note-loaded');
      expect(published, startsWith(AisetEditorStrings.statusLoadedFrom),
          reason: 'the hint is built from the ARB `statusLoadedFrom` resource');
      expect(bubbleText(tester), published,
          reason: 'and the tip shows exactly that string');
      expect(tipTriggers(tester), before,
          reason: 'hovering installs nothing new; the trigger was already '
              'there');
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('HLP-14 the host-seam panels present their hints', () {

    // The `export_panel.dart` / `import_panel.dart` wiring
    // lines are the round's remaining affordance
    // families, and they are reachable through the editor's own
    // PUBLIC host seams, so these cases need no private fixture.
    // Each case is also the mutation target for its
    // file's `AisetChromeTip.attach` line.
    Future<void> openSeamed(
      WidgetTester tester, {
      required bool sink,
      required bool reader,
    }) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final AisetEditorController controller = await openRenderController();
      await tester.pumpWidget(AisetEditor(
        controller: controller,
        // §D2: no sink, the Export entry stays disabled. With one, the
        // panel mounts and its commands are live.
        exportSink:
            sink ? (_) async => const AisetSinkOutcome(success: true) : null,
        // §D1: same rule for the Import source reader.
        importReader: reader
            ? () async => const AisetImportSourceResult(
                text: '{ must: 1 }', displayName: 'probe.json5')
            : null,
      ));
      await tester.pump();
    }

    testWidgets('the Export command and the ladder check row',
        (tester) async {
      final handle = tester.ensureSemantics();
      await openSeamed(tester, sink: true, reader: false);
      await ToolsMenu.openAndTap(tester, 'operations-export');
      await settle(tester);
      final _Hovers h = _Hovers(tester);

      expect(_key('export-confirm-button'), findsOneWidget,
          reason: 'precondition: the sink seam makes the Export command live');
      await h.at(_key('export-confirm-button'));
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'a panel command is an interactive control (§40)');
      expect(bubbleText(tester), AisetEditorStrings.hintExport,
          reason: 'and it presents the ARB hint its label publishes');
      expect(publishedHint(tester, 'export-confirm-button'),
          AisetEditorStrings.hintExport);
      await h.away();

      // `_ExportCheckRow`: a distinct family, and the
      // tip text is the row's OWN label (`tip: label`).
      expect(_key('export-secrets-toggle'), findsOneWidget);
      await h.at(_key('export-secrets-toggle'));
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.exportSecretsLabel,
          reason: 'the check row presents the label it also publishes as its '
              'accessible name');
      expect(publishedHint(tester, 'export-secrets-toggle'),
          AisetEditorStrings.exportSecretsLabel,
          reason: 'identity holds for this family too');
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('the Import commit command and a merge-flag chip',
        (tester) async {
      final handle = tester.ensureSemantics();
      await openSeamed(tester, sink: false, reader: true);
      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);
      final _Hovers h = _Hovers(tester);

      expect(_key('import-commit-button'), findsOneWidget,
          reason: 'precondition: the reader seam makes the review (and its '
              'commit command) render');
      await h.at(_key('import-commit-button'));
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.hintImport,
          reason: 'the commit command presents its ARB hint');
      expect(publishedHint(tester, 'import-commit-button'),
          AisetEditorStrings.hintImport);
      await h.away();

      // `_ImportFlagChip`: the composed-name family, whose
      // accessible name is '$fieldLabel: $label' and whose tip is
      // that SAME composition, not a new string.
      final Finder flag = _key('import-flag-chip-preference-base');
      expect(flag, findsOneWidget,
          reason: 'precondition: the review renders the preference flag chip');
      await h.at(flag);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'a flag selector chip is an interactive control (§40)');
      final String published =
          publishedHint(tester, 'import-flag-chip-preference-base');
      // Measured, not assumed: the composition is the FLAG's own label
      // plus the option value (`importPrefLabel` + ": base"),
      // not the section heading. The point of the assertion is the
      // identity, and it survives either spelling.
      expect(published, contains(AisetEditorStrings.importPrefLabel),
          reason: 'the name is the flag label plus the option, read from the '
              'control');
      expect(bubbleText(tester), published,
          reason: 'and the tip is exactly that composed name — no new '
              'resource was invented for it');
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('HLP-15 the LKG panel\'s commands present their label', () {
    // `_LkgButton` is the twelfth wired affordance class
    // (`lkg_panel.dart`), and §D4 gives its two commands NO
    // separate `hint*` resource, so their tip IS the
    // visible label — which is also exactly what
    // their `Semantics` node publishes. That identity is what these two
    // cases pin, and they are the only witnesses that
    // `lkg_panel.dart`'s `AisetChromeTip.attach` line does
    // anything: without them, deleting that wiring keeps the
    // whole suite green.
    //
    // The two states are the only ones §D4 renders a
    // command in: `recovered` offers the ONE acted affordance
    // (`lkg-use-as-import`) and `storageError` offers Retry and
    // nothing else. The other three outcomes are pure
    // information, and an outcome row is a state READOUT, not an
    // interactive control, so §40's tooltip duty does not reach it.
    //
    // WHY A LOCAL FIXTURE: a `recovered`/`storageError` answer
    // needs an adapter that PROMISES a last-known-good chain
    // (`capabilities.loadLkg`), which `AisetMemoryStorage` does
    // not (`loadLkg: false`, so `loadLkg` answers `unavailable`
    // before any seam is consulted). `render_fixtures.dart`
    // therefore cannot produce these states; the wrapper below
    // delegates EVERY call to a real memory store and changes only that
    // one capability flag, i.e. it adds no behaviour of its own. The
    // seam is the bootstrap's own public `lastKnownGood:`
    // parameter — the same construction `editor_ui5_lkg_test.dart`
    // uses, with no Material import anywhere.
    Future<AisetEditorController> openLkgEditor(
      WidgetTester tester, {
      required Future<AisetStoredDocument> Function() seam,
    }) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(_TipLkgStorage(
            AisetMemoryStorage(initialText: kSixLeafDocument))),
        documentId: 'cfg',
        principal: Principal.demo(),
        descriptorSource: kRenderDescriptor,
        lastKnownGood: seam,
      ).run();
      final session = result.session;
      if (session == null) {
        throw StateError('bootstrap failed: ${result.outcome.label} '
            '${result.failure?.code ?? ''}');
      }
      final controller = AisetEditorController.fromBootstrap(session);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      return controller;
    }

    testWidgets('a RECOVERED copy offers its one acted command, and '
        'hovering it presents that command\'s label', (tester) async {
      final handle = tester.ensureSemantics();
      await openLkgEditor(tester, seam: () async => const AisetStoredDocument(
          sourceText: kSixLeafDocument,
          revision: 'sha256:tip-lkg-token',
          loadedFrom: 'lkg'));
      // NOT a geometry case, on purpose. The
      // panel is §2's seam content, and §2's third path is
      // the INLINE one, where the panel legitimately
      // occupies flow (it is byte-identical to the pre-seam
      // 4d panel by that path's own contract). Asserting the
      // chrome cannot move when a PANEL opens would be a claim
      // about §2's panel geometry, not about §40's help
      // bubble, and it fails honestly for that reason
      // (`search-panel` moves 143 px here). HLP-07 owns
      // the tip's geometry, and it does so with the tip itself
      // open over an unchanged panel state.
      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(_key('lkg-panel'), findsOneWidget,
          reason: 'precondition: the settled LKG view is up');
      final Finder command = _key('lkg-use-as-import');
      expect(command, findsOneWidget,
          reason: 'precondition: a recovered copy this principal may read '
              'offers §D4\'s ONE acted affordance');
      final _Hovers h = _Hovers(tester);
      await h.at(command);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'a live command of a §2 panel is an interactive '
              'control (§40)');
      expect(bubbleText(tester), AisetEditorStrings.lkgUseAsImport,
          reason: '§D4 adds no `hint*` resource for it, so the tip IS the '
              'label — and that label is the ARB resource, not a '
              'literal');
      expect(publishedHint(tester, 'lkg-use-as-import'),
          AisetEditorStrings.lkgUseAsImport,
          reason: 'identity: the same string the node publishes');
      expect(bubbleText(tester), publishedHint(tester, 'lkg-use-as-import'));
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('a STORAGE ERROR offers Retry, and hovering it '
        'presents that command\'s label', (tester) async {
      final handle = tester.ensureSemantics();
      await openLkgEditor(tester, seam: () async {
        throw AisetFailure(AisetErrorCode.storageError,
            'The backup chain could not be read');
      });
      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(_key('lkg-panel'), findsOneWidget,
          reason: 'precondition: the panel settled');
      expect(_key('lkg-storage-error'), findsOneWidget,
          reason: 'precondition: the outcome really is `storageError`, so the '
              'Retry rung below is not an accident of some other state');
      final Finder retry = _key('lkg-retry');
      expect(retry, findsOneWidget,
          reason: '§D4: Retry (re-issue the read) is what this outcome offers');

      final _Hovers h = _Hovers(tester);
      await h.at(retry);
      expect(_bubbleFinder(), findsOneWidget);
      expect(bubbleText(tester), AisetEditorStrings.lkgRetry,
          reason: 'the tip is the label the node publishes');
      expect(publishedHint(tester, 'lkg-retry'), AisetEditorStrings.lkgRetry);
      await h.away();
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('HLP-13 no overflow at any width × text scalar, with help open', () {
    // The grid `editor_chrome_reserve_ui1_test.dart` exercises, plus the two
    // extremes this round's brief names (180 px and 4×).
    const List<double> widths = <double>[180, 360, 640, 1280, 1920];
    const List<double> scalars = <double>[1.0, 2.0, 4.0];

    for (final double scale in scalars) {
      for (final double width in widths) {
        testWidgets('help open at $width px / $scale×: no exception and the '
            'bubble is inside the stage', (tester) async {
          // Captured directly rather than through `takeException`, which
          // aggregates several failures into "Multiple exceptions (N)" and hides
          // the axis that overflowed.
          final List<String> reported = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (FlutterErrorDetails details) {
            reported.add(details.exceptionAsString());
            previous?.call(details);
          };
          addTearDown(() => FlutterError.onError = previous);

          await pumpEditor(tester, width: width, height: 1200, scale: scale);
          final _Hovers h = _Hovers(tester);
          await h.at(_key('toolbar-reload'));
          expect(_bubbleFinder(), findsOneWidget,
              reason: 'precondition at $width px / $scale×: the help IS open, '
                  'so the sweep below measures the open state');
          final Rect box = tester.getRect(_bubbleFinder());
          expect(box.left, greaterThanOrEqualTo(0),
              reason: 'the bubble must not hang off the left edge');
          expect(box.right, lessThanOrEqualTo(width),
              reason: 'nor past the right edge at $width px / $scale×');
          expect(box.top, greaterThanOrEqualTo(0),
              reason: 'nor above the stage at $width px / $scale×');
          expect(box.bottom, lessThanOrEqualTo(1200),
              reason: 'nor below it at $width px / $scale×');
          await h.away();
          await tester.pump();
          expect(reported, isEmpty,
              reason: '0 layout/paint exceptions with help open at '
                  '$width px / $scale×; got: ${reported.join(' | ')}');
        });
      }
    }
  });

  // ---------------------------------------------------------------------
  // HLP-16 (round ui-6, defect D1): the bubble is placed AT THE CONTROL it
  // describes.
  //
  // WHY THIS GROUP HAD TO BE WRITTEN. HLP-01..HLP-15 witness the text, the
  // semantics, the dwell, the dismissal, one-bubble-per-pointer and that no
  // OTHER rect moves — and not one of them compared the BUBBLE's rect
  // with the CONTROL's. A build that parked every bubble at the theatre's
  // top-left corner therefore passed 51/51. That is what shipped
  // (`proposal_ui_update1.md` §15, ui-6/D1): the anchor was read through the
  // `OverlayEntry.builder`'s own `BuildContext`, which resolves to the entry's
  // `LayoutBuilder` box BEFORE that box has a size (the false
  // "it owns no `RenderObject`" wording of the first draft is corrected
  // in `chrome_tooltip.dart`'s `_laidOutBox` doc), so the read was rejected on
  // every hover and `_anchorRect` fell back to `Rect.fromLTWH(0, 0, box.width, 0)`
  // — x = `spacing.edge`, y = `spacing.edge`, for every control.
  //
  // THE LAW, DERIVED BEFORE MEASURING (the anti-circularity rule the project
  // records in `proposal_ui_update1.md` §15, the round ui-r2b ledger entry for
  // `chrome_contract` FO-01: "Setting expectations by watching what the code
  // prints would have turned the contract into a screenshot" — an expectation
  // read off a running build protects nothing).
  // Authorities: this file's own library doc, section "Placement"
  // ("The bubble is anchored to the control's box IN THE THEATRE's coordinate
  // space and placed by [_AisetTipPlacement]: below the control when it fits
  // there, above when it does not, clamped into the theatre minus
  // `spacing.edge` on every axis"); `SPEC.md` §40/LOC-02 (the help belongs to
  // the control under the pointer, so a bubble somewhere else does not
  // discharge the duty); and the user's report of 2026-12-12 recorded in §15:
  // "подсказки появляются в левом верхнем углу, а не под или над
  // элементом, что делает использование некоторых элементов даже
  // невозможным".
  //
  // Symbols, all in the THEATRE's space: A = the control's box, B = the
  // bubble's box, h = `spacing.chipGap` (the gap the mechanism documents
  // keeping from the control), m = `spacing.edge` (the inset it documents
  // clamping into), stage = the theatre's box.
  //
  //  * VERTICAL. If A.bottom + h + B.height <= stage.height - m the help is
  //    BELOW: B.top == A.bottom + h. Else if A.top - h - B.height >= m it is
  //    ABOVE: B.bottom == A.top - h. Either branch keeps B out of A's band:
  //    help covering its own control is the "makes some elements impossible to
  //    use" half of the complaint.
  //  * HORIZONTAL. B.left == clamp(A.left, m, stage.width - m - B.width): tied
  //    to the CONTROL's own left edge, clamped into the theatre. When the
  //    theatre leaves the clamp no room (B.width > stage.width - 2m) the only
  //    statement left is containment, and the helper says so rather than
  //    inventing an edge.
  //  * THE ORIGIN IS NOT A LEGAL ANSWER. For a control whose own top edge is
  //    more than 3m below the theatre's top, B.top > m. That one line is the
  //    witness for D1, and the reason the shipped tree cannot pass this group.
  //
  // The group opens no semantics handle: it is a position witness, and the
  // announced-string census is HLP-05's job.
  group('HLP-16 the bubble sits at the control it describes (ui-6 D1)', () {
    final double gap = AisetTheme.fallback.spacing.chipGap;
    final double margin = AisetTheme.fallback.spacing.edge;

    /// The theatre a tip is inserted into, in global coordinates.
    ///
    /// Asserted to be exactly one: `ensureHostBasics` installs the editor's own
    /// theatre (`AisetOverlayHost`) and these cases pump no host `Overlay`, so
    /// this IS the stage the law is stated against. A second theatre would make
    /// "the stage" a coin flip.
    ///
    /// [atOrigin] states which half of the coordinate-space contract the caller
    /// is witnessing, and it is an ASSERTION rather than a comment
    /// (reviewer finding UI6-01): `_expectPlacementLaw` normalises BOTH rects by
    /// `stage.topLeft`, so on a stage that starts at the window origin the
    /// normalisation is a no-op and a build that skipped the global↔stage
    /// conversion of `_anchorRect` would still pass. Pinning the
    /// origin here means a future host shape that moves the theatre cannot
    /// quietly keep passing on origin-stage evidence — it has to be
    /// re-run with `atOrigin: false`, which is what HLP-16h does.
    Rect stage(WidgetTester tester, {bool atOrigin = true}) {
      final Finder theatres = find.byType(Overlay);
      expect(theatres, findsOneWidget,
          reason: 'the placement law is stated in ONE theatre; a second '
              'one would make the measured stage ambiguous');
      final Rect theatre = tester.getRect(theatres);
      if (atOrigin) {
        expect(theatre.topLeft, Offset.zero,
            reason: 'THIS case witnesses the law on an ORIGIN stage, where '
                'the global↔stage conversion of `_anchorRect` is a no-op; it is '
                'therefore NOT the evidence that the conversion '
                'works (HLP-16h is). Measured stage $theatre — if a host shape '
                'moved the theatre, re-run this witness with `atOrigin: false` '
                'instead of relaxing it.');
      } else {
        expect(theatre.topLeft, isNot(Offset.zero),
            reason: 'THIS case exists to witness the coordinate conversion, so '
                'the stage must NOT start at the window origin — at the '
                'origin the conversion is a no-op and the case proves '
                'nothing (UI6-01). Measured stage $theatre.');
      }
      return theatre;
    }

    /// Hover [control], fail loudly if no bubble opened, and return the
    /// bubble's rect. An open bubble is a PRECONDITION of a placement claim:
    /// asserting geometry about a tip that never mounted is the vacuity that
    /// hid D1 for a whole suite.
    Future<Rect> openTipOn(
        WidgetTester tester, _Hovers h, Finder control, String name) async {
      await h.at(control);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'precondition: hovering `$name` must present help at all');
      return tester.getRect(_bubbleFinder());
    }

    /// Every control that MUST be in HLP-16a's census, with
    /// the case in THIS FILE that already proves the control bears
    /// §40 help.
    ///
    /// WHY THE SET IS BUILT THIS WAY (reviewer finding
    /// UI6-07, round ui-6b). The census floor used to be
    /// `greaterThanOrEqualTo(6)` against a measured 30, so the sweep could
    /// quietly lose an entire control FAMILY — every row
    /// affordance, or the whole toolbar — and still read "every reachable
    /// tip obeys the law" over a set nobody chose. A
    /// hard-coded list of all 30 names today would be
    /// the same mistake in the other direction: it
    /// would be a snapshot of the running build, and the day the tree
    /// legitimately changes it would be both wrong and
    /// unfalsifiable (the anti-circularity rule this file's own header
    /// states). So each entry below cites its
    /// AUTHORITY — another case in this file that hovers that exact
    /// control, or reads the hint it publishes. A name may be
    /// added here only by pointing at such a case, and that is what keeps the
    /// list a statement of intent rather than an observation.
    ///
    /// DELIBERATELY ABSENT: controls that need another state to
    /// exist (`search-clear` needs a query, `row-add:/extra` needs
    /// `showAbsent`, the export/import/LKG commands need their panel
    /// presented). Those are witnessed by their OWN cases
    /// (HLP-12, HLP-14, HLP-15); this census is the DEFAULT stage.
    const Map<String, String> kMustHaveHelp = <String, String>{
      // HLP-12's own `cases` map: the `_ToolbarButton` family,
      // bubble text compared with the ARB golden AND with the
      // control's published hint.
      'toolbar-reload': 'HLP-01, HLP-05, HLP-12 (cases map)',
      'toolbar-validate': 'HLP-05, HLP-12, HLP-16c (the top-edge control)',
      'toolbar-tools': 'HLP-12, HLP-16d (the horizontal clamp witness)',
      // HLP-06 hovers it to prove a DISABLED control keeps its help,
      // and reads `publishedHint` on it.
      'toolbar-apply': 'HLP-06, HLP-12',
      // HLP-07 / HLP-09 hover a container toggle to prove
      // the bubble floats and that a scroll takes it down.
      'row-toggle:': 'HLP-16i (the surviving §40 hint)',
      'row-toggle:/ui': 'HLP-07, HLP-09',
      // HLP-10 is the §5 descriptor-help case: the row TITLE
      // presents the descriptor description through this same path.
      'row-title:/ui/voice': 'HLP-10 (§5 descriptor help)',
      // HLP-12 addresses the `_TapArea` row-action family by this
      // exact key, and HLP-04/HLP-16b hover it too.
      'row-action-add:/tags': 'HLP-04, HLP-12, HLP-16b',
      'row-action-remove:/tags/0': 'HLP-16i (the no-anchor witness)',
      'row-action-remove:/profiles/p1': 'HLP-16e (the ABOVE branch witness)',
      // HLP-12's standalone-`_ChipBox` case hovers the status note and
      // reads its published hint.
      'status-note-loaded': 'HLP-12 (standalone chip)',
      // HLP-12's search-FIELD case: the field is its own wiring site in
      // `editor_search.dart`.
      'search-field': 'HLP-12 (the field, not the bar)',
    };

    /// Hover [control], assert the law, and require the help to be down again
    /// before the next control is measured.
    ///
    /// [atOrigin] is forwarded to the stage precondition: `true`
    /// (every existing case of this group) witnesses the law where the
    /// theatre starts at the window origin, `false` witnesses it where the
    /// theatre does not and is therefore the coordinate-conversion evidence.
    Future<void> expectLawOn(
        WidgetTester tester, _Hovers h, Finder control, String name,
        {bool atOrigin = true}) async {
      final Rect stageRect = stage(tester, atOrigin: atOrigin);
      final Rect anchorRect = tester.getRect(control);
      final Rect b = await openTipOn(tester, h, control, name);
      _expectPlacementLaw(
        control: name,
        bubble: b,
        anchor: anchorRect,
        stage: stageRect,
        margin: margin,
        gap: gap,
      );
      await h.away();
      expect(_bubbleFinder(), findsNothing,
          reason: 'the witness must hand over a closed stage: help that '
              'outlived its pointer would make the NEXT measurement '
              'ambiguous ($name)');
    }

    testWidgets('HLP-16a EVERY reachable tip of the shipped editor obeys the '
        'placement law — a census, not a sample', (tester) async {
      // The census is what makes this the anti-vacuity case HLP-01..15 were
      // not: it addresses every tip trigger the tree exposes on the stage, so
      // a build that fixed only the couple of controls a hand-picked sample
      // happened to name cannot pass.
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Rect stageRect = stage(tester);
      final List<_TipWitness> census = _tipTriggersOnStage(tester, stageRect);
      final List<String> censusNames =
          census.map((_TipWitness t) => t.name).toList();
      // THE FLOOR IS KEPT (it is the cheap smoke test),
      // but it is no longer the ONLY guard: a floor of 6
      // against a measured 30 lets a whole control family lose its
      // help without a single assertion noticing (UI6-07).
      expect(census.length, greaterThanOrEqualTo(6),
          reason: 'non-vacuity: "every tip" must address several controls of '
              'the shipped chrome, or the sweep measures an empty set '
              '($censusNames)');

      // (1) EVERY control another case of this file already proves
      //     hint-bearing must be IN the census. This is the
      //     half that a floor cannot express: it fails when
      //     a known tip disappears from the surface, when a
      //     control is un-mounted, and when
      //     `_tipTriggersOnStage`'s own stage/hit-test filter
      //     silently starts excluding a family.
      expect(censusNames, containsAll(kMustHaveHelp.keys),
          reason: 'a control this file treats as hint-bearing is missing from '
              'the census, so its placement law is no longer being '
              'witnessed. Missing: '
              '${kMustHaveHelp.keys.where((String k) => !censusNames.contains(k)).toList()} '
              '(census = $censusNames). Each expected name cites '
              'the case that establishes it — if a name is genuinely '
              'obsolete, remove it HERE with the reason, never by '
              'relaxing this assertion.');

      // (2) NO TIP ON THIS SURFACE GOES UNTESTED: the census is exactly
      //     the set of installed triggers. `_tipTriggersOnStage` skips a
      //     trigger that is off-stage, zero-sized, painted
      //     under other chrome, or whose control carries no key;
      //     every one of those is a reason the SWEEP would
      //     shrink while the TREE keeps a tip nobody placed. The
      //     equality turns "every" from a claim about a
      //     sample into a claim about the whole surface.
      //     Measured 30 == 30 on the shipped tree.
      expect(census.length, tipTriggers(tester),
          reason: 'the census addresses ${census.length} of '
              '${tipTriggers(tester)} installed tip triggers: at least one tip '
              'on this stage is NOT placement-witnessed. Either a control '
              'lost its key, or the on-stage / hit-test filter in '
              '`_tipTriggersOnStage` started rejecting a real target.');

      final List<String> witnessed = <String>[];
      for (final _TipWitness tip in census) {
        witnessed.add(tip.name);
        await expectLawOn(tester, h, tip.finder, tip.name);
      }
      // The census must cover BOTH chrome families the user reported: the
      // toolbar commands and the tree's own affordances.
      expect(witnessed.any((String n) => n.startsWith('toolbar')), isTrue,
          reason: 'no toolbar command was reachable on the stage: $witnessed');
      expect(witnessed.any((String n) => n.startsWith('row-')), isTrue,
          reason: 'no tree affordance was reachable on the stage: $witnessed');
      expect(tester.takeException(), isNull);
    });

    for (final (double w, double hh) in <(double, double)>[
      (1200, 1200),
      (500, 700),
      (360, 640),
    ]) {
      testWidgets('HLP-16b a row affordance keeps its help adjacent at '
          '${w.toInt()}x${hh.toInt()} — the viewports D1 was measured on, after '
          'the scroller moved it', (tester) async {
        // D1 was measured by the coordinator at exactly these three surfaces,
        // always Rect.fromLTRB(8.0, 8.0, ...), with the control up to 960 px
        // away. The tree is the case a scroll can invalidate: the bubble is
        // laid out against the theatre and the control is not, so
        // stale-anchor arithmetic is precisely what this sweep catches.
        await pumpEditor(tester, width: w, height: hh);
        final _Hovers h = _Hovers(tester);
        for (final String name in <String>[
          'row-action-add:/tags',
          'row-toggle:/ui',
        ]) {
          final Finder control = _key(name);
          expect(control, findsOneWidget,
              reason: 'fixture at ${w.toInt()}x${hh.toInt()}: `$name` must be '
                  'mounted, or this case measures nothing');
          await tester.ensureVisible(control);
          await tester.pump();
          await expectLawOn(tester, h, control, '$name @${w.toInt()}');
        }
        expect(tester.takeException(), isNull,
            reason: 'no layout exception with help open at '
                '${w.toInt()}x${hh.toInt()}');
      });
    }

    testWidgets('HLP-16c a control against the theatre top edge opens its help '
        'BELOW it, one gap under its own bottom edge', (tester) async {
      // `toolbar-validate` is the top-most control of the shipped chrome: its
      // own top edge sits ABOVE the `spacing.edge` inset, so the retired
      // "anchor unknown, show it at the top" fallback painted its bubble ON
      // the toolbar row the button lives in — the control the user could no
      // longer reach.
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Rect stageRect = stage(tester);
      final Finder control = _key('toolbar-validate');
      final Rect anchor = tester.getRect(control);
      expect(anchor.top - stageRect.top, lessThan(margin),
          reason: 'fixture: this is the control at the theatre top edge '
              '($anchor inside $stageRect)');

      final Rect b = await openTipOn(tester, h, control, 'toolbar-validate');
      expect(b.top - stageRect.top,
          closeTo(anchor.bottom - stageRect.top + gap, 0.01),
          reason: 'a control at the top edge takes its help UNDER it, exactly '
              'one gap below its own bottom edge: bubble $b, control $anchor, '
              'theatre $stageRect, gap $gap');
      expect(b.top, greaterThanOrEqualTo(anchor.bottom - 0.01),
          reason: 'the help may not cover the control it explains '
              '($b over $anchor)');
      expect(
          b.left - stageRect.left,
          greaterThanOrEqualTo(anchor.left - stageRect.left - 0.01),
          reason: 'and it starts at the control own left edge, not at the '
              'theatre top-left ($b vs $anchor)');
      await h.away();
      expect(tester.takeException(), isNull);
    });

    for (final double w in <double>[1200, 500, 360]) {
      testWidgets('HLP-16d a control right of centre is clamped INSIDE the '
          'theatre at ${w.toInt()} px — never snapped back to the corner',
          (tester) async {
        // The horizontal half of the law, on `toolbar-tools`: the control's
        // own left edge plus a wide hint is where a naive placement leaves the
        // stage, and the retired fallback answered by going to x = m instead.
        // Both failures are visible here — the clamp equality and the origin
        // exclusion.
        await pumpEditor(tester, width: w, height: 1200);
        final _Hovers h = _Hovers(tester);
        await expectLawOn(
            tester, h, _key('toolbar-tools'), 'toolbar-tools @${w.toInt()}');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('HLP-16e a control with no room below flips ABOVE it (the '
        'other branch of the documented rule)', (tester) async {
      // A short stage plus the row brought to the BOTTOM edge of the
      // viewport: the control's own bottom edge is then at the stage bottom,
      // so no bubble of any height fits below it while plenty fits above.
      // That makes the ABOVE branch a measured necessity rather than a code
      // path no case reaches.
      await pumpEditor(tester, width: 1200, height: 320);
      final _Hovers h = _Hovers(tester);
      const String name = 'row-action-remove:/profiles/p1';
      final Finder control = _key(name);
      expect(control, findsOneWidget,
          reason: 'fixture: the row affordance exists in the shipped tree');
      await Scrollable.ensureVisible(tester.element(control), alignment: 1.0);
      await tester.pump();
      final Rect stageRect = stage(tester);
      final Rect anchor = tester.getRect(control);
      final double aTop = anchor.top - stageRect.top;
      final double aBottom = anchor.bottom - stageRect.top;
      expect(aBottom + gap + 1, greaterThan(stageRect.height - margin),
          reason: 'precondition: this control must have NO room below it, not '
              'even for a 1 px bubble, or the ABOVE branch is never exercised '
              '($anchor in $stageRect)');
      expect(aTop - gap - 20, greaterThanOrEqualTo(margin),
          reason: 'precondition: and it must have room above '
              '($anchor in $stageRect)');

      final Rect b = await openTipOn(tester, h, control, name);
      expect(b.bottom - stageRect.top, closeTo(aTop - gap, 0.01),
          reason: 'with no room below, the help goes one gap ABOVE the '
              'control: bubble $b, control $anchor, theatre $stageRect');
      expect(b.bottom, lessThanOrEqualTo(anchor.top + 0.01),
          reason: 'and it does not cover the chip it describes ($b, $anchor)');
      expect(b.top - stageRect.top, greaterThanOrEqualTo(margin - 0.01),
          reason: 'nor does it escape the theatre at the top ($b in $stageRect)');
      await h.away();
      expect(tester.takeException(), isNull);
    });

    testWidgets('HLP-16f the law is the mechanism own and not the editor '
        'accident, and a tip whose control is gone paints NOTHING',
        (tester) async {
      // Built on the mechanism's public API, on a stage where the
      // control is deliberately NOT near the origin (it is centered), so
      // nothing about the editor chrome can be what makes the placement
      // assertions pass. A STATEFUL wrapper owns the tip here rather than a
      // second `pumpWidget` of a freshly built `Overlay`: re-pumping a new
      // theatre would leave the first one's entry mounted by the
      // old state, which is a harness fact about
      // `Overlay` and not a claim about this mechanism.
      //
      // The second half is the explicit fallback ruling of §15/ui-6: a bubble
      // with no reachable anchor is NOT painted at all. The retired
      // "show it at the top edge" fallback IS the reported symptom, so
      // the correct end state of a control that disappears under a
      // live bubble is NO `chrome-tip` anywhere.
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(
          initialEntries: <OverlayEntry>[
            OverlayEntry(
              builder: (BuildContext context) => Align(
                child: const _Ui6Subject(
                  key: ValueKey<String>('ui6-anchor-box'),
                  tip: AisetEditorStrings.hintReload,
                  child: SizedBox(width: 160, height: 20),
                ),
              ),
            ),
          ],
        ),
      ));
      await tester.pump();
      final _Hovers h = _Hovers(tester);
      final Rect stageRect = stage(tester);
      final Finder control = _key('ui6-anchor-box');
      final Rect anchor = tester.getRect(control);
      expect(anchor.left - stageRect.left, greaterThan(3 * margin),
          reason: 'fixture: this control is nowhere near the origin, so a '
              'corner-parked bubble cannot slip through ($anchor in $stageRect)');

      final Rect b = await openTipOn(tester, h, control, 'ui6-anchor-box');
      _expectPlacementLaw(
        control: 'ui6-anchor-box',
        bubble: b,
        anchor: anchor,
        stage: stageRect,
        margin: margin,
        gap: gap,
      );

      // Now destroy the CONTROL while its bubble is live: the trigger's
      // `dispose` owns the entry's teardown (R2A-L1), so the settled state
      // is no bubble at all — not a bubble stranded at (m, m).
      tester.state<_Ui6SubjectState>(control).detachTip();
      expect(control, findsOneWidget,
          reason: 'the wrapper kept painting its child and dropped only the '
              'tip trigger, so the assertion below is about a trigger that '
              'went away and not about an empty stage');
      // The theatre takes the entry down on the frame after the
      // removal is reported (`OverlayEntry.remove` defers to a post-frame
      // callback when it runs inside a build phase, overlay.dart:237), so
      // the witness settles rather than asserting a same-frame claim.
      for (var frame = 0; frame < 4 && _bubbleFinder().evaluate().isNotEmpty; frame++) {
        await tester.pump();
      }
      expect(_bubbleFinder(), findsNothing,
          reason: 'help whose control is gone must not stay painted, and '
              'above all not at the theatre origin — that fallback is the '
              'reported defect');
      expect(tester.takeException(), isNull);
    });

    testWidgets('HLP-16g the fixed placement still floats: it moves no existing '
        'rect (HLP-07 survives the anchor read)', (tester) async {
      // The guard against the fix's own most likely cost: making the delegate
      // read the theatre geometry must not turn the bubble into an in-flow box
      // (which would push content down, §2) nor let it size the theatre.
      await pumpEditor(tester);
      final _Hovers h = _Hovers(tester);
      final Map<String, Rect> before = witnessRects(tester);
      final Rect stageRect = stage(tester);
      final Rect anchor = tester.getRect(_key('toolbar-reload'));
      await h.at(_key('toolbar-reload'));
      final Rect b = tester.getRect(_bubbleFinder());
      expect(b.top - stageRect.top,
          closeTo(anchor.bottom - stageRect.top + gap, 0.01),
          reason: 'precondition: the placement under test is the fixed one '
              'and not the corner fallback ($b, $anchor)');
      expectRectsUnmoved(tester, before, 'opening help after the ui-6 fix');
      await h.away();
      expect(tester.takeException(), isNull);
    });

    // HLP-16h (round ui-6b, reviewer finding UI6-01) — THE COORDINATE-SPACE
    // WITNESS THIS SUITE LACKED.
    //
    // Every other case of this group pumps the editor straight under the
    // window, so `ensureHostBasics`'s theatre lands at
    // `topLeft == Offset.zero` and the law's stage-relative normalisation, plus
    // `_anchorRect`'s `stage.globalToLocal(anchor.localToGlobal(…))`, are both
    // silent no-ops. The reviewer measured the consequence of that blind
    // spot: DELETING the conversion leaves all 62 cases of this
    // file green, while in a real shell the bubble lands exactly one stage
    // origin away from its control — 21 px off under `AisetSettingsApp`, 200 px
    // off under an inset theatre. That is the user's own reported symptom
    // ("подсказки появляются в левом верхнем углу") re-introducible with
    // nobody noticing, which is the failure class ui-6 exists to close.
    //
    // THE LAW IS UNCHANGED HERE, AND THAT IS THE POINT: the anchor and the
    // bubble are two boxes in two coordinate systems and the
    // placement contract is about their RELATIONSHIP, so the same
    // `_expectPlacementLaw` is asserted, in stage-relative coordinates, on a
    // stage that does not start at the origin. The precondition inside
    // `stage(atOrigin: false)` is what makes this case the conversion evidence
    // rather than a duplicate of HLP-16a.
    //
    // The host shape is a bare `Padding` (a real embedded editor is
    // exactly this: chrome inside a host layout that offsets it). A host
    // `Navigator` is deliberately NOT used as the witness here:
    // `ensureHostBasics` installs the library's own theatre INSIDE its
    // child (`chrome_presentation.dart`, `AisetOverlayHost`), so a route
    // stack above the editor adds a SECOND theatre rather than moving
    // the one the tip is inserted into. That is why
    // `stage()` asserts exactly one `Overlay`: a host shape that
    // introduces a second theatre fails LOUDLY there instead of
    // silently witnessing an ambiguous stage.
    testWidgets('HLP-16h a stage that does NOT start at the window origin '
        'still places help at its control — the global↔stage conversion of '
        '_anchorRect is witnessed, not assumed (UI6-01)', (tester) async {
      // An asymmetric inset: a symmetric one would leave a
      // horizontal-only or vertical-only error able to hide in one
      // axis, and 200/150 is the reviewer's own measured shape.
      const EdgeInsets hostInset = EdgeInsets.fromLTRB(200, 150, 200, 150);
      await pumpEditor(tester, width: 1200, height: 1200, inset: hostInset);
      final Rect stageRect = stage(tester, atOrigin: false);
      expect(stageRect.width, lessThan(1200),
          reason: 'precondition: the inset really shrank the stage, or this '
              'case silently degenerated back to an origin-filling '
              'theatre ($stageRect)');
      expect(stageRect.topLeft, hostInset.topLeft,
          reason: 'the stage is where the HOST put it: the placement '
              'law must still hold inside it ($stageRect)');

      final _Hovers h = _Hovers(tester);
      // Three controls, chosen for the three ways the conversion can fail on
      // an inset stage: the top edge of the chrome (an un-converted y lands
      // the bubble in the middle of the tree instead of under the
      // toolbar), a right-of-centre control (the horizontal clamp half), and a
      // tree affordance (a control the scroller can move).
      for (final String name in <String>[
        'toolbar-validate',
        'toolbar-tools',
        'row-action-add:/tags',
      ]) {
        final Finder control = _key(name);
        expect(control, findsOneWidget,
            reason: 'fixture: `$name` must exist, or this case measures '
                'nothing');
        if (name.startsWith('row-')) {
          await tester.ensureVisible(control);
          await tester.pump();
        }
        final Rect anchor = tester.getRect(control);
        expect(anchor.left, greaterThanOrEqualTo(stageRect.left),
            reason: 'fixture: `$name` is inside the inset stage horizontally, so '
                'the measured mismatch below is the placement and not '
                'a control off the stage ($anchor in $stageRect)');
        expect(anchor.right, lessThanOrEqualTo(stageRect.right),
            reason: '…and likewise on its right edge ($anchor in $stageRect)');
        await expectLawOn(tester, h, control, '$name (inset stage)',
            atOrigin: false);
      }
      expect(tester.takeException(), isNull,
          reason: 'no layout exception placing help on an inset stage');
    });

    // HLP-16i (round ui-6b, reviewer finding UI6-02) — THE PRODUCTION-ROUTE
    // WITNESS FOR "NO ANCHOR, NO BUBBLE".
    //
    // WHY HLP-16f IS NOT THIS WITNESS, AND WHY THE DISTINCTION MATTERS.
    // 16f drops the trigger through `detachTip()`, a
    // method that exists only in this test file's own `_Ui6Subject`
    // (grep `detachTip` in `lib/`: ZERO hits). Dropping the
    // WRAPPER takes the entry down through the trigger's `dispose`, so
    // 16f is honestly a "trigger disposal tears the surface
    // down" case — it never reaches the `anchorRect == null`
    // branch inside the entry's layout callback, because the
    // entry is gone before that callback runs again. The reviewer
    // measured the consequence: instrumented, the branch had
    // ZERO hits across all cases, and BOTH the `throw` mutation (M-B) and
    // the reinstated corner fallback (M-C) left the suite green. An
    // unreachable branch is a comment, not behaviour.
    //
    // THE PRODUCTION ROUTE (measured, not assumed). The branch
    // needs the entry STILL MOUNTED while its anchor becomes
    // unreachable, and the two obvious ways to lose a control are
    // both already pinned as DISMISSALS by HLP-09: a tap anywhere
    // (`_onPointer` takes every open bubble down) and a scroll
    // (`_handleScrollChanged`). So the route must remove the
    // control with NEITHER. It does: hover a row's structural
    // affordance, then call the public view command
    // `AisetEditorController.collapseAll()` — the very command the `⊟`
    // quick button and the `Tools…` entry run (round ui-3), with the
    // pointer still held on the chip. The row unmounts under the hover,
    // its `RenderBox` detaches, the entry is still in the
    // theatre, and the next theatre pass runs the
    // callback against an anchor that no longer exists.
    //
    // THE SAMPLE POINT IS THE WHOLE CASE, and this is the
    // finding the reviewer's M-C survival was hiding. Both builds reach
    // the same settled state, for a framework reason stated by the SDK
    // source itself: `OverlayEntry.remove()` inside a build
    // phase defers the theatre rebuild to a post-frame callback
    // (overlay.dart:237). So measuring after `pumpAndSettle`
    // — or after any second pump — finds no `chrome-tip`
    // in EITHER build and M-C survives, exactly as the reviewer
    // measured. Measured at the FIRST pump after the command,
    // the two builds differ, and they differ every run:
    //
    //   * shipped: the branch returns `SizedBox.shrink()`, so
    //     the frame that still hosts the entry paints NO
    //     `chrome-tip` key at all → 0 nodes;
    //   * M-C: the branch is dead and the fallback anchors to
    //     `Rect.fromLTWH(0, 0, box.width, 0)`, so that frame paints the
    //     bubble AT THE THEATRE'S TOP-LEFT CORNER → 1 node, measured
    //     `Rect.fromLTRB(8.0, 8.0, 330.0, 28.0)`, i.e. `x = y = spacing.edge`.
    //
    // That corner rect IS the user's reported defect, re-painted for
    // exactly one frame. So the assertion below is deliberately
    // a FIRST-FRAME assertion and must not be "tidied" into a settle: the
    // settle version witnesses nothing, which is how the branch stayed
    // unpinned through a whole round.
    //
    // THE §40 HALF, STATED HONESTLY. The brief's shape
    // ("the control's own `Semantics` label is still published")
    // cannot hold for the HOVERED control, and the reason is
    // structural rather than incidental: the branch fires precisely
    // because that control is gone (`!anchor.attached`), so it has
    // no label left to publish. What §40/SPEC.md:1132-1135 actually
    // requires is the hint on the hover/long-press channel AND on the
    // accessibility channel, and the degradation this ruling chooses keeps
    // the accessible half for every control that is still
    // there. That is what is asserted: the surviving tree
    // still publishes its hints (measured 11 published labels after
    // the collapse, the root row's own toggle among them), so losing the
    // transient surface costs a sighted user a floating line and costs an
    // assistive-tech user nothing at all.
    testWidgets('HLP-16i a control that vanishes under a held hover paints '
        'NO bubble — the no-anchor branch reached through the production '
        'route, witnessed on the frame that still mounts the entry '
        '(UI6-02)', (tester) async {
      final handle = tester.ensureSemantics();
      final AisetEditorController controller =
          await pumpEditor(tester, width: 1200, height: 1200);
      final _Hovers h = _Hovers(tester);

      // A child affordance, so collapsing its container
      // really does remove THE hovered control and not merely move it.
      const String hovered = 'row-action-remove:/tags/0';
      final Finder chip = _key(hovered);
      expect(chip, findsOneWidget,
          reason: 'fixture: `$hovered` must be mounted to be hovered');
      await h.at(chip);
      expect(_bubbleFinder(), findsOneWidget,
          reason: 'precondition: help IS open on the held pointer, or the '
              'assertions below are about a bubble that never existed');
      final Rect cornerCheckStage = stage(tester);

      // The production command, with the pointer held and
      // nothing else touched: no tap (HLP-09 would dismiss),
      // no scroll (HLP-09 would dismiss), no test-only backdoor.
      // `pumpEditor`'s own controller, i.e. the one the
      // pumped `AisetEditor` was built with — this is the public view
      // command the `⊟` quick button and the `Tools…` entry run.
      controller.collapseAll();
      await tester.pump();

      // -- THE DISCRIMINATING SAMPLE: this same frame, in
      // the retired-fallback build, paints the bubble at the
      // theatre's top-left corner. --
      expect(_bubbleFinder(), findsNothing,
          reason: 'NO ANCHOR, NO BUBBLE: on the frame whose entry is still '
              'mounted, a help surface whose control has just been '
              'removed from the tree must paint NOTHING. A '
              '`chrome-tip` here is the retired corner fallback '
              '(UI6-02/M-C) — the defect the user reported as '
              'help "appearing in the top-left corner, which makes some '
              'elements impossible to use". Stage $cornerCheckStage.');

      // And it stays down: the entry is torn out by the trigger's
      // `dispose` on the following frames, so a bubble that
      // outlived its control by TWO frames is also a failure.
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump();
        expect(_bubbleFinder(), findsNothing,
            reason: 'the dropped anchor may not re-paint help on a later frame '
                '(pump #${frame + 2})');
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(_bubbleFinder(), findsNothing,
          reason: 'nor after the exit grace elapses');

      // §40's accessible half survives on every control that is still
      // there — the reason dropping the transient surface is the CORRECT
      // degradation rather than a loss of function.
      expect(publishedHint(tester, 'row-toggle:'), isNotEmpty,
          reason: 'the root row survives the collapse and still publishes its '
              'own hint as its accessible name');
      expect(announcedTexts(tester), isNotEmpty,
          reason: 'non-vacuity: the hint census must still measure '
              'something after the collapse');
      expect(mentions(tester, AisetEditorStrings.hintReload), 1,
          reason: 'a toolbar command keeps exactly one published hint with the '
              'transient surface gone: §40 needs both channels and '
              'the accessible one is the half this ruling preserves');

      expect(tester.takeException(), isNull,
          reason: 'losing the anchor is a silent degradation, never a throw '
              '(M-B): no branch body may fail a held hover');
      handle.dispose();
    });

    // HLP-16j / HLP-16k (round ui-6b, reviewer finding UI6-06) —
    // the two `_y` branches the suite did not own, on a stage small enough
    // to force them.
    //
    // WHAT THE REVIEWER SAID AND WHAT MEASUREMENT SHOWS, so
    // nobody re-derives this twice. Instrumenting every `_y` call in this
    // file and mutating each branch separately gives:
    //
    //   * ABOVE-ONLY is NOT uncovered. HLP-16e really does
    //     reach it (instrumented: `ABOVE-ONLY clamp=none aTop=276.0
    //     aBottom=320.0 h=20.0 H=320.0`), and the decisive proof is a
    //     mutation, not a count: forcing `_y` to always place
    //     BELOW kills EXACTLY HLP-16e (`+63 -1`) and nothing
    //     else. So 16e DOES discriminate the direction it is named
    //     for, and no new above-only case is added here — it would
    //     duplicate a witness that is already load-bearing.
    //   * NEITHER-SIDE is uncovered, as reported. No case reaches
    //     it (0 hits instrumented), and replacing the three clamps with
    //     the naive `return margin` answer survives ALL
    //     64 cases. The clamp path — "a hint too tall for BOTH
    //     sides still shows as much of itself as the box allows
    //     and never a negative top" — is therefore
    //     completely unowned. HLP-16k takes it.
    //   * THE BOTH-FIT TIE is reached 64 times but never
    //     PINNED AS A TIE. Every case routes through
    //     `_expectPlacementLaw`, whose vertical branch asks
    //     `fitsBelow` FIRST: when both sides fit it asserts the
    //     below answer without ever recording that ABOVE was also
    //     available. So "the tie goes below" is implied, never
    //     stated, and a build that sent a both-fit bubble above would be
    //     caught only by accident of which controls happen to
    //     sit where. HLP-16j pins it directly, with the
    //     both-fit precondition written as an assertion.
    //
    // THE STAGE IS HAND-BUILT ON PURPOSE, and this is the
    // mechanism's own surface rather than the editor's: the theatre takes
    // `constraints.biggest`, so a SHORT window gives a short stage, and a
    // 60 px editor cannot mount the chrome at all. The idiom is
    // HLP-16f's (a `_Ui6Subject` in an `Align` inside an
    // `Overlay`), reused here with the geometry chosen so that
    // each branch is FORCED. Every bound below is computed from
    // the MEASURED boxes, so the case states the law in the same
    // quantities `_y` uses instead of hard-coding a pixel layout.
    Future<(Rect, Rect, Rect)> openOnStage(
      WidgetTester tester, {
      required double stageHeight,
      required Size control,
      String keyName = 'ui6-stage-box',
    }) async {
      tester.view.physicalSize = Size(400, stageHeight);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(
          initialEntries: <OverlayEntry>[
            OverlayEntry(
              builder: (BuildContext context) => Align(
                child: _Ui6Subject(
                  key: ValueKey<String>(keyName),
                  tip: AisetEditorStrings.hintReload,
                  child: SizedBox(width: control.width, height: control.height),
                ),
              ),
            ),
          ],
        ),
      ));
      await tester.pump();
      final _Hovers h = _Hovers(tester);
      // `stage()` keeps its own guard here: exactly ONE
      // theatre, or "the stage" this law is measured against would be a
      // coin flip. The hand-built Overlay is the root of this
      // tree, so the stage is at the window origin — the case
      // is about the VERTICAL branches, not about the coordinate
      // conversion HLP-16h owns.
      final Rect stageRect = stage(tester);
      final Rect anchor = tester.getRect(_key(keyName));
      final Rect b = await openTipOn(tester, h, _key(keyName), keyName);
      return (stageRect, anchor, b);
    }

    testWidgets('HLP-16j a control with room on BOTH sides '
        'takes its help BELOW — the tie is a ruled branch, not an '
        'accident (UI6-06)', (tester) async {
      final (Rect stageRect, Rect a, Rect b) =
          await openOnStage(tester, stageHeight: 240, control: const Size(120, 20));
      final double aTop = a.top - stageRect.top;
      final double aBottom = a.bottom - stageRect.top;
      final double bTop = b.top - stageRect.top;

      // THE PRECONDITION THAT MAKES THIS A TIE WITNESS: both
      // answers must be legal, or the case is just another
      // below-fit measurement like the 64 that already exist.
      expect(aBottom + gap + b.height, lessThanOrEqualTo(stageRect.height - margin),
          reason: 'precondition: the bubble MUST fit below the control, '
              'or there is no tie to decide ($a in $stageRect, bubble $b)');
      expect(aTop - gap - b.height, greaterThanOrEqualTo(margin),
          reason: 'precondition: and it MUST also fit ABOVE — this case is '
              'about the branch where both are available '
              '(aTop $aTop, height ${b.height}, inset $margin)');

      // THE RULE ITSELF: the tie goes below, one gap under the
      // control's own bottom edge.
      expect(bTop, closeTo(aBottom + gap, 0.01),
          reason: 'with room on neither side lacking, the documented '
              'tie goes BELOW: "the line the help describes is '
              'then above the help, which is the reading order a '
              'caption wants". Measured bubble top '
              '${bTop.toStringAsFixed(2)} against control bottom '
              '${aBottom.toStringAsFixed(2)} + $gap. A bubble at '
              '${(aTop - gap - b.height).toStringAsFixed(2)} here means the '
              'tie preference flipped.');
      expect(b.bottom - stageRect.top, lessThanOrEqualTo(stageRect.height - margin + 0.01),
          reason: 'and the below answer stays inside the theatre ($b)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('HLP-16k a hint that fits on NEITHER side is clamped inside '
        'the theatre and never given a negative top (UI6-06)', (tester) async {
      final (Rect stageRect, Rect a, Rect b) =
          await openOnStage(tester, stageHeight: 40, control: const Size(120, 20));
      final double aTop = a.top - stageRect.top;
      final double aBottom = a.bottom - stageRect.top;
      final double bTop = b.top - stageRect.top;

      // THE PRECONDITION: neither side can host the bubble. Without
      // this the case would silently degrade into HLP-16j.
      expect(aBottom + gap + b.height,
          greaterThan(stageRect.height - margin),
          reason: 'precondition: the bubble must NOT fit below '
              '(aBottom $aBottom + $gap + ${b.height} vs stage '
              '${stageRect.height} − $margin), or the clamp branch is not '
              'the one under test');
      expect(aTop - gap - b.height, lessThan(margin),
          reason: 'precondition: and it must NOT fit above either '
              '(aTop $aTop − $gap − ${b.height} vs $margin) — this is the '
              'NEITHER-SIDE branch, reached 0 times before '
              'this case existed');

      // THE BUBBLE IS STILL SHOWN (§15: "shows as much of itself as
      // the box allows") and it is still INSIDE the stage.
      expect(b.height, greaterThan(0),
          reason: 'a hint that fits nowhere is still a hint: the surface '
              'must paint, not vanish ($b)');
      expect(bTop, greaterThanOrEqualTo(-0.01),
          reason: 'NEVER a negative top: the retired fallback\'s sin was '
              'parking help at the theatre origin, and an '
              'unclamped negative y pushes the bubble off the stage '
              'through the top edge ($b in $stageRect)');
      expect(b.bottom - stageRect.top,
          lessThanOrEqualTo(stageRect.height + 0.01),
          reason: '…nor off the bottom: the clamped answer keeps the whole '
              'bubble on the stage ($b, stage height '
              '${stageRect.height})');

      // THE CLAMP'S OWN CONTRACT: the bottom edge is pulled in
      // to exactly one `spacing.edge` inset. This is the line the
      // `return margin` mutation breaks (it leaves the bubble hanging past
      // the stage's own lower inset instead of clamping it).
      expect(stageRect.height - margin - b.height, greaterThan(margin),
          reason: 'precondition: the stage must leave the clamp real room '
              '(maxTop > margin), or `_y` takes its zero-fallback sub-branch '
              'and this assertion measures a different path');
      expect(bTop, closeTo(stageRect.height - margin - b.height, 0.01),
          reason: 'the neither-side answer is the BOTTOM clamp: '
              'stage − inset − bubble height, so the hint sits as low as '
              'the theatre allows while keeping one `spacing.edge` '
              '($margin) clear. Measured top ${bTop.toStringAsFixed(2)} '
              'against ${(stageRect.height - margin - b.height).toStringAsFixed(2)} '
              '($b, $stageRect).');
      expect(tester.takeException(), isNull);
    });

    // HLP-16l (round ui-6b, reviewer finding UI6-08 residual) —
    // THE D1 × D2 CELL NEITHER SUITE OWNED.
    //
    // The two sweeps stop short of each other: CHIP-04's
    // cluster grid bottomed out at 240 px, while HLP-13's
    // tip grid reaches 180 px but hovers `toolbar-reload`, a control with
    // NO cluster. So "a cluster-bearing row, its help
    // open, on a surface narrower than either suite tests"
    // was verified by neither, and it is the one shape where
    // the two fixes could interact: D2 moved the chips INTO the
    // first-line flow, and D1 made the bubble anchor to a control
    // inside that flow.
    //
    // MEASURED BEFORE WRITING, so the cell is not
    // faked: at 180 and 200 px, at every scalar 1×/2×/4×,
    // `row-action-add:/tags` really is on the stage after
    // `ensureVisible`, a hover really does open the bubble, and
    // the bubble really is inside the theatre (e.g. at 180 px /
    // 4×: cluster `[64,555-164,645]`, bubble `[10,651-172,1192]`,
    // stage 180×1200). 0 layout or paint exceptions in
    // every cell.
    //
    // ONE HONEST TRAP THE PROBE FOUND, and why this case
    // hovers a CHIP rather than the cluster box: on a row whose
    // cluster WRAPS to two runs (e.g. `/profiles/p1`,
    // remove + rename, box 86×90 at 180 px), the box's
    // CENTRE falls in the `runSpacing` gap between the two
    // runs. A hover there hits the ROW, not an
    // affordance, so no tip opens and a `findsOneWidget`
    // would either fail or be quietly relaxed. The
    // per-chip key is the control the §40 hint is
    // actually attached to, so it is what gets
    // hovered. A sweep that addressed the cluster box
    // would have reported this cell as "help does not open here",
    // which is a harness artifact and not a product fact.
    for (final double w in <double>[180, 200]) {
      for (final double scale in <double>[1.0, 2.0, 4.0]) {
        testWidgets('HLP-16l a cluster row’s help obeys the placement law at '
            '${w.toInt()} px / $scale× — the cell between CHIP-04’s floor '
            'and HLP-13’s tip sweep (UI6-08 residual)', (tester) async {
          await pumpEditor(tester, width: w, height: 1200, scale: scale);
          final _Hovers h = _Hovers(tester);
          final Rect stageRect = stage(tester);
          expect(stageRect.width, closeTo(w, 0.01),
              reason: 'precondition: the theatre really is the narrow surface '
                  'this cell is about ($stageRect)');

          // A container row's `add` affordance: a cluster part,
          // and a per-chip key so the hover lands ON the
          // control rather than in a wrap gap.
          const String name = 'row-action-add:/tags';
          final Finder control = _key(name);
          expect(control, findsOneWidget,
              reason: 'fixture: `$name` must exist at ${w.toInt()} px / $scale×, '
                  'or this cell measures nothing');
          final Size hit = tester.getSize(control);
          expect(hit.width, greaterThanOrEqualTo(44),
              reason: 'precondition (§40 condition 3, T-124): the affordance keeps '
                  'its 44 px hit box at ${w.toInt()} px / $scale×, '
                  'measured $hit');
          expect(hit.height, greaterThanOrEqualTo(44),
              reason: '…in both axes, measured $hit');

          await Scrollable.ensureVisible(tester.element(control),
              alignment: 0.5);
          await tester.pump();
          final Rect anchor = tester.getRect(control);
          // The hover must be a REAL hover: a control the
          // narrow chrome pushed off the stage would make the
          // "no bubble" outcome a harness fact (memory item 13).
          expect(anchor.top, greaterThanOrEqualTo(stageRect.top),
              reason: 'precondition: `$name` is on the stage after '
                  'ensureVisible ($anchor in $stageRect)');
          expect(anchor.bottom, lessThanOrEqualTo(stageRect.bottom),
              reason: '…fully, not straddling the fold ($anchor in $stageRect)');

          final Rect b = await openTipOn(tester, h, control, '$name @${w.toInt()}');
          _expectPlacementLaw(
            control: '$name @${w.toInt()} px/$scale×',
            bubble: b,
            anchor: anchor,
            stage: stageRect,
            margin: margin,
            gap: gap,
          );
          // The dropped-hint symptom, restated for this
          // cell: help must not be the thing covering
          // the row on an already-cramped surface.
          expect(b.top >= anchor.bottom - 0.01 || b.bottom <= anchor.top + 0.01,
              isTrue,
              reason: 'the bubble must not sit on the cluster it describes '
                  '($b over $anchor at ${w.toInt()} px / $scale×)');
          await h.away();
          expect(_bubbleFinder(), findsNothing,
              reason: 'the witness hands over a closed stage between '
                  'cells (${w.toInt()} px / $scale×)');
          expect(tester.takeException(), isNull,
              reason: 'no layout or paint exception placing a cluster row’s '
                  'help at ${w.toInt()} px / $scale×');
        });
      }
    }
  });
}

/// One reachable tip of the shipped tree for the HLP-16 census.
typedef _TipWitness = ({String name, Finder finder});

/// Every tip trigger of the built tree whose own box is on
/// [stage] AND actually answers the pointer there.
///
/// The trigger IS the control's box: `AisetChromeTip.attach` wraps the
/// control in a `MouseRegion` and a `GestureDetector`, both
/// `RenderProxyBox`es that pass their child's size through unchanged, so
/// measuring the trigger measures the anchor the placement law is stated
/// against, and hovering its centre is a real hover on the control.
///
/// [name] is the first `ValueKey<String>` below the trigger — the stable key
/// of the control itself (`_TapArea` puts it on the hit box,
/// `_ToolbarButton`/`_FlatButton`/`_ChipBox` on their `Semantics` node), which
/// is the same name every other case in this file addresses.
///
/// The hit-test filter is not decoration: a control the shipped
/// tree paints UNDER other chrome would silently produce a case
/// about "no bubble", and the census is exactly the place
/// where one vacuous entry could hide the defect.
List<_TipWitness> _tipTriggersOnStage(WidgetTester tester, Rect stage) {
  final List<_TipWitness> out = <_TipWitness>[];
  final Set<String> seen = <String>{};
  for (final Element el in find
      .byWidgetPredicate(
          (Widget w) => w is GestureDetector && w.onLongPress != null)
      .evaluate()) {
    final Finder trigger = find.byWidget(el.widget);
    final Rect box = tester.getRect(trigger);
    if (box.isEmpty ||
        box.left < stage.left ||
        box.right > stage.right ||
        box.top < stage.top ||
        box.bottom > stage.bottom) {
      continue; // not on the stage: a hover there is not a real hover.
    }
    final Object? target = el.renderObject;
    final HitTestResult hit = tester.hitTestOnBinding(box.center);
    if (!hit.path.any((HitTestEntry e) => identical(e.target, target))) {
      continue; // painted under something else.
    }
    final String? key = _firstKeyBelow(el);
    if (key == null || !seen.add(key)) continue;
    out.add((name: key, finder: trigger));
  }
  return out;
}

/// The first non-empty `ValueKey<String>` in [root]'s own subtree,
/// depth-first in paint order — the control's stable key.
String? _firstKeyBelow(Element root) {
  String? found;
  void down(Element e) {
    if (found != null) return;
    final Object? key = e.widget.key;
    if (key is ValueKey<String> && key.value.isNotEmpty) {
      found = key.value;
      return;
    }
    e.visitChildren(down);
  }

  root.visitChildren(down);
  return found;
}

/// The HLP-16 placement law for one measured triple, stated in the
/// theatre's coordinate space.
///
/// [margin] is `spacing.edge` (the inset the bubble is clamped inside) and
/// [gap] `spacing.chipGap` (the distance it keeps from the control). The
/// caller reads both from the shipped tokens, so a re-scaled theme
/// moves the law with the paint instead of failing a hard-coded pixel.
void _expectPlacementLaw({
  required String control,
  required Rect bubble,
  required Rect anchor,
  required Rect stage,
  required double margin,
  required double gap,
}) {
  final double aTop = anchor.top - stage.top;
  final double aBottom = anchor.bottom - stage.top;
  final double aLeft = anchor.left - stage.left;
  final double bTop = bubble.top - stage.top;
  final double bLeft = bubble.left - stage.left;
  final bool fitsBelow = aBottom + gap + bubble.height <= stage.height - margin;
  final bool fitsAbove = aTop - gap - bubble.height >= margin;
  final String where = '$control: bubble $bubble, control $anchor, '
      'theatre $stage (gap $gap, inset $margin)';

  // THE ORIGIN IS NOT A LEGAL ANSWER — the one-line witness for ui-6/D1.
  if (aTop > 3 * margin) {
    expect(bTop, greaterThan(margin),
        reason: 'THE ui-6/D1 DEFECT: the help is parked at the theatre '
            'top-left while its control sits ${aTop.toStringAsFixed(1)} px '
            'below the top edge. $where');
  }

  // -- vertical --
  if (fitsBelow) {
    expect(bTop, closeTo(aBottom + gap, 0.01),
        reason: 'with room below, the help sits one gap UNDER its '
            'control. $where');
  } else if (fitsAbove) {
    expect(bTop + bubble.height, closeTo(aTop - gap, 0.01),
        reason: 'with no room below, the help sits one gap ABOVE its '
            'control. $where');
  } else {
    expect(bTop, greaterThanOrEqualTo(margin - 0.01),
        reason: 'a control with room on neither side still keeps the theatre '
            'inset. $where');
    expect(
        bTop + bubble.height, lessThanOrEqualTo(stage.height - margin + 0.01),
        reason: '…and does not escape the bottom. $where');
  }
  // Help must never sit on top of the control it explains.
  expect(bTop >= aBottom - 0.01 || bTop + bubble.height <= aTop + 0.01, isTrue,
      reason: 'the bubble must not overlap its own control — help that covers '
          'the element makes it unusable, which is the reported '
          'symptom. $where');

  // -- horizontal --
  final double maxLeft = stage.width - margin - bubble.width;
  if (maxLeft >= margin) {
    final double expected =
        aLeft < margin ? margin : (aLeft > maxLeft ? maxLeft : aLeft);
    expect(bLeft, closeTo(expected, 0.01),
        reason: 'the help is tied to the control own left edge, clamped into '
            'the theatre. $where');
  }
  expect(bLeft, greaterThanOrEqualTo(-0.01),
      reason: 'nothing hangs off the theatre left edge. $where');
  expect(bubble.right - stage.right, lessThanOrEqualTo(0.01),
      reason: '…nor past its right edge. $where');
}

/// The last-known-good-capable adapter of the HLP-15 cases.
///
/// `AisetMemoryStorage` declares `loadLkg: false`, and the core
/// answers `unavailable` BEFORE consulting any seam when the
/// adapter makes no such promise — so the `recovered` and
/// `storageError` states cannot be reached through the shared
/// fixture. This wrapper delegates EVERY call to a
/// real memory store and changes only that flag, adding
/// no behaviour of its own (it keeps no slots: it is only the mount
/// the host seam is read through). The shape is
/// `editor_ui5_lkg_test.dart`'s `_LkgStorage`, reduced to what these two
/// cases need — none of the counters, because a tip
/// case never asks how often the store was read.
final class _TipLkgStorage implements AisetStorage {
  _TipLkgStorage(this.inner);

  /// The real store every call goes to.
  final AisetMemoryStorage inner;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: true,
        history: false,
        // The one difference from the delegate, and the
        // reason this class exists.
        loadLkg: true,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'tip test wrapper: a host seam is wired; the wrapper itself '
            'keeps no slots',
      );

  @override
  Future<AisetStoredDocument> read() => inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      inner
          .compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      inner.createIfAbsent(sourceText);
}

/// The HLP-16f witness subject: a control whose §40 tip wrapper can be
/// dropped while the theatre and the control itself stay
/// mounted.
///
/// A `StatefulWidget` owns the switch because the property under test is
/// "the control is gone", and that must happen to a live
/// trigger, not by rebuilding a whole new `Overlay` (whose entry list the
/// old state would still hold).
class _Ui6Subject extends StatefulWidget {
  const _Ui6Subject({super.key, required this.tip, required this.child});

  /// The hint the tip presents, and the label the control publishes.
  final String tip;

  /// The control's own box.
  final Widget child;

  @override
  State<_Ui6Subject> createState() => _Ui6SubjectState();
}

class _Ui6SubjectState extends State<_Ui6Subject> {
  bool _attached = true;

  /// Detach the help trigger, leaving the child exactly where it was.
  void detachTip() => setState(() => _attached = false);

  @override
  Widget build(BuildContext context) => _attached
      ? AisetChromeTip.attach(context, tip: widget.tip, child: widget.child)
      : widget.child;
}
