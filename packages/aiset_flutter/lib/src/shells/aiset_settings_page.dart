/// The ready settings PAGE of the Flutter editor layer
/// (`SPEC.md` amendment 16's minimal-page integration, stage-3
/// slice 3e-ii): `AisetSettingsPage(controller: controller)` —
/// a chrome title bar above the default `AisetEditor` filling the
/// rest of the available height.
///
/// The page keeps the amendment-16 contract: it creates NO
/// MaterialApp, router or global theme, and it renders
/// both embedded in a host — where the host's `Scaffold`/`MaterialApp`
/// ancestors simply win, because every ancestor the page needs goes
/// through the shared `ensureHostBasics` conditional injection —
/// and pumped BARE, where it supplies the minimal scaffold-
/// like column itself: direction, media metrics, the chrome
/// localization scope (`DECISION(l10n-ancestor)`), a page
/// background from the theme's `shellBackground` role, and a
/// scrolling editor body. The embedded minimum
/// therefore has nothing to hand-roll, and a host with a
/// `Scaffold` gets the same header and body without the
/// page fighting the host's chrome.
///
/// Locale: the chrome follows `SPEC.md` amendment 20's
/// order — a host localization scope first, then
/// [AisetEditorController.locale] (the explicit host parameter the
/// page was given through its controller), then the platform locale,
/// then the `en` template. Descriptor content resolution keeps
/// reading the controller's locale directly, exactly like the
/// editor's.
///
/// Appearance is the amendment-16 **Theme** level:
/// every color, text shape, radius and metric below comes from
/// `AisetTheme.of(context)` (the shipped defaults under a bare
/// tree). The full override system (slots, decorators, subforms)
/// is a later slice; this page and [AisetEditor]'s `rowDecorator` are
/// all 3e-ii opens.
library;

import 'package:flutter/widgets.dart';

import '../controller/controller.dart';
import '../theme/aiset_theme.dart';
import '../widgets/aiset_editor.dart';
import '../widgets/aiset_host_basics.dart';

/// The ready page: a chrome title bar plus [AisetEditor] filling
/// the body, over the host's [controller].
///
/// ```dart
/// AisetSettingsPage(controller: controller)
/// ```
///
/// The page does NOT dispose [controller] — the host owns it
/// (amendment 18) — and stores nothing: it is pure presentation
/// over the controller's public state, like the editor.
class AisetSettingsPage extends StatelessWidget {
  /// The page over [controller].
  const AisetSettingsPage({
    super.key,
    required this.controller,
    this.title,
    this.rowDecorator,
  });

  /// The headless controller the editor renders and commands
  /// through.
  final AisetEditorController controller;

  /// The title bar text. Null renders the chrome's root label
  /// (`labelRoot`), localized through the same scope as
  /// the editor's chrome.
  final String? title;

  /// Passed through to [AisetEditor] — the one editor slot the
  /// page exposes until the full override system lands.
  final Widget Function(BuildContext context, String path, Widget defaultContent)?
      rowDecorator;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final theme = AisetTheme.of(context);
    final titleBar = Padding(
      padding: EdgeInsets.symmetric(
          horizontal: theme.spacing.edge,
          vertical: theme.spacing.rowGap),
      child: Semantics(
        header: true,
        child: Text(
          title ?? chrome.labelRoot,
          key: const ValueKey<String>('aiset-settings-page-title'),
          style: theme.typography.sectionHeader,
        ),
      ),
    );
    final body = Column(
      key: const ValueKey<String>('aiset-settings-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        titleBar,
        Expanded(
          child: AisetEditor(
            controller: controller,
            rowDecorator: rowDecorator,
          ),
        ),
      ],
    );
    // The conditional injection makes this a no-op under
    // any host that already provides direction, media metrics and
    // a chrome scope (a `Scaffold` inside a host MaterialApp,
    // an `AisetSettingsApp`, or a hand-built host tree). The page paints
    // its OWN background instead of demanding a `Scaffold`: the
    // amendment-16 page must render identically bare, and an
    // extra Material surface under a host Scaffold would only cover
    // the host's.
    return ensureHostBasics(
      DecoratedBox(
        decoration:
            BoxDecoration(color: theme.colors.shellBackground),
        child: body,
      ),
      explicitLocale: parseControllerLocale(controller.locale),
    );
  }
}
