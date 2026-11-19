/// The day/night glue of `examples/basic_editor`
/// (`SPEC_.md` amendment 48.2, stage-4 slice S4k / T-91d2a).
///
/// Amendment 47 gives the example its COLORS; amendment
/// 48.2 gives it a LIGHT AND DARK variant of them, and the
/// user picks which one to see. The pick is one
/// settings value, `/appearance/mode`, and the picker is the
/// app-bar toggle `main.dart` installs. This file holds the
/// reading and the cycling of that value and
/// NOTHING ELSE: it starts from an already-extracted plain value
/// ([appearanceModeOf], [nextMode]) or from a
/// snapshot ([readAppearanceMode]), so every rule here is a pure
/// function a unit test can drive without a widget.
///
/// The value's home is the descriptor's `appearance` section
/// (`assets/settings_descriptor.json5`) and its seed is
/// `system`. `mode` is the one amendment-47/48 style input with
/// NO file-side counterpart — the style document carries
/// no mode key — so, unlike the `theme` colors, declaring the
/// descriptor `default` here cannot outrank a file value. Absent
/// or invalid answers `system`, which is the same
/// answer the descriptor default materializes to.
///
/// Reading goes through the CURRENT authorized snapshot's EFFECTIVE
/// tree (`AisetSnapshot.effectiveAtPointer`) exactly like
/// `style.dart` does: never `sourceText` or `document`, both of
/// which throw for a principal without the secret-read permission.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:flutter/material.dart' show ThemeMode;

/// The pointer of the user's day/night choice inside the settings
/// document.
const String kAppearanceModePointer = '/appearance/mode';

/// The three cycle positions, in cycle order. The names
/// are the descriptor's enum values, and the order is
/// the cycle the app-bar toggle performs:
/// system → light → dark → system.
const List<String> kAppearanceModes = <String>['system', 'light', 'dark'];

/// The mode that answers for "absent" and for "invalid": the
/// platform decides, which is the safe default.
const String kAppearanceModeDefault = 'system';

/// The stored value at [pointer] in [snapshot]'s EFFECTIVE tree, as
/// the raw string it spells, or `null` when there is none — the
/// shared read behind [readAppearanceMode].
///
/// A missing subtree or value answers `null` —
/// `isMissing` is the resolver's sentinel, not a Dart
/// `null`, so the sentinel check comes first and a plain
/// `null` stored value can never reach the string branch.
/// A non-string value is normalized through `toString`,
/// which is how the test seed's parsed
/// `"dark"` string and any host's equivalent read the
/// same way.
String? _modeValueAt(AisetSnapshot? snapshot, String pointer) {
  if (snapshot == null) return null;
  final Object? value = snapshot.effectiveAtPointer(pointer);
  if (value == null || isMissing(value)) return null;
  return '$value';
}

/// The user's day/night choice as the [kAppearanceModes] name: read
/// from [snapshot]'s EFFECTIVE tree and
/// case/whitespace-normalized, with `system` answering an absent,
/// non-string or out-of-enum value (the descriptor's own
/// `default`, and the same answer a malformed value
/// degrades to rather than crashing the shell).
String readAppearanceMode(AisetSnapshot? snapshot) {
  return appearanceModeOf(_modeValueAt(snapshot, kAppearanceModePointer));
}

/// The [kAppearanceModes] name the stored [value] spells: trimmed,
/// lower-cased, and matched against the enum. `null`
/// and anything outside the enum answer
/// [kAppearanceModeDefault].
String appearanceModeOf(Object? value) {
  if (value is! String) return kAppearanceModeDefault;
  final normalized = value.trim().toLowerCase();
  return kAppearanceModes.contains(normalized)
      ? normalized
      : kAppearanceModeDefault;
}

/// The cycle's next mode after [mode]: system → light → dark →
/// system. An unknown [mode] restarts the cycle at
/// system, so the toggle can never
/// strand the user on a value the descriptor does not declare.
String nextMode(String mode) {
  final index = kAppearanceModes.indexOf(appearanceModeOf(mode));
  return kAppearanceModes[(index + 1) % kAppearanceModes.length];
}

/// The [ThemeMode] a stored mode value maps onto for the host's
/// [MaterialApp]: `system` → follow the platform brightness,
/// `light`/`dark` → force that variant. Absent or invalid input
/// maps to [ThemeMode.system], the same degradation
/// [appearanceModeOf] applies, so the shell and the
/// persisted value never disagree about what "no valid choice"
/// means.
ThemeMode themeModeFromStored(Object? value) {
  return themeModeForMode(appearanceModeOf(value));
}

/// The [ThemeMode] the normalized mode [mode] maps onto for the
/// host's `MaterialApp`: `system` → [ThemeMode.system],
/// `light` → [ThemeMode.light], `dark` → [ThemeMode.dark].
/// An input outside [kAppearanceModes] maps to
/// [ThemeMode.system] through the same normalization
/// [appearanceModeOf] applies.
ThemeMode themeModeForMode(String mode) {
  switch (mode) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}
