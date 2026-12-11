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
///  * `chrome-menu:<keyName>` the menu list,
///  * `chrome-menu-item:<keyName>:<index>` a menu row's POSITIONAL key, on the
///    `KeyedSubtree` that owns the row's laid-out box (what `tester.getRect`
///    and the tap hit test measure),
///  * `chrome-menu-item:<keyName>:name:<item.keyName>` the SAME row's STABLE
///    value key, on the row's `Semantics` node, so a consumer addresses its OWN
///    command and a menu reorder cannot silently repoint it
///    (finding UIR2B-F1). Both keys are present on every row.
///
/// The two keys are SPLIT the way the shipped `_FlatButton`/
/// `_ToolbarButton` splits its own pair (`editor_toolbar.dart:866-885`): the
/// laid-out anchor on the `KeyedSubtree`, the stable VALUE key on the
/// `Semantics`. That placement is load-bearing, not
/// cosmetic: a delivered consumer reads the row's semantics through
/// `tester.widget<Semantics>(<the entry finder>)`, so the stable key has to be
/// the `Semantics` node for a name-addressed row to still answer
/// as a control.
///
/// A route the seam pushes is named `aiset-chrome:<keyName>` in its
/// [RouteSettings], so a host that inspects its own route stack sees what pushed
/// it.
///
/// ## Keyboard operability (`SPEC.md` §20: "usable with mouse, keyboard and touch")
///
/// Before `ui-r2b-c1` this file contained NO [Focus] widget at all, so every
/// chrome control was pointer-only: `Tab` never entered an open menu,
/// `Enter` on the focused `Tools…` button closed it instead of running a command,
/// and `Escape` dismissed nothing. That was a §20 regression against
/// the retired inline `_FlatButton` entries. Each control now mirrors the
/// shipped `editor_toolbar.dart` idiom (which itself mirrors
/// `editor_rows.dart`'s `_FlatButton`/`_TapArea`):
///
///  * every [_AisetChromeAction] owns a [Focus] node with
///    `canRequestFocus: enabled` — a disabled entry stays a disabled command and
///    is NOT a tab stop — and activates on `Enter`/`NumpadEnter`/`Space` through
///    [_activateOnChromeKey], returning `handled` so `Space` cannot scroll the
///    panel body and a framework `ActivateIntent` cannot fire it twice;
///  * a focused control switches its 1 px `paint.border` outline to the 2 px
///    `paint.accent` ring the row controls use. The framework paints nothing
///    for a bare [Focus], so an explicit indicator is required — an older comment
///    here claimed otherwise and was wrong. The ring moves no measured pixel: a
///    `DecoratedBox` is a `RenderProxyBox` that lays its child out with the
///    INCOMING constraints, so the border width is paint-only, which is the
///    same flip the shipped toolbar already makes on its primary command
///    (`editor_toolbar.dart`, whose 2 px ring coexists with the pinned/reserve
///    grids). The wrapper this step adds — `KeyedSubtree` plus a `Focus`
///    whose own semantics node is a proxy box — likewise owns no
///    layout;
///  * the floating surface is a [FocusScope] (a plain,
///    FOCUSABLE one: a scope with `canRequestFocus: false` was measured to
///    refuse its OWN descendants' focus, so the wall has to be the scope's
///    identity and not a refusal), and a menu autofocuses its first
///    ENABLED row while a panel autofocuses its own close affordance. `Enter`
///    on `Tools…` therefore lands the user IN the menu. Because that scope is
///    the nearest one, traversal cannot leave the surface: a keyboard user
///    cannot walk into the content behind the scrim;
///  * `Escape` dismisses the presentation through the scope's own
///    [Focus.onKeyEvent], and focus then returns to the control that held the
///    keyboard when the surface mounted, so a keyboard user does not lose
///    their place (see [_AisetChromeMountState]).
///
/// Because `Escape` is read INSIDE the surface, it dismisses exactly when
/// the surface holds the keyboard. A menu whose entries are ALL disabled takes
/// no focus (nothing is activatable), and `Escape` is then the host's
/// key, not the seam's; that is the honest boundary of this step and
/// it is recorded as finding UIR2B-C1-F1 rather than hidden.
///
/// The inline path owns NO keys of its own: it renders the shipped
/// `AisetEditorPanel` verbatim, so its output stays byte-identical to today's
/// 4d panels and a later r3/r4 migration cannot move a bare host's pixels (§2,
/// path 3).
library;

import 'package:flutter/services.dart'
    show KeyEvent, KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'aiset_editor.dart' show AisetEditorPanel;
import 'aiset_host_basics.dart' show chromeOf;
import 'chrome_tooltip.dart' show AisetChromeTip;
import 'theme_resolve.dart' show AisetPaint;

// -- the seam's own constants ------------------------------------------------

/// The keyboard activation of a chrome control: `Enter`, numpad `Enter` and
/// `Space` fire the same callback a tap fires.
///
/// A private restatement of `editor_rows.dart`'s `_activateOnKey` — a standalone
/// library cannot import a private name, the same cost
/// [_kAisetChromeMinTouchTarget] pays — because a chrome control has to answer
/// the keyboard the way every shipped row control already does.
///
/// Only a `KeyDownEvent` activates: the framework delivers an auto-repeat as
/// a separate `KeyRepeatEvent`, and this is what keeps a HELD `Escape` or a held
/// `Space` from popping a host route twice.
///
/// Returning [KeyEventResult.handled] is load-bearing, not tidiness: it stops
/// the event before the ambient `Shortcuts`, so a `Space` keyDown can
/// neither scroll the panel's own `SingleChildScrollView` nor be fired a second
/// time by a framework `Action<ActivateIntent>` on the same node.
/// Anything else is [KeyEventResult.ignored], so traversal keeps working.
KeyEventResult _activateOnChromeKey(
  FocusNode node,
  KeyEvent event,
  VoidCallback? onTap,
) {
  if (onTap == null) return KeyEventResult.ignored;
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  final LogicalKeyboardKey key = event.logicalKey;
  if (key != LogicalKeyboardKey.enter &&
      key != LogicalKeyboardKey.numpadEnter &&
      key != LogicalKeyboardKey.space) {
    return KeyEventResult.ignored;
  }
  onTap();
  return KeyEventResult.handled;
}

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

/// The width of the seam's focus indicator: the SAME 2 px of
/// `paint.accent` every row control uses (`editor_rows.dart`'s private
/// `_kAisetFocusRingWidth`, restated here for the same reason as
/// [_kAisetChromeMinTouchTarget]). Not a new token: the shipped hairline
/// (`radii.borderWidth`) is far too quiet for a focus indicator, and the
/// emphasis width is already the one the primary toolbar command draws at.
const double _kAisetChromeFocusRingWidth = 2.0;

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

  /// The consumer's own name for this entry. It is the stable suffix of the
  /// row's `chrome-menu-item:<menu>:name:` value key, so a test or a host
  /// addresses its command by name and a menu reorder cannot silently
  /// repoint it. The row ALSO keeps the positional
  /// `chrome-menu-item:<menu>:<index>` key on its laid-out box (see the
  /// library doc's key table).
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
  ///
  /// Wrapped in [_AisetChromeScope], which is what makes the surface
  /// the keyboard's: the scope is the nearest one, so traversal cannot
  /// walk into the content behind the scrim, and `Escape` is read
  /// here because this is the only place that knows both the
  /// dismissal and the mode.
  Widget _chromeCard(BuildContext surfaceContext) {
    final _AisetChromeRequest request = widget.request;
    final VoidCallback dismiss = request.mode == AisetChromeMode.hostDialog
        ? _dismissRoute
        : _beginClose;
    final Widget surface = switch (request.kind) {
      _AisetChromeKind.panel => _AisetChromeSurface(
          keyName: request.keyName,
          titleText: request.titleText!,
          hintText: request.hintText,
          body: request.body,
          onClose: dismiss,
          takesKeyboard: true,
        ),
      _AisetChromeKind.menu => _AisetChromeSurface(
          keyName: request.keyName,
          titleText: null,
          hintText: null,
          menu: _AisetChromeMenu(
            keyName: request.keyName,
            items: request.items!,
            takesKeyboard: true,
            onSelect: (VoidCallback action) {
              dismiss();
              action();
            },
          ),
          onClose: null,
        ),
    };
    return _AisetChromeScope(
      debugLabel: 'aiset-chrome:${request.keyName}',
      onEscape: dismiss,
      child: surface,
    );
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

/// The keyboard wall of ONE floating presentation, wrapped around the surface
/// by [_AisetChromeMountState._chromeCard].
///
/// Three jobs, and the reason each is here:
///
///  * CONFINEMENT (§20 modality, `ui-r2b-c1` STEP 6): a [FocusScope] bounds
///    traversal, so `Tab` cycles the surface's own rows and cannot walk
///    into the content behind the scrim. The task listed this as an optional
///    stretch; it turned out to be the mechanism STEP 2 needs anyway — without
///    a scope of its own, the surface's rows are autofocused into the
///    enclosing VIEW/route scope, where a delivered traversal case (search
///    §AF-03) walks that same list and would gain a stop every time a
///    menu is open.
///  * The keyboard claim: a surface that takes the keyboard must have a
///    scope to take it INTO, and this is where the returned focus is
///    handed back (see [dispose]).
///  * `Escape`: keys travel from the FOCUSED node up through its ancestors,
///    so a handler can only see `Escape` while the surface holds the keyboard
///    — which is exactly what [_AisetChromeMenu]'s first ENABLED row and
///    [_AisetChromeSurface]'s close affordance make happen.
///
/// It is a NON-STOP wrapper: `skipTraversal: true`, because the wall owns no
/// box of its own and must not become a tab stop.
///
/// It deliberately does NOT set `canRequestFocus: false`. Measured in a probe:
/// `FocusNode.canRequestFocus` conjoins every ancestor's
/// `descendantsAreFocusable`, so a refusing scope makes its OWN rows
/// unreachable and its key handler never runs. The wall is the scope's
/// IDENTITY, not a refusal.
class _AisetChromeScope extends StatefulWidget {
  const _AisetChromeScope({
    required this.debugLabel,
    required this.onEscape,
    required this.child,
  });

  final String debugLabel;
  final VoidCallback onEscape;
  final Widget child;

  @override
  State<_AisetChromeScope> createState() => _AisetChromeScopeState();
}

class _AisetChromeScopeState extends State<_AisetChromeScope> {
  /// The surface's own scope node, OWNED and disposed here: a [FocusScope]
  /// does not dispose a node it was handed, and the theatre entry that hosts
  /// this widget can be taken a frame before anything else
  /// notices.
  late final FocusScopeNode _node =
      FocusScopeNode(debugLabel: widget.debugLabel);

  /// The keyboard owner this surface took the keyboard FROM, restored
  /// when the surface leaves (§20: "usable with keyboard" is worth
  /// nothing if every dismissal drops the user back at the root of the tree).
  ///
  /// Read in [initState], which the build phase runs BEFORE the framework
  /// applies any pending autofocus: `FocusScopeNode.autofocus` queues onto
  /// `FocusManager._pendingAutofocuses` and the persistent frame callback
  /// drains it after the frame. So at this moment the primary focus is still
  /// the control that opened the surface, and the restore is exact.
  FocusNode? _returnFocus;

  @override
  void initState() {
    super.initState();
    _returnFocus = FocusManager.instance.primaryFocus;
  }

  @override
  void didUpdateWidget(_AisetChromeScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.debugLabel != widget.debugLabel) {
      _node.debugLabel = widget.debugLabel;
    }
  }

  @override
  void dispose() {
    _restoreFocus();
    _node.dispose();
    super.dispose();
  }

  /// Handing the keyboard back.
  ///
  /// Both guards are load-bearing. `canRequestFocus` is the public
  /// liveness test — [FocusNode.parent] survives `FocusNode.dispose`,
  /// so it would not catch a control whose widget went away (a plain
  /// host-dialog close rebuilds the toolbar, and a node disposed in that
  /// rebuild must simply not be focused). And `requestFocus`
  /// is deferred to a post-frame callback because this runs from
  /// [dispose], where the framework has already marked the element `defunct`
  /// while `State.mounted` is still true — the trap recorded for this file.
  void _restoreFocus() {
    final FocusNode? captured = _returnFocus;
    _returnFocus = null;
    if (captured == null) return;
    final FocusNode target = captured;
    if (!_live(target)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Re-checked: a host can dispose the control while the surface's
      // out-transition is still running.
      if (_live(target)) target.requestFocus();
    });
  }

  /// Whether [node] may be focused: it is still in the focus tree
  /// ([FocusNode.parent] is nulled by `detach`, which `dispose` calls, and a
  /// probe measured exactly that for a node whose entry was taken) and
  /// it still accepts focus. A keyboard owner that a rebuild removed
  /// — a disabled control, or the whole tree going away with a
  /// surface open — is simply left alone.
  static bool _live(FocusNode? node) =>
      node != null && node.parent != null && node.canRequestFocus;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      node: _node,
      skipTraversal: true,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        // KeyDown/KeyRepeat only, and `handled`: a held `Escape` must not pop
        // a host route once per auto-repeat, and stopping the key here is what
        // keeps a host shell's own `DismissIntent` binding from dismissing the
        // SAME surface a second time in one press.
        if ((event is! KeyDownEvent && event is! KeyRepeatEvent) ||
            event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        widget.onEscape();
        return KeyEventResult.handled;
      },
      child: widget.child,
    );
  }
}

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
    this.takesKeyboard = false,
  });

  final String keyName;
  final String? titleText;
  final String? hintText;
  final Widget? body;
  final Widget? menu;
  final VoidCallback? onClose;

  /// Whether the close affordance claims the keyboard on mount: set only by
  /// the FLOATING paths, which own a modal surface and therefore need
  /// something inside [_AisetChromeScope] to hold the keyboard so `Escape` is
  /// readable there. The inline fallback renders the shipped `AisetEditorPanel`
  /// verbatim (§2 path 3) and must not steal the host's focus.
  final bool takesKeyboard;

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
                      // A floating panel IS a modal surface: the platform
                      // dialog it stands in for takes the keyboard too, so
                      // `Escape` has something inside the scope to be read by.
                      autofocus: takesKeyboard,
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

/// The menu list, mounted by the floating surface and by the inline
/// fallback alike: one implementation for both.
///
/// [takesKeyboard] is what makes a floating menu claim the keyboard:
/// only its FIRST ENABLED row is autofocused, so `Enter` on `Tools…`
/// lands the user on a row they can actually fire, and a
/// list whose entries are all disabled takes nothing (it has no
/// command to offer). The inline fallback passes `false`: it is in-flow
/// content, and stealing focus from the host's own field would be a
/// defect, not a feature.
class _AisetChromeMenu extends StatelessWidget {
  const _AisetChromeMenu({
    required this.keyName,
    required this.items,
    required this.onSelect,
    this.takesKeyboard = false,
  });

  final String keyName;
  final List<AisetChromeMenuItem> items;
  final void Function(VoidCallback action) onSelect;
  final bool takesKeyboard;

  /// The index of the row that claims the keyboard, or `-1`.
  int get _firstEnabled {
    if (!takesKeyboard) return -1;
    for (int index = 0; index < items.length; index++) {
      if (items[index].onTap != null) return index;
    }
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    final AisetPaint paint = AisetPaint.of(context);
    final int focused = _firstEnabled;
    return Column(
      key: ValueKey<String>('chrome-menu:$keyName'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int index = 0; index < items.length; index++)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : paint.spacing.chipGap),
            child: _AisetChromeAction(
              // The stable VALUE key rides the `Semantics` node and the
              // positional key the laid-out `KeyedSubtree`, the
              // same split `_FlatButton` uses: a consumer that knows
              // its own command addresses it by NAME and cannot be
              // silently repointed by a §7 reorder (UIR2B-F1),
              // while every delivered address of
              // `chrome-menu-item:<menu>:<index>` keeps working.
              keyName: 'chrome-menu-item:$keyName:name:${items[index].keyName}',
              boxKey: ValueKey<String>('chrome-menu-item:$keyName:$index'),
              label: items[index].label,
              hint: items[index].hint,
              autofocus: index == focused,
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

/// The seam's own labelled affordance: a real keyboard control.
///
/// A standalone library cannot import a private name, so the editor's
/// `_FlatButton`/`_TapArea`/`_FocusRing` are unreachable here — the same cost
/// `export_panel.dart`, `import_panel.dart` and `lkg_panel.dart` already pay for
/// the same stated reason. That is why this widget RESTATES the shipped
/// idiom rather than reusing it: a `Focus` with `canRequestFocus: enabled`,
/// `onFocusChange` driving the ring, `onKeyEvent` running
/// [_activateOnChromeKey], and the same 2 px `paint.accent` indicator the
/// row controls use. It was a `StatelessWidget` until `ui-r2b-c1` because it held
/// no focus state at all — the ring needs a rebuild on focus
/// change, so it is now a `StatefulWidget` exactly like `_FlatButton`.
///
/// `Focusable` is NOT the widgets-layer alternative here: the
/// only such widget in the pinned SDK is `FocusableActionDetector`, which
/// answers mouse ENTER/EXIT and activation through Actions/Shortcuts. It would
/// therefore depend on an ambient `Shortcuts` map the library may not assume
/// (`SPEC.md` amendment 16 lets a host render this tree with a bare
/// `pumpWidget`, and a bare tree installs NO bindings — a
/// probe confirmed a raw `Tab` key event does nothing there). A
/// `Focus.onKeyEvent` handler works in every host shape, which is precisely why
/// every shipped control in this package uses it.
class _AisetChromeAction extends StatefulWidget {
  const _AisetChromeAction({
    required this.keyName,
    required this.label,
    required this.onTap,
    this.hint,
    this.boxKey,
    this.autofocus = false,
  });

  /// The stable VALUE key, carried by the `Semantics` node — where
  /// a consumer reads the row's label/enabled state and where
  /// `tester.widget<Semantics>` lands.
  final String keyName;

  /// The optional key on the row's LAID-OUT box (a `KeyedSubtree`
  /// above the `Semantics`): the positional
  /// `chrome-menu-item:<menu>:<index>` address, which the shipped
  /// `_FlatButton`/`_ToolbarButton` pair keeps SEPARATE from [keyName] for
  /// exactly the same reason (finding UIR2B-F1).
  final Key? boxKey;

  final String label;
  final String? hint;
  final VoidCallback? onTap;

  /// Whether this control takes the keyboard when it mounts: set
  /// for the FIRST ENABLED row of a floating menu, and for the close
  /// affordance of a floating panel. Never for the inline fallback, whose
  /// list is in-flow content and must not steal the host's focus.
  final bool autofocus;

  @override
  State<_AisetChromeAction> createState() => _AisetChromeActionState();
}

class _AisetChromeActionState extends State<_AisetChromeAction> {
  /// The control's OWN node, as `_FlatButton`/`_ToolbarButton` own one: the
  /// ring follows it and it is disposed with the control.
  late final FocusNode _focusNode;

  /// Whether [_focusNode] (or a descendant) holds the focus right now — the only
  /// thing that makes the ring get painted.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: widget.keyName);
  }

  @override
  void didUpdateWidget(_AisetChromeAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyName != widget.keyName) {
      _focusNode.debugLabel = widget.keyName;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AisetPaint paint = AisetPaint.of(context);
    final VoidCallback? onTap = widget.onTap;
    final bool enabled = onTap != null;
    // A command with no callback is never a focus candidate, so it never
    // reaches the ring branch — the shipped rule
    // (`editor_toolbar.dart`, which defers to `editor_rows.dart`).
    final bool ringShown = enabled && _focused;
    final Color color = enabled ? paint.primaryText : paint.disabledText;
    final Color outline =
        ringShown ? paint.accent : (enabled ? paint.border : color);
    // §40's help presentation, the same rule the shipped
    // `_FlatButton`/`_ToolbarButton` apply: the bubble's text is
    // the ONE expression the `Semantics` node below publishes
    // (`hint ?? label`), so a menu row's tooltip and its
    // accessible name are the same resource by construction. The
    // wrapper sits OUTSIDE the shipped tree and owns no box, which
    // is what keeps the seam's pinned 44 px floor and the
    // `chrome-menu-item` rect grid untouched.
    return AisetChromeTip.attach(
      context,
      tip: widget.hint ?? widget.label,
      debugName: widget.keyName,
      child: Focus(
      focusNode: _focusNode,
      canRequestFocus: enabled,
      autofocus: widget.autofocus,
      onFocusChange: (bool hasFocus) {
        if (!mounted) return;
        // The focus change is only a paint change: a rebuild must not
        // fire a callback the user did not ask for.
        setState(() => _focused = hasFocus);
      },
      onKeyEvent: (FocusNode node, KeyEvent event) =>
          _activateOnChromeKey(node, event, onTap),
      child: KeyedSubtree(
        key: widget.boxKey,
        child: Semantics(
          key: ValueKey<String>(widget.keyName),
          button: true,
          enabled: enabled,
          label: widget.hint ?? widget.label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: _kAisetChromeMinTouchTarget,
                minHeight: _kAisetChromeMinTouchTarget,
              ),
              // The ring never resizes the box: `RenderDecoratedBox` is a
              // `RenderProxyBox` that lays its child out with the INCOMING
              // constraints, so the border width is a paint-only property and
              // the 44 px floor the grids pin is untouched.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: outline,
                    width: ringShown ? _kAisetChromeFocusRingWidth : 1.0,
                  ),
                  borderRadius: BorderRadius.circular(paint.radii.button),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: paint.spacing.buttonGap,
                      vertical: paint.spacing.fieldVertical),
                  child: Text(
                    widget.label,
                    style:
                        paint.typography.control.merge(TextStyle(color: color)),
                  ),
                ),
              ),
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
