import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// Two more row-1a edges the shipped suite leaves open:
//
//  TB-U1 a UNION node whose active alternative is a bool/enum.
//          `_choiceValues` keys off the node's OWN
//          `type`/`enum`, never off an alternative's, so a
//          union is an OPEN set and keeps the raw field. Row 1a
//          only asked for "an ordinary bool" and "an
//          enum", so this is the correct conservative
//          reading; pinned here so a future
//          "propagate the active alternative's closedness"
//          change is a deliberate decision, not a silent one.
//
//  TB-U2 an enum with FIVE values, one active —
//          the selector must mark EXACTLY one chip selected, the
//          others unselected, and tapping a different one
//          moves the selection. This extends the shipped 2-value
//          enum test to a wider selector.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-p1-TB-union-enum",
  config_version: "1",
  root: {
    type: "object",
    children: {
      cfg: {
        type: "object",
        children: {
          shape: { type: "union", children_options: [ { type: "bool" }, { type: "string" } ], title: "Shape" },
          weekday: { type: "string", title: "Weekday",
            enum: ["mon", "tue", "wed", "thu", "fri"] },
        },
      },
    },
  }
}
''';

  const String kDocument = '{ cfg: { shape: true, weekday: "wed" } }';

  Future<AisetEditorController> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kDocument)),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: kDescriptor,
    ).run();
    final controller = AisetEditorController.fromBootstrap(result.session!);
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

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  bool selected(WidgetTester tester, String k) =>
      tester.widget<Semantics>(key(k)).properties.selected ?? false;

  group('TB-U1 a union stays a container (no closed-set chip row)', () {
    // The task hypothesis was "does the active
    // alternative's closedness propagate to a union?".
    // The shipped answer is neither open-set nor closed-set:
    // `bindings.dart:443` treats a `union` as a
    // CONTAINER (`type == 'object' || 'array' || 'union'`), and
    // `_opensScalarEditor` returns false for a container, so a
    // union row never opens the inline scalar
    // editor at all — no raw field, no chips. `_choiceValues`
    // is only reached INSIDE the scalar editor, so it is
    // structurally impossible for a bool alternative to turn a
    // union row into a closed chip selector.
    //
    // This is a characterization, not a defect pin: it locks
    // the container posture so a future change that
    // surfaced an alternative editor here is a visible decision.
    // Row 1a only asked about "an ordinary bool" and
    // "an enum", so this conservative reading matches
    // the requirement (recorded as TB-T2-3 in the report).
    testWidgets('a union whose first alternative is a bool renders as a '
        'container row: no scalar editor and no chip row '
        '(closedness cannot propagate)', (tester) async {
      await pumpEditor(tester);

      // The union is laid out as a container (it has
      // an expand/collapse toggle), not as an
      // editable scalar leaf.
      expect(key('row-toggle:/cfg/shape'), findsOneWidget,
          reason: 'a union is a container in the tree');

      // The scalar editor's keys are absent for a union
      // whether or not anything was tapped.
      for (final probe in ['editor-field:/cfg/shape',
        'editor-choice:/cfg/shape:true', 'editor-choice:/cfg/shape:false']) {
        expect(key(probe), findsNothing,
            reason: '$probe never renders for a container union row');
      }
    });
  });

  group('TB-U2 a five-value enum selector marks exactly one chip selected',
      () {
    testWidgets('exactly the stored "wed" chip is selected; tapping '
        '"fri" moves the selection to a single chip', (tester) async {
      final controller = await pumpEditor(tester);
      await tester.tap(key('row-value:/cfg/weekday'), warnIfMissed: false);
      await tester.pump();

      const values = ['mon', 'tue', 'wed', 'thu', 'fri'];
      for (final v in values) {
        expect(key('editor-choice:/cfg/weekday:$v'), findsOneWidget,
            reason: 'all five declared members render a chip');
      }
      final activeCount =
          values.where((v) => selected(tester, 'editor-choice-label:/cfg/weekday:$v')).length;
      expect(activeCount, 1, reason: 'exactly one chip reads selected');
      expect(selected(tester, 'editor-choice-label:/cfg/weekday:wed'), isTrue,
          reason: 'the stored value is the selected one');

      await tester.tap(key('editor-choice:/cfg/weekday:fri'), warnIfMissed: false);
      await settle(tester);
      expect(
          values.where((v) => selected(tester, 'editor-choice-label:/cfg/weekday:$v')).length,
          1,
          reason: 'selection moves to exactly one chip, never two');
      expect(selected(tester, 'editor-choice-label:/cfg/weekday:fri'), isTrue);
      expect(selected(tester, 'editor-choice-label:/cfg/weekday:wed'), isFalse);
      expect(controller.pendingOperations, isEmpty,
          reason: 'a chip tap stages nothing — row 1: only Stage commits');
    });
  });
}
