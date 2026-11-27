part of 'aiset_editor.dart';

// The shared inline-panel scaffold of the stage-4 document
// operations (`proposal_stage4_service_operations.md` §D0, slice UI-1).
//
// UI-1 ships the SCAFFOLD ONLY: no panel body and no host seam. The
// Import/Export/Doctor/Last-known-good panels of slices
// UI-2..UI-5 render their bodies through this widget, so the placement,
// the bounded height, the scroll, the title/hint
// chrome and the close affordance are implemented once instead of being
// re-derived per panel (the four panels must not drift apart the way the
// two capability copies did, §D6 ESCALATE-1).
//
// Deliberately NOT used by the 4d `_SourcePanel`: §D0 pins
// that the Source panel "currently sits [in the body slot] and must NOT
// move", so UI-1 leaves it exactly where it is.

/// The shared scaffold of every inline operation panel
/// (`SPEC.md` amendment 14, stage-4 §D0): a titled, bounded,
/// self-scrolling vertical section for the editor's body slot.
///
/// The rules it carries from §D0 — each one is the reason a
/// panel slice must NOT re-implement this widget inline:
///
///  * **Inline and dialog-free.** It is a plain widget subtree, so the
///    library keeps using NO `showDialog`/`Navigator` route and the
///    amendment-16 bare-tree contract holds: it needs no `MaterialApp`,
///    no `Scaffold`, no `Navigator`, no `Overlay`, and it is
///    built only from widgets-layer primitives plus the package's own
///    `_FlatButton` (amendment 17: the public presentation
///    contract must not require specific Material controls).
///  * **Placement.** It is a body-slot child, meant to be stacked
///    between the toolbar and the tree exactly in `_SourcePanel`'s
///    manner, so amendment 16's fluid reflow keeps holding on the 360 px
///    and 1600 px breakpoints.
///  * **Nothing while hidden.** [visible] false renders a zero-size box:
///    a closed panel keeps no layout, and — because its owner drops the
///    document-derived buffers on close, the generalized 4d
///    generation-guard rule — keeps no content either.
///  * **Bounded, self-scrolling.** At most 40 % of the viewport height or
///    [absoluteMaxHeight], whichever is smaller, and the content
///    scrolls inside that box, so a long report never pushes the tree
///    off-stage on a narrow surface.
///  * **Theme paint only.** Border, text and background come from the
///    resolved paint (`theme_resolve.dart`, amendments 47/48.1) — never a
///    hard-coded `Colors.*`, and never the framework fallback.
///  * **ARB chrome only.** [titleText] and [hintText] are `AppLocalizations`
///    resources the CALLER resolved (amendment 40: no user-facing literal
///    lives in library code). The widget cannot take an ARB key *name*
///    and look it up itself: `gen-l10n` generates named getters and no
///    name-keyed lookup, so resolving a name here would mean hand-copying
///    the whole resource table into a switch.
///
/// Owned keys (stable, for the panel slices' widget tests): `panel`
/// (the bounded root), `panel-title`, `panel-hint`,
/// `panel-body` (the caller's [body] subtree) and `panel-close`
/// (present only when [onClose] is non-null).
class AisetEditorPanel extends StatelessWidget {
  /// The panel section, or nothing at all while [visible]
  /// is false.
  const AisetEditorPanel({
    super.key,
    required this.titleText,
    required this.visible,
    required this.body,
    this.onClose,
    this.hintText,
  });

  /// The localized panel title (an `AppLocalizations` `title*`
  /// resource resolved by the panel that owns this one).
  final String titleText;

  /// Whether the section renders. `false` renders nothing and the
  /// caller drops the panel's buffers (the §D0 close rule).
  final bool visible;

  /// The panel's own content. The scaffold wraps it in the bounded
  /// scroll and never interprets it.
  final Widget body;

  /// The close action, wired to the shared `panelClose` affordance.
  /// `null` renders NO close button — a panel whose owner toggles it
  /// from the toolbar instead (the 4d Source pattern).
  final VoidCallback? onClose;

  /// The optional localized note under the title (a `hint*` resource):
  /// the honest place for a panel-level explanation, e.g.
  /// what an operation is about to change.
  final String? hintText;

  /// The hard ceiling of the panel box, used when the viewport
  /// is tall enough that the [maxViewportFraction] share is larger.
  static const double absoluteMaxHeight = 600;

  /// The share of the viewport height a panel may take; the
  /// tree stays reachable under it on every surface.
  static const double maxViewportFraction = 0.4;

  /// The bounded height for a viewport of [viewportHeight] px: 40 % of
  /// it, capped at [absoluteMaxHeight]. A `null` height (a host
  /// scope with no `MediaQuery` at all) gets the cap.
  static double heightForViewport(double? viewportHeight) => viewportHeight == null
      ? absoluteMaxHeight
      : (viewportHeight * maxViewportFraction).clamp(0.0, absoluteMaxHeight);

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return ConstrainedBox(
      key: const ValueKey<String>('panel'),
      constraints: BoxConstraints(
          maxHeight: heightForViewport(MediaQuery.maybeSizeOf(context)?.height)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: paint.border),
          color: paint.pageBackground,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: paint.spacing.edge,
              vertical: paint.spacing.rowGap),
          // The one scroll of the panel: the content keeps its intrinsic
          // height while it fits and scrolls once it does not. A
          // second nested scrollable would fight this one.
          child: SingleChildScrollView(
            key: const ValueKey<String>('panel-scroll'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  titleText,
                  key: const ValueKey<String>('panel-title'),
                  // A panel header is PRIMARY text of its panel (S4f).
                  style: paint.typography.sectionHeader
                      .merge(TextStyle(color: paint.primaryText)),
                ),
                if (hintText case final String hint)
                  Padding(
                    padding: EdgeInsets.only(top: paint.spacing.micro),
                    child: Text(
                      hint,
                      key: const ValueKey<String>('panel-hint'),
                      style: paint.typography.caption
                          .merge(TextStyle(color: paint.secondaryText)),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(top: paint.spacing.rowGap),
                  child: KeyedSubtree(
                    key: const ValueKey<String>('panel-body'),
                    child: body,
                  ),
                ),
                if (onClose case final VoidCallback close)
                  Padding(
                    padding: EdgeInsets.only(top: paint.spacing.rowGap),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _FlatButton(
                        label: chrome.panelClose,
                        keyName: 'panel-close',
                        onTap: close,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
