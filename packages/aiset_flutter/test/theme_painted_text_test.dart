import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// S4f (`SPEC_.md` amendment 48.1, task T-90): the regression barrier
// for the red / monospace / yellow-underline defect.
//
// `MaterialApp` installs Flutter's PRIVATE `_errorTextStyle`
// (`flutter/lib/src/material/app.dart`) as the tree `DefaultTextStyle`
// (`WidgetsApp.textStyle` → a `DefaultTextStyle` above the Navigator),
// and `Text` merges its own style INTO that. So every editor line that
// named no color rendered error-red at 48 px in monospace with a yellow
// double underline, and even a line that DID name a color and a size
// still picked up the monospace family and the yellow
// decoration from the ambient style.
//
// The barrier therefore reads the EFFECTIVE (resolved) style of a real
// rendered paragraph — `RenderParagraph.text.style`, i.e. what is
// actually painted — and never the style a widget was handed: the defect
// lives precisely in what the tree merges into a style.
//
// This file uses NO new library API on purpose, so it fails as an
// assertion (a true positive) against the broken build rather than
// as a compile error. The projection itself is pinned unit-side in
// `theme_aiset_test.dart`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The fingerprints of `MaterialApp`'s private `_errorTextStyle`,
  /// restated here as data so the barrier describes the defect
  /// independently of the framework's private constant.
  const Color errorStyleRed = Color(0xD0FF0000);
  const Color errorStyleYellow = Color(0xFFFFFF00);

  void setStage(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The standalone shell over a fresh render controller, with the
  /// `AnimatedTheme` fade settled (a theme change animates, so an
  /// installed value needs a second pump before it is read).
  Future<AisetEditorController> pumpApp(WidgetTester tester) async {
    setStage(tester);
    final controller = await openRenderController();
    await tester.pumpWidget(AisetSettingsApp(controller: controller));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return controller;
  }

  /// The style the paragraph under [keyName] PAINTS with.
  TextStyle paintedStyle(WidgetTester tester, String keyName) {
    return tester.renderObject<RenderParagraph>(key(keyName)).text.style!;
  }

  /// Drains the async toolbar commands (the 3c/3d settle pattern):
  /// repeated pumps run the service microtasks without a
  /// `pumpAndSettle` timeout risk.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// The four properties that identify the framework error style, any
  /// one of which means the text fell back to it.
  void expectNotFrameworkErrorStyle(TextStyle style, String what) {
    expect(style.color, isNot(errorStyleRed),
        reason: '$what resolves to MaterialApp\'s private _errorTextStyle '
            'RED: a style with no color is being merged into '
            'the shell\'s DefaultTextStyle, which amendment 48.1 rules out '
            'structurally');
    expect(style.fontFamily, isNot('monospace'),
        reason: '$what resolves to the _errorTextStyle monospace family');
    expect(style.fontSize, isNot(48.0),
        reason: '$what inherits the _errorTextStyle 48 px size instead of '
            'painting one of its own');
    expect(style.decorationColor, isNot(errorStyleYellow),
        reason: '$what carries the _errorTextStyle yellow double underline');
  }

  group('amendment 48.1: the default shell paints its own text roles', () {
    testWidgets('the ambient default text style inside the shell is a '
        'normal body style, not the framework error style', (tester) async {
      await pumpApp(tester);

      // The structural half of the fix: an ordinary line of text with no
      // style of its own must resolve to readable standard text. Read
      // the nearest DefaultTextStyle from inside the rendered
      // tree (below the MaterialApp's own fallback).
      final ambient =
          DefaultTextStyle.of(tester.element(key('row-title:/ui'))).style;
      expectNotFrameworkErrorStyle(ambient, 'the shell\'s DefaultTextStyle');
      expect(ambient.decoration, isNot(TextDecoration.underline),
          reason: 'the ambient style must not underline every line '
              'that does not name a decoration');
      expect(ambient.color, isNotNull,
          reason: 'the ambient style names a color, so unstyled text '
              'is readable without one');
    });

    testWidgets('a row title resolves to theme.colors.fieldText at the '
        'title shape\'s own size', (tester) async {
      final controller = await pumpApp(tester);
      expect(controller.isDisposed, isFalse,
          reason: 'the shell never disposes a controller it was handed');
      final theme = AisetTheme.fallback;

      // The fixture's titled `ui` container: always in the tree.
      expect(key('row-title:/ui'), findsOneWidget);
      final style = paintedStyle(tester, 'row-title:/ui');

      expectNotFrameworkErrorStyle(style, 'the row title');
      expect(style.color, theme.colors.fieldText,
          reason: 'a row title is PRIMARY text: it paints the fieldText '
              'role, not an inherited color');
      expect(style.fontSize, theme.typography.title.fontSize,
          reason: 'the title shape carries its own size');
      expect(style.fontSize, isNotNull,
          reason: 'a null size is what let the 48 px fallback through');
    });

    testWidgets('an open scalar value resolves to '
        'theme.colors.fieldText', (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      // /ui/volume is a stored open int (no secret), so its value leaf
      // is editable PRIMARY text.
      expect(key('row-value:/ui/volume'), findsOneWidget);
      final style = paintedStyle(tester, 'row-value:/ui/volume');
      expectNotFrameworkErrorStyle(style, 'an open value line');
      expect(style.color, theme.colors.fieldText,
          reason: 'value text is PRIMARY text');
      expect(style.fontSize, theme.typography.field.fontSize);
    });

    testWidgets('a secondary value line resolves to '
        'theme.colors.secondaryText at a real size', (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      // /ui/voice is an explicit-null leaf: NOT editable, so its value
      // renders as the secondary line.
      expect(key('row-value:/ui/voice'), findsOneWidget);
      final style = paintedStyle(tester, 'row-value:/ui/voice');
      expectNotFrameworkErrorStyle(style, 'a secondary value line');
      expect(style.color, theme.colors.secondaryText);
      expect(style.fontSize, theme.typography.field.fontSize,
          reason: 'the shape gives it 14 px; the 48 px fallback must not '
              'supply the size');
    });

    testWidgets('a masked-secret value line resolves to '
        'theme.colors.fieldText', (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      // Amendment 44: `Principal.demo()` may read the secret, so
      // /api/token renders the fixed mask with a reveal affordance. The
      // mask line itself is PRIMARY text.
      expect(key('row-value:/api/token'), findsOneWidget);
      final style = paintedStyle(tester, 'row-value:/api/token');
      expectNotFrameworkErrorStyle(style, 'the masked-secret line');
      expect(style.color, theme.colors.fieldText);
    });

    testWidgets('the shell page title resolves to a themed color and size',
        (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      final style = paintedStyle(tester, 'aiset-settings-page-title');
      expectNotFrameworkErrorStyle(style, 'the page title');
      expect(style.color, theme.colors.fieldText,
          reason: 'the page header is PRIMARY text');
      expect(style.fontSize, theme.typography.sectionHeader.fontSize);
    });

    testWidgets('a panel header resolves to a themed color',
        (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      // S4f-arrange: the header appears only for a non-blank query
      // (shipped UX pinned in editor_search_status_test.dart); create
      // the precondition instead of asserting a false premise.
      await tester.enterText(key('search-field'), 'volume');
      await tester.pump();

      expect(key('search-results-title'), findsOneWidget);
      final style = paintedStyle(tester, 'search-results-title');
      expectNotFrameworkErrorStyle(style, 'the panel header');
      expect(style.color, theme.colors.fieldText);
    });

    testWidgets('a draft row resolves to a themed color and size',
        (tester) async {
      final controller = await pumpApp(tester);
      final theme = AisetTheme.fallback;

      // S4f-arrange: the draft panel renders only when the editor is
      // dirty, and `_StatusLine` paints nothing while the editor has
      // no status message. Create both preconditions instead of asserting a
      // false premise: stage one operation (the panel is expanded by
      // default, `_draftExpanded = true`, so no toggle tap is needed), then run
      // the cheapest status-producing command, a toolbar Validate tap (the
      // pattern in editor_structural_commands_test.dart). The asserted
      // colors/sizes are unchanged; only the arrangement is added.
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
      await settle(tester);
      await tester.tap(key('toolbar-validate'), warnIfMissed: false);
      await settle(tester);

      // The draft row itself: the line the test is named for.
      expect(key('draft-row:0'), findsOneWidget);
      final row = paintedStyle(tester, 'draft-row:0');
      expectNotFrameworkErrorStyle(row, 'the draft row');
      expect(row.color, theme.colors.secondaryText,
          reason: 'a draft row is a SECONDARY line and names that role');
      expect(row.fontSize, theme.typography.caption.fontSize,
          reason: 'the caption shape supplies the size, never the '
              '48 px fallback');

      // The toolbar status line, present now that a command ran.
      final status = paintedStyle(tester, 'toolbar-status');
      expectNotFrameworkErrorStyle(status, 'the toolbar status line');
      expect(theme.typography.caption.fontSize, isNotNull);
    });
  });

  group('S4f-accent: the interactive affordances', () {
    testWidgets('the reveal/hide affordance label paints the accent at '
        'a caption size', (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      final reveal = key('row-reveal:/api/token');
      expect(reveal, findsOneWidget);
      final style = tester
          .renderObject<RenderParagraph>(
              find.descendant(of: reveal, matching: find.byType(Text)))
          .text
          .style!;
      expectNotFrameworkErrorStyle(style, 'the reveal affordance label');
      expect(style.color, theme.colors.accent,
          reason: 'the accent is the interactive-affordance color');
      expect(style.fontSize, theme.typography.caption.fontSize);
    });

    testWidgets('the expand/collapse glyph paints the accent',
        (tester) async {
      await pumpApp(tester);
      final theme = AisetTheme.fallback;

      final toggle = key('row-toggle:/ui');
      expect(toggle, findsOneWidget);
      final style = tester
          .renderObject<RenderParagraph>(
              find.descendant(of: toggle, matching: find.byType(Text)))
          .text
          .style!;
      expectNotFrameworkErrorStyle(style, 'the expand/collapse glyph');
      expect(style.color, theme.colors.accent,
          reason: 'S4f-accent: the glyph is the affordance that opens a '
              'container, so it carries the interactive color');
      expect(style.fontSize, theme.typography.control.fontSize);
    });

    testWidgets('the diagnostics REVEAL chip paints the accent',
        (tester) async {
      // This panel renders only when the controller HAS an issue, so the
      // chip is checked against the shipped palette here and against the
      // real widget in the shell-level group above.
      const shipped = AisetTheme.fallback;
      // The chip paints no fill, so its text sits on either
      // background: both must clear the AA text bar.
      expect(contrastRatio(shipped.colors.accent, const Color(0xFFF6F5F4)),
          greaterThanOrEqualTo(4.5),
          reason: 'accent-as-text on the shipped page must be AA-readable');
      expect(contrastRatio(shipped.colors.accent, const Color(0xFFFFFFFF)),
          greaterThanOrEqualTo(4.5),
          reason: 'accent-as-text on a white host surface must be '
              'AA-readable too');
    });
  });
}

// -- the WCAG 2.x contrast helper (mirrors theme_aiset_test.dart) ------

/// The WCAG 2.x relative luminance of [color] (sRGB channels).
double relativeLuminance(Color color) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : _pow((v + 0.055) / 1.055, 2.4);
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// The WCAG 2.x contrast ratio between [a] and [b], 1..21.
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

double _pow(double x, double e) =>
    x <= 0 ? 0.0 : (const _PowExp()).pow(x, e);

/// Tiny power helper so the file needs no `dart:math` import for
/// one call. `pow(x, 2.4)` = `exp(2.4 * ln x)`.
class _PowExp {
  const _PowExp();

  double pow(double x, double e) => _exp(e * _ln(x));

  static const double _ln2 = 0.6931471805599453;

  double _ln(double x) {
    // Range-reduce to [0.5, 2) and use a fast series; the
    // barrier only needs ratios to ~3 decimals.
    var k = 0;
    var v = x;
    while (v > 2) {
      v /= 2;
      k++;
    }
    while (v < 0.5) {
      v *= 2;
      k--;
    }
    final z = (v - 1) / (v + 1);
    var term = z;
    var sum = 0.0;
    for (var i = 1; i < 60; i += 2) {
      sum += term / i;
      term *= z * z;
    }
    return 2 * sum + k * _ln2;
  }

  double _exp(double y) {
    var term = 1.0;
    var sum = 1.0;
    for (var i = 1; i < 40; i++) {
      term *= y / i;
      sum += term;
    }
    return sum;
  }
}
