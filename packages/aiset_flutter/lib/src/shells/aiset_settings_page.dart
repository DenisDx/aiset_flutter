/// The ready settings PAGE of the Flutter editor layer
/// (`SPEC.md` amendment 16's minimal-page integration, stage-3
/// slice 3e-ii): `AisetSettingsPage(controller: controller)` —
/// a chrome title bar above the default `AisetEditor` filling the
/// rest of the available height.
///
/// The page keeps the amendment-16 contract: it creates NO
/// MaterialApp, router or GLOBAL theme — every ancestor it needs,
/// the shipped fallback `Theme` included, goes through the shared
/// `ensureHostBasics` CONDITIONAL injection, so a host's
/// `Scaffold`/`MaterialApp` ancestors simply win —
/// and it renders pumped BARE, where it supplies the minimal
/// scaffold-like column itself: direction, media metrics, the chrome
/// localization scope (`DECISION(l10n-ancestor)`), a fallback
/// theme carrying the shipped tokens, a page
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
/// standard text colors resolve from the
/// ambient `ColorScheme` and the shapes, spacing and
/// the aiset-only page fill from the `AisetTheme` extension — the one
/// `AisetPaint.of` choke point of ruling R5 (`src/widgets/theme_resolve.dart`),
/// which the shipped defaults answer under a bare tree.
/// The full override system (slots, decorators, subforms)
/// is a later slice; this page and [AisetEditor]'s `rowDecorator` are
/// all 3e-ii opens.
library;

import 'package:flutter/widgets.dart';

import '../controller/controller.dart';
import '../widgets/aiset_editor.dart';
import '../widgets/aiset_host_basics.dart';
import '../widgets/theme_resolve.dart';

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
    // The conditional injection makes this a no-op under
    // any host that already provides direction, media metrics, a
    // MATERIAL THEME and a chrome scope (a `Scaffold` inside a host
    // MaterialApp, an `AisetSettingsApp`, or a hand-built host tree).
    // The page paints its OWN background instead of demanding a
    // `Scaffold`: the amendment-16 page must render identically
    // bare, and an extra Material surface under a host
    // Scaffold would only cover the host's.
    //
    // R5 (T-91c2): the header, the ambient default and the page
    // background resolve INSIDE the host basics the page
    // injects — the widget's own `context` sits ABOVE a fallback
    // [Theme] `ensureHostBasics` may add, so a bare tree resolves the
    // shipped scheme (equal to the tokens by construction)
    // instead of Material's internal fallback. Under a host the
    // `Builder` resolves through the host's theme exactly as
    // it would have above the injection (the injection is
    // conditional and never wraps a host tree).
    return ensureHostBasics(
      Builder(builder: _buildInsideBasics),
      explicitLocale: parseControllerLocale(controller.locale),
    );
  }

  /// The page body, resolved below [ensureHostBasics]'s
  /// conditional injections (see [build]).
  Widget _buildInsideBasics(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final titleBar = Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.edge,
          vertical: paint.spacing.rowGap),
      child: Semantics(
        header: true,
        child: Text(
          title ?? chrome.labelRoot,
          key: const ValueKey<String>('aiset-settings-page-title'),
          // S4f (`SPEC_.md` amendment 48.1): the page header is
          // PRIMARY text and names its role instead of
          // inheriting the tree default — under the opt-in
          // `AisetSettingsApp` that default is Flutter's private
          // `_errorTextStyle`, the red/monospace defect.
          // T-91c2 (R5): the color is `scheme.onSurface` through
          // [AisetPaint], the shape stays the extension's.
          style: paint.typography.sectionHeader
              .merge(TextStyle(color: paint.primaryText)),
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
    // S4f (`SPEC_.md` amendment 48.1): the page's OWN ambient
    // `DefaultTextStyle`, for the title bar above all (the page
    // header sits OUTSIDE `AisetEditor`'s subtree, so the editor's
    // injection does not cover it). Under `AisetSettingsApp`
    // the inherited style is Flutter's private
    // `_errorTextStyle` — red, monospace, 48 px, yellow
    // double underline — and `Text` merges into it, so a line that
    // names only a color and a size still picks up the
    // monospace family and the underline. This installs a
    // clean default for the page subtree instead (never
    // `DefaultTextStyle.merge`, which would carry the error style
    // forward), and it stays local to the page so the host's own
    // defaults outside it win (amendment 16).
    return DefaultTextStyle(
      style: paint.typography.field.merge(TextStyle(
            color: paint.primaryText,
            decoration: TextDecoration.none,
          )),
      child: DecoratedBox(
        // The page fill STAYS the extension's `shellBackground`
        // role, NOT `scheme.surface`: the amendment-47
        // declarative style layer feeds the EXTENSION
        // (`themeDataWith` changes only the extension map) and
        // `shells_test`/`theme_aiset_test` pin that registering
        // an extension recolors the page. See
        // `theme_resolve.dart`'s library doc.
        decoration: BoxDecoration(color: paint.pageBackground),
        child: body,
      ),
    );
  }
}
