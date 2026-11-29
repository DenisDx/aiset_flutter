// The day/night tests of `examples/basic_editor`
// (`SPEC_.md` amendments 48.2 and 47, stage-4 slice S4k /
// T-91d2a). They pin the EXAMPLE's own appearance glue and the
// host shell, not the library's theme layer (`aiset_flutter`'s
// `theme_aiset_test`/`shell_theme_test`/`theme_resolver_test` do
// that):
//
//  * `appearance.dart`'s pure rules: the stored-value
//    normalization, the absent/invalid degradation to
//    `system`, the cycle order, and the `ThemeMode` mapping;
//  * the D5 brightness rule: a COLOR token from the style
//    document or the settings governs the LIGHT variant only,
//    while a brightness-neutral token governs BOTH;
//  * the host shell: the default seed under `system`
//    paints the light variant, the app-bar toggle CYCLES
//    system → light → dark through a REAL service
//    write round trip (the stored document moves, not only the
//    UI), the dark variant paints the shipped dark palette with
//    the user's geometry, and a freshly built second app over
//    the SAME session boots on the PERSISTED mode.
//
// Like `smoke_test.dart` the assets are read with `dart:io` from
// the package root — byte-for-byte what `rootBundle` ships,
// without the fake-async cold-load pitfall recorded in that file.
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:basic_editor/appearance.dart';
import 'package:basic_editor/main.dart';
import 'package:basic_editor/runtime_types.dart';
import 'package:basic_editor/settings_connection.dart';
import 'package:basic_editor/style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

/// One of the example's tracked assets.
String asset(String name) => File('assets/$name').readAsStringSync();

/// The EXAMPLE's own shipped values, so a change to an asset
/// fails a test instead of quietly changing the demo: the three
/// stored `theme` tokens, the style file they override, and the
/// shipped DARK palette's page and text roles. The two dark
/// values are pinned as LITERALS (T-91d2a: the #171412 page and
/// the #EDEBE9 text are amendment 48's AA-checked dark roles) and
/// re-checked against the library in the D5 group below, so a
/// palette move fails loudly here instead of quietly moving the
/// test's goalposts along with it.
const Color _settingsAccent = Color(0xFF7A3FA0);
const Color _filePage = Color(0xFFFBF9F4);
const Color _fileText = Color(0xFF101820);
const double _settingsFontSize = 16;
const double _compactRowVertical = 2.0;
const Color darkPage = Color(0xFF171412);
const Color darkText = Color(0xFFEDEBE9);
final Color darkAccent = AisetTheme.defaultDark.colors.accent;

/// A snapshot whose EFFECTIVE tree is [effective], for driving
/// `appearance.dart`'s read without a storage round trip. The
/// revisions and provenance are placeholders because nothing
/// here writes. Same shape as
/// `style_integration_test.dart`'s helper.
AisetSnapshot snapshotWith(Map<String, Object?> effective) => AisetSnapshot(
      documentId: kSettingsDocumentId,
      sourceText: '{}',
      storedTree: effective,
      effectiveTree: effective,
      activeTree: effective,
      provenance: const <String, Provenance>{},
      sourceRevision: 'test',
      descriptorRevision: 'test',
      activeRevision: 'test',
      layersRevision: 'test',
      resolverRevision: 'test',
      registryRevision: 'test',
      loadedFrom: 'memory',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final styleText = asset('style.json5');

  /// A stage big enough for the settings tree plus the app bar.
  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The style the paragraph under [keyName] PAINTS with — the
  /// effective resolved text style, which is what
  /// reaches the screen. Local copy of the barrier helper in
  /// `packages/aiset_flutter/test/theme_painted_text_test.dart`.
  TextStyle paintedStyle(WidgetTester tester, String keyName) {
    return tester.renderObject<RenderParagraph>(key(keyName)).text.style!;
  }

  /// The page background the embedded page PAINTS: the page column's
  /// own `DecoratedBox`, whose color is the installed variant's
  /// `shellBackground` role (the library's
  /// `DECISION(page-fill-is-extension)`).
  Color paintedPageColor(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(find
        .ancestor(
            of: key('aiset-settings-page'), matching: find.byType(DecoratedBox))
        .first);
    return (box.decoration as BoxDecoration).color!;
  }

  /// The installed theme the embedded page resolves through the
  /// HOST's `MaterialApp`.
  ThemeData installedTheme(WidgetTester tester) =>
      Theme.of(tester.element(key('aiset-settings-page')));

  /// The installed token extension the same context resolves.
  AisetTheme installedExtension(WidgetTester tester) =>
      AisetTheme.of(tester.element(key('aiset-settings-page')));

  /// Drains the async write round trip of one toggle tap (the
  /// 3c/3d settle pattern): repeated pumps run the
  /// service microtasks without a `pumpAndSettle` timeout risk,
  /// and the final long pump settles the shell's own
  /// `AnimatedTheme` fade so every assertion reads the TARGET
  /// tokens.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The example's real connection over an in-memory store,
  /// with the example's OWN tracked assets and bootstrap principal.
  Future<({AisetMemoryStorage store, RuntimeConnection connection})>
      connectSeed() async {
    final store = AisetMemoryStorage(absent: true);
    final bootstrap = await AisetBootstrap(
      source: AisetBootstrapSourceMemory(store),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: asset('settings_descriptor.json5'),
      seedText: asset('settings.json5'),
    ).run();
    expect(bootstrap.outcome, AisetBootstrapOutcome.seeded,
        reason: '${bootstrap.summary} ${bootstrap.failure ?? ''}');
    return (
      store: store,
      connection: RuntimeConnection.connected(
        bootstrap.session!,
        capabilities: bootstrap.capabilities,
        runtimeDescription: 'memory://appearance'),
    );
  }

  /// The host app over [connection], with the amendment-47
  /// style document installed, and its theme animation
  /// settled.
  Future<void> pumpHost(
    WidgetTester tester,
    RuntimeConnection connection, {
    Key? key,
  }) async {
    await tester.pumpWidget(BasicEditorApp(
      key: key,
      connection: connection,
      style: StyleDocument(text: styleText),
    ));
    await settle(tester);
  }

  Future<void> tapToggle(WidgetTester tester) async {
    await tester.tap(key('appearance-toggle'));
    await settle(tester);
  }

  // -- appearance.dart's pure rules -----------------------------------------

  group('the /appearance/mode reading rules', () {
    test('the cycle is system → light → dark → system', () {
      expect(nextMode('system'), 'light');
      expect(nextMode('light'), 'dark');
      expect(nextMode('dark'), 'system');
      // One full turn of the toggle returns to the start.
      var mode = kAppearanceModeDefault;
      for (var i = 0; i < kAppearanceModes.length; i++) {
        mode = nextMode(mode);
      }
      expect(mode, kAppearanceModeDefault);
    });

    test('an unknown mode restarts the cycle at system, so the '
        'toggle never strands the user on an undeclared value', () {
      expect(nextMode('nonsense'), 'light');
      expect(nextMode(''), 'light');
    });

    test('the stored value normalizes to the enum, and absent or '
        'invalid degrades to system', () {
      expect(appearanceModeOf('dark'), 'dark');
      expect(appearanceModeOf(' Dark '), 'dark',
          reason: 'trimmed and case-insensitive');
      for (final invalid in <Object?>[
        null,
        'SYSTEM!',
        'midnight',
        2,
        true,
        <String>['dark'],
      ]) {
        expect(appearanceModeOf(invalid), kAppearanceModeDefault,
            reason: 'no valid choice means the platform decides: $invalid');
      }
    });

    test('the mode maps onto the MaterialApp themeMode',
        () {
      expect(themeModeForMode('system'), ThemeMode.system);
      expect(themeModeForMode('light'), ThemeMode.light);
      expect(themeModeForMode('dark'), ThemeMode.dark);
      // The stored-value form degrades identically.
      expect(themeModeFromStored('dark'), ThemeMode.dark);
      expect(themeModeFromStored(null), ThemeMode.system);
      expect(themeModeFromStored('Sepia'), ThemeMode.system);
    });

    test('readAppearanceMode reads the EFFECTIVE tree and answers '
        'system for every absent or unusable shape', () {
      expect(
          readAppearanceMode(
              snapshotWith(<String, Object?>{
                'appearance': <String, Object?>{'mode': 'dark'}
              })),
          'dark');
      expect(
          readAppearanceMode(
              snapshotWith(<String, Object?>{
                'appearance': <String, Object?>{'mode': 'DARK'}
              })),
          'dark',
          reason: 'the same normalization as appearanceModeOf');
      // No section at all, no value at all, and a value of the wrong
      // SHAPE all answer the descriptor's own default.
      expect(readAppearanceMode(snapshotWith(<String, Object?>{})), 'system');
      expect(
          readAppearanceMode(
              snapshotWith(<String, Object?>{'appearance': <String, Object?>{}})),
          'system');
      expect(
          readAppearanceMode(
              snapshotWith(<String, Object?>{
                'appearance': <String, Object?>{'mode': 7}
              })),
          'system',
          reason: 'a number is not an enum member');
      expect(
          readAppearanceMode(
              snapshotWith(<String, Object?>{'appearance': 'nope'})),
          'system',
          reason: 'a section that is not an object addresses no mode');
      expect(readAppearanceMode(null), 'system',
          reason: 'no snapshot yet is no choice yet');
    });
  });

  // -- the D5 brightness rule -----------------------------------------------

  group('the brightness rule for the two style inputs (D5)', () {
    test('the pinned dark literals ARE the library\'s shipped '
        'dark roles, so the literal pins above are the real '
        'AA-checked palette', () {
      expect(darkPage, AisetTheme.defaultDark.colors.shellBackground);
      expect(darkText, AisetTheme.defaultDark.colors.fieldText);
    });

    test('withoutColorTokens keeps the neutral keys and drops the '
        'color keys', () {
      final filtered = withoutColorTokens(<Object?, Object?>{
        'accentColor': '#7A3FA0',
        'backgroundColor': '#FBF9F4',
        'textColor': '#101820',
        'secondaryTextColor': '#5E5B59',
        'highlightColor': '#D97C06',
        'errorColor': '#8E1B14',
        'borderColor': '#7A828C',
        'fontSize': 16,
        'labelFontSize': 11,
        'indent': 12,
        'radius': 10,
        'density': 'compact',
      })!;
      expect(filtered.keys,
          <Object?>['fontSize', 'labelFontSize', 'indent', 'radius',
            'density'],
          reason: 'every color-role key is withheld, and '
              'the brightness-neutral keys keep their values and order');
      expect(filtered['fontSize'], 16);
      expect(filtered['density'], 'compact');
      // The library's vocabulary is what the filter reads,
      // so a grown vocabulary is applied and not silently
      // leaked into the dark variant.
      expect(AisetStyleTokens.fromMap(<Object?, Object?>{
        'accentColor': '#7A3FA0',
        'fontSize': 16,
      }).colors.keys, <String>['accentColor']);
      expect(withoutColorTokens(null), isNull,
          reason: 'the "no input" marker passes through');
    });

    test('the dark variant withholds both style inputs\' colors '
        'and keeps their neutral tokens; the light variant keeps both', () {
      final resolved = resolveStyle(
        styleText: styleText,
        snapshot: snapshotWith(<String, Object?>{
          'theme': <String, Object?>{
            'accentColor': '#7A3FA0',
            'fontSize': 16,
            'density': 'compact',
          },
        }),
      );
      expect(resolved.diagnostics, isEmpty);
      // Light: the whole amendment-47 precedence, as before.
      expect(resolved.theme.colors.accent, _settingsAccent);
      expect(resolved.theme.colors.shellBackground, _filePage);
      expect(resolved.theme.colors.fieldText, _fileText);
      // Dark: the shipped dark palette, untouched by either input's
      // colors — a light-tuned accent can never contaminate it.
      expect(resolved.dark.colors, AisetTheme.defaultDark.colors);
      expect(resolved.dark.colors.accent, darkAccent);
      expect(resolved.dark.colors.shellBackground, darkPage);
      expect(resolved.dark.colors.fieldText, darkText);
      // Dark: the brightness-neutral tokens DO apply, identically to light.
      expect(resolved.dark.typography.field.fontSize,
          resolved.theme.typography.field.fontSize);
      expect(resolved.dark.typography.field.fontSize, _settingsFontSize);
      expect(resolved.dark.density.rowVertical, _compactRowVertical);
      expect(resolved.dark.spacing, resolved.theme.spacing);
      expect(resolved.dark.radii, resolved.theme.radii);
      expect(resolved.dark.motion, resolved.theme.motion);
      // And the dark variant really is the dark palette, not
      // a copy of the light one.
      expect(resolved.dark, isNot(equals(resolved.theme)));
    });

    test('with no style inputs at all the two variants are exactly the '
        'library defaults', () {
      final resolved =
          resolveStyle(styleText: null, snapshot: snapshotWith({}));
      expect(resolved.theme, AisetTheme.defaultLight);
      expect(resolved.dark, AisetTheme.defaultDark);
    });
  });

  // -- the host shell ------------------------------------------------------

  group('the day/night host shell', () {
    testWidgets('the default seed with mode system follows the light '
        'platform: the light variant is painted', (tester) async {
      setStage(tester);
      // The precondition, stated rather than assumed:
      // `flutter_tester` reports a LIGHT platform brightness.
      expect(tester.platformDispatcher.platformBrightness, Brightness.light);
      final seed = await connectSeed();
      // And the seed really stores the mode the
      // descriptor defaults to.
      expect(
          readAppearanceMode(seed.connection.session!.snapshot), 'system');

      await pumpHost(tester, seed.connection);

      expect(installedTheme(tester).brightness, Brightness.light);
      // The amendment-47 projection still governs the light
      // variant: the settings accent is the painted primary.
      expect(installedTheme(tester).colorScheme.primary, _settingsAccent);
      expect(paintedPageColor(tester), _filePage);
      expect(paintedStyle(tester, 'row-title:/player').color, _fileText);
      expect(find.byIcon(Icons.brightness_auto), findsOneWidget,
          reason: 'the toggle names the current mode');
    });

    testWidgets('two taps cycle system → light → dark through a real '
        'write round trip, and the dark variant paints', (tester) async {
      setStage(tester);
      // The platform stays LIGHT for the whole test, so
      // every dark pixel below is the PERSISTED MODE's doing and not
      // the platform's.
      expect(tester.platformDispatcher.platformBrightness, Brightness.light);
      final seed = await connectSeed();
      await pumpHost(tester, seed.connection);

      // Tap 1: system → light. The forced light variant is the same
      // palette the platform was already following, so the
      // mode/tooltip/icon move while the pixels do not.
      await tapToggle(tester);
      expect(find.byIcon(Icons.light_mode), findsOneWidget);
      expect(tester.widget<IconButton>(key('appearance-toggle')).tooltip,
          contains('light'));
      expect(installedTheme(tester).brightness, Brightness.light);
      expect(paintedPageColor(tester), _filePage);

      // Tap 2: light → dark. The shipped dark palette surfaces even
      // though the platform brightness never left light.
      await tapToggle(tester);
      expect(find.byIcon(Icons.dark_mode), findsOneWidget);
      expect(installedTheme(tester).brightness, Brightness.dark);
      expect(installedTheme(tester).colorScheme.onSurface, darkText);
      expect(paintedPageColor(tester), darkPage,
          reason: 'the page fill is the DARK variant\'s shellBackground');
      expect(paintedStyle(tester, 'row-title:/player').color, darkText,
          reason: 'a row title is PRIMARY text of the dark scheme');
      expect(paintedStyle(tester, 'row-title:/player').fontSize,
          installedExtension(tester).typography.title.fontSize,
          reason: 'the painted row heading takes the dark variant\'s '
              'own shape');

      // The persistence half of the round trip: the AUTHORITATIVE
      // stored document moved, not only the widget tree.
      final controller =
          tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
              .controller;
      final reloaded = await controller.reload();
      expect(reloaded.snapshot, isNotNull, reason: '${reloaded.failure}');
      expect(controller.snapshot!.effectiveAtPointer('/appearance/mode'),
          'dark');
      expect(controller.snapshot!.storedAt('/appearance/mode'), 'dark',
          reason: 'the value is in the stored tree, not only in a '
              'descriptor default');
      expect(seed.store.text, contains('"dark"'),
          reason: 'the mode is in the bytes on the storage port');

      // And a freshly built SECOND app over the SAME session
      // boots dark: the round trip closes through the service, which
      // is what a real restart does.
      await pumpHost(tester, seed.connection,
          key: const ValueKey<String>('second-app'));
      expect(readAppearanceMode(
              tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
                  .controller
                  .snapshot),
          'dark');
      expect(installedTheme(tester).brightness, Brightness.dark);
      expect(paintedPageColor(tester), darkPage);
      expect(find.byIcon(Icons.dark_mode), findsOneWidget);
    });

    testWidgets('the settings colors do NOT contaminate '
        'dark, while the settings density and font size DO '
        'apply there', (tester) async {
      setStage(tester);
      // The stored style section carries a light-tuned accent, and
      // the style file carries light-tuned text and page colors: all
      // three must stay out of the dark variant.
      final seed = await connectSeed();
      await pumpHost(tester, seed.connection);
      final controller =
          tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
              .controller;
      // Reach DARK the real way: system → light → dark is
      // two taps, and every step is a persisted write.
      await tapToggle(tester);
      await tapToggle(tester);
      expect(installedTheme(tester).brightness, Brightness.dark);

      // The painted text role is the DARK default, not the
      // file's light text color and not the settings accent.
      expect(installedExtension(tester).colors, AisetTheme.defaultDark.colors);
      expect(installedTheme(tester).colorScheme.onSurface, darkText,
          reason: 'D5: a stored/FILE text color governs the light variant '
              'only');
      expect(installedTheme(tester).colorScheme.onSurface, isNot(_fileText));
      expect(installedTheme(tester).colorScheme.primary, darkAccent,
          reason: 'the settings accent stayed in the light variant');
      expect(installedTheme(tester).colorScheme.surface, darkPage);
      expect(paintedPageColor(tester), darkPage);

      // The brightness-NEUTRAL settings tokens DO apply in dark,
      // as shapes the screen actually takes.
      expect(installedExtension(tester).typography.field.fontSize,
          _settingsFontSize,
          reason: 'fontSize is brightness-neutral');
      expect(installedExtension(tester).density.rowVertical,
          _compactRowVertical,
          reason: 'density is brightness-neutral');
      // The PAINTED room of a row: the row's own Container
      // carries the density padding (its nearest Container
      // ancestor is the row box, whose symmetric vertical
      // padding IS the density's row room — top and bottom each).
      final rowContainer = tester.widget<Container>(find
          .ancestor(
              of: key('row-title:/player'), matching: find.byType(Container))
          .first);
      final rowPadding = rowContainer.padding! as EdgeInsets;
      expect(rowPadding.top, _compactRowVertical,
          reason: 'the compact density from settings is the painted '
              'room a dark row takes (top)');
      expect(rowPadding.bottom, _compactRowVertical,
          reason: '…and the same room below (symmetric padding)');

      // The light variant of the SAME resolution still carries the stored
      // accent: the withholding is per variant, never global.
      final resolved =
          resolveStyle(styleText: styleText, snapshot: controller.snapshot);
      expect(resolved.theme.colors.accent, _settingsAccent);
      expect(resolved.dark.colors.accent, darkAccent);
    });

    testWidgets('the toggle is always visible and is the demo\'s '
        'showcase chrome', (tester) async {
      setStage(tester);
      final seed = await connectSeed();
      await pumpHost(tester, seed.connection);
      // D6: present from the FIRST frame, under a host Scaffold/AppBar
      // rather than the opt-in AisetSettingsApp (D1).
      expect(find.byType(AisetSettingsApp), findsNothing);
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(AisetSettingsPage), findsOneWidget);
      expect(key('appearance-toggle'), findsOneWidget);
      expect(
          tester.widget<IconButton>(key('appearance-toggle')).tooltip,
          isNotNull,
          reason: 'the affordance carries a semantic label');
    });

    testWidgets('an external commit moves the revision, so the clean editor '
        'LIVE-ADOPTS it (4f) and the toggle\'s next write lands on '
        'the fresh base WITHOUT overwriting the external change (amendment 8)',
        (tester) async {
      setStage(tester);
      final seed = await connectSeed();
      await pumpHost(tester, seed.connection);
      final controller =
          tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage))
              .controller;
      // D3's CAS is real: an external write moves the
      // revision under the app.
      final external = await controller.service.applyOperations(
        controller.documentId,
        [
          const AisetOperation(
              kind: AisetOperationKind.set,
              path: '/player/volume',
              valueText: '9'),
        ],
        expected: controller.snapshot!.revisionPair,
        principal: controller.principal,
      );
      expect(external.stored, isTrue, reason: '${external.failure}');

      // Slice 4f (`SPEC.md` amendment 8): the app's editor
      // is CLEAN, so its subscription live-adopts the external
      // commit on the next event-loop turn — no conflict, no
      // stale-pair refusal. (The stale-pair REFUSAL this test used
      // to pin is NOT lost: it is the amendment-8 answer for a
      // DIRTY editor, pinned by the dirty sub-block of
      // `editor_ui4f_subscriptions_test.dart` 4f-01 and by
      // `controller_conflict_permissions_test.dart`. For a clean
      // editor amendment 8 prefers adopting the external truth,
      // which is exactly what 4f now does.) Settle so the live
      // refresh lands before asserting.
      await settle(tester);
      expect(controller.snapshot!.sourceRevision, external.revision,
          reason: 'the clean editor LIVE-ADOPTED the external commit '
              '(4f): its snapshot moved to the external revision '
              'with no Reload tap');
      expect(seed.store.text, contains('volume: 9'),
          reason: 'the external write stands');
      expect(readAppearanceMode(controller.snapshot), 'system',
          reason: 'the adoption paints the stored truth (still system)');
      expect(installedTheme(tester).brightness, Brightness.light);

      // The adoption cleared the stale base: the FIRST tap now
      // presents a FRESH pair, so it lands — and the external
      // volume edit is preserved (amendment 8:
      // the adopt reads the CURRENT bytes, so the toggle only
      // changes /appearance/mode).
      await tapToggle(tester);
      expect(seed.store.text, contains('"light"'),
          reason: 'the live-adopted base is fresh, so the toggle '
              'cycles system → light in ONE tap');
      expect(seed.store.text, contains('volume: 9'),
          reason: 'the adopted edit + the toggle coexist; the external '
              'change was never written over');
    });
  });
}
