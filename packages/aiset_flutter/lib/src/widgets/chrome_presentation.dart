/// The adaptive chrome presentation seam (`proposal_ui_update1.md` §2,
/// round ui-r2a): ONE panel body, THREE runtime presentations of it —
/// a host route when the host really does provide Material chrome, a
/// widgets-`Overlay` slide-out when only the library's own theatre is
/// there, and today's inline-expanding panel when nothing else is.
///
/// Why the double code stays small (§2): `Overlay`, `OverlayEntry`,
/// `ModalBarrier` and `RawDialogRoute` all live in
/// `package:flutter/widgets.dart`, NOT in Material. A panel that floats over
/// the tree without pushing content down therefore needs no `MaterialApp`,
/// and the panel BODIES (`source-body`, `doctor-list`, the Import review,
/// `lkg-panel`) are plain widget trees already. Only the presentation wrapper
/// varies.
///
/// ## This file imports no `package:flutter/material.dart`, ON PURPOSE
///
/// `material.dart` is itself `@Deprecated` in the pinned SDK (Flutter 3.50.1:
/// "Use package:material_ui/material_ui.dart instead"), so EVERY import of it
/// is one `deprecated_member_use` issue. This package's analyzer budget is
/// exactly **26** such issues (4 lib + 2 generated l10n + 20 test), a baseline
/// every UI round has held. `showDialog`, `Dialog`, `Card`, `Material` and
/// `PopupMenuButton` live ONLY in `material.dart`, so the host path builds the
/// widgets-level [RawDialogRoute] — the very class Material's `DialogRoute`
/// extends, and exactly the route [showGeneralDialog] pushes internally — and
/// the Material chrome is DETECTED rather than imported (see
/// [AisetChrome.hasMaterialChrome]). The consequence §2 states and the
/// coordinator accepted: the floating panel gets the host's `Navigator`, the
/// host's `Theme` (every role inside the body still resolves through
/// `AisetPaint`, i.e. the host `ColorScheme`) and a real modal barrier, but NOT
/// a `Material` widget's elevation/shape. ui-r1b traded the same way for the
/// same reason.
///
/// ## Visibility: private by LOCATION, not a `part`
///
/// This is a standalone library with PUBLIC names, deliberately absent from
/// `lib/aiset_flutter.dart` — the barrel is the project's public-API gate. The
/// precedent is `aiset_host_basics.dart`: public `chromeOf`/`ensureHostBasics`,
/// no barrel export, reached from `test/` through
/// `package:aiset_flutter/src/widgets/...` and by no external host. A
/// `part of 'aiset_editor.dart'` file would force `_`-prefixed names, which are
/// NOT importable from `test/` at all — then §2's own acceptance ("all three
/// paths proven by anti-vacuity") is unreachable.
///
/// ## The seam is DECLARATIVE, not imperative (finding R2A-01)
///
/// [AisetChrome.presentPanel] and [AisetChrome.presentMenu] are called from the
/// OWNER's `build` and RETURN a widget; they push and insert nothing
/// themselves. That is forced, not stylistic: §2's inline path is "the panel as
/// a child of the caller's own `build`", which an imperative call made outside
/// `build` cannot produce without adding a presentation registry to
/// `_AisetEditorState` — exactly the install-point growth this round must not
/// do. The returned widget IS the presentation: the panel in flow (inline), or
/// a zero-size mount point that installs the floating surface on the frame
/// AFTER the one that asked for it (inserting an `OverlayEntry` and pushing a
/// `Route` both rebuild an ANCESTOR, which the framework forbids during a
/// build — the same one-frame rule the SDK's own `OverlayPortal.show()`
/// follows). Hiding is equally declarative: the owner stops rendering the mount
/// (or passes `visible: false`) and the presentation is torn down.
///
/// ## Owned keys (`chrome-*`, stable for the r2b/r3/r4 consumers)
///
///  * `chrome-mount` the zero-size mount point of a floating path,
///  * `chrome-panel:<keyName>` the floating surface's box,
///  * `chrome-title:<keyName>`, `chrome-hint:<keyName>`,
///    `chrome-body:<keyName>` its parts,
///  * `chrome-close:<keyName>` its close affordance,
///  * `chrome-scrim:<keyName>` the THEATRE path's modal barrier (the host path
///    uses the route's own barrier, which the SDK owns),
///  * `chrome-menu:<keyName>` and `chrome-menu-item:<keyName>:<index>` the menu
///    list and its rows.
///
/// A route the seam pushes is named `aiset-chrome:<keyName>` in its
/// [RouteSettings], so a host that inspects its own route stack sees what pushed
/// it.
///
/// The inline path owns NO keys of its own: it renders the shipped
/// `AisetEditorPanel` verbatim, so its output stays byte-identical to today's
/// 4d panels and a later r3/r4 migration cannot move a bare host's pixels (§2,
/// path 3).
library;

import 'package:flutter/widgets.dart';

import 'aiset_editor.dart' show AisetEditorPanel;
import 'aiset_host_basics.dart' show chromeOf;
import 'theme_resolve.dart' show AisetPaint;

// -- the seam's own constants ------------------------------------------------

/// The name of the Material chrome resource type, as a STRING.
///
/// The type itself (`MaterialLocalizations`) lives in `material.dart` and is
/// `@Deprecated`, so this file must never name or import it. `Localizations`
/// keys its loaded resources by `LocalizationsDelegate.type`, and that key's
/// `Type.toString()` is this exact name. Both a `flutter_localizations` host
/// (`GlobalMaterialLocalizations.delegate`) and a Material app's own generated
/// delegate install a `MaterialLocalizations`-typed key, so both are detected
/// here — which an identity comparison against
/// `GlobalMaterialLocalizations.delegate.type` would not do, and that reference
/// would cost a deprecation as well.
const String kAisetMaterialLocalizationsTypeName = 'MaterialLocalizations';

/// The show/dismiss duration of the THEATRE path's own controller: equal to the
/// SDK's `RawDialogRoute` default (200 ms), which the host path uses by not
/// overriding it, so both floating paths animate at the rate a Material dialog
/// uses.
///
/// Deliberately a local constant and not an `AisetMotion` token: the token set
/// has no panel-motion role, and inventing one is the theme-token surgery
/// `ui-r1a-T` is still holding.
const Duration _kAisetChromeTransition = Duration(milliseconds: 200);

/// The widest a floating panel may get on a wide host surface.
const double _kAisetChromeMaxWidth = 480;

/// The widest an anchored menu may get.
const double _kAisetChromeMaxMenuWidth = 320;

/// The floor of the seam's own affordance hit box: the `report2`/AISET-8 44 px
/// floor the shipped rows apply through the private `_kAisetMinTouchTarget`,
/// restated here because a standalone library cannot import a private name.
const double _kAisetChromeMinTouchTarget = 44;

/// The [RouteSettings.name] of a route the seam pushes.
String aisetChromeRouteName(String keyName) => 'aiset-chrome:$keyName';

// -- the probe -----------------------------------------------------------------

/// Which of §2's three presentations [AisetChrome] picked for a subtree.
enum AisetChromeMode {
  /// The host has a `Navigator` AND resolves a `MaterialLocalizations`-shaped
  /// chrome: present on the host's own route stack, so the host `Navigator`,
  /// `Overlay` and `Theme` drive it.
  hostDialog,

  /// No host chrome, but an `Overlay` is reachable — the theatre
  /// [AisetOverlayHost] installs inside `ensureHostBasics`, or any `Overlay` a
  /// widgets-only host put there: present as a floating bottom slide-out
  /// (§0 R1's "выезжают снизу").
  overlayFloat,

  /// Neither: render the content inline, in flow. For a panel that is the
  /// shipped `AisetEditorPanel` verbatim, i.e. today's behavior (§2 path 3).
  inline,
}

/// One row of an [AisetChrome.presentMenu] list.
class AisetChromeMenuItem {
  /// A menu entry labelled [label] that runs [onTap] when it is enabled.
  const AisetChromeMenuItem({
    required this.keyName,
    required this.label,
    this.onTap,
    this.hint,
  });

  /// The stable suffix of the row's `chrome-menu-item:<menu>:<index>` key.
  final String keyName;

  /// The row's visible label — an `AppLocalizations` resource the CALLER
  /// resolved (amendment 40: no user-facing literal lives in library code, and
  /// gen-l10n generates named getters with no name-keyed lookup, so the seam
  /// cannot take a key NAME).
  final String label;

  /// The action, or `null` for a disabled entry — a command the host has not
  /// wired stays a disabled command, never a fake one (§D0).
  final VoidCallback? onTap;

  /// The optional semantics hint; `null` uses [label].
  final String? hint;
}

/// The runtime presentation seam of the editor's floating chrome: the panel or
/// menu CONTENT is written once by its owner and wrapped here according to what
/// the host tree actually provides. This is `SPEC.md` §17's
/// `AisetUiDelegate`/`AisetUiOverrides` seam given code (§2), and §17 stays
/// *honored*: Material is used only where the host offers it and the bare path
/// still renders.
///
/// Not exported from the barrel — see this file's doc. ui-r2b is the seam's
/// first consumer (`Tools…`, §7).
abstract final class AisetChrome {
  /// True when [context] resolves a `MaterialLocalizations`-shaped chrome
  /// delegate through an ancestor [Localizations].
  ///
  /// The detection is by delegate `type` and reads the resource back by that
  /// very [Type] ([Localizations.of]) — the only public route to the value that
  /// never names the deprecated type (§2's "Detection idiom").
  ///
  /// Two corrections to the pseudocode shape §2 first sketched, both
  /// forced by the pinned SDK and neither changing the algorithm:
  ///
  ///  * `Localizations` is a `StatefulWidget`, so
  ///    `getElementForInheritedWidgetOfExactType<Localizations>()` answers
  ///    `null`, and 3.50.1 has no public `Localizations.allOf` /
  ///    `allSubDelegates`. The delegate list is the widget's PUBLIC
  ///    [Localizations.delegates] field, reached with the public
  ///    [BuildContext.findAncestorWidgetOfExactType] — a plain ancestor walk with
  ///    no inherited dependency, which is what a probe called from `build`
  ///    needs.
  ///  * That list is only the DECLARED delegates, so it is a candidate set and
  ///    [Localizations.of] is still consulted: a `null` resource means the host
  ///    declared the delegate for a locale that resolves to nothing, i.e. no
  ///    usable Material chrome HERE, so the answer is false.
  static bool hasMaterialChrome(BuildContext context) {
    final Type? chromeType = _materialLocalizationsType(context);
    if (chromeType == null) return false;
    return Localizations.of<Object?>(context, chromeType) != null;
  }

  /// True when a [Navigator] is reachable from [context]: the host has a route
  /// stack to present on.
  ///
  /// [Navigator.maybeOf] rather than [Navigator.of]: `of` never returns `null`
  /// (it asserts and throws), so §2's "non-null means" probe is the `maybeOf`
  /// shape here. `rootNavigator: true` matches the `useRootNavigator: true`
  /// default of the SDK's own dialog helpers.
  static bool hasHostNavigator(BuildContext context) =>
      Navigator.maybeOf(context, rootNavigator: true) != null;

  /// The presentation mode for [context], in §2's order: the host route when the
  /// host really offers Material chrome plus a `Navigator`; else the library's
  /// own theatre when an `Overlay` is reachable at all; else inline.
  ///
  /// The `Overlay` probe is [Overlay.maybeOf] WITHOUT `rootOverlay: true`: the
  /// nearest theatre wins, which is [AisetOverlayHost]'s inside the editor and a
  /// widgets-only host's own `Overlay` when it has one.
  static AisetChromeMode modeOf(BuildContext context) {
    if (hasHostNavigator(context) && hasMaterialChrome(context)) {
      return AisetChromeMode.hostDialog;
    }
    if (Overlay.maybeOf(context) != null) return AisetChromeMode.overlayFloat;
    return AisetChromeMode.inline;
  }

  /// Present [body] as the editor's titled panel, choosing the presentation at
  /// runtime.
  ///
  /// Returns a widget for the OWNER's own subtree: the zero-size mount point of
  /// the floating surface in the two floating modes, the shipped
  /// `AisetEditorPanel` verbatim in [AisetChromeMode.inline]. While [visible] is
  /// false nothing renders and nothing is mounted.
  ///
  /// [keyName] namespaces the seam's own keys. [onClose] is the single dismissal
  /// hook: the close affordance, the barrier or scrim tap, the system back
  /// gesture and the inline Close button all end up running it, and the owner's
  /// job is only to stop asking (the `setState` that clears its `_showing*`
  /// flag). [titleText] and [hintText] are `AppLocalizations` resources the
  /// caller resolved, exactly as `AisetEditorPanel` takes them.
  static Widget presentPanel(
    BuildContext context, {
    required String keyName,
    required String titleText,
    required Widget body,
    bool visible = true,
    String? hintText,
    VoidCallback? onClose,
  }) {
    return _AisetChromeMount(
      request: _AisetChromeRequest(
        keyName: keyName,
        mode: modeOf(context),
        kind: _AisetChromeKind.panel,
        titleText: titleText,
        hintText: hintText,
        body: body,
        onClose: onClose,
      ),
      visible: visible,
    );
  }

  /// Present [items] as a menu, choosing the presentation at runtime: the
  /// theatre path puts it under [anchor] when that resolves, a host route centers
  /// it exactly like a Material dialog, and the inline mode stacks the rows in
  /// flow — the shape the shipped toolbar's inline overflow lists use today.
  ///
  /// [anchor] must be a [GlobalKey] of a laid-out widget: the seam is a SIBLING
  /// of the control it anchors to (a toolbar button), and a floating surface
  /// lives ABOVE the anchor's own subtree, so a plain `Key` — which has no public
  /// route to its element — cannot resolve. A `null`, non-global or
  /// not-yet-laid-out anchor is a placement fallback (centered), never an
  /// error.
  static Widget presentMenu(
    BuildContext context, {
    required String keyName,
    required List<AisetChromeMenuItem> items,
    bool visible = true,
    Key? anchor,
    VoidCallback? onClose,
  }) {
    return _AisetChromeMount(
      request: _AisetChromeRequest(
        keyName: keyName,
        mode: modeOf(context),
        kind: _AisetChromeKind.menu,
        titleText: null,
        hintText: null,
        items: items,
        anchor: anchor,
        onClose: onClose,
      ),
      visible: visible,
    );
  }

  /// The `MaterialLocalizations`-typed [Type] among [context]'s nearest ancestor
  /// [Localizations] delegates, or `null` when none is declared.
  static Type? _materialLocalizationsType(BuildContext context) {
    final Localizations? scope =
        context.findAncestorWidgetOfExactType<Localizations>();
    if (scope == null) return null;
    for (final LocalizationsDelegate<dynamic> delegate in scope.delegates) {
      if (delegate.type.toString() == kAisetMaterialLocalizationsTypeName) {
        return delegate.type;
      }
    }
    return null;
  }
}

// -- the request + the mount point -------------------------------------------

enum _AisetChromeKind { panel, menu }

/// One presentation's content and placement, as a value object so the mount can
/// compare across rebuilds: a floating surface must not be torn down and rebuilt
/// just because the owner rebuilt the same content.
class _AisetChromeRequest {
  const _AisetChromeRequest({
    required this.keyName,
    required this.mode,
    required this.kind,
    required this.titleText,
    required this.hintText,
    required this.onClose,
    this.body,
    this.items,
    this.anchor,
  });

  final String keyName;
  final AisetChromeMode mode;
  final _AisetChromeKind kind;
  final String? titleText;
  final String? hintText;
  final Widget? body;
  final List<AisetChromeMenuItem>? items;
  final Key? anchor;
  final VoidCallback? onClose;

  /// The width cap and the resting placement follow from this.
  bool get isMenu => kind == _AisetChromeKind.menu;

  /// Whether the two requests want the SAME installed surface, i.e. the
  /// same slot in the same machinery. Everything else
  /// (`[titleText]`, `[body]`, `[items]`, `[onClose]`) is content that the
  /// mounted surface re-reads in place.
  ///
  /// Content is identity-compared on purpose — an owner that rebuilds with
  /// new closures has NEW content — but identity may not decide the
  /// slot, or every owner rebuild would tear the presentation down.
  bool sameSlotAs(_AisetChromeRequest other) =>
      keyName == other.keyName &&
      mode == other.mode &&
      kind == other.kind &&
      anchor == other.anchor;

  /// Whether the mounted surface has to re-read its content.
  bool sameContentAs(_AisetChromeRequest other) =>
      titleText == other.titleText &&
      hintText == other.hintText &&
      identical(items, other.items) &&
      identical(onClose, other.onClose) &&
      identical(body, other.body);
}

/// The widget [AisetChrome.presentPanel] and [AisetChrome.presentMenu] return:
/// the inline rendering itself, or the zero-size mount point of a floating one.
///
/// The floating lifecycle it owns:
///
///  * mount on the frame AFTER the one that became [visible] (an
///    `OverlayEntry.insert` and a `Navigator.push` both rebuild an ANCESTOR,
///    which the framework forbids during a build);
///  * re-render in place when the content changes while mounted;
///  * close through the transition when the seam's own affordance or barrier
///    runs it, and tear the presentation down IMMEDIATELY when the owner stops
///    asking or when this mount leaves the tree. The immediate branch is what
///    stops a floating panel from outliving its owner, and it is why the mount
///    never depends on a child animation it might not be told about.
class _AisetChromeMount extends StatefulWidget {
  const _AisetChromeMount({required this.request, required this.visible});

  final _AisetChromeRequest request;
  final bool visible;

  @override
  State<_AisetChromeMount> createState() => _AisetChromeMountState();
}

class _AisetChromeMountState extends State<_AisetChromeMount> {
  /// The theatre entry this mount installed (widgets-overlay path). Owned here
  /// so exactly this entry is removed and disposed, exactly once.
  OverlayEntry? _entry;

  /// The route this mount pushed (host path), held so a teardown can remove it
  /// instead of stranding it above the owner.
  Route<void>? _route;

  /// The `Navigator` that took [_route], captured AT MOUNT TIME.
  ///
  /// The theatre entry needs no equivalent field: an
  /// `OverlayEntry` holds its own `Overlay` reference and `remove()` works
  /// from it with no lookup.
  ///
  /// It is captured because a teardown must NOT do an ancestor lookup:
  /// `StatefulElement.unmount()` marks the element `defunct` BEFORE calling
  /// `state.dispose()` and nulls `state._element` only AFTER it
  /// (framework.dart:6046-6065), so inside `dispose` `State.mounted` is still
  /// TRUE while every lookup on the context throws `Looking up a deactivated
  /// widget's ancestor is unsafe`. `State.mounted` on a SAVED state is the
  /// liveness test that costs no lookup, and it is accurate here because
  /// `_InactiveElements._unmount` descends into the children first
  /// (framework.dart:2120-2124): an ancestor `Navigator`/`Overlay` is still
  /// alive when this mount is disposed, and a host that is going away with it
  /// disposes its own routes and entries.
  NavigatorState? _navigator;

  /// The route page's own key: `_ModalScopeState` caches the page
  /// (`_page ??=`), so `buildPage` runs ONCE per route and a
  /// content change has to be pushed into the page widget directly.
  GlobalKey<_AisetChromePageState>? _pageKey;

  /// True while the theatre surface is animating out: the mount takes the entry
  /// when the surface reports it is dismissed.
  bool _closing = false;

  /// True once [AisetChromeRequest.onClose] has run for this presentation, so the
  /// route's completion and a seam-initiated close cannot both report.
  bool _notified = false;

  /// True while a mount has been scheduled but has not run yet, so a hide in the
  /// same frame cancels it instead of resurrecting the panel.
  bool _pending = false;

  bool get _floating => widget.request.mode != AisetChromeMode.inline;

  @override
  void initState() {
    super.initState();
    if (widget.visible && _floating) _scheduleMount();
  }

  @override
  void didUpdateWidget(_AisetChromeMount oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool wasFloating = oldWidget.request.mode != AisetChromeMode.inline;
    if (!widget.visible || !_floating) {
      if (oldWidget.visible && (wasFloating || _floating)) _tearDown();
      return;
    }
    if (!oldWidget.visible || !wasFloating) {
      _scheduleMount();
      return;
    }
    if (!widget.request.sameSlotAs(oldWidget.request)) {
      // A different surface entirely: tear this one down and let
      // the mount install the new one on the next frame.
      _tearDown();
      _scheduleMount();
      return;
    }
    if (!widget.request.sameContentAs(oldWidget.request)) _scheduleRefresh();
  }

  @override
  void dispose() {
    _tearDown();
    super.dispose();
  }

  void _scheduleMount() {
    _pending = true;
    _closing = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_pending) return;
      _pending = false;
      if (!mounted || !widget.visible || !_floating) return;
      _mount();
    });
  }

  void _mount() {
    switch (widget.request.mode) {
      case AisetChromeMode.hostDialog:
        _mountRoute();
      case AisetChromeMode.overlayFloat:
        _mountEntry();
      case AisetChromeMode.inline:
        break;
    }
  }

  /// The host path: a [RawDialogRoute] pushed on the host's ROOT `Navigator` —
  /// the widgets-level route class Material's `DialogRoute` extends
  /// (routes.dart:2593) and exactly the route [showGeneralDialog] builds
  /// (routes.dart:2785). Real route stack, real barrier, real host theme, no
  /// `material.dart`.
  void _mountRoute() {
    final NavigatorState? navigator =
        Navigator.maybeOf(context, rootNavigator: true);
    if (navigator == null) return; // the host moved; nothing to present on.
    _navigator = navigator;
    final GlobalKey<_AisetChromePageState> pageKey =
        GlobalKey<_AisetChromePageState>(debugLabel: widget.request.keyName);
    final RawDialogRoute<void> route = RawDialogRoute<void>(
      settings: RouteSettings(
          name: aisetChromeRouteName(widget.request.keyName)),
      // The ROUTE's own barrier is the host path's scrim, exactly like a Material
      // dialog's: `barrierDismissible` plus a `barrierLabel` is what makes the
      // barrier tap and the accessibility dismiss work, and `ModalBarrier` fills
      // ITSELF so the panel above it stays hit-testable.
      // `barrierDismissible` defaults to true on this route, and the
      // SDK's own `showGeneralDialog` default (false) is NOT what
      // §2 wants: the barrier must close the panel.
      barrierColor: _chromeScrim(context),
      // The barrier's a11y label reuses the shipped `panelClose` resource: no
      // new ARB key this round (§14's parity gate).
      barrierLabel: chromeOf(context).panelClose,
      // `transitionDuration` is deliberately NOT passed: this
      // route's own default is the 200 ms [_kAisetChromeTransition]
      // repeats for the theatre's controller, so the two paths match by
      // construction and the argument would be redundant.
      pageBuilder: (surfaceContext, _, _) => _AisetChromePage(
        key: pageKey,
        builder: _chromeRoutePage,
      ),
      transitionBuilder: _buildRouteTransition,
    );
    _route = route;
    _pageKey = pageKey;
    _notified = false;
    // The push future is the ONE signal that covers every way a host route
    // leaves: the barrier tap, the system back gesture, the seam's own pop and an
    // imperative removal. This is the documented dialog recipe
    // (`await showDialog(...)`), minus the Material wrapper.
    navigator.push<void>(route).then((_) {
      if (!mounted) return;
      if (identical(_route, route)) {
        _route = null;
        _pageKey = null;
      }
      _notifyClosed();
    });
  }

  /// The widgets-overlay path: the SAME content as an `OverlayEntry` in the
  /// nearest theatre — [AisetOverlayHost]'s inside the editor — so a bare host
  /// gets §0 R1's bottom slide-out with no `Navigator` and no Material anywhere.
  void _mountEntry() {
    final OverlayState? overlay = Overlay.maybeOf(context);
    if (overlay == null) return; // the theatre went away mid-frame.
    _notified = false;
    _closing = false;
    final OverlayEntry entry = OverlayEntry(
      builder: (surfaceContext) => _AisetChromeOverlayLayer(
        request: widget.request,
        closing: _closing,
        cardBuilder: _chromeCard,
        onDismiss: _beginClose,
        onClosed: _finishClose,
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  /// The seam ran its own close (theatre path): play the transition out, then let
  /// [_finishClose] take the entry.
  ///
  /// A consequence r2b should expect, and the one a Material dialog has
  /// too: while the surface animates out the scrim is STILL up, so a second tap
  /// on the control that opened it hits the barrier and is absorbed for the rest
  /// of the transition. Nothing here is re-entrant and no surface survives
  /// the animation, because [_finishClose] always takes the entry.
  void _beginClose() {
    if (!mounted || _closing) return;
    setState(() => _closing = true);
    _entry?.markNeedsBuild();
  }

  void _finishClose() {
    final OverlayEntry? entry = _entry;
    if (entry == null) return;
    _removeEntry(entry);
    _closing = false;
    _notifyClosed();
  }

  /// The host path's close: pop the host route, so the host's own reverse
  /// transition runs and the push future reports the close exactly once. Popping
  /// is the SDK's own dialog recipe — a Material dialog's Close button does the
  /// same.
  void _dismissRoute() {
    // The SAVED navigator: this runs from a tap, where a
    // lookup would be legal, but one code path for both cases is the
    // one that cannot forget the rule.
    final NavigatorState? navigator = _navigator;
    if (_route == null || navigator == null || !navigator.mounted) return;
    if (navigator.canPop()) navigator.pop<void>();
  }

  void _notifyClosed() {
    if (_notified) return;
    _notified = true;
    widget.request.onClose?.call();
  }

  /// The content changed while the surface is mounted.
  ///
  /// DEFERRED to the end of the frame, and that is not an
  /// optimization: this runs from `didUpdateWidget`, i.e. inside
  /// the build phase, where marking a widget that is NOT a descendant of the
  /// element being built is exactly what the framework
  /// forbids — `OverlayEntry.markNeedsBuild` reaches the theatre's
  /// `_OverlayEntryWidget`, which sits in a DIFFERENT
  /// subtree (the entry is a child of the `Overlay`, not of
  /// this mount), so calling it here throws
  /// `setState() or markNeedsBuild() called during build`. The same is
  /// true of the route page's `setState`. A
  /// post-frame callback is the framework's own answer (it is what
  /// `OverlayEntry.remove` does with `_markDirty`), and it is the one-frame
  /// rule the mount already follows.
  void _scheduleRefresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.visible || !_floating) return;
      final OverlayEntry? entry = _entry;
      if (entry != null) {
        entry.markNeedsBuild();
        return;
      }
      _pageKey?.currentState?.refresh();
    });
  }

  void _tearDown() {
    _pending = false;
    _closing = false;
    final OverlayEntry? entry = _entry;
    if (entry != null) _removeEntry(entry);
    final Route<void>? route = _route;
    _pageKey = null;
    if (route != null) {
      _route = null;
      // An owner that hid the panel, or a mount leaving the tree, is NOT a
      // user close: swallow the route's completion.
      //
      // This also settles the RACE that LC-07 pins: a user dismissal whose
      // out-transition is still running, overtaken by the owner hiding
      // the panel on its own, reports NOTHING. The
      // contract is deliberate and the reason is the teardown,
      // not the count: `_tearDown` runs from `dispose`, so calling
      // owner code here would re-enter a parent that is
      // mid-unmount (its `setState` may land on a depose
      // node). A presentation is therefore reported at
      // most once and never from a teardown — and no
      // surface survives the race either way, because the entry/route
      // is taken here.
      _notified = true;
      // `Navigator.removeRoute` is the ONLY supported immediate removal (it
      // disposes the route) and `Route.dispose` is `@protected`, so the
      // SAVED state is used with no lookup at all. A `Navigator` that is
      // already gone needs nothing from here: `NavigatorState.dispose`
      // force-disposes every route entry it still holds
      // (navigator.dart:4114-4130).
      final NavigatorState? navigator = _navigator;
      if (navigator != null && navigator.mounted) {
        navigator.removeRoute<void>(route);
      }
    }
    _navigator = null;
  }

  /// `remove` then `dispose`, each exactly once: the SDK's own
  /// `_WrappingOverlayState.dispose` recipe (overlay.dart:963) plus the
  /// `_overlay == null` precondition of `OverlayEntry.dispose`
  /// (overlay.dart:276-281). Legal during deactivation, unlike `markNeedsBuild`
  /// (which asserts on a `defunct` element): `remove` only mutates the state's
  /// list and, mid-frame, defers its repaint mark to a post-frame callback.
  void _removeEntry(OverlayEntry entry) {
    _entry = null;
    entry
      ..remove()
      ..dispose();
  }

  /// The host route's page: the shared card inside the ROUTE's placement
  /// box.
  ///
  /// A route page IS the viewport, so `MediaQuery` is the right cover
  /// here (the theatre path measures its own box instead), and `Align`
  /// is the only legal placement: a `RawDialogRoute` page sits under
  /// `Semantics > DisplayFeatureSubScreen`, never a `Stack`, so a
  /// `Positioned` out of here would throw in `setupParentData`. An
  /// anchored menu therefore centers, which is what a Material dialog does.
  Widget _chromeRoutePage(BuildContext surfaceContext) {
    final _AisetChromeRequest request = widget.request;
    return _AisetChromePlace(
      box: MediaQuery.sizeOf(surfaceContext),
      isMenu: request.isMenu,
      anchorLocal: null,
      child: _chromeCard(surfaceContext),
    );
  }

  /// The floating content — the panel or menu surface — shared by both floating
  /// paths: §2's "the content widget is written once".
  Widget _chromeCard(BuildContext surfaceContext) {
    final _AisetChromeRequest request = widget.request;
    final VoidCallback dismiss = request.mode == AisetChromeMode.hostDialog
        ? _dismissRoute
        : _beginClose;
    return switch (request.kind) {
      _AisetChromeKind.panel => _AisetChromeSurface(
          keyName: request.keyName,
          titleText: request.titleText!,
          hintText: request.hintText,
          body: request.body,
          onClose: dismiss,
        ),
      _AisetChromeKind.menu => _AisetChromeSurface(
          keyName: request.keyName,
          titleText: null,
          hintText: null,
          menu: _AisetChromeMenu(
            keyName: request.keyName,
            items: request.items!,
            onSelect: (VoidCallback action) {
              dismiss();
              action();
            },
          ),
          onClose: null,
        ),
    };
  }

  Widget _buildRouteTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) {
    return _AisetChromeTransition(
      animation: animation,
      slide: !widget.request.isMenu,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final _AisetChromeRequest request = widget.request;
    if (!widget.visible) return const SizedBox.shrink();
    if (request.mode != AisetChromeMode.inline) {
      // The floating paths own a zero-size mount point: it must not take a line
      // of its own in the owner's Column.
      return const SizedBox(
        key: ValueKey<String>('chrome-mount'),
        width: 0,
        height: 0,
      );
    }
    switch (request.kind) {
      case _AisetChromeKind.panel:
        // §2 path 3, the byte-identical rule: the shipped scaffold verbatim,
        // with ZERO layout of the seam's own.
        return AisetEditorPanel(
          titleText: request.titleText!,
          hintText: request.hintText,
          visible: true,
          body: request.body!,
          onClose: request.onClose,
        );
      case _AisetChromeKind.menu:
        return _AisetChromeMenu(
          keyName: request.keyName,
          items: request.items!,
          onSelect: (VoidCallback action) {
            request.onClose?.call();
            action();
          },
        );
    }
  }
}

Color _chromeScrim(BuildContext context) =>
    AisetPaint.of(context).scheme.scrim.withValues(alpha: 0.45);

/// The laid-out rect of [key] in GLOBAL coordinates, or `null`. See
/// [AisetChrome.presentMenu] for why only a [GlobalKey] can resolve.
Rect? _globalRectOfKey(Key? key) {
  if (key is! GlobalKey) return null;
  final BuildContext? anchor = key.currentContext;
  final Object? render = anchor is Element ? anchor.renderObject : null;
  if (render is! RenderBox || !render.attached || !render.hasSize) return null;
  return render.localToGlobal(Offset.zero) & render.size;
}

// -- the two floating mountings --------------------------------------------------

/// The host path's page: the seam's content inside a full-cover placement
/// box, centered like a dialog.
///
/// It is a [StatefulWidget] reached through a [GlobalKey] because
/// `_ModalScopeState` caches the route page after the first `buildPage`
/// (`_page ??=`), so nothing else could re-read a changed request.
///
/// The host path does NOT anchor a menu: a route page covers the
/// whole viewport, so the seam's anchored placement has no box to
/// measure against there — and centering is exactly what a Material
/// dialog does. Anchoring belongs to the theatre
/// path ([_AisetChromeOverlayLayer]), which is the path the editor's
/// own toolbars are in.
class _AisetChromePage extends StatefulWidget {
  const _AisetChromePage({super.key, required this.builder});

  /// The page's content, built through a closure bound to the MOUNT state.
  ///
  /// The page holds no copy of the request: `_ModalScopeState` caches
  /// this page (`_page ??=`), so its own `widget` never changes again,
  /// while the mount's `widget.request` always is the current one. Reading
  /// through the closure is therefore the only way the page can see new
  /// content at all.
  final Widget Function(BuildContext surfaceContext) builder;

  @override
  State<_AisetChromePage> createState() => _AisetChromePageState();
}

class _AisetChromePageState extends State<_AisetChromePage> {
  /// Re-reads the mount's current request. Called from the mount's deferred
  /// refresh, never during a build.
  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// The widgets-overlay path's full-cover layer: the seam's own scrim plus the
/// animated card — the two things the host path gets from its route barrier and
/// route transition for free.
///
/// The layer drives its OWN in/out motion: it fades and slides in when the entry
/// is inserted, and out when the mount sets [closing]. Once closed it reports
/// through [onClosed] so the mount takes the entry — while the mount keeps the
/// authority to remove the entry WITHOUT waiting for this widget (the owner
/// hiding the panel, or the mount leaving the tree), which is what keeps a
/// floating panel from outliving its owner.
class _AisetChromeOverlayLayer extends StatefulWidget {
  const _AisetChromeOverlayLayer({
    required this.request,
    required this.closing,
    required this.cardBuilder,
    required this.onDismiss,
    required this.onClosed,
  });

  final _AisetChromeRequest request;
  final bool closing;
  final Widget Function(BuildContext surfaceContext) cardBuilder;
  final VoidCallback onDismiss;
  final VoidCallback onClosed;

  @override
  State<_AisetChromeOverlayLayer> createState() =>
      _AisetChromeOverlayLayerState();
}

class _AisetChromeOverlayLayerState extends State<_AisetChromeOverlayLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _kAisetChromeTransition,
    reverseDuration: _kAisetChromeTransition,
    value: 0,
  );
  // Typed as CurvedAnimation, not Animation<double>, because
  // `CurvedAnimation` owns the `dispose` the controller's listener
  // needs released (animations.dart:438).
  late final CurvedAnimation _drive =
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  /// Set only while the OUTWARD run is in progress, so the controller's
  /// initial 0 value never reads as a finished close.
  bool _reversing = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
    if (widget.closing) {
      // Mounted already closing (an entry rebuilt into a teardown): the mount is
      // about to take the entry, so no motion.
      _controller.value = 0;
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(_AisetChromeOverlayLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request.keyName != widget.request.keyName ||
        oldWidget.request.mode != widget.request.mode) {
      // A different surface in the same entry: no motion, and no teardown of the
      // entry either (the mount owns it).
      _reversing = false;
      _controller.value = 1;
      return;
    }
    if (!oldWidget.closing && widget.closing) {
      _reversing = true;
      _controller.reverse();
    } else if (oldWidget.closing && !widget.closing) {
      _reversing = false;
      _controller.forward();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (!_reversing || status != AnimationStatus.dismissed) return;
    _reversing = false;
    widget.onClosed();
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _drive.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _AisetChromeRequest request = widget.request;
    // The theatre's box: this layer is a NON-positioned entry
    // child, so the theatre lays it out tight to its own size, and
    // that size IS the editor's box. `MediaQuery`
    // would be wrong for an embedded editor (a fraction of the screen).
    // An un-laid-out theatre (impossible for a
    // mounted entry, but the null check costs nothing) degrades to
    // the viewport with no anchor.
    final Object? theatre =
        context.findAncestorRenderObjectOfType<RenderObject>();
    final RenderBox? cover = theatre is RenderBox &&
            theatre.attached &&
            theatre.hasSize
        ? theatre
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The scrim. `ModalBarrier` fills ITSELF
        // (`ConstrainedBox(BoxConstraints.expand)`), so it needs no `Positioned`,
        // and the card after it wins the hit test wherever they overlap.
        ModalBarrier(
            key: ValueKey<String>('chrome-scrim:${request.keyName}'),
            color: _chromeScrim(context),
            // `dismissible` defaults to true; the tap-outside
            // dismissal is what the host path gets from its route barrier.
            onDismiss: widget.onDismiss,
            // The same shipped `panelClose` resource the host route's barrier label
            // uses: no new ARB key (§14).
            semanticsLabel: chromeOf(context).panelClose),
        _AisetChromePlace(
          box: cover?.size ?? MediaQuery.sizeOf(context),
          isMenu: request.isMenu,
          anchorLocal: cover == null ? null : _anchorIn(request.anchor, cover),
          child: _AisetChromeTransition(
            animation: _drive,
            slide: !request.isMenu,
            child: Builder(builder: widget.cardBuilder),
          ),
        ),
      ],
    );
  }

  /// The anchor converted into the cover's space, or `null` when it names
  /// nothing, is gone, or has not laid out yet (§2's fallback placement).
  Offset? _anchorIn(Key? anchor, RenderBox cover) {
    final Rect? global = _globalRectOfKey(anchor);
    if (global == null) return null;
    return cover.globalToLocal(global.bottomLeft);
  }
}

/// Where a floating surface sits inside its cover box — one placement rule for
/// both floating paths: under the anchor when one resolves and the mounting
/// allows anchoring, otherwise the kind's default (a menu centered, a panel
/// bottom-anchored in the theatre).
///
/// [box] is the COVER the mounting really has: the theatre's own box for
/// the overlay path (an embedded editor is a fraction of the screen, so
/// `MediaQuery` would be wrong there) and the viewport for a host route page
/// (which the SDK sizes to the screen). [anchorLocal] is in that same space.
///
/// A [Positioned] may only be returned where the mounting put this widget
/// DIRECTLY inside a `Stack` — which is why the anchored branch is
/// gated by [anchorLocal] and the host route, whose page is
/// NOT a `Stack` child, always passes `null` (a Material dialog centers
/// anyway).
class _AisetChromePlace extends StatelessWidget {
  const _AisetChromePlace({
    required this.box,
    required this.isMenu,
    required this.anchorLocal,
    required this.child,
  });

  final Size box;
  final bool isMenu;
  final Offset? anchorLocal;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double inset = AisetPaint.of(context).spacing.edge;
    final double cap = isMenu ? _kAisetChromeMaxMenuWidth : _kAisetChromeMaxWidth;
    final double maxWidth = (box.width - 2 * inset).clamp(inset, cap);
    if (anchorLocal case final Offset anchor) {
      return Positioned(
        left: anchor.dx
            .clamp(inset, (box.width - maxWidth).clamp(inset, double.infinity)),
        top: anchor.dy
            .clamp(inset, (box.height - inset).clamp(inset, double.infinity)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: (box.height - anchor.dy - inset).clamp(inset, double.infinity),
          ),
          child: child,
        ),
      );
    }
    return Align(
      alignment: isMenu ? Alignment.center : Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.all(inset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: (box.height - 2 * inset).clamp(inset, double.infinity),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The show/hide motion of a floating surface: a fade everywhere, plus the
/// bottom slide §0 R1 asks for when the surface is a panel rather than a menu.
/// Used by the theatre layer (its own controller) and by the host route (the
/// route's animation), so both floating paths move the same way.
class _AisetChromeTransition extends StatelessWidget {
  const _AisetChromeTransition({
    required this.animation,
    required this.slide,
    required this.child,
  });

  final Animation<double> animation;
  final bool slide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Widget faded = FadeTransition(opacity: animation, child: child);
    if (!slide) return faded;
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero)
          .animate(animation),
      child: faded,
    );
  }
}

// -- the shared surface -------------------------------------------------------------

/// The chrome of a floating panel or menu: the ONE copy of the surface both
/// floating paths mount. (The inline panel is the shipped `AisetEditorPanel`
/// instead — §2 path 3 — and the inline menu is the same [_AisetChromeMenu] the
/// floating surface mounts.)
///
/// Its look is the shipped panel's — `pageBackground` fill, `border` outline, the
/// `sectionHeader`/`caption` text roles — plus a drop shadow, because a floating
/// thing has to read as floating. No `Material` widget and no elevation token:
/// those are the material-only parts this file must not import (see the library
/// doc).
class _AisetChromeSurface extends StatelessWidget {
  const _AisetChromeSurface({
    required this.keyName,
    required this.titleText,
    required this.hintText,
    required this.onClose,
    this.body,
    this.menu,
  });

  final String keyName;
  final String? titleText;
  final String? hintText;
  final Widget? body;
  final Widget? menu;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final AisetPaint paint = AisetPaint.of(context);
    return DecoratedBox(
      key: ValueKey<String>('chrome-panel:$keyName'),
      decoration: BoxDecoration(
        color: paint.pageBackground,
        border: Border.all(color: paint.border),
        borderRadius: BorderRadius.circular(paint.radii.button),
        boxShadow: [
          BoxShadow(
            color: paint.scheme.shadow.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.edge, vertical: paint.spacing.rowGap),
        child: SingleChildScrollView(
          key: const ValueKey<String>('chrome-scroll'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (titleText case final String title)
                Text(
                  title,
                  key: ValueKey<String>('chrome-title:$keyName'),
                  // A panel header is PRIMARY text of its panel (S4f).
                  style: paint.typography.sectionHeader
                      .merge(TextStyle(color: paint.primaryText)),
                ),
              if (hintText case final String hint)
                Padding(
                  padding: EdgeInsets.only(top: paint.spacing.micro),
                  child: Text(
                    hint,
                    key: ValueKey<String>('chrome-hint:$keyName'),
                    style: paint.typography.caption
                        .merge(TextStyle(color: paint.secondaryText)),
                  ),
                ),
              if (body case final Widget content)
                Padding(
                  padding: EdgeInsets.only(top: paint.spacing.rowGap),
                  child: KeyedSubtree(
                    key: ValueKey<String>('chrome-body:$keyName'),
                    child: content,
                  ),
                ),
              if (menu case final Widget list)
                Padding(
                  padding: EdgeInsets.only(top: paint.spacing.rowGap),
                  child: list,
                ),
              if (onClose case final VoidCallback close)
                Padding(
                  padding: EdgeInsets.only(top: paint.spacing.rowGap),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _AisetChromeAction(
                      keyName: 'chrome-close:$keyName',
                      label: chromeOf(context).panelClose,
                      onTap: close,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The menu list, mounted by the floating surface and by the inline fallback
/// alike: one implementation for both.
class _AisetChromeMenu extends StatelessWidget {
  const _AisetChromeMenu({
    required this.keyName,
    required this.items,
    required this.onSelect,
  });

  final String keyName;
  final List<AisetChromeMenuItem> items;
  final void Function(VoidCallback action) onSelect;

  @override
  Widget build(BuildContext context) {
    final AisetPaint paint = AisetPaint.of(context);
    return Column(
      key: ValueKey<String>('chrome-menu:$keyName'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int index = 0; index < items.length; index++)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : paint.spacing.chipGap),
            child: _AisetChromeAction(
              keyName: 'chrome-menu-item:$keyName:$index',
              label: items[index].label,
              hint: items[index].hint,
              // A disabled entry stays a disabled command (§D0).
              onTap: items[index].onTap == null
                  ? null
                  : () => onSelect(items[index].onTap!),
            ),
          ),
      ],
    );
  }
}

/// The seam's own labelled affordance.
///
/// A standalone library cannot import a private name, so the editor's
/// `_FlatButton`/`_TapArea`/`_FocusRing` are unreachable here — the same cost
/// `export_panel.dart`, `import_panel.dart` and `lkg_panel.dart` already pay for
/// the same stated reason. This one is deliberately smaller than `_FlatButton`: a
/// chrome entry needs no focus ring of its own (the framework's default `Focus`
/// visuals are the host's business) and no hover cursor, so it is `Semantics` + a
/// `GestureDetector` + the 44 px floor.
class _AisetChromeAction extends StatelessWidget {
  const _AisetChromeAction({
    required this.keyName,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final String keyName;
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AisetPaint paint = AisetPaint.of(context);
    final bool enabled = onTap != null;
    final Color color = enabled ? paint.primaryText : paint.disabledText;
    return Semantics(
      key: ValueKey<String>(keyName),
      button: true,
      enabled: enabled,
      label: hint ?? label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: _kAisetChromeMinTouchTarget,
            minHeight: _kAisetChromeMinTouchTarget,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: enabled ? paint.border : color),
              borderRadius: BorderRadius.circular(paint.radii.button),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.buttonGap,
                  vertical: paint.spacing.fieldVertical),
              child: Text(
                label,
                style: paint.typography.control.merge(TextStyle(color: color)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -- the theatre the library installs ---------------------------------------------

/// The transparent `Overlay` the library gives ITSELF so a bare host still gets
/// §2's floating presentations: `SPEC.md` §17 must not REQUIRE a host `Overlay`,
/// and amendment 16 forbids demanding a `MaterialApp`.
///
/// `ensureHostBasics` wraps its child in exactly one of these, INSIDE the
/// conditional injections (direction, media metrics, fallback theme, chrome
/// scope) so an installed surface inherits the same ancestors the tree body does,
/// and OUTSIDE `_formColumn` so the centered, width-capped form is a DESCENDANT of
/// the theatre rather than its sibling. §2's geometry claim, verified against the
/// SDK, measured in a throwaway probe, and re-checked by this round's suites
/// (`ui01_breakpoint_test`, `editor_row_alignment_test`,
/// `editor_row_layout_ui2_test`, the ui-1 contract/reserve grids):
///
///  * `alwaysSizeToContent: true` makes the theatre lay its
///    size-determining entry out with the INCOMING constraints and take that
///    child's own size — a genuine pass-through. Measured:
///    `Center → Overlay → Text` keeps the same loose incoming constraints and the
///    same 28×14 shrink-wrap as the bare `Text`. WITHOUT the flag the theatre
///    answers `size = constraints.biggest` and hands its children a TIGHT box,
///    which converts a loose constraint into a tight one and could re-flow a
///    shrink-wrapping host;
///  * the UNBOUNDED-height case — a host that scrolls the editor inside its own
///    page scroller, `aiset_editor.dart`'s fallback arm — is the other half of the
///    same rule: with `alwaysSizeToContent` the theatre MUST have an entry that may
///    size it, and the content entry sets `canSizeOverlay: true`. That is the
///    SDK's own `Overlay.wrap` recipe (`_WrappingOverlayState`,
///    overlay.dart:947-968) restated so the entry can be disposed;
///  * a `Column`'s `mainAxisSize.max` child still receives the incoming tight
///    height through the entry chain, so the editor's `Expanded` tree keeps a
///    bounded parent. `Stack` + `Positioned.fill` alone would NOT give that (a
///    `Stack` loosens its non-positioned children), which is why the host is a bare
///    `Overlay` and not a hand-rolled `Stack`;
///  * the seam's float entries are non-positioned, so they are laid out with
///    `BoxConstraints.tight(theatre size)` — a full cover of the editor's box —
///    painted after the content entry and hit-tested top-down;
///  * the theatre sits at the depth of the child the conditional injections already
///    wrapped, so every ancestor relation the tree relies on (`Localizations`,
///    `Directionality`, `MediaQuery`, `Theme`, `DefaultTextStyle`, the row-grid
///    scope) is preserved, and it exposes no baseline of its own (the entry chain
///    `RenderProxyBoxWithHitTestBehavior`→`RenderProxyBox` answers `null`), so a
///    centering `Flex` that measures a baseline sees exactly what it saw before.
///
/// The host is a transparent BACKGROUND layer: the content entry is the tree, the
/// seam's entries float over it. It is deliberately NOT a `Navigator` — no route
/// stack and no back-button semantics appear for a bare host, which is §2's
/// widgets-overlay path by construction.
class AisetOverlayHost extends StatefulWidget {
  /// The theatre around [child].
  const AisetOverlayHost({super.key, required this.child});

  /// The subtree the theatre sits behind.
  final Widget child;

  @override
  State<AisetOverlayHost> createState() => _AisetOverlayHostState();
}

class _AisetOverlayHostState extends State<AisetOverlayHost> {
  /// The content entry: the host's own child, as the bottom layer and the
  /// theatre's size-determining child.
  late final OverlayEntry _content = OverlayEntry(
    canSizeOverlay: true,
    builder: (BuildContext context) => widget.child,
  );

  @override
  void didUpdateWidget(AisetOverlayHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    // `initialEntries` is read once by `OverlayState.initState`, so a rebuilt
    // child needs the entry's own rebuild — exactly what the SDK's
    // `_WrappingOverlayState.didUpdateWidget` does. Legal in `didUpdateWidget`:
    // the owner is mid-`buildScope`, where the tree is not locked.
    _content.markNeedsBuild();
  }

  @override
  void dispose() {
    _content
      ..remove()
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(
      alwaysSizeToContent: true,
      initialEntries: <OverlayEntry>[_content],
    );
  }
}
