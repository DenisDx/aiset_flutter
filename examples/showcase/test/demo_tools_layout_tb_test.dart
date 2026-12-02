import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:showcase/main.dart';
import 'package:showcase/runtime_types.dart';
import 'package:showcase/settings_connection.dart';

// `proposal_1.md` VISUAL row 3a (the showcase "Demo tools"
// restructure), the two things `smoke_test.dart` 4g-01 does NOT
// probe:
//
//  TB-T6a the `find.textContaining('Aiset showcase')==findsOneWidget`
//          barrier 4g-01 asserts depends on ONE quiet
//          caption ("Host chrome of the Aiset showcase
//          example: …"). This test locks the EXACT
//          wording so a future paraphrase that drops
//          "Aiset showcase" from the caption is caught HERE
//          (at the source of the string), not silently by
//          4g-01's count failing for an unrelated reason.
//
//  TB-T6b the mobile layout of the restructured panel:
//          at a 375-wide phone surface the "Demo tools"
//          section is a SEPARATE block UNDER the editor, the editor
//          keeps its OWN internal scroll (no scroll trap:
//          the demo panel does not consume the editor's viewport
//          and the editor does not push the demo panel
//          off-screen), and the whole `Column` fits the
//          surface with zero `RenderFlex` overflow at
//          realistic portrait heights.
//
// Realistic portrait heights only (667/812/900). A
// 375×480 (landscape-phone) surface DOES overflow the fixed-height
// demo footer — see finding TB-T6-2 in the report;
// that shape is out of row 3a's stated "375 wide
// mobile" acceptance and is recorded, not pinned as a
// defect, so the suite does not lock in a currently-broken
// narrow-HEIGHT posture the coder may fix.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  String asset(String name) => File('assets/$name').readAsStringSync();

  Future<ShowcaseRuntime> importRuntime() async {
    final store = AisetMemoryStorage(absent: true);
    final runtime = await connectShowcaseRuntime(
      RuntimeMemorySource(
        storage: store,
        exportTarget: ExportTarget(write: (_) async {}, description: 'memory://tb'),
        locationDescription: 'memory://tb',
      ),
      settingsText: asset('settings.json5'),
      descriptorText: asset('settings_descriptor.json5'),
    );
    return runtime;
  }

  Future<AisetImportSourceResult?> sampleReader() async =>
      AisetImportSourceResult(
        text: asset('import_sample.json5'),
        displayName: 'import_sample.json5',
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> pumpAt(WidgetTester tester, ShowcaseRuntime runtime,
      {required Size stage}) async {
    tester.view.physicalSize = stage;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        ShowcaseApp(runtime: runtime, importReader: sampleReader));
    await settle(tester);
  }

  group('TB-T6a the Demo tools caption wording (the 4g-01 barrier source)',
      () {
    testWidgets('exactly ONE on-screen text contains '
        '"Aiset showcase", and it is the Demo tools '
        'caption — 4g-01\'s count depends on this precise string',
        (tester) async {
      final runtime = await importRuntime();
      await pumpAt(tester, runtime, stage: const Size(1200, 8000));

      // The barrier 4g-01 asserts: find.textContaining
      // ('Aiset showcase') == findsOneWidget.
      expect(find.textContaining('Aiset showcase'), findsOneWidget,
          reason: '4g-01 depends on there being EXACTLY one '
              '"Aiset showcase" string on screen; if a second '
              'is added (or the editor ever renders the '
              'app title), 4g-01 breaks for a reason unrelated to the '
              'Demo tools restructure');

      // Lock the WORDING at the source, so a paraphrase
      // that drops the phrase is caught here with a clear
      // reason, not by 4g-01's count failing.
      final caption = tester
          .widget<Text>(find.textContaining('Aiset showcase'))
          .data!;
      expect(caption,
          'Host chrome of the Aiset showcase example: demonstrations and '
          'implementation notes, not editor commands.',
          reason: 'the exact shipped caption; if it is reworded, '
              'update 4g-01 in the same change or its count barrier '
              'fails confusingly');

      // And the heading is a DISTINCT text widget.
      expect(key('showcase-demo-heading'), findsOneWidget);
      expect(tester.widget<Text>(key('showcase-demo-heading')).data,
          'Demo tools');
      expect(find.text('Demo tools'), findsOneWidget,
          reason: 'the heading is not folded into the caption');
    });
  });

  group('TB-T6b the Demo tools panel under the editor at 375px',
      () {
    for (final height in const <double>[667, 812, 900]) {
      testWidgets('at 375x$height the panel is a separate block below the '
          'scrolling editor, with zero layout overflow (no scroll trap)',
          (tester) async {
        final runtime = await importRuntime();
        await pumpAt(tester, runtime, stage: Size(375, height));

        // Zero exceptions: no RenderFlex overflow, the
        // demo footer fits the space the Column gave it.
        expect(tester.takeException(), isNull,
            reason: 'the restructured demo panel must not overflow '
                'a realistic phone surface');

        // Both the editor and the demo panel are on screen
        // SIMULTANEOUSLY — the demo block does not push the editor
        // away, and the editor's own scroll keeps it usable.
        expect(key('aiset-editor-scroll'), findsOneWidget,
            reason: 'the editor keeps its OWN SingleChildScrollView, so '
                'it scrolls internally instead of growing to push the demo '
                'panel off-screen (no scroll trap)');
        expect(key('showcase-demo-panel'), findsOneWidget);

        final editorRect = tester.getRect(key('aiset-editor-scroll'));
        final demoRect = tester.getRect(key('showcase-demo-panel'));
        expect(demoRect.top, greaterThanOrEqualTo(editorRect.bottom - 0.01),
            reason: 'the demo panel sits BELOW the editor viewport, a '
                'separate block (row 3a)');
        expect(demoRect.bottom, lessThanOrEqualTo(height + 0.01),
            reason: 'the demo panel fits within the surface: it is not '
                'clipped off the bottom');
        expect(editorRect.height, greaterThan(0),
            reason: 'the editor still gets real height on a '
                'phone surface (the Expanded wins over the '
                'fixed footer here)');
      });
    }

    testWidgets('the Demo tools heading, caption, both demo '
        'buttons and the notes heading all render at 375px',
        (tester) async {
      final runtime = await importRuntime();
      await pumpAt(tester, runtime, stage: const Size(375, 812));
      expect(tester.takeException(), isNull);

      expect(key('showcase-demo-heading'), findsOneWidget);
      expect(find.textContaining('Aiset showcase'), findsOneWidget);
      expect(find.text('Implementation notes'), findsOneWidget);
      expect(key('showcase-simulate'), findsOneWidget);
      expect(key('showcase-demo-fail'), findsOneWidget);

      // Row 3a's emphasis rule, re-checked at the
      // phone width: BOTH demo controls are TextButtons
      // (equal, lowest emphasis), so the failure
      // simulation never out-shouts the editor commands.
      for (final control in ['showcase-simulate', 'showcase-demo-fail']) {
        expect(tester.widget<TextButton>(key(control)), isNotNull,
            reason: '$control stays a borderless TextButton at 375px '
                '(no FilledButton emphasis sneaks back in)');
      }
    });
  });
}
