// TEMPORARY ui-6b probe (deleted before reporting). Two questions:
//   P1  what does the OverlayEntry.builder context resolve to on the
//       FIRST build vs on a REBUILD of the same entry?
//   P2  is the "one frame of stale anchor, then the bubble is gone" limit in
//       _stageBox's doc actually what the shipped mechanism does?
import 'package:aiset_flutter/aiset_flutter.dart' show AisetEditor, AisetEditorController;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

void main() {
  testWidgets('P1 entry-ctx across rebuilds', (WidgetTester tester) async {
    final List<String> log = <String>[];
    final GlobalKey<OverlayState> key = GlobalKey<OverlayState>();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay(
        key: key,
        initialEntries: <OverlayEntry>[
          OverlayEntry(
              canSizeOverlay: true,
              builder: (BuildContext c) => const SizedBox(
                  width: 600, height: 600, child: ColoredBox(color: Color(0xFF101010)))),
        ],
      ),
    ));
    await tester.pump();
    final OverlayState state = key.currentState!;
    int builds = 0;
    late final OverlayEntry probe;
    probe = OverlayEntry(builder: (BuildContext entryCtx) {
      builds++;
      final RenderObject? ro = entryCtx.findRenderObject();
      String s = 'n/a';
      if (ro is RenderBox) {
        s = 'hasSize=${ro.hasSize}';
        if (ro.hasSize) s += ' size=${ro.size}';
      }
      log.add('P1 build#$builds widget=${entryCtx.widget.runtimeType} '
          'ro=${ro?.runtimeType} $s');
      // Same for a LayoutBuilder context one level down.
      return LayoutBuilder(builder: (BuildContext ctx, BoxConstraints cons) {
        final RenderObject? lb = ctx.findRenderObject();
        String t = 'n/a';
        if (lb is RenderBox) {
          t = 'hasSize=${lb.hasSize}';
          if (lb.hasSize) t += ' size=${lb.size}';
        }
        if (builds <= 2) {
          log.add('P1   build#$builds lb-ctx ro=${lb?.runtimeType} $t');
        }
        return const SizedBox.shrink();
      });
    });
    state.insert(probe);
    await tester.pump();
    log.add('P1 --- forcing a rebuild ---');
    probe.markNeedsBuild();
    await tester.pump();
    probe.remove();
    for (final String l in log) debugPrint('PROBE| $l');
  });

  testWidgets('P2 stale-anchor one-frame limit', (WidgetTester tester) async {
    final List<String> log = <String>[];
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final AisetEditorController controller = await openRenderController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();

    final Finder chip =
        find.byKey(const ValueKey<String>('row-action-add:/tags'), skipOffstage: false);
    expect(chip, findsOneWidget);
    final TestGesture g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(2, 2));
    await tester.pump();
    await g.moveTo(tester.getCenter(chip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final Finder bubble = find.byKey(const ValueKey<String>('chrome-tip'));
    expect(bubble, findsOneWidget, reason: 'precondition: bubble open');
    final Rect b0 = tester.getRect(bubble);
    final Rect a0 = tester.getRect(chip);
    log.add('P2 open: bubble=$b0 anchor=$a0');

    // Move the control under the held pointer WITHOUT scrolling and WITHOUT
    // the pointer leaving: the absent-keys view adds rows above /tags.
    controller.showAbsent = true;
    await tester.pump();
    final bool open1 = bubble.evaluate().isNotEmpty;
    final Rect a1 = open1 ? tester.getRect(chip) : Rect.zero;
    final Rect b1 = open1 ? tester.getRect(bubble) : Rect.zero;
    log.add('P2 same-frame: open=$open1 bubble=$b1 anchor=$a1 '
        'stale=${open1 && b1 == b0 && a1 != a0}');
    await tester.pump(const Duration(milliseconds: 400));
    log.add('P2 after exit grace: open=${bubble.evaluate().isNotEmpty} '
        'anchor=${tester.getRect(chip)}');
    await g.removePointer();
    await tester.pump();
    for (final String l in log) debugPrint('PROBE| $l');
    expect(tester.takeException(), isNull);

  });
}
