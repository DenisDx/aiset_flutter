import 'package:aiset_flutter/aiset_flutter.dart'
    show AisetEditor, AisetEditorController, AisetEditorPanel, AisetTheme;
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/chrome_presentation.dart'
    show
        AisetChrome,
        AisetChromeMenuItem,
        AisetChromeMode,
        AisetOverlayHost,
        kAisetMaterialLocalizationsTypeName;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// ui-r2a (`proposal_ui_update1.md` §2): the adaptive presentation seam, its
// THREE runtime paths, and the probe that chooses between them. Nothing else
// moved this round: no shipped panel is migrated (r3/r4) and no toolbar is
// restructured (r2b), so every assertion here is about the seam alone.
//
// The three host shapes, and why each is the shape that selects its path:
//
//  * PATH 1 (host route) — `Localizations(delegates:
//    AppLocalizations.localizationsDelegates) > Navigator`. That generated
//    list carries `GlobalMaterialLocalizations.delegate`, whose
//    `LocalizationsDelegate.type` IS `MaterialLocalizations`, so the tree
//    resolves a real Material chrome delegate AND a real route stack — exactly
//    what a `MaterialApp` provides. It is deliberately NOT a `MaterialApp`:
//    `package:flutter/material.dart` is itself `@Deprecated` in the pinned SDK,
//    so importing it here would be the round's forbidden 27th
//    `deprecated_member_use` (the seam's library doc says why the library may
//    not import it either). `AisetSettingsApp` would work too; this shape is
//    used because it additionally proves the detection reads the DELEGATE TYPE
//    and not the presence of a Material widget class.
//  * PATH 2 (widgets overlay) — the editor's own `ensureHostBasics` over a
//    tree-shaped body, with no `Navigator` and no Material chrome above it.
//    `ensureHostBasics` installs the library's `AisetOverlayHost`, and that
//    theatre is where path 2 floats (§0 R1's "выезжают снизу").
//  * PATH 3 (inline) — no host basics at all: a bare `Directionality` around
//    the seam, i.e. §2's "a test pumps a bare `Column(child: myPanel)`".
//
// Facts verified against the SDK while writing this suite, each of which an
// assertion below depends on:
//
//  * the pinned test viewport is 800×600 LOGICAL px, and the shipped
//    `spacing.edge` token is 8 (asserted in OV-03, not assumed);
//  * a route's `ModalBarrier` is `IgnorePointer`-gated until the route
//    transition has run, so every barrier tap here is preceded by `settle`;
//  * a `Navigator` installs its own `Overlay` (navigator.dart:5974), which is
//    why a route stack WITHOUT Material chrome is path 2 and not path 3
//    (PROBE-04 pins exactly that);
//  * `AisetOverlayHost` shrink-wraps to its content entry, so a path-2 host
//    needs a body with real height — [theatreTree] gives it one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// Drains the seam's one-frame mount deferral and its 200 ms transition (the
  /// suite family's settle shape — no `pumpAndSettle` timeout risk against a
  /// route that owns a live animation).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// The owner's panel body: one keyed marker, so "did the seam render MY
  /// content" is a direct question in every path.
  Widget body() => const Text('the seam body marker',
      textScaler: TextScaler.noScaling,
      key: ValueKey<String>('seam-body-sentinel'));

  late List<String> picked;
  late int treeTaps;
  setUp(() {
    picked = <String>[];
    treeTaps = 0;
  });

  // -- the probe: which path does a host shape select? -------------------------

  group('AisetChrome.modeOf selects §2\'s path from the host shape', () {
    testWidgets('PROBE-01 a route stack + a MaterialLocalizations-typed delegate '
        'select the host-route path', (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(hostDialogTree(Probe(seen)));

      expect(seen, [AisetChromeMode.hostDialog],
          reason: 'both probe halves answer inside the host route, so the seam '
              'must use the host\'s own Navigator');
      final BuildContext context = tester.element(find.byType(Probe));
      expect(AisetChrome.hasHostNavigator(context), isTrue);
      expect(AisetChrome.hasMaterialChrome(context), isTrue,
          reason: 'the chrome is resolved by the delegate TYPE found in the host '
              'scope — the type is never named or imported here');
    });

    testWidgets('PROBE-02 the library\'s own theatre with no host chrome selects the '
        'widgets-overlay path', (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(ensureHostBasics(Probe(seen)));

      expect(seen, [AisetChromeMode.overlayFloat],
          reason: 'no Navigator and no Material chrome, but ensureHostBasics '
              'installed a theatre the seam can float in');
      expect(find.byType(Navigator), findsNothing);
      expect(find.byType(AisetOverlayHost), findsOneWidget,
          reason: 'that theatre IS the signal the mode was read off');
      final BuildContext context = tester.element(find.byType(Probe));
      expect(AisetChrome.hasMaterialChrome(context), isFalse,
          reason: 'the editor\'s injected chrome scope declares AppLocalizations and '
              'WidgetsLocalizations only — no Material chrome');
      expect(AisetChrome.hasHostNavigator(context), isFalse);
    });

    testWidgets('PROBE-03 neither a theatre nor a route stack selects the inline path',
        (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(inlineTree(Probe(seen)));

      expect(seen, [AisetChromeMode.inline],
          reason: 'the strictest bare host: §2 path 3 renders in flow');
      final BuildContext context = tester.element(find.byType(Probe));
      expect(Overlay.maybeOf(context), isNull);
      expect(AisetChrome.hasHostNavigator(context), isFalse);
    });

    testWidgets('PROBE-04 a route stack WITHOUT Material chrome is NOT the host-route '
        'path (the chrome half of the probe is load-bearing)', (tester) async {
      final seen = <AisetChromeMode>[];
      // A real Navigator whose scope declares widgets chrome only.
      await tester.pumpWidget(Localizations(
        locale: const Locale('en'),
        delegates: const <LocalizationsDelegate<dynamic>>[
          DefaultWidgetsLocalizations.delegate,
        ],
        child: Navigator(
          onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (BuildContext context, _, _) => Probe(seen),
          ),
        ),
      ));
      final BuildContext context = tester.element(find.byType(Probe));
      expect(AisetChrome.hasHostNavigator(context), isTrue,
          reason: 'the Navigator half DOES pass…');
      expect(AisetChrome.hasMaterialChrome(context), isFalse,
          reason: '…but no MaterialLocalizations-typed delegate resolves, so path 1 '
              'must NOT fire even though a route stack is right there');
      expect(seen, [AisetChromeMode.overlayFloat],
          reason: '§2 falls to the next path, and a Navigator installs its own '
              'Overlay — a real theatre to float in');
    });

    testWidgets('PROBE-05 the detection matches a TYPE, not the mere presence of chrome',
        (tester) async {
      // (a) the chrome delegate alone, with NO Navigator and NO Material widget
      // anywhere in the tree, is enough for the chrome half.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Localizations(
          locale: const Locale('en'),
          delegates: AppLocalizations.localizationsDelegates,
          child: const _ScopeMarker(),
        ),
      ));
      // Read from a DESCENDANT: `Localizations.of` looks at the
      // ancestor scopes of `context`, and the `Localizations` element itself
      // is above its own scope.
      final BuildContext scope = tester.element(find.byType(_ScopeMarker));
      expect(AisetChrome.hasMaterialChrome(scope), isTrue,
          reason: 'the generated list carries a MaterialLocalizations-typed delegate '
              'and its loaded resource resolves by that Type');
      expect(find.byType(Navigator), findsNothing);
      expect(AisetChrome.hasHostNavigator(scope), isFalse,
          reason: 'and this scope has no route stack at all');
      expect(AisetChrome.modeOf(scope), AisetChromeMode.inline,
          reason: '…but modeOf still needs a theatre for path 2, so chrome alone is '
              'not enough to float anything');

      // (b) a scope that DOES declare and load chrome of its own, whose type is
      // simply not Material's.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Localizations(
          locale: const Locale('en'),
          delegates: const <LocalizationsDelegate<dynamic>>[
            _LookalikeChromeDelegate(),
            DefaultWidgetsLocalizations.delegate,
          ],
          child: const _ScopeMarker(),
        ),
      ));
      final BuildContext lookalike = tester.element(find.byType(_ScopeMarker));
      expect(AisetChrome.hasMaterialChrome(lookalike), isFalse,
          reason: 'a loaded resource whose delegate type is not '
              '`MaterialLocalizations` is not Material chrome');
      expect(kAisetMaterialLocalizationsTypeName, 'MaterialLocalizations',
          reason: 'the exact string the match is on, pinned so an SDK rename cannot '
              'pass silently');
    });

    testWidgets('PROBE-06 the chrome scope the editor injects never turns a bare '
        'tree into a host-route host', (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(ensureHostBasics(Probe(seen)));
      expect(find.byType(Localizations), findsWidgets,
          reason: 'precondition: a chrome scope really was injected');
      expect(seen, [AisetChromeMode.overlayFloat],
          reason: 'and it is not mistaken for Material chrome');
    });
  });

  // -- path 1: the host route ----------------------------------------------------

  group('path 1: a host Navigator + Material chrome present the panel as a real '
      'route on the HOST\'S stack', () {
    testWidgets('HOST-01 the seam pushes ONE named route into the host Navigator and '
        'the owner\'s body is its content', (tester) async {
      final observer = _RecordingObserver();
      var closed = 0;
      await tester.pumpWidget(hostDialogTree(
        GateSeam(keyName: 'host-01', onClose: () => closed++, body: body()),
        rootObserver: observer,
      ));
      await settle(tester);

      expect(observer.chromePushed, ['aiset-chrome:host-01'],
          reason: 'exactly one route, named `aiset-chrome:<keyName>` so the host can '
              'see what the seam pushed');
      expect(key('chrome-panel:host-01'), findsOneWidget);
      expect(key('seam-body-sentinel'), findsOneWidget,
          reason: 'the owner\'s body IS the route content: the seam wraps, it does '
              'not copy or re-derive it');
      expect(textUnder(tester, 'chrome-title:host-01'),
          AisetEditorStrings.titleSourceSection);
      expect(textUnder(tester, 'chrome-close:host-01'),
          AisetEditorStrings.panelClose,
          reason: 'the close label comes from the shipped ARB resource, not a literal '
              '(§40 + this round\'s no-new-string rule)');
      expect(closed, 0, reason: 'presenting is not closing');
      expect(tester.takeException(), isNull);
    });

    testWidgets('HOST-02 the close affordance POPS the host route and runs onClose '
        'exactly once', (tester) async {
      final observer = _RecordingObserver();
      var closed = 0;
      await tester.pumpWidget(hostDialogTree(
        GateSeam(keyName: 'host-02', onClose: () => closed++, body: body()),
        rootObserver: observer,
      ));
      await settle(tester);
      await tester.tap(key('chrome-close:host-02'));
      await settle(tester);

      expect(closed, 1, reason: 'one dismissal, one report');
      expect(observer.chromePopped, ['aiset-chrome:host-02'],
          reason: 'it left through the host\'s own pop, not by hiding a widget');
      expect(key('chrome-panel:host-02'), findsNothing);
      expect(key('seam-body-sentinel'), findsNothing);
    });

    testWidgets('HOST-03 the route BARRIER dismisses the panel (a tap outside)',
        (tester) async {
      var closed = 0;
      await tester.pumpWidget(hostDialogTree(
        GateSeam(keyName: 'host-03', onClose: () => closed++, body: body()),
      ));
      await settle(tester);
      final Rect surface = tester.getRect(key('chrome-panel:host-03'));
      expect(surface.top, greaterThan(16),
          reason: 'precondition: a host route CENTERS the panel, so there really is '
              'barrier above it to tap');
      await tester.tapAt(Offset(surface.center.dx, 8));
      await settle(tester);
      expect(closed, 1,
          reason: 'the barrier tap is a dismissal — §2: the route barrier behaves the '
              'way Material\'s showDialog uses it internally');
      expect(key('chrome-panel:host-03'), findsNothing);
    });

    testWidgets('HOST-04 the panel rides the ROOT stack, not a nested Navigator (the '
        'rootNavigator half of the probe)', (tester) async {
      final rootObserver = _RecordingObserver();
      final nestedObserver = _RecordingObserver();
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(hostDialogTree(
        Navigator(
          observers: [nestedObserver],
          onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (BuildContext context, _, _) => ModeProbe(
                seen: seen, child: CenterSeam(keyName: 'host-04', body: body())),
          ),
        ),
        rootObserver: rootObserver,
      ));
      await settle(tester);

      expect(seen, [AisetChromeMode.hostDialog],
          reason: 'the deepest context still sees the ROOT chrome');
      expect(rootObserver.pushed, contains('aiset-chrome:host-04'),
          reason: 'and the panel went to the host\'s ROOT stack, exactly like '
              'showGeneralDialog(useRootNavigator: true)');
      expect(nestedObserver.chromePushed, isEmpty,
          reason: 'the nested Navigator got NO seam route — the root one did '
              '(its own initial `/` route is not the seam\'s)');
      expect(key('chrome-panel:host-04'), findsOneWidget);
    });

    testWidgets('HOST-05 the host route outranks the library theatre, and the route '
        'content still resolves theme and chrome', (tester) async {
      // Both floating hosts at once: the owner runs `ensureHostBasics`
      // (so the library's theatre is present) INSIDE a host route
      // (so a Navigator and Material chrome are too). §2's
      // order says the host wins — and the theatre must not hijack it.
      final AisetTheme shipped = AisetTheme.defaultLight;
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(hostDialogTree(ensureHostBasics(
        ModeProbe(
            seen: seen,
            child:
                GateSeam(keyName: 'host-05', onClose: () {}, body: body())),
      )));
      await settle(tester);

      expect(seen, [AisetChromeMode.hostDialog],
          reason: 'the host route outranks the theatre the library installed');
      expect(key('chrome-panel:host-05'), findsOneWidget);
      expect(
          find.ancestor(
              of: key('chrome-panel:host-05'),
              matching: find.byType(AisetOverlayHost)),
          findsNothing,
          reason: 'the surface is on the host route, NOT in the library theatre');
      // The surface box itself carries the resolved paint.
      final DecoratedBox surface =
          tester.widget<DecoratedBox>(key('chrome-panel:host-05'));
      expect((surface.decoration as BoxDecoration).color,
          shipped.colors.shellBackground,
          reason: 'the panel fill is the resolved `pageBackground`, i.e. the '
              'ambient theme reaches the route content');
      final Text title = tester.widget<Text>(key('chrome-title:host-05'));
      expect(title.style?.fontSize, shipped.typography.sectionHeader.fontSize,
          reason: 'the header paints the resolved `sectionHeader` role, not a '
              'literal size');
      expect(tester.takeException(), isNull);
    });
  });

  // -- path 2: the library's own theatre ------------------------------------------

  group('path 2: a bare tree presents the panel in the library\'s own Overlay', () {
    testWidgets('OV-01 the panel floats in the theatre `ensureHostBasics` installed, '
        'with NO route involved', (tester) async {
      var closed = 0;
      await tester.pumpWidget(theatreTree(
        GateSeam(keyName: 'ov-01', onClose: () => closed++, body: body()),
        onTreeTap: () => treeTaps++,
      ));
      await settle(tester);

      expect(key('chrome-panel:ov-01'), findsOneWidget);
      expect(key('seam-body-sentinel'), findsOneWidget);
      expect(find.byType(Navigator), findsNothing,
          reason: 'this host has no route stack at all, so the surface cannot have '
              'come from a route: it is the theatre\'s entry');
      expect(
          find.ancestor(
              of: key('chrome-panel:ov-01'),
              matching: find.byType(AisetOverlayHost)),
          findsOneWidget,
          reason: 'the surface is installed inside the library\'s own theatre');
      expect(key('chrome-scrim:ov-01'), findsOneWidget,
          reason: 'the theatre path owns its scrim (the host path uses the route '
              'barrier instead)');
      expect(key('tree-marker'), findsOneWidget,
          reason: 'the tree stays behind the panel rather than being replaced');
      expect(closed, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OV-02 the panel FLOATS: it covers the tree instead of pushing it down '
        '(§2\'s "without pushing content down")', (tester) async {
      await tester.pumpWidget(theatreTree(
          const SizedBox(key: ValueKey<String>('placeholder'), width: 0, height: 0),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect idle = tester.getRect(key('tree-marker'));

      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'ov-02', onClose: () {}, body: body()),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect withPanel = tester.getRect(key('tree-marker'));
      final Rect panel = tester.getRect(key('chrome-panel:ov-02'));

      expect(withPanel, idle,
          reason: 'the tree does not move a pixel when the panel opens');
      expect(panel.top, lessThan(withPanel.bottom),
          reason: 'and the two really overlap: the panel is ON TOP of the tree, not a '
              'line of its own in the Column');
    });

    testWidgets('OV-03 the theatre surface is a BOTTOM slide-out (§0 R1)',
        (tester) async {
      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'ov-03', onClose: () {}, body: body()),
          onTreeTap: () => treeTaps++));
      expect(key('chrome-panel:ov-03'), findsNothing,
          reason: 'the frame that asked renders only the zero-size mount: inserting '
              'into an Overlay during a build is illegal');
      await tester.pump();
      expect(key('chrome-panel:ov-03'), findsOneWidget,
          reason: 'and it paints on the very NEXT frame, not a later one — the gap the '
              'rejected `OverlayPortal` route has (see the progress log)');
      final Rect start = tester.getRect(key('chrome-panel:ov-03'));
      await tester.pump(const Duration(milliseconds: 100));
      final Rect mid = tester.getRect(key('chrome-panel:ov-03'));
      await settle(tester);
      final Rect rest = tester.getRect(key('chrome-panel:ov-03'));

      expect(mid.top, greaterThan(rest.top),
          reason: 'mid-transition it is still BELOW its resting place: the motion '
              'travels up from the bottom edge');
      expect(rest.top, lessThan(start.top), reason: 'it slid upward');
      const double viewportHeight = 600; // the pinned test viewport
      const double edge = 8;
      expect(rest.bottom, closeTo(viewportHeight - edge, 1.0),
          reason: 'it rests against the bottom of the theatre box, inset by '
              '`spacing.edge`');
      expect(AisetTheme.defaultLight.spacing.edge, edge,
          reason: 'that inset is the shipped token, not a literal this file invented');
    });

    testWidgets('OV-04 the scrim dismisses a theatre panel AND takes the entry (nothing '
        'is left swallowing taps)', (tester) async {
      var closed = 0;
      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'ov-04', onClose: () => closed++, body: body()),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect panel = tester.getRect(key('chrome-panel:ov-04'));
      await tester.tapAt(Offset(panel.center.dx, 8));
      await settle(tester);
      expect(closed, 1);
      expect(key('chrome-panel:ov-04'), findsNothing);
      expect(key('chrome-scrim:ov-04'), findsNothing,
          reason: 'the entry is REMOVED from the theatre, not painted away: a stale '
              'entry would keep eating taps');
      expect(tester.takeException(), isNull);
    });

    testWidgets('OV-05 the scrim BLOCKS the tree beneath it (a floating panel is '
        'modal, not decoration)', (tester) async {
      var closed = 0;
      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'ov-05', onClose: () => closed++, body: body()),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect tree = tester.getRect(key('tree-marker'));
      final Rect panel = tester.getRect(key('chrome-panel:ov-05'));
      final Offset abovePanel = Offset(tree.center.dx, panel.top / 2);
      expect(abovePanel.dy, lessThan(panel.top),
          reason: 'precondition: this point is over the tree and outside the panel, so '
              'the tap must cross the scrim');
      await tester.tapAt(abovePanel);
      await settle(tester);
      expect(treeTaps, 0, reason: 'the scrim, not the tree, owns that tap');
      expect(closed, 1, reason: 'and the tap dismisses the panel');
    });

    testWidgets('OV-06 the mount point takes NO line of its own: identical layout with '
        'the seam mounted and unmounted', (tester) async {
      Future<Rect> measure(String keyName) async {
        await tester.pumpWidget(theatreTree(
            GateSeam(keyName: keyName, onClose: () {}, body: body()),
            onTreeTap: () => treeTaps++));
        await settle(tester);
        return tester.getRect(key('tree-marker'));
      }

      final Rect first = await measure('ov-06a');
      final Rect second = await measure('ov-06b');
      expect(second, first,
          reason: 'the floating mount is a 0×0 box, so nothing around it moves '
              'when the seam presents');
      expect(first.height, greaterThan(0), reason: 'and it is a real laid-out box');
    });

    testWidgets('OV-07 the surface the theatre installs resolves the injected chrome '
        '(the theatre sits INNERMOST precisely so)', (tester) async {
      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'ov-07', onClose: () {}, body: body()),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      // The chrome the surface paints is the editor's own localized resource: an
      // entry installed ABOVE the injected scope could not resolve it.
      expect(textUnder(tester, 'chrome-title:ov-07'),
          AisetEditorStrings.titleSourceSection);
      expect(textUnder(tester, 'chrome-close:ov-07'),
          AisetEditorStrings.panelClose);
      expect(tester.takeException(), isNull,
          reason: 'no missing Directionality/MediaQuery/Theme/Localizations inside the '
              'entry');
    });

    testWidgets('OV-08 a widgets-only host that brings its OWN Overlay gets the same '
        'path 2 (the seam does not require the library theatre)',
        (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 500)),
          child: Overlay(initialEntries: <OverlayEntry>[
            OverlayEntry(
                canSizeOverlay: true,
                builder: (BuildContext context) => Column(children: [
                      ModeProbe(
                          seen: seen,
                          child: const GateSeamHosted(
                              keyName: 'ov-08', hintSource: true),
                      ),
                    ])),
          ]),
        ),
      ));
      await settle(tester);
      expect(seen.toSet(), {AisetChromeMode.overlayFloat},
          reason: 'every read agrees; the owner may rebuild more than once');
      expect(seen, isNotEmpty);
      expect(key('chrome-panel:ov-08'), findsOneWidget,
          reason: 'the host\'s own theatre is used, with no AisetOverlayHost in '
              'the tree');
      expect(find.byType(AisetOverlayHost), findsNothing);
    });
  });

  // -- path 3: the inline fallback -----------------------------------------------

  group('path 3: no theatre and no route stack renders the shipped inline panel', () {
    testWidgets('IN-01 the inline fallback IS the shipped `AisetEditorPanel`: the same '
        'keyed/painted subtree', (tester) async {
      await tester.pumpWidget(inlineTree(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SeamPanel(keyName: 'in-01', body: body(), onClose: () {})],
      )));
      final List<String> viaSeam = surfaceCensus(tester);
      expect(key('panel'), findsOneWidget,
          reason: 'the shipped scaffold\'s own key, not a `chrome-*` one');
      expect(key('panel-title'), findsOneWidget);
      expect(key('panel-body'), findsOneWidget);
      expect(key('panel-close'), findsOneWidget);
      expect(key('seam-body-sentinel'), findsOneWidget);
      expect(key('chrome-panel:in-01'), findsNothing,
          reason: 'the seam adds ZERO floating chrome and ZERO inline layout of its '
              'own (§2 path 3)');

      await tester.pumpWidget(inlineTree(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AisetEditorPanel(
            titleText: AisetEditorStrings.titleSourceSection,
            hintText: AisetEditorStrings.hintSourceToggle,
            visible: true,
            body: body(),
            onClose: () {},
          ),
        ],
      )));
      final List<String> direct = surfaceCensus(tester);

      expect(viaSeam, direct,
          reason: '§2\'s byte-identical rule: the fallback reuses the shipped panel, so '
              'an r3/r4 migration cannot move a bare host\'s pixels');
      expect(viaSeam.length, greaterThan(4),
          reason: 'the census is not vacuously small');
    });

    testWidgets('IN-02 the inline panel is a real in-flow child (it takes its line, '
        'unlike a floating one)', (tester) async {
      await tester.pumpWidget(inlineTree(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('above', textScaler: TextScaler.noScaling),
          SeamPanel(keyName: 'in-02', body: body()),
          const Text('below', textScaler: TextScaler.noScaling),
        ],
      )));
      final Rect above = tester.getRect(find.text('above'));
      final Rect panel = tester.getRect(key('panel'));
      final Rect below = tester.getRect(find.text('below'));
      expect(panel.top, greaterThanOrEqualTo(above.bottom),
          reason: 'inline means in flow: the panel sits BETWEEN the rows');
      expect(below.top, greaterThanOrEqualTo(panel.bottom),
          reason: 'and it pushes the later row down to its own bottom edge');
      expect(panel.height, greaterThan(20),
          reason: 'so the inline panel takes a REAL line, unlike a 0×0 '
              'floating mount');
      expect(below.top - above.bottom, greaterThan(panel.height - 1),
          reason: 'the gap between the two rows IS the panel height: the panel '
              'is in flow, not floating over anything');
    });

    testWidgets('IN-03 the inline Close button runs the owner\'s onClose (one dismissal '
        'hook for all three paths)', (tester) async {
      var closed = 0;
      await tester.pumpWidget(inlineTree(
          SeamPanel(keyName: 'in-03', body: body(), onClose: () => closed++)));
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await tester.pump();
      expect(closed, 1);
    });

    testWidgets('IN-04 `visible: false` renders NOTHING and mounts nothing, in every '
        'path (§D0\'s "hidden means no box")', (tester) async {
      for (final MapEntry<String, Widget Function(Widget)> entry
          in <String, Widget Function(Widget)>{
        'inline': inlineTree,
        'theatre': (Widget child) => theatreTree(child, onTreeTap: () {}),
        'host route': hostDialogTree,
      }.entries) {
        await tester.pumpWidget(entry.value(const HiddenSeam(keyName: 'hidden')));
        await settle(tester);
        expect(key('panel'), findsNothing, reason: '${entry.key}: no inline box');
        expect(key('chrome-mount'), findsNothing,
            reason: '${entry.key}: a floating path mounts nothing while hidden');
        expect(key('seam-body-sentinel'), findsNothing,
            reason: '${entry.key}: the body is not painted offstage either');
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });

    testWidgets('IN-05 the inline path costs no Overlay: a host that never installs the '
        'theatre still presents its panel', (tester) async {
      await tester.pumpWidget(inlineTree(SeamPanel(keyName: 'in-05', body: body())));
      expect(find.byType(AisetOverlayHost), findsNothing);
      expect(find.byType(Overlay), findsNothing,
          reason: '§2\'s last-resort path adds no infrastructure at all');
      expect(key('panel'), findsOneWidget);
    });
  });

  // -- the menu -------------------------------------------------------------------

  group('presentMenu: one list, three placements', () {
    List<AisetChromeMenuItem> items() => <AisetChromeMenuItem>[
          AisetChromeMenuItem(
              keyName: 'source',
              label: AisetEditorStrings.actionShowSource,
              onTap: () => picked.add('source')),
          AisetChromeMenuItem(
              keyName: 'reload',
              label: AisetEditorStrings.actionReload,
              onTap: () => picked.add('reload')),
          const AisetChromeMenuItem(
              keyName: 'nope', label: 'not wired in this build'),
        ];

    testWidgets('MENU-01 the theatre menu anchors UNDER its anchor, and the no-anchor '
        'fallback is a genuinely different place', (tester) async {
      final GlobalKey anchorKey = GlobalKey(debugLabel: 'menu-anchor');
      await tester.pumpWidget(theatreTree(
          MenuSeam(keyName: 'menu-01', anchor: anchorKey, items: items()),
          leading: Text('TOOLS',
              key: anchorKey, textScaler: TextScaler.noScaling),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect anchor = tester.getRect(find.byKey(anchorKey));
      final Rect anchoredMenu = tester.getRect(key('chrome-panel:menu-01'));
      expect(anchoredMenu.top, closeTo(anchor.bottom, 1.0),
          reason: 'the surface starts exactly at the anchor\'s bottom edge');
      expect(key('chrome-menu:menu-01'), findsOneWidget);

      await tester.pumpWidget(theatreTree(
          MenuSeam(keyName: 'menu-01b', items: items()),
          leading: Text('TOOLS',
              key: anchorKey, textScaler: TextScaler.noScaling),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      final Rect unanchored = tester.getRect(key('chrome-panel:menu-01b'));
      expect(unanchored.top, greaterThan(anchoredMenu.bottom),
          reason: 'without an anchor the surface falls back to the bottom of the '
              'theatre box — this is what fails if the anchor is ignored');
    });

    testWidgets('MENU-02 a menu row runs its action AND closes the menu', (tester) async {
      var closed = 0;
      await tester.pumpWidget(theatreTree(
          MenuSeam(keyName: 'menu-02', items: items(), onClose: () => closed++),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      await tester.tap(key('chrome-menu-item:menu-02:0'));
      await settle(tester);
      expect(picked, ['source'], reason: 'the row\'s own action ran');
      expect(closed, 1, reason: 'and picking a row closes the menu');
      expect(key('chrome-menu:menu-02'), findsNothing);
    });

    testWidgets('MENU-03 a row with no action is a DISABLED command that closes nothing '
        '(§D0: never a fake one)', (tester) async {
      var closed = 0;
      await tester.pumpWidget(theatreTree(
          MenuSeam(keyName: 'menu-03', items: items(), onClose: () => closed++),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      await tester.tap(key('chrome-menu-item:menu-03:2'));
      await settle(tester);
      expect(picked, isEmpty, reason: 'a disabled row does nothing');
      expect(closed, 0, reason: 'and it does not close the menu either');
      expect(key('chrome-menu:menu-03'), findsOneWidget);
    });

    testWidgets('MENU-04 the host-route menu is a route; the inline menu is in-flow rows '
        'with the SAME keys and labels', (tester) async {
      final observer = _RecordingObserver();
      await tester.pumpWidget(hostDialogTree(
          MenuSeam(keyName: 'menu-04h', items: items()),
          rootObserver: observer));
      await settle(tester);
      expect(observer.chromePushed, ['aiset-chrome:menu-04h']);
      expect(key('chrome-menu:menu-04h'), findsOneWidget);
      expect(key('chrome-scrim:menu-04h'), findsNothing,
          reason: 'the host path\'s scrim IS the route barrier, so no duplicate');

      await tester.pumpWidget(inlineTree(MenuSeam(keyName: 'menu-04i', items: items())));
      expect(key('chrome-menu:menu-04i'), findsOneWidget,
          reason: 'inline: the same rows in flow, no scrim, no entry');
      expect(key('chrome-scrim:menu-04i'), findsNothing);
      expect(textUnder(tester, 'chrome-menu-item:menu-04i:0'),
          AisetEditorStrings.actionShowSource,
          reason: 'one implementation for both paths: the row labels are the same ARB '
              'resources');
      expect(find.byType(Navigator), findsNothing,
          reason: 'and the inline menu is not a hidden route');
    });

    testWidgets('MENU-05 every menu row meets the 44 px hit floor (AISET-8)',
        (tester) async {
      await tester.pumpWidget(inlineTree(MenuSeam(keyName: 'menu-05', items: items())));
      for (final int index in <int>[0, 1, 2]) {
        final Size box = tester.getSize(key('chrome-menu-item:menu-05:$index'));
        expect(box.height, greaterThanOrEqualTo(44),
            reason: 'row $index is smaller than the floor the shipped chips got');
      }
    });

    testWidgets('MENU-06 the surface is placed inside THEATRE box, not the '
        'screen box (an embedded editor)', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final GlobalKey anchorKey = GlobalKey(debugLabel: 'embedded-anchor');
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            // Only the editor's box gets the theatre: an embedded host of
            // 300×200 in the top-left of a 1200×900 screen.
            child: ensureHostBasics(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('T', key: anchorKey, textScaler: TextScaler.noScaling),
                MenuSeam(keyName: 'menu-06', items: items()),
              ],
            )),
          ),
        ),
      ));
      await settle(tester);
      final Rect menu = tester.getRect(key('chrome-panel:menu-06'));
      expect(menu.bottom, lessThanOrEqualTo(200),
          reason: 'the surface stays inside the theatre (the editor\'s box); a '
              'MediaQuery-based placement would sit at 900');
      expect(menu.right, lessThanOrEqualTo(300));
      expect(tester.takeException(), isNull);
    });
  });

  // -- lifecycle ---------------------------------------------------------------------

  group('a floating presentation cannot outlive its owner', () {
    testWidgets('LC-01 the owner HIDING the panel takes the entry, and onClose does NOT '
        'fire (hiding is not a user dismissal)', (tester) async {
      var closed = 0;
      late OwnerHandle owner;
      await tester.pumpWidget(theatreTree(
          Owner(builder: (BuildContext context, OwnerHandle handle) {
            owner = handle;
            return handle.hidden
                ? const SizedBox.shrink()
                : GateSeam(
                    keyName: 'lc-01', onClose: () => closed++, body: body());
          }),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      expect(key('chrome-panel:lc-01'), findsOneWidget);

      owner.hide();
      await settle(tester);
      expect(key('chrome-panel:lc-01'), findsNothing,
          reason: 'the surface is gone the frame after the owner stopped asking');
      expect(closed, 0,
          reason: 'and the owner is not told "the user closed it" — it already knows');
      expect(tester.takeException(), isNull);
    });

    testWidgets('LC-02 re-presenting after a close installs cleanly (the SDK\'s "already '
        'present in the Overlay" assert cannot fire)', (tester) async {
      late OwnerHandle owner;
      await tester.pumpWidget(theatreTree(
          Owner(builder: (BuildContext context, OwnerHandle handle) {
            owner = handle;
            return handle.hidden
                ? const SizedBox.shrink()
                : GateSeam(keyName: 'lc-02', onClose: () {}, body: body());
          }),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      owner.hide();
      await settle(tester);
      expect(key('chrome-panel:lc-02'), findsNothing);
      owner.show();
      await settle(tester);
      expect(key('chrome-panel:lc-02'), findsOneWidget,
          reason: 'a second presentation installs: `remove()` + `dispose()` ran, so the '
              'old entry\'s `_overlay` is null');
      expect(tester.takeException(), isNull);
    });

    testWidgets('LC-03 the whole tree going away with a panel open leaves no exception and '
        'no live surface, in BOTH floating paths', (tester) async {
      for (final MapEntry<String, Widget Function(Widget)> entry
          in <String, Widget Function(Widget)>{
        'theatre': (Widget child) => theatreTree(child, onTreeTap: () {}),
        'host route': hostDialogTree,
      }.entries) {
        await tester.pumpWidget(entry.value(
            GateSeam(keyName: 'lc-03', onClose: () {}, body: body())));
        await settle(tester);
        expect(key('chrome-panel:lc-03'), findsOneWidget,
            reason: 'precondition: ${entry.key} really presented the panel');
        await tester.pumpWidget(const SizedBox.shrink());
        await settle(tester);
        expect(key('chrome-panel:lc-03'), findsNothing);
        expect(tester.takeException(), isNull,
            reason: '${entry.key}: tearing the mount down must not touch a dead '
                'Overlay or a dead Navigator');
      }
    });

    testWidgets('LC-04 content changes while a floating panel is open re-render IN PLACE '
        '(no second route, no stale body)', (tester) async {
      final observer = _RecordingObserver();
      late OwnerHandle owner;
      await tester.pumpWidget(hostDialogTree(Owner(
        builder: (BuildContext context, OwnerHandle handle) {
          owner = handle;
          return AisetChrome.presentPanel(
            context,
            keyName: 'lc-04',
            titleText: handle.swapped
                ? AisetEditorStrings.titleDescriptorSection
                : AisetEditorStrings.titleSourceSection,
            body: body(),
            onClose: () {},
          );
        },
      ), rootObserver: observer));
      await settle(tester);
      expect(textUnder(tester, 'chrome-title:lc-04'),
          AisetEditorStrings.titleSourceSection);

      owner.swap();
      await settle(tester);
      expect(textUnder(tester, 'chrome-title:lc-04'),
          AisetEditorStrings.titleDescriptorSection,
          reason: 'the mounted route page picked up the new request — the SDK caches '
              'the page, so the refresh has to reach it explicitly');
      expect(observer.chromePushed.length, 1, reason: '…without pushing a second route');
      expect(observer.popped, isEmpty);
    });

    testWidgets('LC-04b the same in-place refresh in the theatre path', (tester) async {
      late OwnerHandle owner;
      await tester.pumpWidget(theatreTree(Owner(
        builder: (BuildContext context, OwnerHandle handle) {
          owner = handle;
          return AisetChrome.presentPanel(
            context,
            keyName: 'lc-04b',
            titleText: handle.swapped
                ? AisetEditorStrings.titleDescriptorSection
                : AisetEditorStrings.titleSourceSection,
            body: body(),
            onClose: () {},
          );
        },
      ), onTreeTap: () => treeTaps++));
      await settle(tester);
      expect(textUnder(tester, 'chrome-title:lc-04b'),
          AisetEditorStrings.titleSourceSection);
      owner.swap();
      await settle(tester);
      expect(textUnder(tester, 'chrome-title:lc-04b'),
          AisetEditorStrings.titleDescriptorSection);
      expect(key('chrome-panel:lc-04b'), findsOneWidget,
          reason: 'still exactly one surface (no second entry)');
    });

    testWidgets('LC-05 the mode is RE-READ when the host shape changes (inline → '
        'theatre), with nothing left behind', (tester) async {
      await tester.pumpWidget(inlineTree(
          GateSeam(keyName: 'lc-05', onClose: () {}, body: body())));
      await settle(tester);
      expect(key('panel'), findsOneWidget, reason: 'inline first');
      expect(key('chrome-mount'), findsNothing);

      await tester.pumpWidget(theatreTree(
          GateSeam(keyName: 'lc-05', onClose: () {}, body: body()),
          onTreeTap: () => treeTaps++));
      await settle(tester);
      expect(key('chrome-panel:lc-05'), findsOneWidget,
          reason: 'then the theatre path, on the same seam key');
      expect(key('panel'), findsNothing, reason: 'the inline box is gone');
      expect(tester.takeException(), isNull);
    });

    testWidgets('LC-07 a dismissal still animating out, overtaken by the owner '
        'hiding the panel, reports NOTHING and leaks NOTHING',
        (tester) async {
      // The race §2 does not spell out and the seam resolves in
      // the mount's favour: the owner that already
      // stopped asking is not called back from a teardown, and no
      // surface survives the race in either state.
      var shown = true;
      var closed = 0;
      late StateSetter set;
      await tester.pumpWidget(theatreTree(StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          set = setState;
          return shown
              ? GateSeam(
                  keyName: 'lc-07', onClose: () => closed++, body: body())
              : const SizedBox.shrink();
        },
      ), onTreeTap: () => treeTaps++));
      await settle(tester);
      expect(key('chrome-panel:lc-07'), findsOneWidget);

      // 1. the seam's own dismiss starts the out-animation…
      await tester.tap(key('chrome-close:lc-07'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(key('chrome-panel:lc-07'), findsOneWidget,
          reason: 'precondition: the surface is still animating out');
      // 2. …and the owner hides the panel before it finishes.
      set(() => shown = false);
      await settle(tester);

      expect(key('chrome-panel:lc-07'), findsNothing,
          reason: 'DECISIVE: the immediate teardown does not wait for an animation '
              'whose owner is gone — the panel cannot outlive the owner');
      expect(closed, 0,
          reason: 'and the owner is NOT called back from a teardown: a hide is not '
              'a report, and a parent mid-unmount must not be '
              're-entered (the seam\'s declarative close)');
      expect(tester.takeException(), isNull);

      // 3. re-presenting after that race must still install.
      set(() => shown = true);
      await settle(tester);
      expect(key('chrome-panel:lc-07'), findsOneWidget,
          reason: 'the entry taken in the race is fully released');
      expect(tester.takeException(), isNull);
    });

    testWidgets('LC-06 onClose fires exactly once per user dismissal, and a teardown '
        'afterwards reports nothing', (tester) async {
      var closed = 0;
      await tester.pumpWidget(hostDialogTree(GateSeam(
          keyName: 'lc-06', onClose: () => closed++, body: body())));
      await settle(tester);
      await tester.tap(key('chrome-close:lc-06'));
      await settle(tester);
      expect(closed, 1, reason: 'one report per dismissal');
      // Tearing the whole host down after the close must not re-report.
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      expect(closed, 1);
      expect(tester.takeException(), isNull);

      var again = 0;
      late OwnerHandle owner;
      await tester.pumpWidget(hostDialogTree(Owner(
        builder: (BuildContext context, OwnerHandle handle) {
          owner = handle;
          return handle.hidden
              ? const SizedBox.shrink()
              : GateSeam(
                  keyName: 'lc-06b', onClose: () => again++, body: body());
        },
      )));
      await settle(tester);
      owner.hide();
      await settle(tester);
      expect(again, 0, reason: 'a hide is not a user close (§2 path 1)');
      expect(tester.takeException(), isNull);
    });
  });

  // -- the theatre is a pass-through box ---------------------------------------------

  group('AisetOverlayHost does not move the tree it installs', () {
    testWidgets('THE-01 the child gets the SAME incoming constraints it had bare '
        '(§2\'s geometry claim, measured in the arrangement that can see it)',
        (tester) async {
      // The arrangement IS the test. The host must sit
      // INSIDE a widget that hands out LOOSE constraints (`Center`) and
      // its child must be the measured widget DIRECTLY,
      // because: (a) an alignment widget in front of the probe
      // re-loosens a tight box, hiding a tight-fitting theatre, and (b) under
      // an already-tight root the theatre is tight either way. Measured
      // all six arrangements; only this one distinguishes a pass-through
      // theatre from a tight-fitting one, and `MUT-6`
      // (dropping the flag) was blind here until the shape was fixed.
      BoxConstraints? bare;
      BoxConstraints? hosted;
      final Key marker = UniqueKey();

      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints c) {
          bare = c;
          return Text('hi', key: marker, textScaler: TextScaler.noScaling);
        })),
      ));
      final Size bareChild = tester.getSize(find.byKey(marker));

      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: AisetOverlayHost(
            child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints c) {
              hosted = c;
              return Text('hi', key: marker, textScaler: TextScaler.noScaling);
            }),
          ),
        ),
      ));
      final Size hostedChild = tester.getSize(find.byKey(marker));

      expect(hosted, bare,
          reason: 'the theatre hands the tree EXACTLY the loose constraints it was '
              'given; a theatre that tight-fits `constraints.biggest` would '
              're-flow a shrink-wrapping host');
      expect(hostedChild, bareChild,
          reason: 'and the tree\'s own box is unchanged (a tight-fitting '
              'theatre inflates this 28×14 Text to the whole viewport)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('THE-01b the theatre box itself shrink-wraps to its content under a '
        'loose parent, and fills under a tight one', (tester) async {
      final Key marker = UniqueKey();
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: AisetOverlayHost(
                child: Text('hi',
                    key: marker, textScaler: TextScaler.noScaling))),
      ));
      // The theatre IS its content's box here: 28×14, not 800×600.
      expect(tester.getSize(find.byType(AisetOverlayHost)),
          tester.getSize(find.byKey(marker)),
          reason: 'a `canSizeOverlay` content entry under `alwaysSizeToContent` '
              'shrink-wraps, so an embedded editor keeps its own footprint');
      expect(tester.getSize(find.byType(AisetOverlayHost)).width, lessThan(100));

      // And under a TIGHT root it still fills, which is what the
      // editor's `Expanded` tree needs.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: AisetOverlayHost(
            child: Column(
          children: [
            const Text('hi', textScaler: TextScaler.noScaling),
            const Expanded(child: SizedBox(key: ValueKey<String>('fill'))),
          ],
        )),
      ));
      expect(tester.getRect(key('fill')).height, greaterThan(0),
          reason: 'the bounded height reaches the `Expanded`: a '
              '`Stack`+`Positioned` host would loosen it and throw');
      expect(tester.takeException(), isNull);
    });

    testWidgets('THE-02 an UNBOUNDED height (a host that scrolls the editor inside its '
        'own page scroller) does not throw', (tester) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: AisetOverlayHost(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (var i = 0; i < 40; i++) Text('line $i')],
          )),
        ),
      ));
      expect(tester.takeException(), isNull,
          reason: '`alwaysSizeToContent` requires a `canSizeOverlay` entry, and the '
              'content entry is exactly that');
      expect(find.text('line 39'), findsOneWidget);
    });

    testWidgets('THE-03 a rebuilt child reaches the surface (`initialEntries` is read once '
        'by the Overlay)', (tester) async {
      Widget tree(String label) => Directionality(
            textDirection: TextDirection.ltr,
            child: AisetOverlayHost(child: Text(label)),
          );
      await tester.pumpWidget(tree('first'));
      await tester.pumpWidget(tree('second'));
      await tester.pump();
      expect(find.text('second'), findsOneWidget,
          reason: 'a stale content entry would still paint "first"');
      expect(find.text('first'), findsNothing);
    });

    testWidgets('THE-04 the editor still renders bare with the theatre installed, and its '
        'form keeps its exact box', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final AisetEditorController controller = await openRenderController();
      await tester.pumpWidget(AisetEditor(controller: controller));
      await settle(tester);

      final Rect form = tester.getRect(key('aiset-editor-tree'));
      expect(form.width, 390,
          reason: 'below the form cap the form fills the surface — unchanged by the '
              'theatre');
      expect(form.left, 0);
      expect(key('row-title:/ui'), findsOneWidget);
      expect(key('row-value:/api/host'), findsOneWidget);
      expect(find.byType(Navigator), findsNothing,
          reason: 'the theatre is an Overlay, NOT a route stack: a bare host gains '
              'no back-button semantics and no path-1 signal');
      expect(tester.takeException(), isNull);
    });

    testWidgets('THE-05 the theatre does NOT make a bare tree look like a host-route '
        'host', (tester) async {
      final seen = <AisetChromeMode>[];
      await tester.pumpWidget(ensureHostBasics(Stack(children: [Probe(seen)])));
      expect(seen, [AisetChromeMode.overlayFloat],
          reason: 'an Overlay is path 2\'s signal, never path 1\'s — otherwise every '
              'embedded editor would push host routes');
    });
  });
}

// -- the hosts -------------------------------------------------------------------------

/// Path 1's host: a route stack plus a `MaterialLocalizations`-typed chrome
/// delegate. See the file header for why this is not a `MaterialApp`.
Widget hostDialogTree(Widget child, {NavigatorObserver? rootObserver}) {
  return Localizations(
    locale: const Locale('en'),
    delegates: AppLocalizations.localizationsDelegates,
    child: Navigator(
      observers: <NavigatorObserver>[?rootObserver],
      onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
        settings: settings,
        pageBuilder: (BuildContext context, _, _) => child,
      ),
    ),
  );
}

/// Path 2's host, in the editor's own shape: [ensureHostBasics] (which
/// installs the theatre) over a body that FILLS the viewport, because
/// `AisetOverlayHost` shrink-wraps to its content entry — a body with no
/// height would leave the floating placement nowhere to sit.
///
/// The tree is a real hit target ([onTreeTap]) so the
/// scrim assertions prove blocking rather than guessing it.
Widget theatreTree(Widget seamChild,
    {required void Function() onTreeTap, Widget? leading}) {
  return ensureHostBasics(Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ?leading,
      Expanded(
        child: GestureDetector(
          key: const ValueKey<String>('tree-tap-target'),
          behavior: HitTestBehavior.opaque,
          onTap: onTreeTap,
          child: const DecoratedBox(
            key: ValueKey<String>('tree-marker'),
            decoration: BoxDecoration(color: Color(0xFF112233)),
            child: SizedBox(
                key: ValueKey<String>('tree-bottom-edge'),
                width: double.infinity,
                height: double.infinity,
                child: Align(
                    alignment: Alignment.topLeft,
                    child: Text('the tree below the panel',
                        textScaler: TextScaler.noScaling))),
          ),
        ),
      ),
      seamChild,
    ],
  ));
}

/// Path 3's host: the barest thing that can build — no `Localizations`, no
/// `Overlay`, no `Navigator`.
Widget inlineTree(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

// -- the seam wrappers --------------------------------------------------------------------

/// Reads the seam's probe at the depth a panel body would sit, so a test pins
/// `modeOf` instead of inferring it from what rendered.
class Probe extends StatelessWidget {
  const Probe(this.seen);
  final List<AisetChromeMode> seen;
  @override
  Widget build(BuildContext context) {
    seen.add(AisetChrome.modeOf(context));
    return const SizedBox.shrink();
  }
}

/// A panel presented through the seam.
class GateSeam extends StatelessWidget {
  const GateSeam({required this.keyName, required this.body, this.onClose});

  final String keyName;
  final Widget body;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => AisetChrome.presentPanel(
        context,
        keyName: keyName,
        titleText: AisetEditorStrings.titleSourceSection,
        hintText: AisetEditorStrings.hintSourceToggle,
        body: body,
        onClose: onClose,
      );
}

/// The same seam for a host that builds its own body (OV-08), so the
/// file does not need a `body()` in scope there.
class GateSeamHosted extends StatelessWidget {
  const GateSeamHosted({required this.keyName, this.hintSource = false});

  final String keyName;
  final bool hintSource;

  @override
  Widget build(BuildContext context) => AisetChrome.presentPanel(
        context,
        keyName: keyName,
        titleText: AisetEditorStrings.titleSourceSection,
        hintText: hintSource ? AisetEditorStrings.hintSourceToggle : null,
        body: const Text('the seam body marker',
            textScaler: TextScaler.noScaling,
            key: ValueKey<String>('seam-body-sentinel')),
        onClose: () {},
      );
}

/// A seam panel whose key comes from the test (HOST-04).
class CenterSeam extends StatelessWidget {
  const CenterSeam({required this.keyName, required this.body});
  final String keyName;
  final Widget body;
  @override
  Widget build(BuildContext context) => AisetChrome.presentPanel(
        context,
        keyName: keyName,
        titleText: AisetEditorStrings.titleSourceSection,
        body: body,
        onClose: () {},
      );
}

/// The same seam, hidden.
class HiddenSeam extends StatelessWidget {
  const HiddenSeam({required this.keyName});
  final String keyName;
  @override
  Widget build(BuildContext context) => AisetChrome.presentPanel(
        context,
        keyName: keyName,
        titleText: AisetEditorStrings.titleSourceSection,
        body: const Text('the seam body marker',
            textScaler: TextScaler.noScaling,
            key: ValueKey<String>('seam-body-sentinel')),
        visible: false,
        onClose: () {},
      );
}

/// A seam panel for the inline comparisons.
class SeamPanel extends StatelessWidget {
  const SeamPanel({required this.keyName, required this.body, this.onClose});
  final String keyName;
  final Widget body;
  final VoidCallback? onClose;
  @override
  Widget build(BuildContext context) => AisetChrome.presentPanel(
        context,
        keyName: keyName,
        titleText: AisetEditorStrings.titleSourceSection,
        hintText: AisetEditorStrings.hintSourceToggle,
        body: body,
        onClose: onClose,
      );
}

/// A menu presented through the seam.
class MenuSeam extends StatelessWidget {
  const MenuSeam(
      {required this.keyName,
      required this.items,
      this.anchor,
      this.onClose});

  final String keyName;
  final List<AisetChromeMenuItem> items;
  final Key? anchor;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => AisetChrome.presentMenu(context,
      keyName: keyName, items: items, anchor: anchor, onClose: onClose);
}

/// Lets a test mutate the owner's own state and rebuild the seam.
class Owner extends StatefulWidget {
  const Owner({super.key, required this.builder});

  final Widget Function(BuildContext context, OwnerHandle handle) builder;

  @override
  State<Owner> createState() => _OwnerState();
}

class _OwnerState extends State<Owner> {
  bool hidden = false;
  bool swapped = false;

  @override
  Widget build(BuildContext context) => widget.builder(
      context,
      OwnerHandle._(
        hidden: hidden,
        swapped: swapped,
        hide: () => setState(() => hidden = true),
        show: () => setState(() => hidden = false),
        swap: () => setState(() => swapped = true),
      ));
}

class OwnerHandle {
  const OwnerHandle._(
      {required this.hidden,
      required this.swapped,
      required this.hide,
      required this.show,
      required this.swap});

  final bool hidden;
  final bool swapped;
  final VoidCallback hide;
  final VoidCallback show;
  final VoidCallback swap;
}

/// Reads the seam's mode at a point deeper in the tree and keeps a child.
class ModeProbe extends StatelessWidget {
  const ModeProbe({required this.seen, required this.child});
  final List<AisetChromeMode> seen;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    seen.add(AisetChrome.modeOf(context));
    return child;
  }
}

/// A named descendant to read a localization scope from.
class _ScopeMarker extends StatelessWidget {
  const _ScopeMarker();
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A chrome delegate whose resource type is NOT Material's, so PROBE-05
/// proves the detection matches a Type and not a mere loaded resource.
class _LookalikeChromeDelegate
    extends LocalizationsDelegate<_LookalikeResources> {
  const _LookalikeChromeDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<_LookalikeResources> load(Locale locale) =>
      SynchronousFuture<_LookalikeResources>(const _LookalikeResources());
  @override
  bool shouldReload(_LookalikeChromeDelegate old) => false;
}

class _LookalikeResources {
  const _LookalikeResources();
}

/// Records the route names a `Navigator` pushed and popped, so the host path is
/// proven on the host's OWN machinery rather than by what shape rendered.
class _RecordingObserver extends NavigatorObserver {
  final List<String> pushed = <String>[];
  final List<String> popped = <String>[];

  // The host `Navigator` installs its own initial '/' route, so
  // "which route did the SEAM push" is answered by the seam's
  // documented name prefix rather than by counting everything.
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name case final String name) pushed.add(name);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name case final String name) popped.add(name);
  }

  /// Only the routes the seam pushed.
  List<String> get chromePushed =>
      pushed.where((String n) => n.startsWith('aiset-chrome:')).toList();

  /// Only the routes the seam popped.
  List<String> get chromePopped =>
      popped.where((String n) => n.startsWith('aiset-chrome:')).toList();
}

// -- the file's own helpers ------------------------------------------------------------------

/// The first painted text at or under the widget carrying [keyName], or `''`.
String textUnder(WidgetTester tester, String keyName) {
  final Element? root = _elementWithKey(tester, keyName);
  if (root == null) return '';
  String? found;
  void walk(Element element) {
    if (found != null) return;
    final Widget widget = element.widget;
    if (widget is Text && (widget.data?.isNotEmpty ?? false)) {
      found = widget.data;
      return;
    }
    element.visitChildren(walk);
  }

  walk(root);
  return found ?? '';
}

/// Every keyed node and every painted line in the tree, sorted: the identity of
/// a rendered surface, for the byte-identical comparison.
List<String> surfaceCensus(WidgetTester tester) {
  final List<String> entries = <String>[];
  void walk(Element element) {
    final Widget widget = element.widget;
    final Key? key = widget.key;
    if (key is ValueKey<String>) {
      entries.add('key:${key.value}:${widget.runtimeType}');
    }
    if (widget is Text && (widget.data?.isNotEmpty ?? false)) {
      entries.add('text:${widget.data}');
    }
    if (widget is EditableText) {
      entries.add('text:${widget.controller.text}');
    }
    element.visitChildren(walk);
  }

  walk(tester.element(find.byType(View).first));
  entries.sort();
  return entries;
}

Element? _elementWithKey(WidgetTester tester, String keyName) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    if (element.widget.key == ValueKey<String>(keyName)) {
      found = element;
      return;
    }
    element.visitChildren(visit);
  }

  visit(tester.element(find.byType(View).first));
  return found;
}
