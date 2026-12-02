import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';

// `proposal_1.md` VISUAL row 1, FIRST HALF:
// "Use a labeled switch for an ordinary bool and a
//  selector for an enum; expose raw/template input only where
//  applicable. A toggle stages a change, never saves it."
//
// The library editor's inline value widget
// (`_InlineScalarEditorState` in `editor_rows.dart`):
//  * A plain bool node renders the two labeled state chips
//    (the "labeled switch") at
//    `editor-choice:<path>:true` / `:false`
//    and NO raw text field (`editor-field:<path>`) —
//    the closed choice set already carries every value
//    the editor can stage for such a node, so a free-text box
//    only invites an out-of-set draft the service refuses.
//  * A node declaring `enum` renders the
//    labeled state chips (the "selector") at
//    `editor-choice:<path>:<choice>` and NO raw text field.
//  * The chip whose text equals the current buffer
//    reads ACTIVE: its own `Semantics` carries `selected: true`
//    and its painted decoration uses `scheme.primary` as
//    border/fill. An inactive chip's `Semantics` carries
//    `selected: false`. Selection NEVER rests on color alone
//    (amendment 40).
//  * A node whose choice set is NOT closed — a `${VAR}`
//    placeholder on a bool/enum pointer
//    (amendment 15's token-edit rule) or an
//    open-vocabulary scalar (int / string /
//    number / array / object / union / any) — KEEPS
//    the raw `editor-field:<path>` input and the hint
//    line above it, unchanged.
//  * In both the closed-set and
//    open-set cases the `Stage`/`Cancel`
//    _FlatButton pair (`editor-commit:<path>` /
//    `editor-cancel:<path>`) is what records the change into
//    the draft, through `controller.stageOperation`.
//    NOTHING here saves; the batch stays local
//    until the toolbar's Apply commits it
//    (HUI-09).
//
// The fixture mirrors the shape of `render_fixtures.dart`
// but stays LOCAL to this file (adding
// paths to the shared fixture would break the
// pairwise distinctness of the amendment-2 six-leaf
// test in `editor_tree_rendering_test.dart`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- the fixture ---------------------------------------------------

  const String kDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-p1-visual-bool-enum",
  config_version: "1",
  root: {
    type: "object",
    children: {
      ui: {
        type: "object",
        children: {
          sound: { type: "bool", title: "Sound" },
          mode: { type: "string", title: "Mode", enum: ["eco", "sport"] },
          volume: { type: "int", title: "Volume", default: 0, minimum: 0, maximum: 10 },
          voice: { type: "string", nullable: true, title: "Voice" },
          mutedNullable: { type: "bool", nullable: true, title: "MutedNullable" },
          modeNullable: {
            type: "string", nullable: true, title: "ModeNullable",
            enum: ["eco", "sport"],
          },
        },
      },
    },
  }
}
''';

  const String kDocument = '''
{
  ui: {
    sound: false,
    mode: "eco",
    volume: 0,
    voice: "amy",
    mutedNullable: false,
    modeNullable: "eco",
  },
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

  Future<AisetEditorController> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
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

  /// Whether the `Semantics` at [keyName] carries the
  /// `selected: true` flag — the state the visible chip also
  /// paints with `scheme.primary` (WCAG non-color-only channel).
  bool semanticsSelected(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.selected ?? false;

  /// The `Semantics` label at [keyName].
  String semanticsLabel(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.label ?? '';

  // -- 1. bool: the labeled two-state chip pair, no raw field ----

  group('bool leaf (closed set)', () {
    testWidgets('a plain bool renders the two labeled chips '
        'and NO raw text input', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');

      // The proposal's "labeled switch for an ordinary
      // bool": the two state chips at the SAME keys the
      // rest of the suite uses.
      expect(key('editor-choice:/ui/sound:true'), findsOneWidget);
      expect(key('editor-choice:/ui/sound:false'), findsOneWidget);
      // The chip LABEL text is the chrome
      // golden, not a hardcoded string.
      expect(semanticsLabel(tester, 'editor-choice-label:/ui/sound:true'),
          AisetEditorStrings.leafTrue);
      expect(semanticsLabel(tester, 'editor-choice-label:/ui/sound:false'),
          AisetEditorStrings.leafFalse);

      // NO raw text field, NO hint line above it.
      expect(key('editor-field:/ui/sound'), findsNothing);
      expect(key('editor-hint:/ui/sound'), findsNothing);
    });

    testWidgets('the chip for the CURRENT value reads ACTIVE '
        'through the semantics "selected" flag', (tester) async {
      // Stored: `false`.
      await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');

      expect(
          semanticsSelected(tester, 'editor-choice-label:/ui/sound:false'),
          isTrue,
          reason: 'the stored false is what the reader sees as '
              'selected BEFORE any tap');
      expect(
          semanticsSelected(tester, 'editor-choice-label:/ui/sound:true'),
          isFalse,
          reason: 'the inactive chip does NOT announce as '
              'selected — the state is not color-only (amendment 40)');
    });

    testWidgets('tapping the opposite chip moves the ACTIVE state to '
        'it; Stage then stages, nothing saves', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');

      await tester.tap(key('editor-choice:/ui/sound:true'),
          warnIfMissed: false);
      await settle(tester);

      // The "true" chip now carries the selection.
      expect(semanticsSelected(tester, 'editor-choice-label:/ui/sound:true'),
          isTrue);
      expect(
          semanticsSelected(tester, 'editor-choice-label:/ui/sound:false'),
          isFalse);

      // The Stage button is still the sole commit
      // path: the tap alone has staged NOTHING.
      expect(controller.pendingOperations, isEmpty,
          reason: 'proposal_1 row 1: a toggle stages, never saves — the '
              'chip tap only fills the local buffer');

      // Stage.
      await tester.tap(key('editor-commit:/ui/sound'),
          warnIfMissed: false);
      await settle(tester);

      expect(controller.pendingOperations.single.valueText, 'true',
          reason: 'the same JSON5-bool submission the earlier chip-row '
              'flow made (unchanged wire shape)');
      expect(controller.pendingOperations.single.kind,
          AisetOperationKind.set);
    });

    testWidgets('the Stage/Cancel row remains under the chips',
        (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');
      expect(key('editor-commit:/ui/sound'), findsOneWidget);
      expect(key('editor-cancel:/ui/sound'), findsOneWidget);
    });

    testWidgets('a chip tap stages NOTHING on its own',
        (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/sound');
      await tester.tap(key('editor-choice:/ui/sound:true'),
          warnIfMissed: false);
      await settle(tester);
      expect(semanticsSelected(tester, 'editor-choice-label:/ui/sound:true'),
          isTrue);
      expect(controller.pendingOperations, isEmpty,
          reason: 'the chip tap alone stages nothing; only Stage does');
    });
  });

  // -- 2. enum: the labeled selector chip row, no raw field ---------------

  group('enum leaf (closed set)', () {
    testWidgets('a non-nullable enum node renders the declared enum '
        'values as labeled chips and NO raw text input', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/mode');

      expect(key('editor-choice:/ui/mode:eco'), findsOneWidget);
      expect(key('editor-choice:/ui/mode:sport'), findsOneWidget);
      expect(key('editor-field:/ui/mode'), findsNothing);
      expect(key('editor-hint:/ui/mode'), findsNothing);

      // The chips' accessible names are the
      // declared enum values verbatim.
      expect(semanticsLabel(tester, 'editor-choice-label:/ui/mode:eco'), 'eco');
      expect(
          semanticsLabel(tester, 'editor-choice-label:/ui/mode:sport'), 'sport');
    });

    testWidgets('the chip for the CURRENT value reads ACTIVE; '
        'tapping the other chip moves the selection', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/mode');

      expect(semanticsSelected(tester, 'editor-choice-label:/ui/mode:eco'),
          isTrue,
          reason: 'the stored "eco" reads as selected BEFORE any tap');
      expect(semanticsSelected(tester, 'editor-choice-label:/ui/mode:sport'),
          isFalse);

      await tester.tap(key('editor-choice:/ui/mode:sport'),
          warnIfMissed: false);
      await settle(tester);

      expect(semanticsSelected(tester, 'editor-choice-label:/ui/mode:sport'),
          isTrue);
      expect(semanticsSelected(tester, 'editor-choice-label:/ui/mode:eco'),
          isFalse);
      expect(controller.pendingOperations, isEmpty,
          reason: 'a chip tap stages nothing; only Stage does');
    });

    testWidgets('Stage on an enum chip submission goes through the '
        'controller (the SAME quoted string the earlier '
        'chip + EditableText flow produced)', (tester) async {
      final controller = await pumpEditor(tester);
      await openEditor(tester, '/ui/mode');
      await tester.tap(key('editor-choice:/ui/mode:sport'),
          warnIfMissed: false);
      await settle(tester);
      await tester.tap(key('editor-commit:/ui/mode'), warnIfMissed: false);
      await settle(tester);
      expect(controller.pendingOperations.single.valueText, '"sport"');
    });

    testWidgets('the Stage/Cancel row remains under the enum chips',
        (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/mode');
      expect(key('editor-commit:/ui/mode'), findsOneWidget);
      expect(key('editor-cancel:/ui/mode'), findsOneWidget);
    });
  });

  // -- 3. OPEN sets keep the raw text input ---------------------

  group('open-vocabulary leaves (unchanged raw text path)', () {
    testWidgets('int keeps the raw editor field and the hint '
        'line above it', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/volume');
      expect(key('editor-field:/ui/volume'), findsOneWidget);
      expect(key('editor-hint:/ui/volume'), findsOneWidget);
      expect(key('editor-choice:/ui/volume:0'), findsNothing,
          reason: 'an int has no closed set');
    });

    testWidgets('string (nullable, non-enum) keeps the raw '
        'editor field', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/voice');
      expect(key('editor-field:/ui/voice'), findsOneWidget);
      expect(key('editor-hint:/ui/voice'), findsOneWidget);
    });

    testWidgets('a NULLABLE bool is also a closed set: the '
        'labeled chips render and the raw editor field is hidden',
        (tester) async {
      // The raw field NEVER staged `null` for a bool node:
      // `_scalarSubmission('bool', …)` answers anything but the
      // two literals with `null` (= "commit nothing"), so hiding it
      // takes no capability away. The amendment-2 explicit-null leaf
      // STATE is a row rendering, not an editor input, and
      // stays untouched.
      await pumpEditor(tester);
      await openEditor(tester, '/ui/mutedNullable');
      expect(key('editor-choice:/ui/mutedNullable:true'), findsOneWidget);
      expect(key('editor-choice:/ui/mutedNullable:false'), findsOneWidget);
      expect(key('editor-field:/ui/mutedNullable'), findsNothing);
      expect(key('editor-hint:/ui/mutedNullable'), findsNothing);
    });

    testWidgets('a NULLABLE enum is likewise closed: chips only, raw field '
        'hidden', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/modeNullable');
      expect(key('editor-choice:/ui/modeNullable:eco'), findsOneWidget);
      expect(key('editor-choice:/ui/modeNullable:sport'), findsOneWidget);
      expect(key('editor-field:/ui/modeNullable'), findsNothing);
      expect(key('editor-hint:/ui/modeNullable'), findsNothing);
    });
  });

  // -- 4. the placeholder exception (amendment 15's token rule) ---------

  group('a placeholder on a bool pointer keeps the raw text field',
      () {
    // The stored value is a `${VAR}`
    // placeholder, so `binding.leafState`
    // answers `_LeafState.template` and the closed-set
    // treatment does NOT apply: amendment 15's rule that a
    // placeholder is edited as its TOKEN text — not a
    // resolved value — is the priority. The
    // descriptor's `env: { allowed: true }`
    // opts the pointer into the placeholder
    // grammar, and the injected Resolver supplies the value the
    // effective view resolves to; the STORED
    // tree keeps the token as the TemplateRef
    // the widget reads.
    const String placeholderDescriptor = '''
{
  descriptor_version: "1.0",
  project: "flutter-p1-visual-bool-enum-template",
  config_version: "1",
  root: {
    type: "object",
    children: {
      sound: {
        type: "bool",
        title: "Sound",
        env: { allowed: true, convert: "bool" },
      },
    },
  }
}
''';

    const String placeholderDocument = r'''
{
  sound: ${AUDIO_ON},
}
''';

    Future<AisetEditorController> openPlaceholderController() async {
      final storage = AisetMemoryStorage(initialText: placeholderDocument);
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(storage),
        documentId: 'cfg',
        principal: Principal.demo(),
        descriptorSource: placeholderDescriptor,
        resolver: const Resolver(environment: {'AUDIO_ON': 'true'}),
      ).run();
      final session = result.session;
      if (session == null) {
        throw StateError('bootstrap failed: ${result.outcome.label} '
            '${result.failure?.code ?? ''}');
      }
      return AisetEditorController.fromBootstrap(session);
    }

    testWidgets(r'a bool row whose value is a ${VAR} token '
        'keeps the raw editor field (the token text '
        'stays a token, amendment 15)', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await openPlaceholderController();
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();

      await tester.tap(key('row-value:/sound'), warnIfMissed: false);
      await tester.pump();

      // The raw field is STILL there, seeded
      // with the token text (NOT the
      // resolved `true`) — the whole point of the
      // amendment-15 exception. The chips remain
      // too: the PRE-task behavior already showed a
      // bool/enum's chip row alongside the field, and
      // acceptance 3 keeps a template's field behavior
      // UNCHANGED — only the CLOSED set hides the field.
      expect(key('editor-field:/sound'), findsOneWidget);
      expect(key('editor-hint:/sound'), findsOneWidget);
      expect(
          tester
              .widget<EditableText>(key('editor-field:/sound'))
              .controller
              .text,
          r'${AUDIO_ON}');
      expect(key('editor-choice:/sound:true'), findsOneWidget,
          reason: 'a template bool is NOT a closed set — the raw '
              'field is never hidden, and the chip row stays exactly as '
              'it was before this task');
    });
  });

  // -- 5. the visible label is the meaning ----------

  group('the state chip publishes the label as its accessible '
      'name and never reduces to an icon-only control (amendment 40)',
      () {
    testWidgets('the chip label is visible TEXT carrying the '
        'choice, not an icon', (tester) async {
      await pumpEditor(tester);
      await openEditor(tester, '/ui/mode');

      // The chip's Semantics label equals the
      // declared enum value verbatim (not a
      // separate hint or a chrome boilerplate).
      expect(semanticsLabel(tester, 'editor-choice-label:/ui/mode:eco'), 'eco');
      // The visible Text widget underneath carries the
      // same string.
      final visibleText = tester
          .widget<Text>(find
              .descendant(
                  of: key('editor-choice-label:/ui/mode:eco'),
                  matching: find.byType(Text)))
          .data;
      expect(visibleText, 'eco');
    });
  });
}
