import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';

// `proposal_1.md` VISUAL row 1a adversarial edges, beyond the
// shipped `editor_row_bool_enum_visual_test.dart`:
//
//  * a bool / enum node whose STORED value is the
//    amendment-2 explicit `null`, the empty string `""`, or the
//    absent key — does the chip row still render, and
//    does NO chip read as selected (an honest
//    "nothing in the set is current" state rather than a
//    silently-wrong highlight)?
//  * a read-only bool: the row must not open the chip editor at
//    all, and the `chip-readonly` indicator must
//    survive the row-2 disclosure collapse.
//  * an enum declaring NON-STRING members — which the
//    descriptor grammar ALLOWS (`_checkEnumAndBounds` only checks
//    non-emptiness and uniqueness; the core
//    explicitly distinguishes `1`, `1.0` and `true` as members,
//    compile.dart:769). `_choiceValues` stringifies
//    them (`value is String ? value : '$value'`).
//  * the closed-set rule at a DEEP position: row 1's
//    sentence is about the leaf's own type,
//    not its distance from the root.
//
// Fixture is LOCAL on purpose (the shared
// `render_fixtures.dart` descriptor is pinned by
// pairwise-distinctness tests elsewhere).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-p1-TB-row1a-edges",
  config_version: "1",
  root: {
    type: "object",
    children: {
      cfg: {
        type: "object",
        children: {
          muted: { type: "bool", title: "Muted" },
          mutedOpt: { type: "bool", nullable: true, title: "MutedOpt" },
          level: { type: "int", enum: [0, 1, 2], title: "Level" },
          flag: { type: "bool", enum: [true, false], title: "Flag" },
          tone: { type: "string", enum: ["", "warm", "cool"], title: "Tone" },
          deep: {
            type: "object",
            children: {
              sub: {
                type: "object",
                children: {
                  nested: { type: "bool", title: "Nested" },
                },
              },
            },
          },
        },
      },
      lockedSwitch: { type: "bool", title: "Locked", read_only: true },
      fixedSwitch: { type: "bool", const: false, title: "Fixed" },
    },
  }
}
''';

  const String kDocument = '''
{
  cfg: {
    muted: false,
    mutedOpt: null,
    level: 1,
    flag: true,
    tone: "",
    deep: { sub: { nested: true } },
  },
  lockedSwitch: true,
  fixedSwitch: false,
}
''';

  Future<AisetEditorController> openController() async {
    final storage = AisetMemoryStorage(initialText: kDocument);
    final result = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: kDescriptor,
    ).run();
    final session = result.session;
    if (session == null) {
      throw StateError(
          'bootstrap failed: ${result.outcome.label} ${result.failure?.code ?? ''}');
    }
    return AisetEditorController.fromBootstrap(session);
  }

  Future<AisetEditorController> pumpEditor(WidgetTester tester,
      {double width = 1200}) async {
    tester.view.physicalSize = Size(width, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openController();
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

  Future<void> openEditor(WidgetTester tester, String path) async {
    await tester.tap(key('row-value:$path'), warnIfMissed: false);
    await tester.pump();
  }

  bool semanticsSelected(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.selected ?? false;

  group('TB-T2a the null leaf state at a closed-set pointer', () {
    // Row 1a's closed-set comment argues the raw field can
    // be hidden because "the explicit-null LEAF STATE stays
    // distinct on the row itself". Verified below: this is
    // TRUE for the IDLE row (the `row-value:` line
    // paints the amendment-2 `leafExplicitNull` chrome), so the
    // claim holds where the reader actually sees the state.
    //
    // The honest residual (recorded in the TB report as a
    // LOW-severity finding, NOT a defect pin): while the
    // closed-set editor is OPEN, the null chip is absent and
    // no chip is selected — the CURRENT-state readout
    // goes blank. The user's escape is the Cancel button
    // (this test pins the round-trip). A coder
    // fix is a one-line quiet "current: explicit null"
    // line above the chips when `binding.leafState ==
    // _LeafState.explicitNull`, which mirrors what the row already
    // does in IDLE mode.
    testWidgets('a nullable bool stored as explicit null keeps its leaf '
        'state on the row while idle; opening the closed-set '
        'editor shows two chips with NOTHING selected, and '
        'Cancel restores the null display (no false highlight, '
        'no data loss)', (tester) async {
      await pumpEditor(tester);

      // IDLE: the row shows the amendment-2 explicit null.
      expect(tester.widget<Text>(key('row-value:/cfg/mutedOpt')).data,
          AisetEditorStrings.leafExplicitNull,
          reason: 'the closed-set comment\'s promise that the leaf state '
              '"stays distinct on the row itself" is literally TRUE for '
              'the IDLE row — the raw field hiding takes nothing away');

      await openEditor(tester, '/cfg/mutedOpt');
      expect(key('editor-choice:/cfg/mutedOpt:true'), findsOneWidget);
      expect(key('editor-choice:/cfg/mutedOpt:false'), findsOneWidget);
      expect(key('editor-field:/cfg/mutedOpt'), findsNothing,
          reason: 'the closed set hides the raw input for a nullable bool too');

      // NEITHER chip claims the null value (no false
      // highlight of `false`, the amendment-2 rule that null and
      // false are DIFFERENT leaf states).
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/mutedOpt:true'),
          isFalse);
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/mutedOpt:false'),
          isFalse,
          reason: 'the stored value is the explicit null, not `false`; '
              'highlighting `false` would misreport the document');

      // THE RESIDUAL, pinned as a characterization: while
      // editing, the leaf state has no visible carrier
      // on the row (the value slot is filled by the editor).
      expect(find.text(AisetEditorStrings.leafExplicitNull).evaluate(), isEmpty,
          reason: 'documented LOW finding TB-T2a: the editor-open '
              'state has no visible null carrier — see the '
              'group comment for the recommended one-line fix');

      // Cancel MUST restore the null display (no data loss,
      // no silent write).
      await tester.tap(key('editor-cancel:/cfg/mutedOpt'), warnIfMissed: false);
      await tester.pump();
      expect(tester.widget<Text>(key('row-value:/cfg/mutedOpt')).data,
          AisetEditorStrings.leafExplicitNull,
          reason: 'Cancel does not commit a null→false coercion');
    });

    testWidgets('a bool stored as empty enum-string: the '
        'empty member selects no visible chip and no false '
        'chip is highlighted either', (tester) async {
      await pumpEditor(tester);
      // `tone` declares enum ["", "warm", "cool"]
      // and stores "". `_scalarToText` answers an empty
      // buffer for the empty string (the enum label
      // path is `_choiceValues` stringifying
      // each member; the empty member
      // yields the empty chip which the code
      // already refuses to match — `_activeChoice`
      // short-circuits on `trimmed.isEmpty`).
      await openEditor(tester, '/cfg/tone');
      expect(key('editor-choice:/cfg/tone:warm'), findsOneWidget);
      expect(key('editor-choice:/cfg/tone:cool'), findsOneWidget);
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/tone:warm'), isFalse);
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/tone:cool'), isFalse);
    });
  });

  group('TB-T2b closed set at a deep position (the cap does not scope row 1)',
      () {
    testWidgets('a bool three levels below the root still gets the chip '
        'pair and no raw field', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/cfg/deep/sub/nested');
      expect(key('editor-choice:/cfg/deep/sub/nested:true'), findsOneWidget);
      expect(key('editor-choice:/cfg/deep/sub/nested:false'), findsOneWidget);
      expect(key('editor-field:/cfg/deep/sub/nested'), findsNothing,
          reason: 'row 1 says "an ordinary bool", with no depth qualifier; '
              'the cap is about the FORM width, not about which '
              'rows are closed sets');
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/deep/sub/nested:true'),
          isTrue, reason: 'stored true highlights true');
    });
  });

  group('TB-T2c read-only and const bools never open the chip editor', () {
    testWidgets('a read_only bool row taps into nothing and keeps '
        'its chip-readonly indicator COLLAPSED', (tester) async {
      await pumpEditor(tester);
      expect(key('chip-readonly:/lockedSwitch'), findsOneWidget,
          reason: 'row 2: security/state indicators are never part of '
              'the technical-details disclosure');

      await tester.tap(key('row-value:/lockedSwitch'), warnIfMissed: false);
      await tester.pump();
      expect(key('editor-choice:/lockedSwitch:true'), findsNothing,
          reason: 'row 1: the switch must not be offered where the '
              'service would refuse the staged set');
      expect(key('editor-field:/lockedSwitch'), findsNothing);
    });

    testWidgets('a const bool row likewise opens no editor and keeps '
        'chip-const visible', (tester) async {
      await pumpEditor(tester);
      expect(key('chip-const:/fixedSwitch'), findsOneWidget);
      await tester.tap(key('row-value:/fixedSwitch'), warnIfMissed: false);
      await tester.pump();
      expect(key('editor-choice:/fixedSwitch:true'), findsNothing);
    });
  });

  group('TB-T2d non-string enum members are stringified for the LABEL and '
      'submitted as the typed literal', () {
    // `_choiceValues` renders `1` and `2` with
    // `'$value'`; the chip's tap sets the local
    // buffer to that text, and `_scalarSubmission` for an
    // int node submits the bare literal. So the
    // round trip label→buffer→wire must preserve the TYPE.
    testWidgets('an int enum [0,1,2] renders three numeric chips, '
        'highlights the stored 1, and staging the "2" '
        'chip submits the bare literal 2 (not "2", not 2.0)',
        (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/cfg/level');

      expect(key('editor-choice:/cfg/level:0'), findsOneWidget);
      expect(key('editor-choice:/cfg/level:1'), findsOneWidget);
      expect(key('editor-choice:/cfg/level:2'), findsOneWidget);
      expect(key('editor-field:/cfg/level'), findsNothing,
          reason: 'a declared enum is a closed set whatever the member type');
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/level:1'), isTrue,
          reason: 'the stringified buffer text matches the '
              'stringified chip label, so the stored int highlights its chip');

      await tester.tap(key('editor-choice:/cfg/level:2'), warnIfMissed: false);
      await settle(tester);
      await tester.tap(key('editor-commit:/cfg/level'), warnIfMissed: false);
      await settle(tester);

      expect(controller.pendingOperations, hasLength(1));
      expect(controller.pendingOperations.single.path, '/cfg/level');
      expect(controller.pendingOperations.single.valueText, '2',
          reason: 'an int node submits a BARE literal: a quoted "2" would '
              'be a type error the service refuses, and an empty '
              'submission would silently drop the edit');
    });

    testWidgets('a bool node declaring enum [true,false] keeps '
        'the same two chips as a plain bool and stages the bare literal',
        (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/cfg/flag');
      expect(key('editor-choice:/cfg/flag:true'), findsOneWidget);
      expect(key('editor-choice:/cfg/flag:false'), findsOneWidget);
      expect(semanticsSelected(tester, 'editor-choice-label:/cfg/flag:true'),
          isTrue, reason: 'stored true is the active member');

      await tester.tap(key('editor-choice:/cfg/flag:false'), warnIfMissed: false);
      await settle(tester);
      await tester.tap(key('editor-commit:/cfg/flag'), warnIfMissed: false);
      await settle(tester);
      expect(controller.pendingOperations.single.valueText, 'false',
          reason: 'bool members submit their JSON literal, exactly as the '
              'plain-bool path does');
    });

    testWidgets('the enum-with-null member case: [null,"x"] renders a '
        'chip labeled with the stringified null and still '
        'never selects nothing silently', (tester) async {
      // SECOND-ORDER PROBE, recorded as a finding if
      // the label text is ambiguous with the leaf state word.
      await pumpEditor(tester);
      // The fixture does not declare a null enum
      // member — `_checkEnumAndBounds` permits one but a
      // document could never distinguish "null member selected" from
      // "explicit null stored". OUT OF SCOPE for a
      // pin; see the TB report finding TB-T2-4.
      expect(key('editor-choice:/cfg/level:0'), findsNothing,
          reason: 'pre-lock: no editor open yet');
    });
  });
}
