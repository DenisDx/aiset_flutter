import 'dart:io';

import 'package:aiset_core/aiset_core.dart' show AisetMemoryStorage;
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// Stage-3 slice 3e-ii, the two shells (`SPEC.md` amendment 16):
//
//  * `AisetSettingsPage` — the ready page. It creates NO MaterialApp,
//    router or global theme, so it is pumped BARE here exactly like
//    the editor suite, and once inside a host `MaterialApp` to pin
//    that embedding;
//  * `AisetSettingsApp` — the opt-in standalone shell, the ONE
//    MaterialApp in the package: it boots with the chrome delegates,
//    the clamped locale and the theme plumbing wired, and commands
//    still leave only through the host's controller
//    (HUI-09: the widget path stages, nothing more).
//
// The chrome title comes from the injected delegate's `labelRoot`
// (`DECISION(l10n-ancestor)`), and the appearance layer is pinned
// by `theme_aiset_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers (the 3b/3c/3d conventions) --------------------------------------

  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Finder rowValue(String path) => key('row-value:$path');
  Finder rowTitle(String path) => key('row-title:$path');
  Finder editorField(String path) => key('editor-field:$path');
  Finder editorButton(String action, String path) =>
      key('editor-$action:$path');

  String titleText(WidgetTester tester) =>
      tester.widget<Text>(key('aiset-settings-page-title')).data!;

  /// The page, pumped BARE (no MaterialApp) unless [wrap].
  Future<AisetEditorController> pumpPage(
    WidgetTester tester, {
    String? title,
    Widget Function(Widget page)? wrap,
  }) async {
    setStage(tester);
    final controller = await openRenderController();
    final page = AisetSettingsPage(controller: controller, title: title);
    await tester.pumpWidget(wrap?.call(page) ?? page);
    await tester.pump();
    return controller;
  }

  /// The standalone shell over a fresh render controller.
  Future<AisetEditorController> pumpApp(
    WidgetTester tester, {
    ThemeData? theme,
    AisetMemoryStorage? store,
  }) async {
    setStage(tester);
    final controller = await openRenderController(store: store);
    await tester.pumpWidget(
        AisetSettingsApp(controller: controller, theme: theme));
    await tester.pump();
    return controller;
  }

  /// Opens the inline editor on [path], types [text], commits
  /// (the 3b scalar path, this time through a shell).
  Future<void> editScalar(WidgetTester tester, String path, String text) async {
    await tester.tap(rowValue(path), warnIfMissed: false);
    await tester.pump();
    expect(editorField(path), findsOneWidget,
        reason: 'the inline field opened through the shell');
    await tester.enterText(editorField(path), text);
    await tester.pump();
    await tester.tap(editorButton('commit', path), warnIfMissed: false);
    await tester.pump();
  }

  // -- 1. AisetSettingsPage, bare --------------------------------------------------

  testWidgets('AisetSettingsPage renders BARE: the chrome title from the '
      'injected delegate plus the tree rows, no MaterialApp anywhere',
      (tester) async {
    final controller = await pumpPage(tester);
    expect(tester.takeException(), isNull);

    // The amendment-16 premise: the page created no app shell and
    // the host supplied nothing.
    expect(
        find.ancestor(
            of: find.byType(AisetSettingsPage),
            matching: find.byType(MaterialApp)),
        findsNothing);
    final pageContext = tester.element(find.byType(AisetSettingsPage));
    expect(Localizations.maybeLocaleOf(pageContext), isNull,
        reason: 'no scope above the page itself');

    // The title bar: `labelRoot` through the injected chrome scope,
    // published as an accessibility header.
    expect(titleText(tester), lookupAppLocalizations(const Locale('en')).labelRoot);
    expect(titleText(tester), 'configuration');
    expect(_headerSemanticsOfTitle(tester).properties.header, isTrue,
        reason: 'the title bar is an accessibility header');

    // The body is the default editor with its tree.
    expect(find.byType(AisetEditor), findsOneWidget);
    expect(rowTitle(''), findsOneWidget);
    expect(rowValue('/ui/volume'), findsOneWidget);
    expect(key('toolbar-apply'), findsOneWidget);
    expect(find.descendant(
        of: key('node-row:/ui'), matching: find.text('Interface')),
        findsOneWidget);
    expect(controller.isDisposed, isFalse,
        reason: 'the shell never disposes a controller it was handed');
  });

  testWidgets('the page [title] slot overrides only the bar text',
      (tester) async {
    await pumpPage(tester, title: 'Studio Settings');
    expect(titleText(tester), 'Studio Settings');
    expect(
        find.descendant(
            of: key('aiset-settings-page'), matching: rowTitle('')),
        findsOneWidget,
        reason: 'the ROOT ROW still shows the chrome label');
    expect(tester.widget<AisetEditor>(find.byType(AisetEditor)).rowDecorator,
        isNull);
  });

  // -- 2. AisetSettingsPage inside a host MaterialApp --------------------------------

  testWidgets('the page embeds in a host MaterialApp shipping the chrome '
      'delegate: the host instance is used verbatim, the host locale '
      'honored', (tester) async {
    await pumpPage(
      tester,
      wrap: (page) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates:
            const <LocalizationsDelegate<dynamic>>[AppLocalizations.delegate],
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(key('aiset-settings-page-title'), findsOneWidget);
    expect(titleText(tester), 'configuration');

    // The delegate the host supplied is used verbatim: the chrome
    // the page reads IS the host instance, identity
    // included (the pattern l10n_app_localizations_test pins for
    // the editor).
    final hostScope =
        AppLocalizations.of(tester.element(find.byType(AisetSettingsPage)));
    final inner = AppLocalizations.of(tester.element(key('toolbar-validate')));
    expect(hostScope, isNotNull);
    expect(inner, same(hostScope));
    expect(inner!.localeName, 'en',
        reason: 'the host FORCED locale is honored (the shipped set is '
            'en-only, so the honored value is en)');
  });

  testWidgets('a host MaterialApp WITHOUT the chrome delegate still '
      'renders the page: the merged scope keeps the HOST locale',
      (tester) async {
    // A realistic host: its own delegates DO serve its locale
    // (the Global* list supports zh), they just do not
    // carry the aiset chrome — which is exactly the case
    // `ensureHostBasics` merges for.
    const hostLocale = Locale('zh');
    await pumpPage(
      tester,
      wrap: (page) => MaterialApp(
        locale: hostLocale,
        // The host's forced locale must sit in ITS OWN supported
        // list, or the framework drops it and the scope locale
        // is not the host's.
        supportedLocales: const <Locale>[hostLocale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: page,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(titleText(tester), 'configuration',
        reason: 'the chrome delegate is merged for the subtree');
    final inner = tester.element(key('toolbar-validate'));
    expect(Localizations.maybeLocaleOf(inner), hostLocale,
        reason: 'the override keeps the host locale (amendment 20 '
            'step 1)');
    expect(AppLocalizations.of(inner)!.localeName, 'en',
        reason: 'and the clamping chrome delegate answers with the en '
            'template instead of resolving to nothing');
  });

  // -- 3. AisetSettingsApp, standalone -------------------------------------------------

  testWidgets('AisetSettingsApp boots standalone: it IS the MaterialApp, '
      'ships the chrome wiring, and the editor renders',
      (tester) async {
    final controller = await pumpApp(tester);
    expect(tester.takeException(), isNull);

    expect(find.byType(MaterialApp), findsOneWidget,
        reason: 'the opt-in shell is the ONE MaterialApp in the package');
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'Aiset Settings',
        reason: 'the raw window title is host text, never chrome text');
    expect(app.localizationsDelegates,
        AppLocalizations.localizationsDelegates,
        reason: 'the example must not hand-roll the gen-l10n wiring');
    expect(app.supportedLocales, AppLocalizations.supportedLocales);

    // Home is the ready page over the host's controller.
    expect(find.byType(AisetSettingsPage), findsOneWidget);
    expect(find.byType(AisetEditor), findsOneWidget);
    expect(rowValue('/ui/volume'), findsOneWidget);
    expect(titleText(tester), 'configuration');
    expect(key('toolbar-apply'), findsOneWidget);
    expect(
        tester.widget<AisetSettingsPage>(find.byType(AisetSettingsPage)).controller,
        same(controller));
    expect(controller.isDisposed, isFalse);
  });

  testWidgets('a scalar edit staged through AisetSettingsApp reaches the '
      'controller and writes nothing (HUI-09)', (tester) async {
    final store = AisetMemoryStorage(initialText: kSixLeafDocument);
    final controller = await pumpApp(tester, store: store);

    await editScalar(tester, '/ui/volume', '8');
    expect(controller.pendingOperations.single.valueText, '8');
    expect(controller.isDirty, isTrue);
    expect(key('chip-pending:/ui/volume'), findsOneWidget,
        reason: 'the badge echoes the draft through the shell');
    expect(store.text, isNot(contains('volume: 8')),
        reason: 'staging writes NOTHING — only Apply does, and no '
            'Apply ran here');
  });

  // -- 4. the app's theme plumbing ---------------------------------------------------------

  testWidgets('AisetSettingsApp registers the token facets on its own '
      'default theme and honors a [theme] override', (tester) async {
    // Default: the app's own ThemeData carries the extension, so a
    // widget inside the app reads the tokens THROUGH it (a bare
    // tree would answer the same values by
    // fallback — this pins the registration itself).
    await pumpApp(tester);
    expect(tester.takeException(), isNull);
    final inside = tester.element(key('aiset-settings-page-title'));
    expect(Theme.of(inside).extension<AisetTheme>(), isNotNull);
    // S4c: this is the redesign's
    // shipped page color. The app registers
    // `AisetTheme.themeDataWith(ThemeData.fallback())`, i.e. the
    // default token set and no literal of its own, so
    // what this pins is "the app hands down the shipped
    // default" — the value simply follows the
    // redesign.
    expect(AisetTheme.of(inside).colors.shellBackground,
        const Color(0xFFF6F5F4));

    // Override: the host's AisetTheme reaches the rendered page
    // background through the app's theme slot. The MaterialApp
    // FADES theme changes (kThemeAnimationDuration), so settle
    // past the fade before reading the tokens.
    const customPage = Color(0xFF102030);
    setStage(tester);
    final overrideController = await openRenderController();
    await tester.pumpWidget(AisetSettingsApp(
      controller: overrideController,
      theme: AisetTheme.themeDataWith(
        ThemeData.fallback(),
        theme: AisetTheme(
            colors: AisetColors.fallback.copyWith(shellBackground: customPage)),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        AisetTheme.of(tester.element(key('aiset-settings-page-title')))
            .colors
            .shellBackground,
        customPage);
    final painted = tester.widget<DecoratedBox>(find
        .ancestor(
            of: key('aiset-settings-page'),
            matching: find.byType(DecoratedBox))
        .first);
    expect((painted.decoration as BoxDecoration).color, customPage);
  });

  // -- 5. import hygiene of the shells -----------------------------------------------------

  test('the shells and the theme import no dart:io, no FFI/isolate '
      'access and no storage package (`SPEC.md` amendments 1 and 16)',
      () {
    // File IO here is TEST-side scanning only
    // (`flutter test` runs with the package root as the working
    // directory; the repository-root fallback keeps the
    // check alive under a runner started elsewhere).
    final sources = <String, String>{};
    for (final relative in const [
      'lib/src/shells/aiset_settings_page.dart',
      'lib/src/shells/aiset_settings_app.dart',
      'lib/src/theme/aiset_theme.dart',
    ]) {
      for (final base in [
        Directory.current.path,
        '${Directory.current.path}/packages/aiset_flutter',
      ]) {
        final file = File('$base/$relative');
        if (file.existsSync()) {
          sources[relative] = file.readAsStringSync();
          break;
        }
      }
    }
    expect(sources.length, 3,
        reason: 'every scanned file was found relative to the '
            'working directory');

    const forbiddenPrefixes = [
      'dart:io',
      'dart:ffi',
      'dart:isolate',
      'dart:developer',
      'package:aiset_storage_',
      'package:aiset_remote',
      'package:aiset_functional',
      'package:http',
      'package:dio',
      'package:path_provider',
      'package:shared_preferences',
    ];
    for (final entry in sources.entries) {
      final imports = _importUris(entry.value);
      expect(imports, isNotEmpty,
          reason: 'non-vacuity: ${entry.key} yields import lines');
      for (final uri in imports) {
        for (final forbidden in forbiddenPrefixes) {
          expect(uri, isNot(startsWith(forbidden)),
              reason: '${entry.key} imports $uri');
        }
      }
    }

    // Amendment 17: the PAGE needs no Material — only the
    // opt-in shell, which owns the single MaterialApp, may
    // import it. (The theme file imports Material for the
    // ThemeExtension/ThemeData types alone, documented there.)
    final pageImports = _importUris(sources['lib/src/shells/aiset_settings_page.dart']!);
    expect(pageImports, contains('package:flutter/widgets.dart'));
    expect(
        pageImports.where((uri) => uri.startsWith('package:flutter/material.dart')),
        isEmpty,
        reason: 'the page is a pure widgets-layer shell');
  });
}

/// Every `import`/`export` URI of [source], in order.
List<String> _importUris(String source) => [
      for (final match in RegExp("^(?:import|export)\\s+'([^']+)'", multiLine: true)
          .allMatches(source))
        match.group(1)!,
    ];

/// The NEAREST [Semantics] ancestor of the title bar's Text —
/// the page's own header wrapper (the editor's rows carry
/// their own Semantics widgets deeper in the tree, so a finder
/// over ALL ancestors is ambiguous).
Semantics _headerSemanticsOfTitle(WidgetTester tester) {
  final element = tester.element(
      find.byKey(const ValueKey<String>('aiset-settings-page-title')));
  late Semantics found;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is Semantics) {
      found = widget;
      return false;
    }
    return true;
  });
  return found;
}
