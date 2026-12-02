import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// `proposal_1.md` VISUAL row 2a adversarial edges: the cap BOUNDARY,
// the no-title fallback, many sections, and the narrow-surface
// layout health of the `Center + ConstrainedBox + SizedBox` wrapper.
//
// The shipped `editor_form_layout_test.dart` measures at 1280
// (desktop) and 360 (narrow). It never measures AT the cap
// or one pixel past it, so an off-by-one in the
// constraint (`maxWidth: 840` vs a `width:
// 840` fixed box, or a cap applied to the wrong node)
// would pass the whole shipped suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const double kCap = 840;

  // A descriptor with MANY top-level containers, each with a
  // title, plus two without any title at all (the
  // `_resolvedTitle` fallback path).
  const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-p1-TB-row2a-cap",
  config_version: "1",
  root: {
    type: "object",
    children: {
      player: { type: "object", title: "Player", children: { volume: { type: "int", title: "Volume", default: 0, minimum: 0, maximum: 10 } } },
      profile: { type: "object", title: "Profile", children: { name: { type: "string", title: "Name" } } },
      appearance: { type: "object", title: "Appearance", children: { theme: { type: "string", title: "Theme" } } },
      audio: { type: "object", title: "Audio", children: { a: { type: "int", default: 0 } } },
      video: { type: "object", title: "Video", children: { v: { type: "int", default: 0 } } },
      network: { type: "object", title: "Network", children: { n: { type: "int", default: 0 } } },
      security: { type: "object", title: "Security", children: { s: { type: "int", default: 0 } } },
      sync: { type: "object", title: "Sync", children: { y: { type: "int", default: 0 } } },
      labs: { type: "object", title: "Labs", children: { l: { type: "int", default: 0 } } },
      advanced: { type: "object", title: "Advanced", children: { g: { type: "int", default: 0 } } },
      telemetry: { type: "object", title: "Telemetry", children: { t: { type: "int", default: 0 } } },
      storage: { type: "object", title: "Storage", children: { r: { type: "int", default: 0 } } },
      untitled_container: { type: "object", children: { u: { type: "int", default: 0 } } },
      bare_container: { type: "object", children: { b: { type: "int", default: 0 } } },
    },
  }
}
''';

  const String kDocument = '''
{
  player: { volume: 4 },
  profile: { name: "amy" },
  appearance: { theme: "dark" },
  audio: { a: 0 }, video: { v: 0 }, network: { n: 0 }, security: { s: 0 },
  sync: { y: 0 }, labs: { l: 0 }, advanced: { g: 0 }, telemetry: { t: 0 },
  storage: { r: 0 },
  untitled_container: { u: 0 },
  bare_container: { b: 0 },
}
''';

  const List<String> kSectionOrder = [
    '/player', '/profile', '/appearance', '/audio', '/video', '/network',
    '/security', '/sync', '/labs', '/advanced', '/telemetry', '/storage',
    '/untitled_container', '/bare_container',
  ];

  Future<AisetEditorController> openController() async {
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kDocument)),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: kDescriptor,
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError('bootstrap failed: ${result.outcome.label}');
    }
    return AisetEditorController.fromBootstrap(session);
  }

  Future<AisetEditorController> pumpEditor(WidgetTester tester,
      {required double width, double height = 9000}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
    return controller;
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Rect rect(WidgetTester tester, String keyName) =>
      tester.getRect(key(keyName));

  group('TB-T4 the width cap boundary', () {
    testWidgets('at EXACTLY the cap width the form fills the surface '
        'flush (no margins): the cap is a maximum that '
        'binds only ABOVE it', (tester) async {
      await pumpEditor(tester, width: kCap);
      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(kCap, 0.01),
          reason: 'at 840 the form is exactly 840 wide');
      expect(tree.left, closeTo(0, 0.01),
          reason: 'a maximum constraint at its own bound leaves no '
              'centering margin — if the wrapper forced a fixed '
              '840 width this test is where the two shapes '
              'diverge');
      expect(tree.right, closeTo(kCap, 0.01));
      expect(tester.takeException(), isNull,
          reason: 'the boundary width must not overflow');
    });

    testWidgets('one pixel past the cap the form stops at the cap and '
        'gains equal centering margins', (tester) async {
      await pumpEditor(tester, width: kCap + 1);
      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(kCap, 0.01),
          reason: 'the cap binds at 841 too');
      expect(tree.left, closeTo(0.5, 0.01),
          reason: 'the centering is symmetric: (841 - 840) / 2');
      expect(tree.right, closeTo(kCap + 0.5, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 360 the Center + ConstrainedBox + SizedBox wrapper '
        'introduces no layout overflow and no negative width',
        (tester) async {
      await pumpEditor(tester, width: 360, height: 4000);
      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(360, 0.01),
          reason: 'a narrow surface still gets the whole viewport');
      expect(tester.takeException(), isNull,
          reason: 'the row-2 wrapper must not create a RenderFlex '
              'overflow on the compact screen row 2 asks for');

      // The heading + columnar form survive the narrow
      // surface: `Center` must not force a min width.
      expect(key('section-heading:/player'), findsOneWidget);
      expect(key('node-row:/player/volume'), findsOneWidget);
    });

    testWidgets('a SHORT surface at the cap width still '
        'scrolls and keeps every heading inside the capped box',
        (tester) async {
      await pumpEditor(tester, width: 1024, height: 480);
      final tree = rect(tester, 'aiset-editor-tree');
      expect(tree.width, closeTo(kCap, 0.01));
      for (final path in kSectionOrder) {
        final heading = key('section-heading:$path');
        expect(heading, findsOneWidget, reason: '$path heading renders');
        final box = tester.getRect(heading);
        expect(box.left, greaterThanOrEqualTo(tree.left - 0.01),
            reason: '$path heading stays inside the capped form');
        expect(box.right, lessThanOrEqualTo(tree.right + 0.01),
            reason: 'nothing escapes the width cap, so a wide '
                'divider cannot reappear (row 2\'s measured defect)');
      }
    });
  });

  group('TB-T4b section headings: many sections and the no-title fallback',
      () {
    testWidgets('14 top-level containers render EXACTLY 14 headings, in '
        'declaration order, each above its own first row', (tester) async {
      await pumpEditor(tester, width: 1280);

      final headings = find.byWidgetPredicate((w) =>
          w is Semantics &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('section-heading:'));
      final paths = headings
          .evaluate()
          .map((e) => ((e.widget as Semantics).key! as ValueKey<String>).value)
          .toList();
      expect(paths, hasLength(kSectionOrder.length),
          reason: 'one heading per container, no duplicates: $paths');
      for (var i = 0; i < kSectionOrder.length; i++) {
        expect(paths[i], 'section-heading:${kSectionOrder[i]}',
            reason: 'heading $i is ${kSectionOrder[i]} (the container order)');
      }
      // Each heading sits above its own row and below the previous
      // section's last row.
      for (final path in kSectionOrder) {
        expect(rect(tester, 'section-heading:$path').bottom,
            lessThanOrEqualTo(rect(tester, 'node-row:$path').top + 0.01),
            reason: '$path: the heading precedes the container row');
      }
    });

    testWidgets('a container WITHOUT a title falls back to the pointer '
        'TOKEN (so the heading reads "untitled_container", never an '
        'empty string)', (tester) async {
      await pumpEditor(tester, width: 1280);
      final text = tester
          .widget<Text>(find
              .descendant(
                  of: key('section-heading:/untitled_container'),
                  matching: find.byType(Text))
              .first)
          .data;
      expect(text, 'untitled_container',
          reason: 'row 2 wants human names, but an UNTITLED section must '
              'still be labelled by its key, not blank');
      expect(text, isNotEmpty);
      // And it is findable BY LABEL, which a blank heading could never be.
      expect(find.text('untitled_container'), findsWidgets);
    });

    testWidgets('the heading announces as ONE semantics header whose label '
        'is the title (excludeSemantics does not swallow the text)',
        (tester) async {
      await pumpEditor(tester, width: 1280);
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(key('section-heading:/player'));
      expect(node, matchesSemantics(isHeader: true, label: 'Player'),
          reason: 'the reader gets a HEADER named "Player" — '
              '`excludeSemantics: true` must drop the inner Text\'s '
              'duplicate announcement, not the heading itself');
      handle.dispose();
    });

    testWidgets('collapsing one section removes only its own children; its '
        'heading and every other section stay (regression barrier)',
        (tester) async {
      await pumpEditor(tester, width: 1280);
      await tester.tap(key('row-toggle:/player'), warnIfMissed: false);
      await tester.pump();

      expect(key('section-heading:/player'), findsOneWidget,
          reason: 'the heading is the section NAME and stands collapsed');
      expect(key('node-row:/player/volume'), findsNothing,
          reason: 'the collapsed subtree is gone');
      for (final path in kSectionOrder.skip(1)) {
        expect(key('section-heading:$path'), findsOneWidget,
            reason: 'a sibling section keeps its own heading when /player '
                'collapses');
      }
      // Re-expanding restores it.
      await tester.tap(key('row-toggle:/player'), warnIfMissed: false);
      await tester.pump();
      expect(key('node-row:/player/volume'), findsOneWidget);
    });

    testWidgets('collapsing the FIRST section does not shift another '
        'section\'s heading into the wrong place', (tester) async {
      await pumpEditor(tester, width: 1280);
      final appearanceBefore = rect(tester, 'section-heading:/appearance').top;

      await tester.tap(key('row-toggle:/player'), warnIfMissed: false);
      await tester.pump();

      expect(rect(tester, 'section-heading:/appearance').top,
          lessThan(appearanceBefore),
          reason: 'collapsing /player shortens the form, so a later heading '
              'moves UP — proof the headings are in the live list, '
              'not stacked in a fixed-height wrapper');
      expect(rect(tester, 'section-heading:/appearance').bottom,
          lessThanOrEqualTo(rect(tester, 'node-row:/appearance').top + 0.01),
          reason: 'and it still sits directly above ITS OWN section');
    });
  });
}
