/// The chrome help bubble (`proposal_ui_update1.md` §5 + §2, round ui-r2c):
/// the PRESENTATION half of `SPEC.md` §40 — "Every interactive control MUST
/// expose a localized platform tooltip on long press and hover and publish
/// its hint to accessibility", acceptance ID `LOC-02`.
///
/// ## Why this file exists
///
/// Since amendment 40 every interactive control of this library carries a
/// localized hint and publishes it as its `Semantics` label, and §40 has
/// always carried a second, unmet clause: the same hint must ALSO reach the
/// user as a tooltip on long press (touch) and on hover (pointer). Until now
/// the library rendered no tooltip anywhere, and both `editor_toolbar.dart`
/// and `editor_rows.dart` admitted it in a `TODO(l10n-hints)`. The blocker was
/// never wording, it was machinery: a tooltip has to float, and a floating
/// surface needs a theatre the library may own (§2). That theatre has existed
/// since ui-r2a — `AisetOverlayHost`, installed innermost by
/// `ensureHostBasics` — so the deferred HLP-02 tooltip slice ships here.
///
/// ## Mechanism, and why it is not the SDK's own tooltip
///
/// [AisetChromeTip.attach] wraps the control's existing subtree in a
/// hover/long-press trigger and, when the trigger fires, inserts an
/// [OverlayEntry] into the nearest reachable [OverlayState]. It is
/// deliberately NOT the widgets-level `RawTooltip`, for one measured reason
/// (checked by this round's probe before the design was fixed): `RawTooltip`'s
/// overlay child adds a semantics node even when the bubble's text is
/// excluded — the tree census went 4 → 5 while its bubble was open and back to
/// 4 when it closed. This round's acceptance is stronger than "no duplicate
/// label": the semantics tree of a control must be UNCHANGED with the
/// bubble open. So the mechanism owns its own insertion and adds nothing the
/// tree was not asked to add.
///
/// ## The three properties §40/LOC-02 demands, true BY CONSTRUCTION
///
///  1. TEXT IDENTITY. The bubble shows the SAME string the control already
///     publishes to semantics: [attach] takes ONE `tip` argument and every
///     caller passes the very `hint` expression its `Semantics` label uses,
///     so "tooltip text == accessible hint" cannot drift without changing one
///     expression. A null or empty tip mounts NO trigger and NO layer at all —
///     never an empty bubble, never a placeholder.
///  2. NO GEOMETRY MOVEMENT. An [OverlayEntry] in a theatre is laid out
///     against the theatre's box, not the owner's parent, so opening a bubble
///     changes no rect in the tree. `_kAisetChromeReserveRungs` in
///     `aiset_editor.dart` is untouched by this round and must stay untouched: a
///     rung that moved would mean the bubble had taken layout space.
///  3. NO DOUBLE ANNOUNCEMENT. The trigger's `GestureDetector` carries
///     `excludeFromSemantics: true` — its default is false, and a detector that
///     gains a long-press recognizer writes `onLongPress` into its
///     `RenderSemanticsGestureHandler`, which would surface as a
///     `SemanticsAction.longPress` on a node the control did not have — and the
///     bubble is wrapped in `ExcludeSemantics`. The hint reaches a screen
///     reader exactly once, through the control's own pre-existing
///     `Semantics(label:)`.
///
/// ## Honest degradation (the bare-render contract, `SPEC.md` §17)
///
/// §17 forbids requiring Material or a host `Overlay`, and a shipped test pumps
/// the editor with nothing around it. The bubble therefore asks the tree for a
/// theatre through the same public probe §2's mode selection uses —
/// `Overlay.maybeOf` — and when the answer is null it installs NOTHING: no
/// trigger, no timer, no recognizer. That is the chosen reading of "no overlay
/// reachable", and it is honest in the direction that matters: a bare host
/// loses the floating presentation and keeps the accessibility hint, which is
/// the half §40 ranks as the accessible contract ("disabled state,
/// errors and progress remain perceivable without the hint"). It never loses
/// the resource and it never throws.
///
/// ## Gestures: what the added recognizer may and may not do
///
/// The trigger adds a long-press recognizer only, placed OUTSIDE the control's
/// own `GestureDetector`, and it takes no space in the arena a tap needs.
/// Measured, and pinned by this round's suite:
///
///  * a quick tap is won by the control's own tap recognizer — `onTap` fires
///    exactly once and no bubble appears;
///  * a press that turns into a drag is CANCELLED (`onLongPressCancel`), so the
///    scrollable keeps the arena and no bubble fights the scroll;
///  * a pointer that leaves the control, a scroll of the host viewport, a
///    second control's tip, any other pointer-down, and `Escape` all dismiss
///    it. Dismissal is never a command: the trigger calls no owner callback,
///    so closing help cannot stage an operation.
///
/// ## Nesting: one bubble per pointer
///
/// Several shipped controls wrap one another — a row action's `_TapArea`
/// contains a `_ChipBox`, and a chip inside a tappable row carries a
/// label of its own. Both would otherwise pop a bubble for one pointer.
/// [attach] therefore reads [_AisetTipScope], an ancestor marker owned by
/// the outer trigger, and the INNER wrapper declines. The rule keeps the OUTER
/// hint, which is the one the library publishes as the control's accessible
/// name.
///
/// ## Placement
///
/// The bubble is anchored to the control's box IN THE THEATRE's coordinate
/// space and placed by [_AisetTipPlacement]: below the control when it
/// fits there, above when it does not, clamped into the theatre minus
/// `spacing.edge` on every axis. The theatre, not the viewport, is the right
/// container because an embedded editor is a fraction of the screen — the same
/// correction §2's placement layer makes. The horizontal clamp plus the
/// bubble's own relative width cap is what makes "never overflows the screen
/// at any width or text scalar" a property rather than a hope.
///
/// THREE FACTS about that anchor, all bought as one defect
/// (`proposal_ui_update1.md` §15, ui-6/D1) and all pinned by
/// `editor_chrome_tooltip_test.dart` HLP-16:
///
///  * THE STAGE IS THE [OverlayState]'S OWN BOX. The theatre box is read
///    from `overlay.context`, never from the `OverlayEntry.builder`'s own
///    `BuildContext`. That context is NOT geometry-less — see
///    [_laidOutBox] for the measured mechanism, which corrects this file's
///    first (wrong) explanation of itself — it resolves to the
///    entry's own `LayoutBuilder` box, which is not laid out during the very
///    pass that invokes the builder, so the read is rejected and the
///    anchor is lost. Lost on EVERY hover, which is why the bubble fell
///    back to the theatre's top-left corner for every control in
///    the editor.
///  * THE STAGE'S ORIGIN IS NOT THE WINDOW'S. Because the anchor is a
///    GLOBAL-to-STAGE conversion (`_anchorRect`), the placement is stated in
///    the theatre's own coordinate space and a host that offsets
///    the editor — an embedded panel, a padded shell — moves the stage
///    without moving the law. Pinned by HLP-16h on an inset stage; the
///    other HLP-16 cases pump a theatre at `Offset.zero` and assert that
///    as a visible precondition, because on an origin stage the conversion is
///    a no-op and cannot be the evidence that it works.
///  * NO ANCHOR, NO BUBBLE. When the control is gone there is
///    nothing to place help against, and this mechanism paints
///    nothing rather than defaulting to the top edge. That default was
///    the second half of the report ("elements already in the top-left
///    corner become unusable"): help parked on a control it does not
///    describe hides that control. Dropping the bubble costs
///    the transient surface only — the hint stays the control's own
///    `Semantics` label, which is the half §40 ranks as the
///    accessible contract.
///
/// ## Visibility: private by LOCATION
///
/// A standalone library with PUBLIC names, deliberately absent from
/// `lib/aiset_flutter.dart`, exactly like its two neighbours
/// `chrome_presentation.dart` and `aiset_host_basics.dart`: the barrel is the
/// public-API gate and a host composes the public widgets rather than calling
/// the plumbing. `test/` reaches it through
/// `package:aiset_flutter/src/widgets/chrome_tooltip.dart`.
///
/// ## This file imports no `package:flutter/material.dart`, ON PURPOSE
///
/// Same rule as `chrome_presentation.dart`: the aggregate is itself
/// `@Deprecated` in the pinned SDK, so importing it would be the round's
/// forbidden 27th `deprecated_member_use`. Everything used here —
/// `MouseRegion`, `GestureDetector`, `Overlay`, `OverlayEntry`,
/// `CustomSingleChildLayout`, `SingleChildLayoutDelegate`, `ExcludeSemantics`,
/// `SelectionContainer`, `FocusManager` — is widgets-level.
library;

import 'dart:async' show Timer;

import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerDownEvent,
        PointerEnterEvent,
        PointerEvent,
        PointerExitEvent;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyEvent,
        KeyDownEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'theme_resolve.dart' show AisetPaint;

// -- the seam's own constants ------------------------------------------------

/// The distance the bubble keeps from the control it describes.
///
/// Not a new token: `spacing.chipGap` (6.0) is the existing "a chip and its
/// neighbour" gap, and a tip is exactly that — a neighbour of the control, one
/// gap away. Restated as a const because a standalone library cannot read
/// the private token constants of `aiset_editor.dart`; the VALUE is the
/// shipped gap, not a new number.
const double _kAisetTipGap = 6.0;

/// The bubble's width ceiling as a fraction of the theatre's width.
///
/// RELATIVE and then hard-clamped, deliberately: a fixed pixel cap would be
/// wider than the theatre on a 180 px surface at 4×, where the clamp has
/// nothing left to work with. 0.9 leaves the horizontal edge inset visible on
/// both sides so the bubble reads as floating rather than as a clipped panel.
const double _kAisetTipMaxWidthFraction = 0.9;

/// How long a touch-triggered bubble stays after the finger lifts.
///
/// The SDK's own tooltip shows help for 1500 ms after a long press
/// (`RawTooltip`'s default `touchDelay`); matching it is what keeps this
/// library's help from feeling different from every other control a host may
/// show. A local constant, not a theme token: `AisetMotion` has no
/// transient-help role, and inventing one is the theme-token surgery
/// `ui-r1a-T` is still holding.
const Duration _kAisetTipTouchShow = Duration(milliseconds: 1500);

/// The grace period before a pointer-exit takes the bubble down.
///
/// Short, and only long enough to survive the crossing from a control to the
/// bubble just below it. Again the SDK's own number
/// (`RawTooltip`'s default `dismissDelay`), for the same reason as
/// [_kAisetTipTouchShow].
const Duration _kAisetTipExitGrace = Duration(milliseconds: 100);

/// The presentation half of `SPEC.md` §40 for one control.
///
/// Static and declarative: [attach] is called from the OWNER's `build` and
/// returns either the wrapped child or, when nothing can present a tip, the
/// child UNCHANGED. It inserts nothing at attach time — the insertion happens
/// on a hover or long-press callback, i.e. outside any build phase — which is
/// what makes it safe to add to a control being built inside a scrollable.
abstract final class AisetChromeTip {
  const AisetChromeTip._();

  /// [child] wrapped so [tip] is presented on pointer-enter and on long press.
  ///
  /// [tip] is the control's localized hint — the SAME resolved resource string
  /// the caller hands to that control's `Semantics` label. A null or empty
  /// [tip] returns [child] with NO wrapper at all: the control keeps its
  /// cursor, its focus, its tap and its semantics, and nothing is mounted that
  /// could present an empty bubble.
  ///
  /// [debugName] labels the trigger in the framework's own debug output and is
  /// never user-facing.
  static Widget attach(
    BuildContext context, {
    required Widget child,
    required String? tip,
    String debugName = 'chrome-tip',
  }) {
    if (tip == null || tip.isEmpty) return child;
    // The bare-host gate (§17). `Overlay.maybeOf` registers no dependency and
    // answers null rather than throwing, which is exactly the question
    // "is there a theatre to present in".
    if (Overlay.maybeOf(context) == null) return child;
    // A control that sits INSIDE another control already offering
    // help is one pointer with two hints; the outer one wins (see the library
    // doc's "Nesting").
    if (_AisetTipScope.ownedByAncestor(context)) return child;
    return _AisetTipTrigger(
      debugName: debugName,
      tip: tip,
      child: child,
    );
  }
}

// -- the trigger -------------------------------------------------------------

/// The hover/long-press trigger [AisetChromeTip.attach] installs around a
/// control that carries a hint.
///
/// It lays out nothing and paints nothing: every widget it adds
/// (`_AisetTipScope`, `MouseRegion`, `GestureDetector`) is a proxy with no
/// box of its own except the `MouseRegion`/`GestureDetector`
/// render objects, which are `RenderProxyBox`es that pass their
/// child's size through unchanged. That is the structural half of
/// "opening a tooltip moves no geometry".
class _AisetTipTrigger extends StatefulWidget {
  const _AisetTipTrigger({
    required this.tip,
    required this.debugName,
    required this.child,
  });

  final String tip;
  final String debugName;
  final Widget child;

  @override
  State<_AisetTipTrigger> createState() => _AisetTipTriggerState();
}

class _AisetTipTriggerState extends State<_AisetTipTrigger> {
  /// The bubble this trigger owns, or null while none is showing. Held as
  /// an entry handle rather than a boolean so [dispose] can take it down
  /// with NO ancestor lookup — R2A-L1: inside `dispose` `State.mounted` is
  /// still true while every lookup on the context throws "deactivated widget's
  /// ancestor is unsafe".
  _AisetTipBubbleHandle? _bubble;

  /// The pointer devices inside the trigger's bounds. Non-empty means a hover
  /// is in progress, which is what keeps one device's exit from dismissing a
  /// bubble another device is still hovering, and what keeps a long-press lift
  /// from hiding a bubble a mouse is now reading.
  final Set<int> _hovering = <int>{};

  Timer? _showTimer;
  Timer? _hideTimer;

  /// The scrolling viewport this control lives in, if any, and
  /// the listener that takes the bubble down when it moves.
  ///
  /// Captured rather than looked up on demand: a bubble that stayed pinned to
  /// its theatre coordinates while the rows scrolled away underneath it
  /// would describe a control the user can no longer see, and a scroll is the
  /// one gesture that must never be fought (the row tree has
  /// drag-to-select, inline editors and the `_tapOutside` dismissal
  /// `Listener` all living in the same scroller).
  ScrollPosition? _position;

  /// The theme the CONTROL resolved, captured in [build].
  ///
  /// Two things this buys, and the first is why the brief's R2A-L1
  /// rule demands it: a hover or long-press callback that
  /// called `AisetPaint.of(context)` would do an ancestor lookup from an
  /// event, which is exactly the class of call that throws once the
  /// element is deactivated (a control removed while its
  /// row rebuilds, with the pointer still inside it). And the
  /// dwell is read off the same resolved value, so a theme change
  /// re-scales it on the frame that paints it.
  AisetPaint? _paint;

  /// The hover dwell before the bubble appears: half of
  /// `motion.revealHighlight`, the token set's ONE transient-highlight
  /// duration (200 ms shipped), which is the scale a pointer dwell
  /// wants. A theme that re-scales the reveal flash re-scales the dwell
  /// with it; a theme that sets it to zero gets an instant bubble, a
  /// legitimate reading of an immediate highlight. It is NOT a new
  /// theme token: `AisetMotion` gains no field.
  Duration get _hoverDelay {
    final AisetPaint? paint = _paint;
    if (paint == null) return Duration.zero;
    return Duration(
        microseconds: paint.motion.revealHighlight.inMicroseconds ~/ 2);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listenToScroll(Scrollable.maybeOf(context)?.position);
  }

  @override
  void dispose() {
    // Nothing below may touch `context` (R2A-L1).
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _bubble?.dismiss();
    _bubble = null;
    _AisetTipRegistry.remove(this);
    super.dispose();
  }

  void _listenToScroll(ScrollPosition? next) {
    if (identical(next, _position)) return;
    _position?.removeListener(_handleScrollChanged);
    _position = next;
    next?.addListener(_handleScrollChanged);
  }

  /// Any motion of the host viewport dismisses the help.
  ///
  /// `isScrollingNotifier` is not used here on purpose: it reports the
  /// DRAGGING activity, so a flung viewport that has already
  /// left the control behind would keep a stale bubble on screen. The position
  /// itself is what matters, and its listeners fire on every
  /// pixel of it.
  void _handleScrollChanged() {
    if (_bubble == null) return;
    dismiss();
  }

  // -- the triggers -----------------------------------------------------------

  void _handleEnter(PointerEnterEvent event) {
    _hovering.add(event.device);
    _hideTimer?.cancel();
    _hideTimer = null;
    if (_bubble != null) return;
    _showTimer ??= Timer(_hoverDelay, _showFromHover);
  }

  void _handleExit(PointerExitEvent event) {
    if (!_hovering.remove(event.device)) return;
    if (_hovering.isNotEmpty) return;
    _showTimer?.cancel();
    _showTimer = null;
    if (_bubble == null) return;
    _hideTimer = Timer(_kAisetTipExitGrace, dismiss);
  }

  void _showFromHover() {
    _showTimer = null;
    if (!mounted || _bubble != null) return;
    _present();
  }

  /// Long press: the touch path, which has no hover state to enter.
  void _handleLongPress() {
    _showTimer?.cancel();
    _showTimer = null;
    if (!mounted) return;
    _present();
  }

  /// The finger lifted after a recognized long press.
  void _handleLongPressUp() {
    if (_hovering.isNotEmpty) return;
    if (_bubble == null) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(_kAisetTipTouchShow, dismiss);
  }

  /// A press that became a drag: the scrollable won the arena and help must
  /// not fight it.
  void _handleLongPressCancel() {
    _showTimer?.cancel();
    _showTimer = null;
    dismiss();
  }

  /// Take this trigger's bubble down, if it has one. Also the callback every
  /// timer above fires.
  void dismiss() {
    _showTimer?.cancel();
    _showTimer = null;
    _hideTimer?.cancel();
    _hideTimer = null;
    _bubble?.dismiss();
    _bubble = null;
    _AisetTipRegistry.remove(this);
  }

  void _present() {
    if (_bubble != null) return;
    final AisetPaint? paint = _paint;
    final RenderBox? anchor = _laidOutBox(context);
    final OverlayState? overlay = Overlay.maybeOf(context);
    if (paint == null || anchor == null || overlay == null) {
      return; // honest no-op: no theatre, nothing to anchor to
    }
    // One bubble on screen at a time: reaching for a second control must not
    // leave the first one's text painted.
    _AisetTipRegistry.dismissAllExcept(this);
    final _AisetTipBubbleHandle handle = _AisetTipBubbleHandle(
      overlay: overlay,
      anchor: anchor,
      paint: paint,
      tip: widget.tip,
    );
    _bubble = handle;
    _AisetTipRegistry.add(this);
    handle.show();
  }

  @override
  Widget build(BuildContext context) {
    // Captured HERE, in the build phase, so no trigger
    // callback ever needs an ancestor lookup (R2A-L1).
    _paint = AisetPaint.of(context);
    return _AisetTipScope(
      owned: true,
      child: MouseRegion(
        onEnter: _handleEnter,
        onExit: _handleExit,
        // `deferToChild` (the default) is right and is the
        // least it can do: the region covers exactly the control's own box,
        // which is the box the bubble anchors to, and it does not
        // claim a hover for the transparent margin around
        // an enlarged hit box.
        child: GestureDetector(
          // Load-bearing (library doc, property 3): without this the added
          // long-press recognizer publishes a `SemanticsAction.longPress` on a
          // new gesture-handler node, and the control's semantics tree would
          // change the moment help became attachable.
          excludeFromSemantics: true,
          // NO `behavior`: the default keeps this detector out of the arena
          // a tap needs, and it never widens the control's hit box.
          onLongPress: _handleLongPress,
          onLongPressUp: _handleLongPressUp,
          onLongPressCancel: _handleLongPressCancel,
          child: widget.child,
        ),
      ),
    );
  }
}

/// The laid-out [RenderBox] of [context], or null when the context's own box
/// is not a usable geometry source YET.
///
/// The `!render.hasSize` clause is the load-bearing one and it is NOT about a
/// null render object (ui-6b, reviewer finding UI6-08; an earlier version of
/// this file's docs claimed the `OverlayEntry.builder` context "has no
/// `RenderObject`", which is false). `Element.renderObject` resolves DOWN
/// through `renderObjectAttachingChild` until it reaches a
/// `RenderObjectElement` (framework.dart:3797-3807, 3822-3830), so a builder
/// context usually DOES resolve to a box — it is simply not laid out
/// during the pass that invokes it. Measured in this SDK:
///
///  * inside a `LayoutBuilder`, its own context resolves to
///    `_RenderLayoutBuilder`, `attached=true`, `hasSize=false` —
///    `performLayout` runs the callback before assigning `size`
///    (layout_builder.dart:445-452);
///  * the same entry on a LATER, non-layout rebuild resolves to that
///    same `_RenderLayoutBuilder` with `hasSize=true`.
///
/// So a null here means "no box at all" (a context outside any
/// `View`, or an element with no render-attaching child yet, which is
/// what the entry builder measured on its very first build) and
/// a false `hasSize` means "the box exists, its geometry does not
/// yet". Only the second is the trap this mechanism fell into, and
/// rejecting both here is what makes the failure loud instead of
/// silent.
RenderBox? _laidOutBox(BuildContext context) {
  final RenderObject? render = context.findRenderObject();
  if (render is! RenderBox || !render.attached || !render.hasSize) {
    return null;
  }
  return render;
}

// -- the nesting marker ------------------------------------------------------

/// The "a tip already owns this subtree" signal [AisetChromeTip.attach]
/// reads before installing a trigger.
///
/// An `InheritedWidget` rather than a scan, because the question is
/// positional — "is there a tip ABOVE me, i.e. am I the inner one" — and only
/// `getInheritedWidgetOfExactType` answers it during a build WITHOUT
/// registering a rebuild dependency (registering one would make every outer
/// tip rebuild on an inner control's changes, which is a behavior change in a
/// round that is allowed to change none). It owns no render object, so it
/// cannot move a pixel or add a semantics node.
class _AisetTipScope extends InheritedWidget {
  const _AisetTipScope({required this.owned, required super.child});

  /// True when a trigger owns everything below this node.
  final bool owned;

  static bool ownedByAncestor(BuildContext context) => context
          .getInheritedWidgetOfExactType<_AisetTipScope>()
          ?.owned ??
      false;

  @override
  bool updateShouldNotify(_AisetTipScope oldWidget) =>
      owned != oldWidget.owned;
}

// -- the registry ------------------------------------------------------------

/// The triggers with a bubble open, so one `Escape` handler and one global
/// pointer route cover the whole tree and a second hover takes the first
/// bubble down.
///
/// A deliberately small static list rather than a scoped service: a tooltip is
/// transient VIEW state — the SDK's own `RawTooltip` keeps exactly such a
/// static set — and a per-tree owner would need somewhere to live in every
/// host shape the library supports, including the bare `Column` a test pumps.
/// Entries are removed on dismiss and on `State.dispose`, and both listeners
/// are installed only while the list is non-empty and released the moment it
/// is, so no trigger can outlive its registration and a tree with no open
/// help pays nothing.
abstract final class _AisetTipRegistry {
  const _AisetTipRegistry._();

  static final List<_AisetTipTriggerState> _open = <_AisetTipTriggerState>[];
  static bool _listening = false;

  static void add(_AisetTipTriggerState trigger) {
    if (!_open.contains(trigger)) _open.add(trigger);
    if (_listening) return;
    _listening = true;
    // An EARLY key handler, i.e. one that runs before the focus tree sees the
    // key: `Escape` must close help without also popping the host route
    // underneath it, and a hover bubble is usually open on a control that does
    // NOT hold the focus.
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    // THE SECOND HANDLER IS NOT REDUNDANT, and this is the SDK's own
    // solution to the same problem (`RawTooltip` registers both, see
    // its `_handleHardwareKeyEvent`): `FocusManager.handleKeyMessage`
    // RETURNS EARLY when `primaryFocus == null`
    // (focus_manager.dart:2237), so in a tree that owns no focus at all —
    // a bare host, or an editor whose chrome nobody has tabbed into — the
    // early handler above is never reached and `Escape` would
    // do nothing. `HardwareKeyboard` runs BEFORE `FocusManager`, so it covers
    // exactly that case; it defers whenever a focus owner exists, so
    // the two handlers never both act on one press.
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    // The same global pointer route `RawTooltip` installs: any press anywhere
    // means the user moved on.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  static void remove(_AisetTipTriggerState trigger) {
    _open.remove(trigger);
    if (_open.isNotEmpty || !_listening) return;
    _listening = false;
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  /// The pre-`FocusManager` half of `Escape`, for a tree with no focused node.
  ///
  /// Returning false (rather than handling) whenever a primary focus EXISTS
  /// is what keeps this from stealing a host's own `Escape`
  /// binding, and from dismissing the same bubble twice.
  static bool _onHardwareKey(KeyEvent event) {
    if (FocusManager.instance.primaryFocus != null) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;
    if (_open.isEmpty) return false;
    dismissAll();
    return true;
  }

  /// Every open bubble, gone. The `Escape` paths both end here.
  static void dismissAll() {
    for (final _AisetTipTriggerState trigger in
        List<_AisetTipTriggerState>.of(_open)) {
      trigger.dismiss();
    }
  }

  static void dismissAllExcept(_AisetTipTriggerState keep) {
    for (final _AisetTipTriggerState trigger in
        List<_AisetTipTriggerState>.of(_open)) {
      if (identical(trigger, keep)) continue;
      trigger.dismiss();
    }
  }

  static KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_open.isEmpty) return KeyEventResult.ignored;
    dismissAll();
    // `handled`: the key belongs to the help that is now gone, so it cannot
    // also dismiss the surface behind it.
    return KeyEventResult.handled;
  }

  static void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    if (_open.isEmpty) return;
    // Any press dismisses, including one on the control itself: a press means
    // the pointer has moved on to acting, which is what every desktop tooltip
    // does — and the help a press needs is by then already read.
    for (final _AisetTipTriggerState trigger in
        List<_AisetTipTriggerState>.of(_open)) {
      trigger.dismiss();
    }
  }
}

// -- the bubble --------------------------------------------------------------

/// The [OverlayEntry] half of one bubble: shown once, taken down once.
///
/// An object rather than a widget, so the trigger owns the entry's lifetime
/// directly. That is the only shape that can be undone from `dispose` with no
/// ancestor lookup (R2A-L1) and that never marks a foreign subtree dirty during
/// a build (R2A-L2).
class _AisetTipBubbleHandle {
  _AisetTipBubbleHandle({
    required this.overlay,
    required this.anchor,
    required this.paint,
    required this.tip,
  });

  /// The theatre the entry is inserted into — captured at show time for the
  /// same reason as [anchor].
  final OverlayState overlay;

  /// The control's own box, captured while it was reachable.
  final RenderBox anchor;

  /// The paint the CONTROL resolved, so a bubble matches the surface it
  /// describes rather than whatever the theatre's ancestors say.
  final AisetPaint paint;

  /// The hint text to present: the SAME string the control publishes to
  /// semantics, handed over by the trigger at show time (library doc,
  /// property 1).
  final String tip;

  OverlayEntry? _entry;

  bool get isShowing => _entry != null;

  void show() {
    if (_entry != null) return;
    final OverlayEntry entry = OverlayEntry(builder: _build);
    _entry = entry;
    overlay.insert(entry);
  }

  void dismiss() {
    final OverlayEntry? entry = _entry;
    if (entry == null) return;
    _entry = null;
    // `remove` then `dispose`, each exactly once: the SDK's own
    // `_WrappingOverlayState.dispose` recipe, which `chrome_presentation.dart`
    // follows for the same reason. `remove` is legal during deactivation (it
    // mutates the state's list and defers its repaint mark), unlike
    // `markNeedsBuild`, which asserts on a defunct element.
    entry
      ..remove()
      ..dispose();
  }

  Widget _build(BuildContext context) {
    // `LayoutBuilder`, not the entry's build directly: the anchor's global
    // rect is LAYOUT state, and reading it during a build would read last
    // frame's geometry.
    //
    // WHY a layout pass is the right moment, stated as the ordering argument
    // that actually holds (ui-6b, reviewer finding UI6-08). The first version
    // of this comment asserted outright that "the content entry it describes has
    // already been laid out by the theatre, this entry being the topmost
    // one". The order half of that is true and is what the placement may rely
    // on; the guarantee that it is therefore always
    // CURRENT is not, and this file's own one-frame limit (see
    // [_stageBox]) contradicts it. Precisely:
    //
    //  * WITHIN a pass the theatre really performs, the order is the SDK's
    //    own: `_RenderTheater.performLayout` assigns its OWN `size`
    //    first and only then walks `_childrenInPaintOrder()` laying out
    //    each child (overlay.dart:1474-1492). A tip entry added by
    //    `OverlayState.insert` with no `below`/`above` lands LAST in
    //    `_entries` and so LAST in that walk. So the stage IS
    //    sized when this callback runs, and `constraints.biggest`
    //    IS the theatre's box (each non-positioned child gets
    //    `BoxConstraints.tight(theatre size)`).
    //  * What that ordering does NOT promise is that a pass
    //    happens at all. If nothing marks the theatre dirty in a frame, neither
    //    this callback nor the control's own layout runs, and the entry keeps the
    //    anchor it computed in the last pass that did. That — not a wrong
    //    order — is the stale frame documented on [_stageBox].
    //
    // The layout callback is also what makes reading the anchored
    // control's `size` legal at all: `RenderBox.size` is only readable
    // during a layout pass this object participates in
    // (`RenderObject.debugActiveLayout.debugDoingThisLayoutWithCallback`),
    // which is precisely the state `runLayoutCallback` puts the
    // `_RenderLayoutBuilder` in.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size box = constraints.biggest;
        // ui-6/D1. The stage is the THEATRE's own box, read
        // through the `OverlayState` this handle inserted the entry
        // into — NOT through the `context` of this callback.
        //
        // WHY NOT `context`, stated correctly (ui-6b, reviewer
        // finding UI6-08 — the first version of this comment said that context
        // "has no `RenderObject`", and that is FALSE for the read that
        // actually failed). The `context` in scope HERE is the
        // LAYOUTBUILDER's own, not the entry builder's:
        // `Element.renderObject` walks DOWN through
        // `renderObjectAttachingChild` until it reaches a
        // `RenderObjectElement` (framework.dart:3797-3807, 3822-3830), so it
        // resolves to a real box — this `LayoutBuilder`'s
        // OWN `_RenderLayoutBuilder`. The read still fails,
        // one clause later: `_RenderLayoutBuilder.performLayout`
        // invokes the callback BEFORE it assigns `size`
        // (layout_builder.dart:445-452), so during the very pass
        // that runs this builder its own box has `hasSize == false`, and
        // `_laidOutBox` rejects it on that clause rather than on a null
        // render object.
        //
        // Measured in this SDK, both contexts, so the two are not
        // confused again: inside this callback the LAYOUTBUILDER context
        // gives `_RenderLayoutBuilder`, `attached=true`,
        // `hasSize=false`; the ENTRY BUILDER's context gives
        // null on the entry's FIRST build (no child to walk down to yet) and
        // the same `_RenderLayoutBuilder` with `hasSize=true` on a later
        // rebuild outside a layout pass. So "no `RenderObject`"
        // was not merely the wrong reason — it described a
        // different element at a different moment than
        // the one whose read failed. Practical rule: never read
        // your own `LayoutBuilder` box from inside your own
        // builder, and reject such a read on `hasSize`, not on null.
        //
        // The `OverlayState`'s context is outside the entry, so its
        // theatre box is already laid out by the time this callback
        // runs (see [_stageBox]).
        final Rect? anchorRect = _anchorRect(_stageBox());
        if (anchorRect == null) {
          // NO ANCHOR, NO BUBBLE. A fallback that painted the text at
          // the theatre's top edge is what this round is
          // removing: the corner is exactly where the controls the
          // user could no longer reach live, so a help bubble
          // parked there is worse than no help bubble —
          // it hides a control without explaining it. The
          // accessible half of `SPEC.md` §40 is unaffected: the hint
          // is still the control's own `Semantics` label
          // whether or not this surface ever mounts.
          return const SizedBox.shrink();
        }
        final AisetPaint paint = this.paint;
        final double margin = paint.spacing.edge;
        final double maxWidth = box.width * _kAisetTipMaxWidthFraction;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(
              child: IgnorePointer(
                // A help bubble is never an obstacle: keeping it out of the hit
                // test entirely means a pointer that lands on the bubble
                // reaches whatever the control's own tree would have reached,
                // including the control beneath it. It also means the
                // bubble cannot steal a hover away from the control that
                // raised it.
                child: CustomSingleChildLayout(
                  delegate: _AisetTipPlacement(
                    anchor: anchorRect,
                    box: box,
                    margin: margin,
                    maxWidth: maxWidth,
                  ),
                  child: _AisetTipBox(
                    text: tip,
                    paint: paint,
                    maxWidth: maxWidth,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The laid-out box of the theatre this handle's entry sits in, or null when
  /// the theatre is gone.
  ///
  /// `OverlayState.context` is the `Overlay`'s own element and its render
  /// object is the theatre (`_RenderTheater`). Either way its
  /// `performLayout` assigns the theatre's OWN `size`
  /// before it lays out the entries this handle could be
  /// competing with: the finite-constraint branch answers
  /// `constraints.biggest` outright, the content-sizing branch
  /// (`alwaysSizeToContent`, which is what `AisetOverlayHost`
  /// uses) lays out the ONE size-determining entry, takes its size, and only
  /// then walks `_childrenInPaintOrder()` for the rest
  /// (overlay.dart:1474-1492). So by the time this
  /// entry's layout callback runs the stage box is sized — and because
  /// `OverlayState.insert` with no `below`/`above` appends the entry LAST in
  /// `_entries` (`_insertionIndex` returns `_entries.length`,
  /// overlay.dart:661-670, and `OverlayState.build` keeps that
  /// order, :889-918), this entry is the LAST child of a pass the
  /// theatre actually performs. It never measures ahead of the stage
  /// it converts into, which is the only ordering the placement
  /// relies on.
  ///
  /// Read PER LAYOUT and never captured: a handle that stored a
  /// `RenderBox` would measure against a detached or re-sized theatre, which
  /// is the same class of stale-geometry bug this round exists to fix.
  ///
  /// ONE KNOWN LIMIT — ASSERTED, NOT RE-MEASURED (ui-6b). The entry is
  /// laid out only when the theatre lays it out, so a bubble whose control
  /// moves WITHOUT a theatre pass keeps the anchor rect of the last pass
  /// that ran. What makes that invisible in practice is the
  /// dismissal rule, not the layout rule: the two movements a control can
  /// actually make under a pointer each take the bubble DOWN — a scroll via
  /// `_handleScrollChanged` (pinned by HLP-09) and a pointer exit, because the
  /// stationary pointer is no longer inside a control that moved away
  /// (`_handleExit`). The ui-6 wording here claimed a control moved
  /// out from under a held pointer keeps the OLD rect for exactly
  /// one frame and is gone when the exit grace elapses. The
  /// duration is plausible and the OUTCOME is what the two rules above
  /// guarantee, but this round could NOT re-verify the
  /// "exactly one frame" quantification: the probe built to measure it
  /// (`showAbsent = true` under a held pointer) did not move the chosen
  /// control at all, so it witnessed nothing either way. Treat
  /// the one-frame figure as unverified detail; the
  /// never-a-bubble-stranded-at-the-theatre-origin property is
  /// the load-bearing part, and it is the defect HLP-16 pins.
  /// Actively re-issuing `markNeedsBuild` from the trigger's rebuild to
  /// close the stale window is deliberately NOT done: it is the
  /// foreign-subtree-during-build mutation class this file's own
  /// R2A-L2 rule forbids, and it buys one frame of a
  /// self-correcting transient.
  RenderBox? _stageBox() {
    if (!overlay.mounted) return null;
    return _laidOutBox(overlay.context);
  }

  /// The control's box in the theatre's own coordinate space, or null when the
  /// control is no longer reachable (`ui-6/D1`: that is the point where
  /// NOTHING is painted rather than the text drifting to the corner).
  Rect? _anchorRect(RenderBox? stage) {
    if (stage == null || !anchor.attached || !anchor.hasSize) return null;
    final Offset topLeft =
        stage.globalToLocal(anchor.localToGlobal(Offset.zero));
    return topLeft & anchor.size;
  }
}

/// The bubble's own box: a token-painted caption carrying the hint text, and
/// NOTHING in the semantics tree.
class _AisetTipBox extends StatelessWidget {
  const _AisetTipBox({
    required this.text,
    required this.paint,
    required this.maxWidth,
  });

  final String text;
  final AisetPaint paint;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      // The whole bubble is excluded, and that is the §40/LOC-02 decision on
      // this round's terms: the hint is ALREADY the control's accessible name,
      // so a screen reader must hear it exactly once. Excluding it is also
      // honest about what a tooltip is for a non-visual user — the same
      // information the label already carries, painted.
      //
      // Colors are the pair the amendment-48.1 projection documents as the
      // ambient scheme's own inverse roles: `inverseSurface` and
      // `onInverseSurface`. The shipped `toColorScheme` binds neither,
      // so under the library default they answer Material 3's documented
      // fallbacks — `onSurface` (fieldText) as the fill and `surface`
      // (shellBackground) as the text — i.e. an INVERTED version of the
      // page, 15.4:1 light and 14.4:1 dark, so the bubble clears WCAG AA
      // day and night without a single new token, and a host `ThemeData`
      // drives it exactly as it drives every other role.
      child: SelectionContainer.disabled(
        // A `Text` inside an excluded subtree is still selectable when a host
        // installs a `SelectionContainer` (a Material host does), and a
        // selection that starts on the help line would drag a handle across the
        // control the line describes.
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            key: const ValueKey<String>('chrome-tip'),
            decoration: BoxDecoration(
              color: paint.scheme.inverseSurface,
              border: Border.all(
                  color: paint.border, width: paint.radii.borderWidth),
              borderRadius: BorderRadius.circular(paint.radii.chip),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.chipPadding,
                  vertical: paint.spacing.fieldVertical),
              // The `caption` shape is this library's resource-text shape (the
              // row description, the status line, the seam's own panel hint),
              // which is what makes a hint read as chrome prose rather than as
              // a control label.
              child: Text(
                text,
                // `maxLines` is deliberately unset: the width cap and
                // the height bound make the text WRAP, and a clamped
                // ellipsis would hide part of the very help the
                // user asked for.
                style: paint.typography.caption
                    .merge(TextStyle(color: paint.scheme.onInverseSurface)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the bubble sits in the theatre: below the control when it fits there,
/// above when it does not, clamped into the theatre on both axes.
///
/// The same rule the SDK's own `positionDependentBox` expresses, restated
/// because that helper lives in `package:flutter/painting.dart`, which
/// `package:flutter/widgets.dart` does not re-export, and because a §40 bubble
/// needs the THEATRE as its container and a hard horizontal clamp — which the
/// helper's `margin` arithmetic states but does not own.
class _AisetTipPlacement extends SingleChildLayoutDelegate {
  const _AisetTipPlacement({
    required this.anchor,
    required this.box,
    required this.margin,
    required this.maxWidth,
  });

  /// The control's box, in the theatre's coordinate space.
  final Rect anchor;

  /// The theatre's box: the container the bubble must stay inside.
  final Size box;

  /// The minimum distance from every edge of [box].
  final double margin;

  /// The bubble's own width ceiling.
  final double maxWidth;

  /// The preferred distance from the control to the bubble.
  double get gap => _kAisetTipGap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    // LOOSE and capped: a bubble is a shrink-wrapped label, never a band. The
    // height bound is what makes a long hint at 4× WRAP instead of overflowing
    // the theatre, and the width bound is the horizontal half of the same
    // promise.
    final double room = box.width - 2 * margin;
    final double width = maxWidth < room ? maxWidth : room;
    return constraints.loosen().copyWith(
          maxWidth: width < 0 ? 0 : width,
          maxHeight: _maxRoomHeight,
        );
  }

  /// The greatest height the bubble may take: the taller of the two sides it
  /// could sit on, never below one margin and never above the theatre.
  double get _maxRoomHeight {
    final double below = box.height - anchor.bottom - gap - margin;
    final double above = anchor.top - gap - margin;
    final double best = below > above ? below : above;
    if (best < margin) return margin;
    return best > box.height ? box.height : best;
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    return Offset(
      _x(childSize.width, size.width),
      _y(childSize.height, size.height),
    );
  }

  double _x(double width, double containerWidth) {
    // Prefer the control's own left edge, then keep the bubble inside the
    // theatre. When the bubble is wider than the room the margins leave, center
    // it — the same last resort `positionDependentBox` documents.
    final double space = containerWidth - width;
    if (space <= 2 * margin) return space > 0 ? space / 2 : 0;
    final double maxLeft = space - margin;
    if (anchor.left < margin) return margin;
    if (anchor.left > maxLeft) return maxLeft;
    return anchor.left;
  }

  double _y(double height, double containerHeight) {
    // BELOW when it fits there, ABOVE when it does not, a tie going
    // below (the line the help describes is then above the help, which is the
    // reading order a caption wants). Neither branch may leave the theatre, so
    // the answer is clamped either way: a hint too tall for BOTH sides
    // still shows as much of itself as the box allows and never a negative top
    // that would push it off the stage.
    final double below = anchor.bottom + gap;
    final double above = anchor.top - gap - height;
    final bool fitsBelow = below + height <= containerHeight - margin;
    final bool fitsAbove = above >= margin;
    final double chosen =
        fitsAbove == fitsBelow ? below : (fitsBelow ? below : above);
    final double maxTop = containerHeight - margin - height;
    if (maxTop <= margin) return 0;
    if (chosen < margin) return margin;
    if (chosen > maxTop) return maxTop;
    return chosen;
  }

  @override
  bool shouldRelayout(_AisetTipPlacement oldDelegate) {
    return oldDelegate.anchor != anchor ||
        oldDelegate.box != box ||
        oldDelegate.margin != margin ||
        oldDelegate.maxWidth != maxWidth;
  }
}
