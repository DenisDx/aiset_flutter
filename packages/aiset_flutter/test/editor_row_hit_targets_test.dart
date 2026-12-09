import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// ui-r1a regression: the row's structural affordances
// (`add` / `remove` / `rename` / `move up` / `move down`) must reach a
// ≥44×44 logical-px HIT box while their painted chip keeps its
// density-token size (`local_aiset_bug_report2.md` AISET-8,
// `proposal_ui_update1.md` §6).
//
// The whole point of the round is hit-rect ≠ painted-rect, so this
// file never asserts only a size — that is the tautology the mechanism
// (`_MinHitTarget` in `editor_rows.dart`) explicitly avoids. The
// decisive assertion is the CORNER TAP: a point inside the grown box
// but OUTSIDE the ~23 px painted chip must still fire
// the control. A box that only grew `getSize` would report 44
// here and still miss the tap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AisetEditorController> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  // `profiles` is a dynamic-keyed object whose stored child `/profiles/p1`
  // renders the remove + rename affordances; `tags` is a
  // string array (add / move affordances on its container row).
  testWidgets('HT-01 every present row-action chip has a ≥44×44 HIT box',
      (tester) async {
    await pumpEditor(tester);

    // A dynamic-keyed leaf row: remove + rename chips.
    for (final keyName in <String>[
      'row-action-remove:/profiles/p1',
      'row-action-rename:/profiles/p1',
    ]) {
      expect(key(keyName), findsOneWidget, reason: '$keyName must render');
      final size = tester.getSize(key(keyName));
      expect(size.width, greaterThanOrEqualTo(44),
          reason: '$keyName hit width was ${size.width} (< 44)');
      expect(size.height, greaterThanOrEqualTo(44),
          reason: '$keyName hit height was ${size.height} (< 44)');
    }
  });

  // HT-02 proves the growth is TRANSPARENT MARGIN, not a
  // bigger chip (the report asks the PAINTED size to stay
  // density-driven). The painted text must stay under 44
  // while the box reaches 44. A "just make the chip 44 tall"
  // resize would put the label at/over 44 and fail here.
  // Catches the `minHit=zero` shrink-back mutation too
  // (that mutation leaves box.height < 44).
  testWidgets('HT-02 the grown box is TRANSPARENT margin, not a bigger chip: '
      'the painted text stays under 44 while the box reaches 44 '
      '(AISET-8 is about the target, not the label size)', (tester) async {
    await pumpEditor(tester);

    final hitKey = 'row-action-remove:/profiles/p1';
    final box = tester.getRect(key(hitKey));
    // The chip's own text — the painted part.
    final label = tester.getRect(find
        .descendant(of: key(hitKey), matching: find.byType(Text))
        .first);

    expect(box.height, greaterThanOrEqualTo(44),
        reason: 'the hit box must reach the floor (${box.height})');
    expect(label.height, lessThan(44),
        reason: 'the painted chip must stay SMALLER than the floor '
            '(${label.height}) — a resized chip defeats the report');
  });

  // HT-03 is the ANTI-TAUTOLOGY detector, and it targets the OPPOSITE
  // failure from HT-01/HT-02. A fake implementation can make
  // `getSize` report 44 (OverflowBox / a Stack underlay) while taps in
  // the transparent margin still fall THROUGH to the row behind
  // — the exact tautology `proposal_ui_update1.md` §6 and the
  // round brief forbid. HT-03 fails ONLY for that fake; under the
  // `minHit=zero` shrink mutation it correctly PASSES (a small
  // honest box still answers its own corner tap), which is why the
  // defect-injection harness checks it against a SEPARATE
  // `HitTestBehavior` mutation.
  testWidgets('HT-03 DECISIVE: a tap in the transparent CORNER of the hit '
      'box (outside the painted chip) still fires the control', (tester) async {
    final controller = await pumpEditor(tester);

    final hitKey = 'row-action-remove:/profiles/p1';
    final box = tester.getRect(key(hitKey));
    final label = tester.getRect(find
        .descendant(of: key(hitKey), matching: find.byType(Text))
        .first);

    // A point inside the hit box but OUTSIDE the painted text, on the
    // transparent BOTTOM margin (the chip is vertically
    // centred, so the gap between the text bottom and the box bottom
    // belongs to the opaque hit box, not the ink).
    final corner = Offset(
      box.center.dx,
      box.bottom - (box.bottom - label.bottom) / 2,
    );
    // Guard the fixture: the point must sit BELOW the painted chip but
    // INSIDE the hit box, else it does not exercise the margin.
    expect(corner.dy, greaterThan(label.bottom),
        reason: 'probe point must be below the painted chip');
    expect(corner.dy, lessThan(box.bottom),
        reason: 'probe point must be inside the hit box');

    await tester.tapAt(corner);
    await settle(tester);

    expect(controller.pendingOperations, isNotEmpty,
        reason: 'a corner tap inside the grown hit box must STAGE the remove; '
            'if this is empty the box grew only for getSize (the '
            'forbidden tautology) and taps outside the chip still miss');
    expect(controller.pendingOperations.first.kind, AisetOperationKind.remove,
        reason: 'the staged op is the remove this chip owns');
  });
}
