import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';

// T-77 + amendment 40, the inline STRUCTURAL mini-form only.
//
// Two defects, two assertions:
//  * T-77 (S3C-FOCUS-01): the add form's Key and Value
//    `EditableText`s shared ONE `FocusNode`, so keyboard Tab
//    could not move between them — the node is the focus
//    unit. Asserted as `identical(a.focusNode, b.focusNode) ==
//    false`, which is red on the shared-node code.
//  * amendment 40: the visible `Text` label ("Key"/"Value") sits in a
//    SIBLING node, not on the input, so a screen reader reaching the
//    input heard nothing useful. Asserted as a non-empty `Semantics`
//    label on each field's own subtree, carrying the descriptive chrome
//    hint — the same mechanism and the same naming
//    convention as the search field (`editor_search.dart`).
//
// The fixture and the pump follow the 3c conventions in
// `editor_structural_commands_test.dart`: a memory-backed REAL service,
// the editor pumped BARE, chrome strings asserted against
// the golden constants rather than retyped.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A dynamic-keyed object (`profiles`, `key_pattern ^p.*`) is the
  /// add-on-dynamic-keyed-object state: its add affordance
  /// opens the `askKey=true` form with TWO fields. `tags` is the
  /// array (add asks no key) and is only here to keep the tree
  /// shape identical to the 3c fixture.
  const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-s3c-a11y",
  config_version: "1",
  root: {
    type: "object",
    children: {
      tags: { type: "array", title: "Tags", children: { type: "string" } },
      profiles: { type: "object", key_pattern: "^p.*", additional_children: { type: "int" } },
    },
  }
}
''';

  const String kDocument = '''
{
  tags: ["alpha"],
  profiles: { p1: 2 },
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

  Future<void> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openController();
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
  }

  /// The 3c settle loop: taps run async through the controller,
  /// and a focused field blinks past any `pumpAndSettle`.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  Future<void> openAddForm(WidgetTester tester, String path) async {
    await tester.tap(key('row-action-add:$path'), warnIfMissed: false);
    await settle(tester);
  }

  Future<void> openRenameForm(WidgetTester tester, String path) async {
    await tester.tap(key('row-action-rename:$path'), warnIfMissed: false);
    await settle(tester);
  }

  EditableText fieldAt(WidgetTester tester, String keyName) =>
      tester.widget<EditableText>(key(keyName));

  /// The [expected] accessible name must be published by a
  /// `Semantics` ancestor of the field. Framework wrappers put other
  /// (unlabelled) `Semantics` nodes above an `EditableText`, so the
  /// assertion is "some ancestor carries this name", not "there is
  /// exactly one ancestor".
  void expectFieldName(WidgetTester tester, String keyName, String expected) {
    final labels = find
        .ancestor(of: key(keyName), matching: find.byType(Semantics))
        .evaluate()
        .map((e) => (e.widget as Semantics).properties.label)
        .nonNulls
        .toList();
    expect(labels, contains(expected),
        reason: 'the $keyName field must publish "$expected" as its '
            'accessible name (amendment 40: the visible Text label is a '
            'sibling node, so the input itself needs a name)');
  }

  group('the structural mini-form focus nodes (T-77)', () {
    testWidgets('the add form gives its Key and Value fields '
        'DISTINCT FocusNodes, so Tab moves between them', (tester) async {
      await pumpEditor(tester);
      await openAddForm(tester, '/profiles');

      final keyField = fieldAt(tester, 'form-key:/profiles');
      final valueField = fieldAt(tester, 'form-value:/profiles');
      expect(keyField.focusNode, isNotNull);
      expect(valueField.focusNode, isNotNull);
      expect(identical(keyField.focusNode, valueField.focusNode), isFalse,
          reason: 'T-77: one shared node makes the two fields a single '
              'focus unit, so keyboard Tab cannot leave the first field');
    });

    testWidgets('the rename form (single field) stays focusable through '
        'its own node and is unaffected by the split', (tester) async {
      await pumpEditor(tester);
      await openRenameForm(tester, '/profiles/p1');

      final keyField = fieldAt(tester, 'form-key:/profiles/p1');
      expect(keyField.focusNode, isNotNull);
    });
  });

  group('the structural mini-form accessible names (amendment 40)', () {
    testWidgets('both add fields publish the descriptive hint as '
        'their semantics label', (tester) async {
      await pumpEditor(tester);
      await openAddForm(tester, '/profiles');

      expectFieldName(tester, 'form-key:/profiles',
          AisetEditorStrings.hintFormKey);
      expectFieldName(tester, 'form-value:/profiles',
          AisetEditorStrings.hintFormValue);
    });

    testWidgets('the rename field publishes the key hint as its '
        'semantics label', (tester) async {
      await pumpEditor(tester);
      await openRenameForm(tester, '/profiles/p1');

      expectFieldName(tester, 'form-key:/profiles/p1',
          AisetEditorStrings.hintFormKey);
    });
  });
}
