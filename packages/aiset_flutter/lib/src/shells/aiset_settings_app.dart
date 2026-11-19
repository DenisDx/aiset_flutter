/// The OPT-IN standalone shell of the Flutter editor layer
/// (`SPEC.md` amendment 16: "a separate opt-in `AisetSettingsApp`
/// provides a ready standalone shell for examples and simple
/// apps", stage-3 slice 3e-ii).
///
/// This is the ONE place in the package that creates a
/// [MaterialApp] — and only because the host chose it. A host that
/// embeds [AisetEditor]/`AisetSettingsPage` in its own tree never
/// sees this file; a host that has no app shell of its own (an
/// example, a settings-only tool) gets the MaterialApp, the
/// chrome localization delegates, the supported-locale
/// list, the theme plumbing and the home page without
/// hand-rolling any of them.
///
/// That makes this shell the MINIMAL integration path — the
/// one-liner the shipped example documents in its `README.md`.
/// It is NOT what that example runs: since `SPEC_.md` amendment
/// 48.3 `examples/basic_editor` is a full host of its own —
/// its `MaterialApp`, `Scaffold` and day/night-toggle `AppBar`
/// over an embedded [AisetSettingsPage] — and its appearance
/// test asserts this class is absent. The README keeps the
/// one-liner beside the host snippet, so both flavors stay
/// documented.
///
/// It is deliberately THIN: no storage, no bootstrap,
/// no router, no business logic — the controller comes
/// in fully wired through [controller] (the host constructed its
/// session; amendment 18 keeps ownership outside the widget), and
/// every appearance decision stays with the
/// `AisetTheme` tokens the home page reads.
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import '../theme/aiset_theme.dart';
import '../widgets/aiset_host_basics.dart';
import 'aiset_settings_page.dart';

/// The ready standalone settings application.
///
/// ```dart
/// AisetSettingsApp(controller: controller)
/// ```
///
/// [title] is the raw taskbar/window title, exactly like
/// [MaterialApp.title]: a host-provided string is never chrome text,
/// so nothing here localizes it; an app that wants a
/// localized title passes one from its own resources. The
/// settings PAGE's header instead comes from the chrome resources
/// (`AisetSettingsPage`'s title).
///
/// The theme: [theme] overrides the Material theme
/// wholesale (the MaterialApp's own `theme` slot); by default
/// the app synthesizes its Material 3 theme FROM the shipped
/// token set — [AisetTheme.defaultLight] [AisetTheme.toThemeData],
/// i.e. a [ThemeData] whose `colorScheme`/`textTheme` ARE the
/// amendment-48.1 projection, plus the facets registered (T-91c
/// ruling R2). A host that passes its own theme keeps it untouched,
/// scheme included: synthesis happens only when `theme` is null.
class AisetSettingsApp extends StatelessWidget {
  /// The standalone app showing [controller]'s settings.
  const AisetSettingsApp({
    super.key,
    required this.controller,
    this.title = 'Aiset Settings',
    this.theme,
  });

  /// The wired headless controller the shell renders. The app
  /// does NOT dispose it — the host owns it (amendment 18).
  final AisetEditorController controller;

  /// The window/taskbar title (raw [MaterialApp.title] semantics).
  final String title;

  /// The Material theme override. Null keeps the default:
  /// the shipped token set synthesized into a Material 3
  /// theme (see [AisetTheme.toThemeData]).
  final ThemeData? theme;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: title,
      // The chrome ships with the shell — the standard
      // gen-l10n integration an example should not repeat.
      // `AppLocalizations.localizationsDelegates` is the
      // generated convenience list (chrome + Global*
      // material/widgets/cupertino); an unshipped locale still
      // resolves to the `en` template because the editor's
      // own delegate-merge path
      // (`DECISION(l10n-ancestor)`) covers a MaterialApp whose
      // own resolution dropped the chrome.
      locale: _appLocale(controller.locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: theme ?? AisetTheme.defaultLight.toThemeData(),
      home: AisetSettingsPage(controller: controller),
      // No router, no observers, no custom builder: the
      // amendment-16 opt-in shell is one page.
    );
  }

  /// The MaterialApp locale: the controller's tag when it
  /// names one, CLAMPED to a shipped resource. WidgetsApp
  /// asserts a FORCED locale is in `supportedLocales`, and the
  /// chrome ships exactly `AppLocalizations.supportedLocales` — so
  /// the clamp is both the assertion's satisfy and amendment 40's
  /// "requested locale unavailable → the shipped fallback" rule
  /// applied to the whole shell. An unusable tag forces
  /// nothing: WidgetsApp's own platform resolution then
  /// runs, exactly like a locale-unaware controller.
  Locale? _appLocale(String? tag) {
    final parsed = parseControllerLocale(tag);
    if (parsed == null) return null;
    return clampToShipped(parsed);
  }
}
