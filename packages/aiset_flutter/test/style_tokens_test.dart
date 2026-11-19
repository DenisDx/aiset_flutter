import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Stage-4 slice S4b: the contract tests for the declarative
// style-token parser of `SPEC_.md` amendment 47
// (`src/theme/aiset_style_tokens.dart`). The parser is pure
// Dart over a decoded map, so this is a plain `test` suite: no widget,
// no binding, no theme installation.
//
// Every diagnostic string below is the EXACT format the lib emits —
// copied from `aiset_style_tokens.dart` (the `notes.add` sites and the
// `diagnostics` doc comment), not invented here. Amendment 47's
// rule is "lenient at the edges, honest in failure": unknown keys are
// IGNORED but REPORTED, malformed values are NOT APPLIED (the base
// theme's value stays), a total failure answers with the base theme
// itself, and the typography rescale runs against the SHIPPED sizes
// (the `_kShippedFontSizes` table: label 11, caption 12, control and
// section header 13, field 14), never against whatever the base facet
// happens to hold.
void main() {
  /// The lib's documented base-rescale formula:
  /// `shippedSize * fontSize / 14` (14 being the shipped field
  /// size, `_kShippedFieldSize`). Same operation order as the
  /// parser's `role()`, so exact double equality holds; a pin
  /// probe against the library confirmed these values
  /// (amendment 47: fontSize 20 → label 220/14, caption 240/14,
  /// control/sectionHeader 260/14, field and title 20).
  double scaled(double shippedSize, double baseSize) =>
      shippedSize * baseSize / 14;

  // -- parsing ----------------------------------------------------------------

  group('parsing', () {
    test('hex colors: #RRGGBB composes FF alpha, #AARRGGBB is kept, '
        'surrounding whitespace is trimmed', () {
      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'backgroundColor': '#0A1B2C',
        'textColor': '  #8000FF00  ',
        'accentColor': '#aBcDeF',
      });

      expect(tokens.colors['backgroundColor'], const Color(0xFF0A1B2C),
          reason: 'a six-digit value means opaque (FF alpha inserted)');
      expect(tokens.colors['textColor'], const Color(0x8000FF00),
          reason: '#AARRGGBB keeps its explicit alpha, whitespace trimmed');
      expect(tokens.colors['accentColor'], const Color(0xFFABCDEF),
          reason: 'hex digits are case-insensitive');
      expect(tokens.diagnostics, isEmpty);
      expect(tokens.isEmpty, isFalse);
    });

    test('malformed colors are rejected with the exact diagnostics', () {
      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'accentColor': 'oops',
        'borderColor': '#12 ',
        'errorColor': '   ',
        'textColor': 0xFF0063B1,
        'highlightColor': true,
      });

      expect(
          tokens.diagnostics,
          equals(<String>[
            "invalid hex for accentColor: 'oops'",
            "invalid hex for borderColor: '#12'",
            "invalid hex for errorColor: ''",
            'textColor must be a #RRGGBB or #AARRGGBB hex string',
            'highlightColor must be a #RRGGBB or #AARRGGBB hex string',
          ]),
          reason: 'a String keeps quotes and is trimmed in the line; '
              'a non-String states the grammar instead of echoing the value');
      expect(tokens.colors, isEmpty);
      expect(tokens.ignoredKeys,
          equals(<String>[
            'accentColor',
            'borderColor',
            'errorColor',
            'textColor',
            'highlightColor',
          ]));
      expect(tokens.malformedKeys, equals(tokens.ignoredKeys),
          reason: 'every one of these is a vocabulary key, i.e. broken, '
              'not unknown');
    });

    test('font sizes: positive numbers accepted; zero, '
        'negative, NaN, infinity and wrong types rejected with the exact '
        '"must be a positive number" line', () {
      final accepted = AisetStyleTokens.fromMap(<Object?, Object?>{
        'fontSize': 20,
        'labelFontSize': 11.5,
        'captionFontSize': ' 12 ',
      });
      expect(accepted.baseFontSize, 20);
      expect(accepted.fontRoleSizes['labelFontSize'], 11.5);
      expect(accepted.fontRoleSizes['captionFontSize'], 12,
          reason: 'a numeric String is the lenient hand-written-map case');
      expect(accepted.diagnostics, isEmpty);

      for (final bad in <Object?>[0, -3, double.nan, double.infinity, 'abc', true]) {
        final tokens =
            AisetStyleTokens.fromMap(<Object?, Object?>{'fontSize': bad});
        expect(tokens.baseFontSize, isNull, reason: 'rejected: $bad');
        expect(tokens.diagnostics,
            equals(<String>['fontSize must be a positive number']),
            reason: 'every positive-rule break shares this one line ($bad)');
        expect(tokens.malformedKeys, equals(<String>['fontSize']));
      }
    });

    test('spacing lengths: zero is ACCEPTED, negatives and bad '
        'types get the exact "non-negative number" line', () {
      final zero = AisetStyleTokens.fromMap(<Object?, Object?>{
        'indent': 0,
        'radius': '0.0',
      });
      expect(zero.lengths['indent'], 0,
          reason: 'amendment 47 lengths allow zero (S3a: a flat 0 indent '
              'is a layout choice, a 0 font size is a bug)');
      expect(zero.lengths['radius'], 0);
      expect(zero.hasToken('indent'), isTrue);
      expect(zero.diagnostics, isEmpty);

      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'gutter': -1,
        'chipGap': 'edge',
      });
      expect(tokens.diagnostics, equals(<String>[
        'gutter must be a non-negative number',
        'chipGap must be a non-negative number',
      ]));
      expect(tokens.lengths, isEmpty);
    });

    test('density: the three keywords parse case- and whitespace-insensitively; '
        'anything else gets the exact "invalid density" line', () {
      expect(AisetStyleTokens.fromMap(<Object?, Object?>{'density': 'compact'})
          .density, AisetDensityLevel.compact);
      expect(
          AisetStyleTokens.fromMap(<Object?, Object?>{'density': ' COMFORTABLE '})
              .density,
          AisetDensityLevel.comfortable);
      expect(AisetStyleTokens.fromMap(<Object?, Object?>{'density': 'Expanded'})
          .density, AisetDensityLevel.expanded);

      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'density': 'cozy',
      });
      expect(tokens.density, isNull);
      expect(tokens.diagnostics, equals(<String>['invalid density: cozy']));
      expect(tokens.malformedKeys, equals(<String>['density']));

      // The line echoes the rejected value verbatim (untrimmed):
      // pinned here because the raw echo is the message contract.
      final raw = '  cozy  ';
      expect(
          AisetStyleTokens.fromMap(<Object?, Object?>{'density': raw})
              .diagnostics,
          equals(<String>['invalid density: $raw']));
    });

    test('unknown keys are ignored for application but REPORTED; a '
        'non-String key is reported via its toString', () {
      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        7: 'compact',
        'foregroundColor': '#FFFFFF',
        'accentColor': '#00FF00',
      });

      expect(
          tokens.diagnostics,
          equals(<String>[
            'unknown key ignored: 7',
            'unknown key ignored: foregroundColor',
          ]),
          reason: 'lenient means not applied, never silent; the non-String '
              'key reports its toString as the name');
      expect(tokens.ignoredKeys,
          equals(<String>['<non-String key>', 'foregroundColor']),
          reason: 'non-String keys land as the <non-String key> marker');
      expect(tokens.malformedKeys, isEmpty,
          reason: 'unknown keys are unknown, not broken');
      expect(tokens.colors['accentColor'], const Color(0xFF00FF00),
          reason: 'the one known key still applied');
    });

    test('AisetStyleTokens.keys is exactly the 21-name vocabulary', () {
      expect(
          AisetStyleTokens.keys,
          equals(<String>{
            // colors (7)
            'backgroundColor',
            'textColor',
            'secondaryTextColor',
            'accentColor',
            'highlightColor',
            'errorColor',
            'borderColor',
            // type (7)
            'fontSize',
            'titleFontSize',
            'labelFontSize',
            'captionFontSize',
            'fieldFontSize',
            'controlFontSize',
            'sectionHeaderFontSize',
            // geometry (6)
            'indent',
            'edge',
            'inset',
            'gutter',
            'chipGap',
            'radius',
            // density (1)
            'density',
          }));
      expect(AisetStyleTokens.keys.length, 21);
    });

    test('isEmpty / hasToken / malformedKeys / ignoredKeys semantics over '
        'a mixed map', () {
      expect(AisetStyleTokens.fromMap(const <Object?, Object?>{}).isEmpty,
          isTrue);
      final empty = AisetStyleTokens.fromMap(const <Object?, Object?>{});
      expect(empty.diagnostics, isEmpty,
          reason: 'an empty map is not a failure to report');
      expect(empty.hasToken('fontSize'), isFalse);

      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'fontSize': 16,
        'accentColor': '#00FF00',
        'indent': 0,
        'density': 'compact',
        'labelFontSize': 0,
        'radius': 'nope',
        'foregroundColor': '#FFFFFF',
      });
      expect(tokens.isEmpty, isFalse);
      expect(tokens.hasToken('fontSize'), isTrue);
      expect(tokens.hasToken('accentColor'), isTrue);
      expect(tokens.hasToken('indent'), isTrue,
          reason: 'zero is a usable value, so the token IS present');
      expect(tokens.hasToken('density'), isTrue);
      expect(tokens.hasToken('labelFontSize'), isFalse,
          reason: 'malformed means absent, never a fabricated stand-in');
      expect(tokens.hasToken('radius'), isFalse);
      expect(tokens.hasToken('foregroundColor'), isFalse,
          reason: 'a key outside the vocabulary never has a token');
      expect(tokens.hasToken('titleFontSize'), isFalse,
          reason: 'a vocabulary key the map did not name is absent');
      expect(tokens.malformedKeys, equals(<String>['labelFontSize', 'radius']));
      expect(tokens.ignoredKeys,
          equals(<String>['labelFontSize', 'radius', 'foregroundColor']),
          reason: 'ignored = malformed ∪ unknown, in iteration order');
    });
  });

  // -- applyTo ----------------------------------------------------------------

  group('applyTo', () {
    test('one color token replaces exactly that role; the base\'s '
        'other seven colors survive (per-token, not per-facet, merge)',
        () {
      const base = AisetTheme();
      final theme = AisetStyleTokens.fromMap(<Object?, Object?>{
        'errorColor': '#FF0000',
      }).applyTo(base: base);

      expect(theme.colors.error, const Color(0xFFFF0000));
      expect(theme.colors.accent, base.colors.accent);
      expect(theme.colors.secondaryText, base.colors.secondaryText);
      expect(theme.colors.disabledText, base.colors.disabledText);
      expect(theme.colors.border, base.colors.border);
      expect(theme.colors.fieldText, base.colors.fieldText);
      expect(theme.colors.revealHighlight, base.colors.revealHighlight);
      expect(theme.colors.shellBackground, base.colors.shellBackground);
      expect(theme.typography, equals(base.typography));
      expect(theme.spacing, equals(base.spacing));
      expect(theme.radii, equals(base.radii));
      expect(theme.density, equals(base.density));
    });

    test('an empty map and a wholly-malformed map both leave the base '
        'unchanged; with no base the answer is the shipped fallback', () {
      final base = AisetTheme.fallback.copyWith(
        colors: AisetColors.fallback.copyWith(error: const Color(0xFF111111)),
        spacing: AisetSpacing.fallback.copyWith(indent: 33),
      );
      expect(AisetStyleTokens.fromMap(const <Object?, Object?>{}).applyTo(base: base),
          equals(base),
          reason: 'amendment 47: nothing to apply means the base verbatim');

      final broken = AisetStyleTokens.fromMap(<Object?, Object?>{
        'accentColor': 'nope',
        'fontSize': 0,
        'density': 'cozy',
        'unknownKey': 1,
      });
      expect(broken.isEmpty, isTrue);
      expect(broken.diagnostics.length, 4);
      expect(broken.applyTo(base: base), equals(base));
      expect(broken.applyTo(), equals(AisetTheme.fallback),
          reason: 'a total parse failure yields the built-in default theme '
              '(amendment 47), field for field, when no base is given');
    });

    test('fontSize rescales every sized role from its SHIPPED ratio, gives '
        'title the base outright, and keeps the weights', () {
      // A base facet whose label size is NOT the shipped
      // 11 proves the rescale reads the shipped table, not the base's current
      // value ("a base of 20 must not silently flatten the hierarchy").
      final hostBase = AisetTheme.fallback.copyWith(
        typography: AisetTypography.fallback.copyWith(
          label: const TextStyle(fontSize: 30, fontWeight: FontWeight.w500),
        ),
      );
      final t = AisetStyleTokens.fromMap(<Object?, Object?>{'fontSize': 20})
          .applyTo(base: hostBase)
          .typography;

      expect(t.field.fontSize, scaled(14, 20), reason: 'the base IS the field size');
      expect(t.field.fontSize, 20);
      expect(t.label.fontSize, scaled(11, 20),
          reason: 'rescaled from the SHIPPED 11, not the base\'s 30');
      expect(t.label.fontWeight, FontWeight.w500,
          reason: 'a rescale keeps the shape, only the size moves');
      expect(t.caption.fontSize, scaled(12, 20));
      expect(t.captionEmphasized.fontSize, scaled(12, 20),
          reason: 'captionEmphasized follows the caption tier');
      expect(t.captionEmphasized.fontWeight, FontWeight.w600);
      expect(t.control.fontSize, scaled(13, 20));
      expect(t.sectionHeader.fontSize, scaled(13, 20));
      expect(t.sectionHeader.fontWeight, FontWeight.w600);
      expect(t.title.fontSize, 20,
          reason: 'title ships weight-only, so fontSize gives it a size');
      // S4c: the redesign strengthened the shipped
      // `title` to w700; a rescale keeps the shape, so the
      // weight still rides through untouched.
      expect(t.title.fontWeight, FontWeight.w700);
    });

    test('a role override wins over the base rescale', () {
      final t = AisetStyleTokens.fromMap(<Object?, Object?>{
        'fontSize': 20,
        'titleFontSize': 15,
      }).applyTo().typography;

      expect(t.title.fontSize, 15, reason: 'the absolute override beats the rescale');
      expect(t.field.fontSize, 20, reason: 'everything else still follows the base');
      expect(t.label.fontSize, scaled(11, 20));
      expect(t.caption.fontSize, scaled(12, 20));
      // S4c: the shipped `title` weight is w700 since the
      // redesign; an override moves the size, never the weight.
      expect(t.title.fontWeight, FontWeight.w700);
    });

    test('captionEmphasized follows the caption tier only: captionFontSize '
        'moves it, titleFontSize does not', () {
      final withCaption = AisetStyleTokens.fromMap(<Object?, Object?>{
        'captionFontSize': 18,
      }).applyTo().typography;
      expect(withCaption.caption.fontSize, 18);
      expect(withCaption.captionEmphasized.fontSize, 18,
          reason: 'it IS the caption at w600');
      expect(withCaption.captionEmphasized.fontWeight, FontWeight.w600);
      expect(withCaption.label.fontSize, 11,
          reason: 'no base token means no rescale at all');

      final withTitle = AisetStyleTokens.fromMap(<Object?, Object?>{
        'titleFontSize': 15,
      }).applyTo().typography;
      expect(withTitle.title.fontSize, 15);
      expect(withTitle.caption.fontSize, 12, reason: 'the shipped size stays');
      expect(withTitle.captionEmphasized.fontSize, 12,
          reason: 'the emphasized caption belongs to the caption tier, '
              'NOT the title\'s');
    });

    test('radius sets BOTH corner roles; the hairline border width is never '
        'touched by a token', () {
      final hostBase = AisetTheme.fallback.copyWith(
        radii: AisetRadii.fallback.copyWith(borderWidth: 2),
      );
      final radii =
          AisetStyleTokens.fromMap(<Object?, Object?>{'radius': 6}).applyTo(base: hostBase).radii;

      expect(radii.chip, 6);
      expect(radii.button, 6,
          reason: 'one "control radius" token, two corner roles, both set');
      expect(radii.borderWidth, 2, reason: 'preserved from the HOST base');

      expect(
          AisetStyleTokens.fromMap(const <Object?, Object?>{})
              .applyTo()
              .radii
              .borderWidth,
          AisetTheme.fallback.radii.borderWidth);
    });

    test('density moves rowVertical only (2/4/6); rowHorizontal stays '
        'the base\'s knob', () {
      const compactBase = AisetTheme(density: AisetDensity.compact());
      expect(compactBase.density.rowVertical, 2,
          reason: 'the ready compact variant the token level continues');

      final expanded = AisetStyleTokens.fromMap(<Object?, Object?>{
        'density': 'expanded',
      }).applyTo(base: compactBase).density;
      expect(expanded.rowVertical, 6);
      expect(expanded.rowHorizontal, compactBase.density.rowHorizontal,
          reason: 'horizontal padding is a separate knob no token touches');

      expect(AisetStyleTokens.fromMap(<Object?, Object?>{'density': 'compact'})
          .applyTo()
          .density
          .rowVertical, 2);
      expect(AisetStyleTokens.fromMap(<Object?, Object?>{'density': 'comfortable'})
          .applyTo()
          .density
          .rowVertical, 4, reason: 'comfortable IS the shipped default room');
    });

    test('applyTo(base:) respects the host base for every untouched field',
        () {
      final host = AisetTheme(
        colors: AisetTheme.fallback.colors
            .copyWith(accent: const Color(0xFF123450), disabledText: const Color(0xFF654321)),
        spacing: AisetTheme.fallback.spacing.copyWith(indent: 30),
        radii: AisetTheme.fallback.radii.copyWith(borderWidth: 2),
        density: const AisetDensity.compact(),
        motion: AisetTheme.fallback.motion
            .copyWith(revealHighlight: const Duration(milliseconds: 50)),
      );
      final theme = AisetStyleTokens.fromMap(<Object?, Object?>{
        'errorColor': '#FF0000',
        'gutter': 40,
      }).applyTo(base: host);

      expect(theme.colors.error, const Color(0xFFFF0000), reason: 'applied');
      expect(theme.colors.accent, const Color(0xFF123450), reason: 'host value kept');
      expect(theme.colors.disabledText, const Color(0xFF654321),
          reason: 'the one role with NO token still survives from the host');
      expect(theme.spacing.gutter, 40, reason: 'applied');
      expect(theme.spacing.indent, 30, reason: 'host value kept');
      expect(theme.radii.borderWidth, 2, reason: 'untouched facet keeps the host');
      expect(theme.radii.chip, host.radii.chip);
      expect(theme.density.rowVertical, 2, reason: 'the compact host stays compact');
      expect(theme.motion.revealHighlight, const Duration(milliseconds: 50),
          reason: 'the motion facet takes no token of this vocabulary');
    });

    test('aisetThemeFromTokens is exactly tokens.applyTo — same result '
        'fields, with and without a base', () {
      const raw = <Object?, Object?>{
        'accentColor': '#0063B1',
        'fontSize': 18,
        'radius': 6,
        'density': 'compact',
        'bogus': true,
      };
      final host = AisetTheme.fallback.copyWith(
        spacing: AisetSpacing.fallback.copyWith(indent: 44),
      );

      final viaShorthand = aisetThemeFromTokens(raw);
      final viaApply = AisetStyleTokens.fromMap(raw).applyTo();
      expect(viaShorthand, equals(viaApply));
      expect(viaShorthand.colors.accent, viaApply.colors.accent);
      expect(viaShorthand.typography.field.fontSize,
          viaApply.typography.field.fontSize);
      expect(viaShorthand.radii.chip, viaApply.radii.chip);
      expect(viaShorthand.density.rowVertical, viaApply.density.rowVertical);
      expect(viaShorthand.spacing.indent, 22, reason: 'no base means the fallback');

      expect(aisetThemeFromTokens(raw, base: host),
          equals(AisetStyleTokens.fromMap(raw).applyTo(base: host)));
      expect(aisetThemeFromTokens(raw, base: host).spacing.indent, 44,
          reason: 'the base parameter carries the host precedence');
    });
  });

  // -- immutability & data ------------------------------------------------------

  group('immutability & data', () {
    test('every map and list the parser hands back is unmodifiable', () {
      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'backgroundColor': '#FFFFFF',
        'fontSize': 16,
        'labelFontSize': 11,
        'indent': 2,
        'density': 'compact',
        'oops': 'x',
        'accentColor': 'nope',
      });

      // A type-correct value per map: `[]=` type-checks its
      // argument at entry, so an `int` in a `Map<String, Color>` reports a
      // type error, not the immutability error under test.
      final Map<String, Color> colors = tokens.colors;
      final Map<String, double> fontRoles = tokens.fontRoleSizes;
      final Map<String, double> lengths = tokens.lengths;
      expect(() => colors['evil'] = const Color(0xFF000000),
          throwsUnsupportedError);
      expect(() => colors.clear(), throwsUnsupportedError);
      expect(() => colors.remove('backgroundColor'), throwsUnsupportedError);
      expect(() => fontRoles['evil'] = 1, throwsUnsupportedError);
      expect(() => fontRoles.clear(), throwsUnsupportedError);
      expect(() => fontRoles.remove('labelFontSize'), throwsUnsupportedError);
      expect(() => lengths['evil'] = 1, throwsUnsupportedError);
      expect(() => lengths.clear(), throwsUnsupportedError);
      expect(() => lengths.remove('indent'), throwsUnsupportedError);
      for (final list in <List<String>>[
        tokens.diagnostics,
        tokens.ignoredKeys,
        tokens.malformedKeys,
      ]) {
        expect(() => list.add('x'), throwsUnsupportedError);
        expect(() => list[0] = 'x', throwsUnsupportedError);
        expect(() => list.clear(), throwsUnsupportedError);
      }
      // The data the immutability guards: this map carried
      // five usable tokens and two honest reports, in document order.
      expect(tokens.colors.length, 1);
      expect(tokens.diagnostics.length, 2);
    });

    test('diagnostics read in the map\'s own iteration order', () {
      final forward = AisetStyleTokens.fromMap(<Object?, Object?>{
        'foregroundColor': '#FFFFFF',
        'density': 'cozy',
      });
      expect(
          forward.diagnostics,
          equals(<String>[
            'unknown key ignored: foregroundColor',
            'invalid density: cozy',
          ]));

      // Inserting the same two entries in reverse order flips
      // the list: the order is the DOCUMENT's, not an alphabetical or
      // per-category one the parser imposes.
      final backward = AisetStyleTokens.fromMap(<Object?, Object?>{
        'density': 'cozy',
        'foregroundColor': '#FFFFFF',
      });
      expect(
          backward.diagnostics,
          equals(<String>[
            'invalid density: cozy',
            'unknown key ignored: foregroundColor',
          ]));
    });

    test('a full realistic map (all 21 keys valid) yields an empty-report, '
        'fully-specified theme: every facet has its changed fields', () {
      final tokens = AisetStyleTokens.fromMap(<Object?, Object?>{
        'backgroundColor': '#FF102030',
        'textColor': '#323130',
        'secondaryTextColor': '#797775',
        'accentColor': '#0078D4',
        'highlightColor': '#33F2C200',
        'errorColor': '#C42B1C',
        'borderColor': '#8A8886',
        'fontSize': 18,
        'titleFontSize': 24,
        'labelFontSize': 12,
        'captionFontSize': 13,
        'fieldFontSize': 18,
        'controlFontSize': 14,
        'sectionHeaderFontSize': 16,
        'indent': 20,
        'edge': 10,
        'inset': 14,
        'gutter': 18,
        'chipGap': 7,
        'radius': 6,
        'density': 'expanded',
      });

      expect(AisetStyleTokens.keys.length, 21);
      expect(
          AisetStyleTokens.keys.every(tokens.hasToken), isTrue,
          reason: 'every vocabulary token is present and usable');
      expect(tokens.isEmpty, isFalse);
      expect(tokens.diagnostics, isEmpty);
      expect(tokens.ignoredKeys, isEmpty);
      expect(tokens.malformedKeys, isEmpty);
      expect(tokens.colors.length, 7);
      expect(tokens.fontRoleSizes.length, 6);
      expect(tokens.baseFontSize, 18);
      expect(tokens.lengths.length, 6);
      expect(tokens.density, AisetDensityLevel.expanded);

      const base = AisetTheme();
      final theme = tokens.applyTo(base: base);

      // colors: all seven token roles moved, the token-less role stayed.
      expect(theme.colors.shellBackground, const Color(0xFF102030));
      expect(theme.colors.fieldText, const Color(0xFF323130));
      expect(theme.colors.secondaryText, const Color(0xFF797775));
      expect(theme.colors.accent, const Color(0xFF0078D4));
      expect(theme.colors.revealHighlight, const Color(0x33F2C200));
      expect(theme.colors.error, const Color(0xFFC42B1C));
      expect(theme.colors.border, const Color(0xFF8A8886));
      expect(theme.colors.disabledText, base.colors.disabledText);

      // typography: every role carries its ABSOLUTE override (the
      // overrides beat the rescale, so no ratio math is expected here).
      expect(theme.typography.title.fontSize, 24);
      // S4c: the shipped `title` weight is w700 since the
      // redesign; the absolute size override leaves
      // the (redesigned) weight of the shape in place.
      expect(theme.typography.title.fontWeight, FontWeight.w700);
      expect(theme.typography.label.fontSize, 12);
      expect(theme.typography.caption.fontSize, 13);
      expect(theme.typography.captionEmphasized.fontSize, 13,
          reason: 'follows the caption override at w600');
      expect(theme.typography.field.fontSize, 18);
      expect(theme.typography.control.fontSize, 14);
      expect(theme.typography.sectionHeader.fontSize, 16);
      expect(theme.typography.sectionHeader.fontWeight, FontWeight.w600);

      // spacing: the five token keys moved, the scale's other values stayed.
      expect(theme.spacing.indent, 20);
      expect(theme.spacing.edge, 10);
      expect(theme.spacing.inset, 14);
      expect(theme.spacing.gutter, 18);
      expect(theme.spacing.chipGap, 7);
      expect(theme.spacing.controlGap, base.spacing.controlGap);

      // radii and density.
      expect(theme.radii.chip, 6);
      expect(theme.radii.button, 6);
      expect(theme.radii.borderWidth, base.radii.borderWidth);
      expect(theme.density.rowVertical, 6);
      expect(theme.density.rowHorizontal, base.density.rowHorizontal);

      // motion takes no token.
      expect(theme.motion, equals(base.motion));
    });
  });
}
