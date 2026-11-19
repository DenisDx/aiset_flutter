// The shared WCAG 2.x contrast helpers, factored out of the
// per-file copies when T-91c1 added the dark-palette
// battery to `test/shell_theme_test.dart`. Three test files already
// carried a local copy of this math
// (`theme_aiset_test.dart`, `theme_projection_test.dart`,
// `theme_painted_text_test.dart`); those files are pinned contracts and
// are deliberately left UNTOUCHED, so this helper is the
// single copy NEW contrast tests use instead of adding a fourth duplicate.
//
// The functions are written to the WCAG 2.x definition here, NOT copied
// from `lib/src/theme/aiset_theme.dart`'s rationale comment: a barrier that
// reused the thing it guards would guard nothing. Both operate on the
// color's own sRGB channels (`.r`/`.g`/`.b`/`.a` are 0..1 doubles on Flutter
// 3.47).

import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The WCAG 2.x relative luminance of [color]'s
/// sRGB channels: `0.2126R + 0.7152G + 0.0722B` over the
/// linearized channels. Alpha is ignored — pass an
/// opaque or already-composited color.
double relativeLuminance(Color color) {
  return 0.2126 * _linearize(color.r) +
      0.7152 * _linearize(color.g) +
      0.0722 * _linearize(color.b);
}

/// The WCAG contrast ratio between [a] and [b]:
/// `(Lbrighter + 0.05) / (Ldarker + 0.05)`, i.e. 1.0 for equal
/// colors and 21.0 for black on white. Alpha is ignored.
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [overlay] onto [underlying] as source-over at [overlay]'s own
/// alpha, i.e. what the eye actually sees. An
/// opaque overlay is returned unchanged; the alpha
/// is never premultiplied twice because the
/// result's alpha is dropped (the composited color is opaque).
Color compositeOverlay(Color overlay, Color underlying) {
  final a = overlay.a;
  if (a == 1.0) return overlay;
  double mix(double top, double bottom) => a * top + (1 - a) * bottom;
  return Color.fromRGBO(
    (mix(overlay.r, underlying.r) * 255).round(),
    (mix(overlay.g, underlying.g) * 255).round(),
    (mix(overlay.b, underlying.b) * 255).round(),
    1.0,
  );
}

/// `#RRGGBB`, for a readable failure reason.
String hexColor(Color color) {
  String two(double channel) =>
      (channel * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${two(color.r)}${two(color.g)}${two(color.b)}';
}

/// The WCAG sRGB channel linearization. The 0.04045 knee is the
/// current WCAG 2.x definition; the legacy 0.03928 gives the same
/// verdicts for both shipped palettes (checked).
double _linearize(double channel) {
  return channel <= 0.04045
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}
