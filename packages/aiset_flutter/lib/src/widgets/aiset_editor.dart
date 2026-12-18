/// The default tree rendering of the Flutter editor layer
/// (`SPEC.md` amendments 15, 16 and 17, stage-3 slice 3b):
/// the minimal-embedded `AisetEditor` widget over the headless
/// [AisetEditorController].
///
/// HUI-09: every widget here READS bindings derived from the
/// controller's public state (the authorized snapshot, the descriptor,
/// the staged draft, the remembered validation) and every command goes
/// BACK through the controller — no widget touches storage, the
/// [AisetService] or the authorization code directly, and no
/// visible button replaces a service check.
///
/// Amendment 16 (minimal embedded integration): this widget creates
/// NO MaterialApp, router or global theme, and the production tree
/// requires none — it renders under a bare `pumpWidget` with no
/// ancestors at all. Where an ancestor already provides direction and
/// media metrics the editor inherits them; where none does it supplies
/// the plain inherited widgets itself (see
/// [ensureHostBasics]) — never an app shell. The editor uses NO Material
/// leaf controls: rows, buttons and the inline editor are
/// widgets-layer primitives, so amendment 17's rule "the public
/// presentation contract MUST NOT require specific Material controls"
/// holds for the default UI itself.
///
/// DECISION(l10n-ancestor): every chrome string is an ARB resource
/// compiled by `flutter gen-l10n` into `AppLocalizations`
/// (`lib/l10n/app_en.arb`, `SPEC_.md` amendment 40) and read
/// through [chromeOf], which needs a [Localizations] ancestor.
/// A host that embeds the editor under its own app shell ALREADY has
/// one; when it also carries an `AppLocalizations.delegate` the
/// editor uses the host's instance verbatim, so the host's own
/// MaterialApp locale flows into the chrome exactly like it
/// flows into the descriptor titles. When a host scope exists but
/// carries no chrome delegate, the editor adds ONLY that delegate
/// through [Localizations.override] for its own
/// subtree, keeping the host locale. When the tree is BARE —
/// the amendment-16 minimum with no ancestors at all — the editor
/// injects a [Localizations] scoped to itself with the resolved
/// chrome locale. The locale resolution order is
/// `SPEC.md` amendment 20's: a host-provided [Localizations] locale
/// first, then the platform locales matched against
/// [AppLocalizations.supportedLocales], then the `en` template.
/// Every delegate the editor injects loads synchronously, so strings
/// are present on the FIRST pumped frame; the injected [Localizations]
/// necessarily provides a [WidgetsLocalizations] (framework
/// assertion, hence [DefaultWidgetsLocalizations.delegate]), and
/// the shared `ensureHostBasics` helper re-states the AMBIENT
/// [Directionality] inside that scope so the injection changes no
/// direction behavior.
/// The injected chrome delegate CLAIMS every locale and clamps an
/// unshipped one to a shipped resource
/// (its locale-claiming, clamping chrome delegate) — the plain
/// generated delegate would load nothing for an unshipped host
/// locale. The framework's
/// [Localizations] also calls `setApplicationLocale` for its locale
/// — the same thing every WidgetsApp does with its own app
/// locale, and in the bare case the editor is the only
/// localizable component on screen. Stage 5 adds the
/// other languages and the amendment-40 REPORTED locale fallback
/// (until then a not-yet-shipped locale renders the English
/// template — the clamp — and this is the documented, visible gap,
/// not a silent one).
library;

import 'dart:async' show Timer, unawaited;
import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:aiset_core/aiset_core.dart';
// The rendering layer, for the two selection types
// `package:flutter/widgets.dart` does not re-export: `RenderParagraph` (whose
// public `registrar` setter binds one display cell's text to that
// cell's `SelectableRegion`; see `_AisetCellSelectability` in
// `editor_rows.dart`) and `SelectionRegistrar` (the type of that setter and
// of `SelectionContainer.maybeOf`). Neither is a Material type and neither
// is deprecated; the editor still owns no Material leaf control
// (`SPEC.md` amendment 17).
import 'package:flutter/rendering.dart'
    show RenderParagraph, SelectionRegistrar;
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        KeyDownEvent,
        KeyEvent,
        LogicalKeyboardKey,
        TextInputFormatter;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import '../io/web_io_facade.dart'
    show createWebExportSink, createWebImportReader, webIoSupported;
import '../theme/aiset_theme.dart';
import 'aiset_host_basics.dart';
import 'chrome_presentation.dart'
    show AisetChrome, AisetChromeMenuItem;
import 'chrome_tooltip.dart' show AisetChromeTip;
import 'export_panel.dart';
import 'import_panel.dart';
import 'lkg_panel.dart';
import 'theme_resolve.dart';

part 'bindings.dart';
part 'editor_rows.dart';
part 'editor_toolbar.dart';
part 'editor_status.dart';
part 'editor_search.dart';
part 'editor_panel.dart';

/// The widest the editor's FORM may get (`proposal_1.md` VISUAL
/// row 2: "use a centered, width-limited form").
///
/// A MAXIMUM, never a fixed width: a surface narrower than this
/// still gives the tree its full width, so the fluid
/// reflow UI-01 asserts keeps holding. The value is a plain
/// layout constant, not a theme token: the
/// shipped `AisetSpacing` has no "form width" role and inventing
/// one would be a palette/typography change the proposal forbids
/// ("use the host's existing theme... rather than a new palette").
const double _kAisetFormMaxWidth = 840;

// -- the pinned chrome geometry (AISET-1, `local_aiset_bug_report1.md`) ----
//
// Pinning chrome above a scrollable tree needs one rule the
// single-scroll editor never needed: the pinned area below the command
// run grows with the DOCUMENT (an open Doctor report, an import
// review), and an UNCAPPED pinned area is AISET-1's defect
// inverted — the chrome squeezing the tree out of a short
// viewport. So `_ChromeBand` gets one ceiling, and every
// number below is a ceiling and never a claim: content shorter
// than the ceiling takes its own height, which is why no open panel
// still leaves the tree the whole surface.
//
// The ratio and the absolute cap are the ones the sibling
// operation panels already ship (`AisetEditorPanel.heightForViewport`,
// `editor_panel.dart`): several bounded surfaces stacked above one
// scrollable are only navigable if each is a fraction of the screen.

/// The share of the editor's height the chrome band may take.
const double _kAisetChromeViewportFraction = 0.4;

/// The absolute ceiling of the chrome band.
const double _kAisetChromeMaxHeight = 600;

// The pinned layout stacks TWO rows the document cannot resize —
// the command run and the search field bar (report2/AISET-5's entry
// point) — above the two areas whose height the document does decide
// (the chrome band, the tree). `proposal_ui_update1.md` §7 reduced
// THREE to TWO by making the technical-details disclosure a control
// OF the command run instead of a row of its own, and it removed the
// reason the command run needed an uncapped inline
// overflow: the single `toolbar-tools` menu is presented through the
// §2 seam, so it FLOATS and adds nothing to this height (the two
// retired inline lists used to be in flow here,
// which is exactly the "pushes the content down" defect §7 fixes).
//
// What §7 did NOT remove is the reason these rows still set
// a measured FLOOR rather than a guess: the command run is WRAPPED
// TEXT and can now wrap to MORE runs than it used to (six equal-width
// controls, §7's user decision), so its height is a staircase in the
// text scale, and a `Column` with an `Expanded` child overflows once
// the uncapped rows exceed the surface. Below that the honest shape is
// the shipped one-scroller editor, which the host or the user scrolls
// as a unit.

/// The uncapped pinned rows, measured in px at the WORST reachable
/// chrome state, as a step table over the text scale.
///
/// Measurement method (the numbers below are MEASURED on this
/// revision, not derived and not copied): the uncapped rows' painted
/// rects on the shipped render fixture —
/// `(chrome-band top − form top)` for the command run plus
/// `(tree-scroll top − chrome-band bottom)` for the field bar — on a
/// 40 000 px surface so nothing is capped and every row shows its
/// natural height, in the worst state: one staged operation (the dirty
/// chip), a Validate status line, a typed query (so the clear command
/// and the hit rows exist) and, for the reader variant, the
/// reveal-feedback line — the maximum over BOTH principals is what the
/// tables carry. Widths 180/200/240/280/300/320/360/420/500/600/700/
/// 760/840, text scalars 1.0/1.15/1.3/1.5/2.0/2.5/2.75/3.0/4.0.
///
/// The pre-ui-r2b wording of this list named
/// `Document tools` AND `More` open at once as part of the worst
/// state, because those two inline overflow lists laid out inside the
/// command run's row. They are retired (§7): the one
/// `toolbar-tools` menu is presented through the §2 seam, so in
/// the two FLOATING modes an open menu adds NO height at all — which
/// is the defect §7 exists to remove. The editor is always
/// in one of those two modes: `ensureHostBasics` installs the
/// `AisetOverlayHost` theatre, so `AisetChrome.modeOf` answers
/// `overlayFloat` for a bare host and `hostDialog` under a Material
/// host, and `inline` is reachable only for a caller that builds a
/// seam owner OUTSIDE the editor (pinned by TT-01/TT-06 of
/// `test/editor_toolbar_tools_menu_test.dart`). The rungs therefore no
/// longer need to budget an open list. §D0's
/// close hooks still fire in every mode: an entry selection
/// closes the menu, and so do a reload and a controller
/// swap; in a hypothetical inline host the body tap-outside closes it
/// too, because there the list genuinely IS in flow.
///
/// Why a table and not a linear reserve (review findings
/// UI1-01/UI1-02): the rows are wrapped TEXT, so their height grows
/// as (lines × line height) — lines themselves multiply with the
/// scalar while the wrap width is fixed. A `C × scale` model is
/// wrong at BOTH ends. At 360 px the measured command run plus
/// field bar is 308/413/722/1135/1964 px at
/// 1×/1.3×/2×/3×/4× (the review's own numbers); the disclosure
/// adds 78/133/315/682/1195, so the pinned rows need
/// 386/546/1037/1817/3159 px. The old
/// `(formWidth >= 700 ? 280 : 400) * scale` gave 400/520/800/1200/1600:
/// it UNDER-stated reality above ≈2.4× (UI1-02's
/// `RenderFlex overflowed by 244 pixels on the bottom`) while
/// OVER-stating it at 1× (UI1-01's band capped to nothing).
///
/// Each entry is the measured rung rounded UP, and
/// [at] answers with the first rung AT OR ABOVE the requested
/// scalar: within a segment the true height is a monotone staircase,
/// so the next measured rung is an upper bound. Above the last
/// rung (4.0×) [at] continues the LAST
/// segment's slope, and the sentence “which is the
/// steepest one, so the envelope holds there too” was
/// FALSE — plain arithmetic on [_kAisetChromeReserveRungs]
/// shows the last segment is the steepest one only
/// for rungs 180/320/360/840; for 240/500/700 the maximum
/// slope is their 2.75→3.0 segment (2160/1104/696 px per
/// scale step against the last segment's 1690/831/661). At those
/// three widths the continued slope is therefore shallower
/// than a slope the same table already records, and the only
/// headroom over it is the one caption line of
/// [_aisetChromeReserveMargin]. An under-stated reserve in
/// this direction is the UI1-02 class: the predicate can then
/// pin a surface whose uncapped rows exceed what it budgeted, and
/// the root `Column` clips the difference. Measured on this
/// revision (bisecting [_aisetUsePinnedChrome]'s switching height
/// and driving the worst chrome state there): exception-free
/// through 4.0×, and a VERTICAL `RenderFlex` overflow above it
/// (8.5 px at 700 px × 4.5×, 98 px at 700 px × 5.0×,
/// 80 px at 1280 px × 5.5×). No shipped case runs a
/// scalar above 4.0×, so this is the table's SCOPE
/// (the acceptance grid ends where the measurements do),
/// not a failing acceptance run: to raise the grid, ADD
/// measured rungs — do not trust the last slope, and do not
/// read the two guards in [_aisetChromeBandHeight] as a net
/// under an under-stated reserve.
///
/// RE-MEASURED at `proposal_ui_update1.md` ui-r2b, which changed
/// WHAT the uncapped rows are — and a chrome change is exactly when
/// this table must be re-run, not assumed:
///
///  * the technical-details disclosure is no longer an uncapped row of
///    its own: §7 made it a control of the command run, so `toolbar`
///    plus `searchField` are the uncapped rows and the disclosure's
///    caption line now rides inside the first;
///  * the command run can WRAP TO MORE RUNS than it used to (six
///    equal-width controls instead of five natural-width ones — §7's
///    user decision), which is the risk this note exists for: a taller
///    toolbar over an unchanged reserve IS the UI1-02 failure class;
///  * the two retired inline overflow lists add no in-flow height to
///    the worst state any more, because the single `toolbar-tools` menu
///    is presented through the §2 seam and floats (an open menu
///    costs the layout nothing).
///
/// The measurement reuses the recipe
/// `editor_chrome_reserve_ui1_test` RS-03 uses (bisect
/// [_aisetUsePinnedChrome]'s switching height, then drive the worst
/// chrome state THERE), over the FULL envelope — rungs
/// 180/240/320/360/500/700/840 × scalars
/// 1.0/1.15/1.3/1.5/2.0/2.5/2.75/3.0/4.0, 63 cells — with the
/// overflow AXIS captured from `FlutterError.onError` so a VERTICAL
/// `RenderFlex` could not hide inside a "Multiple exceptions"
/// summary. Result, per cell: the SWITCHING HEIGHT is
/// unchanged to the pixel in all 63 (so no rung moved and the
/// predicate takes exactly the same decisions), the implied
/// `px` of every cell reproduces the table below to under 1 px, and
/// the layout was EXCEPTION-FREE in every cell in BOTH the worst
/// state and the resting state. The worst-state uncapped chrome GREW in 7
/// of the 63 cells and by at most 24 px (360 px at 1.0×, 500 px at
/// 1.0/1.15/1.3×, 700 px at 1.5/2.0×, 840 px at 2.0× — the mid-range
/// widths where the six controls gain one extra run), and
/// FELL in the compact cells (mean 1 173 px → 1 049 px, because an
/// open overflow list is no longer in flow).
///
/// THE CURRENT HEADROOM, from re-running that same 63-cell grid
/// AFTER ui-3 added an always-pinned row to the command run (the
/// two quick view commands: 44 px hit boxes plus the 1 px offset
/// `editor_toolbar.dart` documents). Reserve slack X is the
/// room the predicate's own arithmetic leaves,
/// `X = rung_px + 16 × scale − measured worst chrome`:
///  * X-min is **11.083 px**, at 500 px and 1.0× (it was
///    56.083 px before that row) — i.e. BELOW the one caption line
///    [_aisetChromeReserveMargin] exists to absorb, so the ui-r2b
///    sentence this note replaces ("more than the one caption line")
///    is no longer true and must not be quoted as a margin;
///  * 2 of the 63 cells now exceed the RUNG ITSELF and fit only
///    because of the margin (by 4.92 px at 500 px/1.0×, 0.74 px at
///    500 px/1.15×); no cell is negative, and none was before;
///  * `b`, the switching height, is a closed form of (rung, scale) —
///    `_aisetUsePinnedChrome` never reads the measured chrome — so
///    it is identical in all 63 cells before and after ui-3 and no rung
///    moved;
///  * 0 NEW overflow cells: the 6 the final grid reports are all
///    horizontal and all pre-date this round — the same
///    6 are in the pre-ui-3 grid of the same recipe, so
///    they are the T-113 class (≤240 px at ≥2.5×),
///    record-only. The resting state is exception-free in every cell.
///
/// So the rungs below are kept VERBATIM, but on a different and
/// weaker basis than ui-r2b claimed: an over-stated
/// reserve only costs a fallback, which `_aisetUsePinnedChrome`'s
/// fail-safe direction prefers, while re-measuring the rungs to buy
/// slack back costs fallbacks in the compact cells. THESE NUMBERS
/// PROVE NO BOUND FOR FUTURE CHROME — at 11 px, ONE more
/// always-pinned row of this size drives X negative in 6 of the 63
/// cells (tightest ≈ −33 px at 500 px/1.0×), and the consequence is
/// not an overflow but the predicate STOPPING to pin those surfaces:
/// losing AISET-1's pinned chrome and the `b` stability above. Adding
/// chrome here is a decision, not a detail — see T-124
/// for the options (band-internal chrome costs no reserve; the 44 px
/// §40 hit floor is not tradeable).
/// Never quote the alternative formula Y = `b − measured worst chrome`
/// as reserve slack: Y = X + 180, because `b` also carries
/// [_kAisetChromeBandMinUsable] and [_kAisetChromeTreeFloor]; the
/// 180 px are floors, not margin. Per-cell grids, both formulas and the
/// identity check: the `proposal_ui_update1.md` §15 ui-3 ledger
/// ("Headroom").
class _AisetChromeReserveTable {
  const _AisetChromeReserveTable({required this.scales, required this.px});

  /// The measured text scalars, ascending.
  final List<double> scales;

  /// The measured uncapped-row px at each scalar, ascending.
  final List<double> px;

  /// The conservative reserve for text scale [scale]: the next
  /// measured rung at or above [scale], plus
  /// [_aisetChromeReserveMargin]. Above the table the LAST
  /// segment's slope is continued, which is an upper bound only for
  /// the rungs whose last segment IS their steepest — see the class
  /// doc for which those are and what the measured consequence is.
  double at(double scale) {
    for (var i = 0; i < scales.length; i++) {
      if (scale <= scales[i]) return px[i] + _aisetChromeReserveMargin(scale);
    }
    final n = scales.length - 1;
    final slope = (px[n] - px[n - 1]) / (scales[n] - scales[n - 1]);
    return px[n] + slope * (scale - scales[n]) +
        _aisetChromeReserveMargin(scale);
  }
}

/// The measured text scalars every bucket is stepped at.
const List<double> _kAisetChromeReserveScales = <double>[
  1.0,
  1.15,
  1.3,
  1.5,
  2.0,
  2.5,
  2.75,
  3.0,
  4.0,
];

/// One measured width rung of the envelope: the uncapped-row
/// heights measured at exactly [width].
class _AisetChromeReserveRung {
  const _AisetChromeReserveRung({
    required this.width,
    required this.px,
  });

  /// The form width these rungs were measured at.
  final double width;

  /// The measured rungs at [_kAisetChromeReserveScales].
  final List<double> px;
}

/// The measured envelope, NARROWEST FIRST, one entry per
/// measured width.
///
/// Why "the widest rung at or below [formWidth]" is an upper
/// bound and not a guess: these rows are wrapped text, and a wrapped
/// block is never TALLER at a wider width — more width means fewer
/// or equal lines at the same line height. So for a form of width F
/// and the largest measured rung s ≤ F,
/// `height(F) ≤ height(s) = px`. Choosing a narrower rung is also
/// safe (it only over-states); choosing a
/// WIDER rung is what produced UI1-02.
const List<_AisetChromeReserveRung> _kAisetChromeReserveRungs =
    <_AisetChromeReserveRung>[
  _AisetChromeReserveRung(
      width: 180,
      px: <double>[649, 765, 870, 1038, 1779, 2569, 2954, 3458, 6467]),
  _AisetChromeReserveRung(
      width: 240,
      px: <double>[526, 638, 760, 946, 1301, 1977, 2273, 2813, 4503]),
  _AisetChromeReserveRung(
      width: 320,
      px: <double>[440, 504, 613, 739, 1131, 1560, 1787, 2000, 3443]),
  _AisetChromeReserveRung(
      width: 360,
      px: <double>[386, 455, 546, 683, 1037, 1440, 1685, 1817, 3159]),
  _AisetChromeReserveRung(
      width: 500,
      px: <double>[351, 397, 438, 523, 725, 1064, 1252, 1528, 2359]),
  _AisetChromeReserveRung(
      width: 700,
      px: <double>[297, 323, 364, 425, 613, 837, 910, 1084, 1745]),
  // The form cap: a surface WIDER than this still wraps
  // the rows at exactly [_kAisetFormMaxWidth].
  _AisetChromeReserveRung(
      width: 840,
      px: <double>[277, 323, 348, 384, 541, 773, 829, 964, 1541]),
];

/// The step table of the measured envelope [px].
_AisetChromeReserveTable _aisetChromeReserveTable(List<double> px) =>
    _AisetChromeReserveTable(scales: _kAisetChromeReserveScales, px: px);

/// The headroom the reserve adds on top of the measured rung:
/// one wrapped caption line at the current scalar. It absorbs a
/// status or reveal message one run longer than the measured
/// fixture's and any rounding of the staircase, and it is what
/// keeps the claim "the rows can never exceed the reserve" rather
/// than "the rows equal the measured fixture".
double _aisetChromeReserveMargin(double scale) => 16 * scale;

/// The reserve the uncapped pinned rows need at the form
/// width [formWidth] (already capped by [_kAisetFormMaxWidth]) and
/// text scale [scale].
///
/// Over-stating the reserve costs a fallback (everything is still
/// reachable by scrolling); under-stating it costs a clipped or
/// overflowing chrome, which is the defect UI1-01/UI1-02 are
/// about — so the selected rung is always one measured at a
/// width AT OR NARROWER THAN [formWidth].
double _aisetChromeRowReserve(double formWidth, double scale) {
  // A form NARROWER than the narrowest rung (180) keeps that rung, which
  // OVER-states the reserve: pinning is then merely refused and the shipped
  // one-scroller shape is used — fail-safe, so do NOT "fix" it by
  // extrapolating below 180.
  var chosen = _kAisetChromeReserveRungs.first;
  for (final rung in _kAisetChromeReserveRungs) {
    if (rung.width > formWidth) break;
    chosen = rung;
  }
  return _aisetChromeReserveTable(chosen.px).at(scale);
}


/// The smallest band the pinned layout insists on: the status line
/// and its chips (~28 px at 1×) must stay readable, because the
/// conflict chip and the loaded-from note are the only surface
/// for those facts. A band capped to
/// nothing would hide them, which is worse than scrolling.
const double _kAisetChromeBandMinUsable = 60;

/// The smallest tree strip the pinned layout insists on (a few
/// readable rows).
const double _kAisetChromeTreeFloor = 120;

/// Whether to pin the chrome on a surface of
/// [surfaceHeight] × [formWidth] px at text scale [scale]: only while
/// the uncapped rows, a USABLE band and a readable
/// tree strip all fit, i.e. only while the pinned shape is
/// provably feasible with the measured reserve.
///
/// The decision is deliberately one-sided: an over-sized
/// reserve means the editor keeps the shipped one-scroller shape,
/// where every pinned piece is instead merely one
/// flick away — reachable, not clipped. An under-sized reserve is what
/// let UI1-02's `RenderFlex overflowed by 244 pixels on the bottom`
/// through, so the arithmetic here uses the measured step table
/// ([_aisetChromeRowReserve]) rather than a growth guess, and
/// [_aisetChromeBandHeight] clamps the band up to
/// [_kAisetChromeBandMinUsable] so the "pinned but the band is
/// nothing" state of UI1-01 cannot be produced even if a future
/// chrome row is added without re-measuring.
bool _aisetUsePinnedChrome(
        double surfaceHeight, double formWidth, double scale) =>
    surfaceHeight >=
    _aisetChromeRowReserve(formWidth, scale) +
        _kAisetChromeBandMinUsable +
        _kAisetChromeTreeFloor;

/// The ceiling of the pinned chrome band: the same rule the
/// sibling operation panels ship, clamped by what the uncapped rows
/// and the tree floor leave over, and NEVER below
/// [_kAisetChromeBandMinUsable] while the pinned shape is chosen.
///
/// The painted band is `min(this ceiling, its content)`:
/// `_ChromeBand` is a `ConstrainedBox` over a
/// `SingleChildScrollView`, so the box shrink-wraps while the content
/// fits and only the cap binds once it does not —
/// which is why the ceiling needs no knowledge of the content
/// height (measuring it would require a second layout pass
/// over a chrome whose height the document decides).
///
/// The two clamps are the two defects this slice fixes:
///
///  * UI1-01: an over-stated reserve (the old linear model below
///    ≈2.76× at compact widths) made `spare` small or negative, so the
///    cap fell under the height of the status line and its chips
///    and they were clipped to a sliver. The reserve is now the
///    measured step table ([_aisetChromeRowReserve]) and the
///    [_kAisetChromeBandMinUsable] floor below is a hard guard: a
///    pinned band is never smaller than a readable status line, and
///    the band's own inner scroll is what keeps a taller
///    chrome reachable.
///  * UI1-02: an UNDER-stated reserve (the same linear model above
///    ≈2.76×) let the predicate choose the pinned shape although the
///    uncapped rows plus a usable band plus the tree floor did not fit,
///    and the root `Column` hard-clipped the overflow. The predicate
///    now compares against the measured reserve, so a surface that
///    cannot host `minUsable band + rows + tree floor` falls back,
///    which in turn makes the `spare < 0` branch of this function
///    unreachable — it stays as belt-and-braces.
double _aisetChromeBandHeight(
  double surfaceHeight,
  double formWidth,
  double scale,
) {
  // The panels' own rule first: the band is never more than
  // 40 % of the surface or 600 px.
  var ceiling = surfaceHeight * _kAisetChromeViewportFraction;
  if (ceiling > _kAisetChromeMaxHeight) ceiling = _kAisetChromeMaxHeight;
  // What the uncapped rows and the tree floor leave over.
  final spare = surfaceHeight -
      _aisetChromeRowReserve(formWidth, scale) -
      _kAisetChromeTreeFloor;
  if (ceiling > spare) ceiling = spare;
  // The `spare < 0` case the doc above names, spelled
  // out so the guard is not mistaken for dead weight: pinning requires
  // `h >= reserve + 60 + 120`, i.e. `spare >= 60 > 0`, so this line
  // can only bind for a future caller that skips
  // `_aisetUsePinnedChrome`. Keep it (and do not read it as proof
  // that the reserve is exact — see the table above).
  if (ceiling < 0) ceiling = 0;
  // A band shorter than the status line is not a band, and
  // pinning is refused earlier (`_aisetUsePinnedChrome`)
  // whenever a usable band AND the tree floor do not
  // fit — so this floor only lifts a band whose surface really has
  // the room for it.
  if (ceiling < _kAisetChromeBandMinUsable) ceiling = _kAisetChromeBandMinUsable;
  return ceiling;
}

/// The default editor: the mandatory-usable tree of the document
/// with the minimal editable scalar path.
///
/// The minimal embedding shape of `SPEC.md` amendment 16:
///
/// ```dart
/// AisetEditor(controller: controller)
/// ```
///
/// The editor does NOT dispose [controller] — the host owns it
/// (amendment 18). While [AisetEditorController.snapshot] is null the
/// editor asks the controller to [AisetEditorController.load] once and
/// renders a placeholder meanwhile; a load failure leaves the
/// placeholder (the refusal itself reaches the host exactly like
/// any other command refusal; slice 3d's panels render the
/// document/validation state once a snapshot exists).
///
/// What the tree renders (slice 3b):
///
///  * every section/node of the AUTHORIZED view with its descriptor
///    title/description resolved for the controller's
///    locale ([AisetEditorController.locale]), and distinct row
///    treatments for the six leaf states of `SPEC.md` amendment 2
///    (absent / explicit null / false / 0 / "" / default-applied —
///    see `bindings.dart`);
///  * the indicator set of amendment 15 derivable from public state:
///    required, read-only, const, secret (`SPEC_.md` amendment 44:
///    a secret the principal may not read renders value HIDDEN +
///    label + reason, NEVER value text; a readable one renders a
///    fixed mask with an explicit reveal action), default-applied,
///    and the invalid-on-disk marker the snapshot's own error issues
///    carry;
///  * expand/collapse of every container honoring the controller's
///    expandAll/collapseAll view hints, with per-row taps;
///  * the inline scalar editor for a typed leaf: commit stages an
///    [AisetOperationKind.set] through the controller and opens the
///    service's [AisetEditorController.validatePending]; staged rows
///    carry a pending badge and per-path error chips come from
///    [AisetEditorController.lastValidation];
///  * the absent-keys view behind the controller's showAbsent flag:
///    declared-but-absent children render as rows with a DISABLED
///    'add'-style placeholder affordance (the real add/remove/rename/
///    move command UI is slice 3c).
///
/// What slice 3d adds:
///
///  * the search bar and its live results panel
///    (`editor_search.dart`): the rows are the controller's
///    `search` output rendered verbatim — no second filtering, no
///    bypass (`SPEC_.md` amendment 42, SEC-01) — and only
///    amendment 44's mask is a presentation decision made here;
///  * the reveal flow: tapping a result or an issue's Reveal calls
///    [AisetEditorController.revealPath] and expands the target's
///    ancestors in the WIDGET's expansion state (the controller
///    owns no per-row expansion — see
///    [_AisetEditorState._reveal]), briefly highlights the target
///    row, and answers a withheld/redacted/absent/undeclared path
///    with its honest reason string;
///  * the diagnostics panel (`editor_status.dart`): the snapshot's
///    issues, the current validation's issues, and the issues of
///    a refused Apply, each with its path and a Reveal button;
///  * the extended status line: the dirty chip, the conflict chip
///    (which links to the banner — the banner keeps its single
///    owner in `editor_toolbar.dart`), the stale-validation
///    notice, the non-`file` loaded-from note, and one owner for
///    the invalid-on-disk display.
///
/// Extension points stay deliberately minimal per `SPEC.md`
/// amendment 17 (the full override system is NOT this slice): the
/// [rowDecorator] slot wraps each row's default content without
/// copying the row implementation, and the row builders dispatch on
/// the node's semantic type — the 3e renderer/override registry plugs
/// into the same seam without the widgets changing.
class AisetEditor extends StatefulWidget {
  /// The editor over [controller].
  const AisetEditor({
    super.key,
    required this.controller,
    this.rowDecorator,
    this.exportSink,
    this.importReader,
  });

  /// The headless controller this presentation reads and commands
  /// through.
  final AisetEditorController controller;

  /// DECISION(minimal-slots): the only slot this slice opens — it
  /// wraps a node row's default content (a decorator in amendment
  /// 17's sense) without copying the row implementation. Null renders
  /// the default content unchanged.
  final Widget Function(BuildContext context, String path, Widget defaultContent)? rowDecorator;

  /// The host-injected export destination seam (slice
  /// UI-3, `proposal_stage4_service_operations.md` §D0/§D2, `SPEC.md`
  /// amendment 12). When non-null the `operations-export` overflow entry
  /// becomes enabled and the Export panel writes through
  /// it — ALWAYS through this seam, never through the default below.
  ///
  /// When null, §9's resolution `C1` decides per platform
  /// (`proposal_ui_update1.md`): a BROWSER build engages the library's
  /// own default sink, a plain `<a download>` of the copy, so a
  /// web host gets a working Export with no wiring. On every
  /// other platform (VM, desktop, Android) a plugin-free default is
  /// impossible — the library owns no host IO — so null there
  /// still means the entry renders disabled with the
  /// `hintExportDisabled` ARB hint per §D0's rule: a missing seam means a
  /// disabled command, never a fake. See `src/io/web_io_facade.dart`.
  final AisetExportSink? exportSink;

  /// The host-injected import source seam (slice UI-4a,
  /// `proposal_stage4_service_operations.md` §D0/§D1, `SPEC.md`
  /// amendment 12). When non-null the `operations-import` overflow entry
  /// becomes enabled and the Import panel reads its source through
  /// it — ALWAYS through this seam, never through the default below.
  ///
  /// When null, §9's resolution `C1` decides per platform
  /// (`proposal_ui_update1.md`): a BROWSER build engages the library's own
  /// default reader, a plain hidden file input
  /// (`<input type="file">`), whose `cancel` answer is the same IO-06 user
  /// cancel this seam documents. On every other platform a
  /// plugin-free default is impossible, so null there still means the entry
  /// renders disabled with the `hintImportDisabled` ARB hint per §D0's rule:
  /// a missing seam means a disabled command, never a fake. The §D4
  /// "use the recovered copy" hand-off keeps winning over BOTH this seam and
  /// the default. See `src/io/web_io_facade.dart`.
  final AisetImportSourceReader? importReader;

  @override
  State<AisetEditor> createState() => _AisetEditorState();
}

class _AisetEditorState extends State<AisetEditor> {
  /// The pointer whose inline scalar editor is open, or `null`.
  String? _editingPath;

  /// The container pointer whose inline ADD mini-form is open
  /// (slice 3c), or `null`.
  String? _addingPath;

  /// The object-member pointer whose inline RENAME mini-form is
  /// open (slice 3c), or `null`.
  String? _renamingPath;

  /// Whether the pending-draft panel is expanded (slice 3c).
  bool _draftExpanded = true;

  /// Whether the GLOBAL technical-details disclosure is open
  /// (`proposal_1.md` VISUAL row 2: "keep technical keys/types available
  /// in details without hiding security, read-only or error states").
  ///
  /// ONE flag for the whole tree, default CLOSED so the first thing a
  /// reader sees is the human label and its value rather than
  /// `Volume volume 0 int`. Open, every row also renders
  /// `row-key:<pointer>` in its name column and `row-type:<pointer>` in
  /// its indicator group — the same widgets and the same keys as before,
  /// so nothing is renamed and nothing is reachable only
  /// one way.
  ///
  /// Deliberately NOT the state the security/visibility gate lives in:
  /// a secret, read-only, required, const, pending or invalid indicator
  /// renders whatever this says (see
  /// `_NodeRow._metadata`), and the descriptor's own help line is not
  /// technical data either.
  ///
  /// A view preference like [_draftExpanded]: it is
  /// reset by no reload, no controller swap and no apply, and toggling it
  /// touches no draft and no focus — the row subtree is rebuilt in
  /// place under the same `node-row:` keys.
  bool _technicalDetails = false;

  /// Whether the search-results panel is expanded (slice 3d).
  bool _searchExpanded = true;

  /// Whether the diagnostics panel is expanded (slice 3d).
  bool _diagnosticsExpanded = true;

  /// Whether the read-only raw source panel is expanded (slice 4d,
  /// `SPEC.md` amendment 14). The source/descriptor texts are held
  /// ONLY while the panel is open: closing drops both buffers, so no
  /// secret-bearing source bytes linger in widget state after the user
  /// hides the view.
  bool _sourceExpanded = false;

  /// Whether a source/descriptor load is in flight (slice 4d).
  bool _sourceLoading = false;

  /// The loaded raw source text (slice 4d), or `null` for "no view":
  /// withheld by SEC-01, ungated by `readSource`, or a read
  /// failure. NEVER a partial or re-encoded copy.
  String? _sourceText;

  /// The loaded descriptor source text (slice 4d), or `null` when the
  /// principal lacks `descriptorRaw` or the read failed.
  String? _descriptorText;

  /// Whether the descriptor sub-section body is expanded (slice 4d).
  bool _descriptorExpanded = true;

  /// The generation counter of the source fetches (slice 4d): closing
  /// the panel, re-opening it, and a controller swap bump it, so an
  /// in-flight fetch from a superseded request can never write
  /// its buffers into a newer view.
  int _sourceRequestId = 0;

  // -- the editable raw source (round ui-r3, `proposal_ui_update1.md` §8) ----

  /// Whether the source panel is the EDITOR rather than the read
  /// view. Per-document presentation state, so every
  /// lifecycle reset that closes the panel drops it with it.
  bool _sourceEditing = false;

  /// The text the last validate/save round trip acted on. It is
  /// reported by the body's `onChanged` and is what
  /// the dry run and the commit are measured over — the panel is
  /// deliberately NOT re-read through a controller
  /// `TextEditingController` because that would thread a mutable
  /// buffer through `_SourcePanel`'s stateless shape.
  String? _sourceDraft;

  /// Whether a §8 validate/save round trip is in flight (the
  /// one-command-at-a-time posture `_validate`/`_apply` already use).
  bool _sourceBusy = false;

  /// The problems the last §8 dry run answered with (pointer + rule +
  /// core message only — amendment 26 forbids a configured value).
  List<String> _sourceProblems = const <String>[];

  /// The one-line §8 outcome, and whether it is a refusal.
  String? _sourceStatus;
  bool _sourceStatusIsError = false;

  /// The §8 dirty-guard presentation is owned by the seam: this
  /// is the owner's "I am asking" flag, dropped as soon as
  /// the surface dismisses (see [_dismissSourceGuard]).
  bool _sourceGuardShowing = false;

  /// The §8 review the last settled dry run answered with. It is the
  /// ONLY thing `Save` may hand to the commit: the core
  /// drives its conditional write from [AisetImportReview.base], so a
  /// store that moved after the review is refused
  /// `REVISION_CONFLICT` (`proposal_1.md` item 1). Dropped by every
  /// keystroke, every re-validate, every Cancel/close and every
  /// refused commit — a commit that could run without it is the defect
  /// this field exists to prevent.
  AisetImportReview? _sourceReview;

  /// Whether the `toolbar-tools` menu (`proposal_ui_update1.md` §7) is
  /// open. The state lives HERE — not in the toolbar widget — exactly
  /// as the retired `toolbar-operations` bit did, so the lifecycle hooks
  /// that reset the rest of the view (a reload, a controller swap,
  /// and, in the inline fallback only, a tap on the tree body) close
  /// it from one place. The other two entry points of §D0's rule are
  /// the seam's own: its scrim/barrier and the system back gesture
  /// both end in the toolbar's `onClose`.
  bool _toolsExpanded = false;

  /// Whether the inline Export panel is expanded (slice UI-3,
  /// `SPEC.md` amendment 12, §D2). The exported copy and every
  /// outcome live ONLY in the panel's own `State`; removing
  /// the widget on close disposes them, so no document-derived copy
  /// outlives the panel (§D0's close rule, met structurally here).
  /// A non-null [AisetEditor.exportSink] is what makes the
  /// `operations-export` entry able to open it; with no seam the entry
  /// stays disabled.
  bool _exportExpanded = false;

  /// Whether the inline Import panel is expanded (slice UI-4a,
  /// `SPEC.md` amendment 12, §D1). The picked source, the dry-run
  /// preview and the commit answer live ONLY in the panel's own
  /// `State`; removing the widget on close disposes them, so no
  /// document-derived copy outlives the panel (§D0's close rule, met
  /// structurally here). A non-null [AisetEditor.importReader] is what makes
  /// the `operations-import` entry able to open it; with no seam the
  /// entry stays disabled.
  bool _importExpanded = false;

  /// Whether the inline Last-known-good panel is expanded (slice UI-5,
  /// `SPEC.md` amendments 11/14, §D4). The query result and its authorized
  /// copy live ONLY in the panel's own `State`; removing the widget on close
  /// disposes them, so no recovered copy outlives the panel (§D0's close
  /// rule, met structurally here). Unlike Import/Export this command has NO
  /// host seam — §D4 makes it always available and run on demand — so
  /// nothing gates the entry.
  bool _lkgExpanded = false;

  /// The recovered copy handed to the Import review by the LKG panel's
  /// "Use the recovered copy as Import source" command (§D4). It is held HERE,
  /// in the editor, because it must survive the LKG panel's own close (the
  /// hand-off opens the Import panel) and it must not outlive
  /// THAT panel: [_closeImport] and both lifecycle resets drop
  /// it with `_importExpanded` (§D0's buffer rule).
  ///
  /// While it is non-null it is the import SOURCE and it WINS over the host's
  /// [AisetEditor.importReader] seam — the point of §D4's escape hatch is that
  /// a host without a picker can still feed a recovered copy through the full
  /// §D1 review. It is held for as long as the panel it feeds is open
  /// (`ImportPanel` reads its source synchronously during build, so the
  /// reader cannot clear it there), and [_closeImport] plus both
  /// lifecycle resets drop it — never outliving the panel, per §D0.
  AisetImportSourceResult? _lkgImportSource;

  /// Whether the inline Doctor panel is expanded (slice UI-2a,
  /// `SPEC.md` amendment 14, §D3). Like the 4d raw view, the
  /// diagnosis report is document-derived and is held ONLY
  /// while the panel is open: closing drops both buffers (§D0's
  /// generation-guard rule).
  bool _doctorExpanded = false;

  /// Whether a report-only diagnosis is in flight (slice UI-2a).
  bool _doctorLoading = false;

  /// The loaded report-only diagnosis (slice UI-2a), or `null`
  /// while it has not arrived. Never a re-interpretation of it: the
  /// panel renders the core's own pointers, rules, messages and
  /// reasons verbatim.
  AisetDoctorReport? _doctorReport;

  /// Why the diagnosis could not run (slice UI-2a): the
  /// `AisetFailure` the service THREW for this call — an unregistered
  /// document, or `FORBIDDEN` for a principal without
  /// `settings_read_effective` (§D3: a thrown refusal is rendered, never
  /// allowed to escape the widget). `null` when the report arrived.
  AisetFailure? _doctorFailure;

  /// The generation counter of the doctor fetches (slice UI-2a), the
  /// exact `_sourceRequestId` pattern: closing the panel, re-opening
  /// it, a controller swap and a revision change all bump
  /// it, so an in-flight diagnosis of a superseded state can never
  /// write its report into a newer view.
  int _doctorRequestId = 0;

  /// The repair classes the user selected (slice UI-2b, §D3's "fix
  /// selection"). Immutable and ALL OFF by default: no class is applied
  /// without a user command (amendment 13), and the report-only diagnosis
  /// never sends a `fix` argument at all.
  Set<AisetDoctorFixClass> _doctorSelected = const <AisetDoctorFixClass>{};

  /// Whether a repair apply is in flight (slice UI-2b). Mirrors the
  /// toolbar's `_busy` posture: the flag guards a double tap and is
  /// what disables every repair control while the batch runs.
  bool _doctorApplying = false;

  /// The revision token a successful apply produced (slice UI-2b),
  /// or `null`. It survives the §D0 revision-change buffer drop on
  /// purpose: the reload it triggers re-diagnoses the document, and the
  /// user still needs to see WHAT happened.
  String? _doctorOutcomeOk;

  /// The stable code of a refused APPLY (slice UI-2b) — e.g. the
  /// `REVISION_CONFLICT` the service THROWS when the store moved since the
  /// diagnosis. Deliberately separate from [_doctorFailure], which is
  /// UI-2a's refusal of the DIAGNOSIS itself.
  String? _doctorOutcomeErr;

  /// Finding T4-02 (§D3): the core's verbatim REVISION_CONFLICT
  /// reason — `service.dart`'s refused-commit message,
  /// copied EXACTLY so that a future change to the core's wording
  /// surfaces as a visible reference rather than a silently dead
  /// comparison.
  ///
  /// Why a message string is load-bearing here at all: for a
  /// DELEGATED WRITE the conflict is part of the batch's reported
  /// skip rows, not a thrown [AisetFailure], so the `on AisetFailure`
  /// catch of [_doctorApply] never runs for it (see that method).
  static const String kDoctorConflictSkipReason =
      'The document changed while the candidate was prepared; re-read before saving';

  /// The query buffer of the search field (slice 3d). Owned by the
  /// STATE — not the panel widget — so a controller
  /// notification (stage/validate) rebuilds the tree without
  /// clearing what the user typed (`SPEC.md` amendment 17's
  /// input preservation), and the live results re-run
  /// against it on every keystroke.
  final TextEditingController _search = TextEditingController();

  /// The last reveal feedback line (slice 3d), or `null` for no
  /// message. A non-found reveal sets it; a found reveal, a new
  /// query and the clear button drop it.
  String? _revealMessage;

  /// The pointer whose row a reveal last
  /// highlighted, while the highlight is pending its timer.
  String? _highlightPath;
  Timer? _highlightTimer;

  /// The issues of the LAST refused/failed Apply
  /// (slice 3d): applyPending clears the remembered validation,
  /// so without keeping this result the diagnostics panel
  /// would go empty exactly when the reason matters. A
  /// successful apply, a new stage/clear and a
  /// reload drop it.
  AisetApplyOutcome? _lastApply;

  /// The identity of the conflict whose banner the user
  /// dismissed with keep-staged. The controller keeps
  /// `conflict != null` (the draft survives); this is
  /// presentation only, and a NEW conflict (a different
  /// revision pair) re-surfaces the banner.
  String? _dismissedConflictKey;

  /// The toolbar status line, or `null` for
  /// no message. Set by a Validate/Apply/Reload command.
  String? _statusMessage;
  bool _statusIsError = false;

  /// The controller's external-refresh count as
  /// last observed. 4f (`SPEC.md` amendment 8) uses the
  /// move of that counter — which happens ONLY on a live reload
  /// from another window's commit — as the one signal for the
  /// status line, so the widget re-derives no security or revision
  /// state of its own (HUI-09).
  int _externalRefreshSeen = 0;

  /// Whether a toolbar command is in flight (blocks
  /// re-entrancy; the service serializes commits regardless).
  bool _busy = false;

  /// The readable-secret rows whose value is explicitly revealed
  /// (`SPEC_.md` amendment 44: reveal is an explicit action, never the
  /// default). Only pointers whose value the principal may already
  /// read enter this set — a hidden secret has no reveal affordance to
  /// set it with, so no reveal here ever discloses a value the
  /// service withheld.
  final Set<String> _revealed = <String>{};

  /// Per-row expansion state layered on the controller's view hints
  /// (see [_openContainerSet]).
  final Set<String> _collapsed = <String>{};
  final Set<String> _openExplicitly = <String>{};

  /// The hint values the expansion sets were last synced to, so an
  /// expandAll/collapseAll command resets the other layer once.
  bool _lastAllExpanded = false;
  bool _lastAllCollapsed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    // 4f: baseline the external-refresh counter so a controller
    // that already live-refreshed does not paint a status
    // line the moment it is mounted (see [_trackExternalRefresh]).
    _externalRefreshSeen = widget.controller.externalRefreshCount;
    if (widget.controller.snapshot == null) {
      _loadInitial();
    }
  }

  @override
  void didUpdateWidget(AisetEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      // 4f: the counter belongs to the new controller; re-baseline it
      // silently with the rest of the per-document state.
      _externalRefreshSeen = widget.controller.externalRefreshCount;
      _editingPath = null;
      _addingPath = null;
      _renamingPath = null;
      _revealed.clear();
      _revealMessage = null;
      _lastApply = null;
      // Slice UI-1: the tools menu is per-document presentation state;
      // a swap closes it with everything else.
      _toolsExpanded = false;
      // Slice 4d: the raw view is per-document state;
      // a swap supersedes any in-flight fetch and drops the buffers.
      _sourceRequestId++;
      _sourceExpanded = false;
      _sourceLoading = false;
      _sourceText = null;
      _descriptorText = null;
      // Slice UI-2a: same rule for the diagnosis report.
      _doctorRequestId++;
      _doctorExpanded = false;
      _doctorLoading = false;
      _doctorReport = null;
      _doctorFailure = null;
      // Slice UI-2b: the repair half is per-document state too.
      _doctorSelected = const <AisetDoctorFixClass>{};
      _doctorApplying = false;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
      // Slice UI-3: the Export panel is per-document view state; a
      // swap closes it (its own `State.dispose()` drops the copy).
      _exportExpanded = false;
      // Slice UI-4a: the Import panel is per-document view state too; a
      // swap closes it (its own `State.dispose()` drops source + preview).
      _importExpanded = false;
      // Slice UI-5: the LKG panel is per-document view state too, and the
      // recovered copy handed to the Import review is document-derived — both
      // go with the swap (§D0's close rule).
      _lkgExpanded = false;
      _lkgImportSource = null;
      _setSearchQuery('');
      if (widget.controller.snapshot == null) {
        _loadInitial();
      }
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _search.dispose();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// Rebuilds on every controller notification. The notification
  /// carries no payload and NOTHING here resets the inline editor: a
  /// stage/validate notification must not destroy the input buffer
  /// (`SPEC.md` amendment 17). The editor closes by commit, cancel, or
  /// a controller swap; a committed document change swaps the row's
  /// binding, and the staged echo replaces the value column.
  ///
  /// Slice 3d: a DRAFT-EPOCH change drops the remembered refused
  /// apply (its issues described the batch as it
  /// was), and a snapshot-revision change drops a stale reveal
  /// message and highlight.
  void _onControllerChanged() {
    if (!mounted) return;
    final controller = widget.controller;
    _trackExternalRefresh(controller);
    if (controller.draftEpoch != _draftEpochSeen) {
      _draftEpochSeen = controller.draftEpoch;
      _lastApply = null;
    }
    final revision = controller.snapshot?.sourceRevision;
    if (revision != _snapshotRevisionSeen) {
      _snapshotRevisionSeen = revision;
      _revealMessage = null;
      _highlightPath = null;
      // Slice 4d: the raw view shows what was JUST
      // loaded — an adopted revision change drops the
      // old buffers (and any in-flight fetch of the old
      // state) and re-reads while the panel is open. The re-read
      // also covers the "hidden note shown, source became
      // visible" direction, so no `if (buffer != null)`
      // guard decides whether the view refreshes.
      if (_sourceExpanded || _sourceLoading) {
        _sourceRequestId++;
        _sourceText = null;
        _descriptorText = null;
        _sourceLoading = _sourceExpanded;
        if (_sourceExpanded) {
          final generation = _sourceRequestId;
          unawaited(_loadSourceView(generation));
        }
      }
      // Slice UI-2a: the same §D0 rule for the diagnosis — a
      // report describes the revision it was made at, so an
      // adopted revision change drops it and re-diagnoses behind
      // the guard while the panel is open.
      if (_doctorExpanded || _doctorLoading) {
        _doctorRequestId++;
        _doctorReport = null;
        _doctorFailure = null;
        _doctorLoading = _doctorExpanded;
        if (_doctorExpanded) {
          final generation = _doctorRequestId;
          unawaited(_fetchDoctor(generation));
        }
      }
      // Finding T4-01 (CRITICAL) §D0's rule for the three panels that
      // hold a NON-refetchable buffer. Unlike the two views above, Export,
      // Import and LKG cannot re-fetch here: an Export copy is a
      // one-shot product of the revision it was made at, and an Import
      // source and an LKG recovered copy are host-provided hand-offs. §D0
      // gives such a buffer exactly one honest treatment — close
      // the panel, which drops it. The close runs from
      // [_trackExternalRefresh], which is where the controller's own
      // "another window moved this document" fact lands; see that
      // method for why the decision cannot be made here.
    }
    setState(() {});
  }

  int _draftEpochSeen = 0;
  String? _snapshotRevisionSeen;

  /// The 4f affordance (`SPEC.md` amendment 8): when the
  /// controller reports a LIVE refresh — a commit from another
  /// window arrived as a change event and the controller reloaded from
  /// it — say so on the status line, one-shot, no dialog,
  /// no Overlay (§D0).
  ///
  /// The trigger is the controller's own [externalRefreshCount]
  /// moving: the counter bumps ONLY inside the controller's
  /// 4f subscription listener after a reread actually moved
  /// the revision, so a user's Apply/Reload, a
  /// dirty editor whose refresh the amendment-8
  /// rule defers, and a suppressed secret event all leave
  /// it alone and leave the status line alone. The widget therefore
  /// re-derives no revision, permission or security
  /// state (HUI-09) — it only relabels an event the
  /// controller already decided was an external refresh.
  ///
  /// The label: a reload just ran and adopted fresh
  /// state, which is exactly what the existing `actionReload`
  /// chrome names (the manual Reload command renders
  /// the same word for the same operation). No new ARB key is
  /// invented here, and nothing the user did not see is claimed.
  ///
  /// Finding T4-01 (CRITICAL, `proposal_stage4_service_operations.md`
  /// §D0): the same counter is the one honest trigger for
  /// closing the panels whose buffer a live move
  /// makes stale. Slice 4f made the revision move SPONTANEOUSLY under an
  /// open panel, so a preview, an Export copy or a handed recovered copy
  /// made at the OLD revision can now sit on screen over a document
  /// it no longer describes — and an armed Import commit would present a
  /// stale base. §D0: a revision change while a panel is open bumps the
  /// epoch, drops the buffers and REFETCHES behind the guard, OR closes the
  /// panel when the buffer cannot be refetched. The Source and Doctor
  /// views take the re-fetch branch in [_onControllerChanged] (their
  /// body is re-derivable from the service). Export, Import and
  /// LKG hold a NON-refetchable buffer: an Export
  /// copy is a one-shot product of the revision it was made at, and an
  /// Import source and an LKG recovered copy are host-provided
  /// hand-offs. The honest treatment of such a buffer is to
  /// close the panel, which drops it (each panel's own
  /// `State.dispose()` clears its state and bumps its generation guard, so
  /// an in-flight dry run or fetch is abandoned too). This mirrors
  /// [_reload] and the controller-swap treatment exactly.
  ///
  /// WHY HERE AND NOT IN THE [_onControllerChanged] REVISION BRANCH:
  /// that branch fires for EVERY revision move, including the ones the
  /// user asked for — a stored Import commit, a Doctor Apply, the
  /// stale rung's Reload & review, the Reload button. Closing there would
  /// throw away the very panel the command in flight is
  /// answering, destroying the §D1 state 4 outcome and
  /// §D3's REVISION_CONFLICT rung (both pinned by UI4a-04 and the
  /// UI-2b suite). Those self-initiated moves are exactly what the
  /// controller does NOT count here: [externalRefreshCount]
  /// bumps only on the other-window path. A dirty editor's
  /// deferred refresh likewise leaves the counter alone, so
  /// its panels stay open.
  void _trackExternalRefresh(AisetEditorController controller) {
    final count = controller.externalRefreshCount;
    if (count == _externalRefreshSeen) return;
    _externalRefreshSeen = count;
    _setStatus(chromeOf(context).actionReload, isError: false);
    // Finding T4-01 (revised): the panel's OWN listener in
    // `import_panel.dart` now re-previews (or the Export/LKG
    // panel re-derives) on any base move while reviewing,
    // and IGNORES the echo of its own commit by phase. Forcing a
    // close here was the wrong tool: it dismissed the
    // panel mid-`import-done` on the self-echo (breaking showcase
    // 4g-03), and Import/Export/LKG are all re-derivable behind a
    // guard, exactly like Source/Doctor. So the honest §D0 branch is
    // REFETCH, and that lives with each panel.
  }

  Future<void> _loadInitial() async {
    try {
      await widget.controller.load();
    } on AisetFailure {
      // The editor keeps its placeholder; surfacing the refusal as a
      // panel is the 3d error display. A host that wants the failure
      // itself awaits controller.load() before mounting.
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    _syncExpansionHints(controller);
    final snapshot = controller.snapshot;
    if (snapshot == null) {
      return ensureHostBasics(
        // The paint (and the chrome) must resolve INSIDE the
        // injected host basics: the editor's own `context` sits
        // ABOVE the fallback Theme [ensureHostBasics] may
        // inject, and a bare tree must paint the shipped
        // tokens, not Material's internal fallback.
        Builder(
          builder: (context) =>
              _withShellTextDefaults(context, const _StatusPlaceholder()),
        ),
      );
    }
    final model = _buildTreeModel(
      snapshot: snapshot,
      descriptor: controller.descriptor,
      showAbsent: controller.showAbsent,
    );
    final openContainers = _openContainerSet(model);
    final order = _visibleOrder(model, openContainers);
    final staged = _stagedSets(controller.pendingOperations);
    final structural = _stagedTargets(controller.pendingOperations);
    final errorsByPath = _currentErrorPaths(controller);
    final conflict = controller.conflict;
    final showConflictBanner =
        conflict != null && _conflictKey(conflict) != _dismissedConflictKey;
    final currentValidation = controller.lastValidation;
    final validationForPanel = currentValidation != null &&
            controller.validationIsCurrent(currentValidation)
        ? currentValidation
        : null;
    final diagnostics =
        _diagnosticsOf(chromeOf(context), snapshot, validationForPanel, _lastApply);
    final ownership = _invalidOwnership(snapshot);
    final bannerShowsInvalid = ownership == _InvalidOwnership.banner;

    // Slice UI-1: the toolbar is built apart from the body
    // rows because it sits OUTSIDE the overflow's tap-outside
    // region (the `Listener` below wraps only the body), so a tap
    // on `More` toggles instead of closing and immediately
    // re-opening.
    final toolbar = _DraftToolbar(
      controller: controller,
      onApply: _apply,
      onValidate: _validate,
      onReload: _reload,
      onSourceToggle: _toggleSource,
      // §7: the disclosure lives in the command run. Its STATE is
      // still the editor's (`_technicalDetails`), so a reload or a
      // controller swap keeps resetting it exactly as before.
      detailsExpanded: _technicalDetails,
      onDetailsToggle: () =>
          setState(() => _technicalDetails = !_technicalDetails),
      toolsExpanded: _toolsExpanded,
      onToolsToggle: _toggleTools,
      onToolsClose: _closeTools,
      onDoctor: _openDoctor,
      // §D0: with no host sink seam the entry stays a disabled
      // command, never a fake one.
      onExport: _exportSink == null ? null : _openExport,
      // §D0: with no reader seam the import entry stays a disabled
      // command, never a fake one.
      onImport: _importReader == null ? null : _openImport,
      // §D4: the LKG command has NO host seam at all — it is a live read-only
      // query of the backup chain, so it is wired UNCONDITIONALLY exactly like
      // the Doctor entry. Per-principal gating is not chrome here:
      // `loadLkg` THROWS `FORBIDDEN` for a principal without
      // `settings_load_lkg` and the panel renders the refusal (§D0).
      onLkg: _openLkg,
    );
    // AISET-1 (`local_aiset_bug_report1.md`): the editor is PINNED
    // CHROME above a SCROLLING TREE instead of ONE
    // `SingleChildScrollView` of everything — the report's first
    // suggested shape, `Column([toolbar, banners, search field,
    // Expanded(<tree scroll>)])`, with the banners in one bounded
    // band. See `build`'s return for the widget geometry;
    // these are its row groups:
    //
    //  * `toolbar` — the command run, FIRST, and never capped or
    //    scrolled: this is AISET-1's "the only way to Apply/Validate
    //    or search is lost while reading a long tree". Since
    //    `proposal_ui_update1.md` §7 it also carries the
    //    technical-details disclosure, and its single overflow
    //    (`toolbar-tools`) is presented through the §2 seam, so it
    //    FLOATS over the tree instead of laying out under this row and
    //    pushing the content down — which is what the two retired
    //    inline overflow lists did.
    //  * `panelRows` + `statusRows` + `conflictRows`
    //    (`aiset-editor-chrome` + `aiset-editor-chrome-scroll`
    //    when pinned) — the operation panels of §D0's "between the
    //    toolbar and the tree", the status line and chips and the
    //    conflict banner: the chrome whose height the DOCUMENT decides
    //    (a Doctor report, an import review), so this is the ONE
    //    capped area — see `_ChromeBand` for the ceiling rule and the
    //    reason the two rows named by the report are deliberately
    //    left out of it.
    //  * `bodyRows` — the content inside `aiset-editor-scroll` →
    //    `aiset-editor-body`: the hits of the current query (the
    //    other half of the split search panel: see
    //    `editor_search.dart`), the pending-draft and diagnostics
    //    panels, the document banner and every node row. This is the
    //    ONLY thing a wheel or a drag scrolls in the
    //    pinned shape; the fallback scrolls everything in one
    //    `aiset-editor-scroll`.
    //
    // `searchField` is the one uncapped ENTRY-POINT row of its
    // own (report2/AISET-5: a view command that scrolls away is a
    // command the reader cannot find): pinned it stacks between the
    // band and the tree, in the fallback it keeps its shipped slot,
    // and either way it renders EXACTLY ONCE. §7's second entry
    // point, the technical-details disclosure, is now a control of
    // the `toolbar` row, so it is pinned by being in the first
    // row rather than by being one of its own.
    //
    // The band, the search field and the tree each
    // carry the SAME `_onBodyPointerDown` tap-outside
    // `Listener` the single pre-AISET-1 body column wrapped, so a
    // pointer-down anywhere but the command run still closes the
    // `More` overflow while the toolbar — `More` itself and the
    // entries of its open list — keeps its own gesture and TOGGLES
    // instead of close-then-reopen (the earlier toolbar slice's rule,
    // unchanged).
    final panelRows = <Widget>[
      // Source is a BOUNDED panel (its body has
      // its own fixed-height viewport) and the four
      // operation panels are the shared `AisetEditorPanel`
      // scaffold, capped at min(40 % viewport, 600 px)
      // and self-scrolling (`editor_panel.dart`). An open
      // panel therefore costs the tree a bounded strip
      // instead of pushing it off-stage, which is what makes it
      // safe to pin here (AISET-1 asked for pinned chrome, not for
      // a chrome that eats the screen).
      if (_sourceExpanded)
        _SourcePanel(
          loading: _sourceLoading,
          sourceText: _sourceText,
          descriptorText: _descriptorText,
          descriptorExpanded: _descriptorExpanded,
          onToggleDescriptor: () =>
              setState(() => _descriptorExpanded = !_descriptorExpanded),
          // ui-r3 §8: the editable raw source.
          editing: _sourceEditing,
          canEdit: controller.canWrite,
          busy: _sourceBusy,
          onEdit: _requestSourceEdit,
          onSourceChanged: _onSourceDraftChanged,
          onValidateText: _sourceValidate,
          onSaveText: _sourceSave,
          onCancelEdit: _sourceCancelEdit,
          problems: _sourceProblems,
          statusText: _sourceStatus,
          statusIsError: _sourceStatusIsError,
        ),
      // The §8 dirty guard, presented through the §2 seam. It is a
      // SIBLING of the panel rather than part of it: the panel is the
      // read view while the guard is up, and the seam chooses host
      // dialog / floating surface / inline by itself.
      AisetChrome.presentPanel(
        context,
        keyName: 'source-dirty-guard',
        titleText: chromeOf(context).titleSourceSection,
        body: _DoctorLine(
          text: chromeOf(context).sourceDirtyGuard,
          keyName: 'source-dirty-guard-message',
          color: AisetPaint.of(context).error,
        ),
        visible: _sourceGuardShowing,
        onClose: _dismissSourceGuard,
      ),
      // Slice UI-2a: the Doctor report is a body-slot panel
      // stacked between the toolbar and the tree, exactly the
      // §D0 placement, and it is the one panel the shared
      // `AisetEditorPanel` scaffold renders (the 4d Source
      // panel deliberately keeps its own shape, §D5).
      if (_doctorExpanded)
        _DoctorPanel(
          loading: _doctorLoading,
          report: _doctorReport,
          failure: _doctorFailure,
          onClose: _closeDoctor,
          onReveal: _reveal,
          // Slice UI-2b: the repair half of §D3.
          selected: _doctorSelected,
          applying: _doctorApplying,
          outcomeOk: _doctorOutcomeOk,
          outcomeErr: _doctorOutcomeErr,
          canWrite: controller.canWrite,
          onToggleClass: _toggleDoctorClass,
          onSafeRepair: _doctorSafeRepair,
          onApply: _doctorApply,
          onReloadReread: _doctorReloadReread,
          onReread: _doctorReread,
        ),
      // Slice UI-3: the Export panel is a body-slot panel on the
      // shared scaffold (§D0), stacked between the toolbar and the
      // tree exactly like Doctor. The sink is the
      // `AisetEditor.exportSink` seam; it is non-null whenever
      // this panel can be open (`_openExport` is reachable only
      // through the enabled entry).
      // ui-r4b (`proposal_ui_update1.md` §9, ruling `UIR4-F1`): the Export
      // panel is PRESENTED through the §2 seam instead of rendering its
      // own scaffold. `ExportPanel` is now the BODY; the title and the
      // close affordance are THIS call's arguments, so the seam's inline path
      // (path 3) issues the very `AisetEditorPanel(titleText, hintText, body,
      // onClose)` call the panel used to make itself — a bare host's
      // pixels therefore cannot move, and a host with Material chrome gets
      // the host route instead of a strip in the body slot.
      //
      // THE `KeyedSubtree` IS LOAD-BEARING, not decoration. `panelRows` is
      // a positional, conditional list, and every presentation here is
      // the SAME runtime type (`_AisetChromeMount`). Without a key of its
      // own, a mount that moves to another panel's index — which is
      // exactly what §D4's LKG → Import hand-off does, in ONE
      // `setState` — has its `State` REUSED by the new presentation, and the
      // old route's completion then reports a close against the
      // NEW request: the freshly opened Import surface is dismissed one
      // frame later (finding `UIR4B-F1`). A distinct key makes the old
      // presentation deactivate and the new one inflate, which is the
      // semantics §15's residual risk (b) needs. `KeyedSubtree` is a
      // `ProxyWidget`: no render object, so the inline path's layout and paint
      // are unchanged. The `presentation:` prefix keeps this owner-side key
      // distinct from the §7 command key it names and from every
      // `chrome-*` key the seam itself owns.
      if (_exportExpanded && _exportSink != null)
        KeyedSubtree(
          key: const ValueKey<String>('presentation:operations-export'),
          child: AisetChrome.presentPanel(
            context,
            keyName: 'operations-export',
            titleText: chromeOf(context).exportTitle,
            body: ExportPanel(controller: controller, sink: _exportSink!),
            onClose: _closeExport,
          ),
        ),
      // Slice UI-4a: the Import panel is a body-slot panel on the shared
      // scaffold (§D0), stacked between the toolbar and the tree exactly
      // like Export. Its source is the recovered LKG copy while
      // [_lkgImportSource] is held (the §D4 hand-off, which WINS over the
      // host seam), and the `AisetEditor.importReader` seam otherwise;
      // the mount condition is what keeps the seam read below
      // non-null. ui-r4b (`UIR4-F1`) moves the scaffold to the
      // presentation, exactly as for Export; `onClose` stays on the
      // BODY because it is the panel's IO-06 cancel channel, not a button.
      if (_importExpanded && (_importReader != null || _lkgImportSource != null))
        KeyedSubtree(
          key: const ValueKey<String>('presentation:operations-import'),
          child: AisetChrome.presentPanel(
            context,
            keyName: 'operations-import',
            titleText: chromeOf(context).importTitle,
            body: ImportPanel(
              controller: controller,
              reader: _lkgImportSource == null
                  ? _importReader!
                  : _lkgImportReader(_lkgImportSource!),
              onClose: _closeImport,
            ),
            onClose: _closeImport,
          ),
        ),
      // Slice UI-5: the Last-known-good panel is a body-slot panel on the
      // shared scaffold (§D0), stacked exactly like Import. It needs NO host
      // seam (§D4: a live read-only query, always available), so nothing
      // conditions its mount beyond the expansion flag. ui-r4b
      // (`UIR4-F1`) presents it through the §2 seam, and §10's
      // "still routed via Import review" semantics are untouched: the hand-off
      // is the body's own `onUseAsImport`.
      if (_lkgExpanded)
        KeyedSubtree(
          key: const ValueKey<String>('presentation:operations-lkg'),
          child: AisetChrome.presentPanel(
            context,
            keyName: 'operations-lkg',
            titleText: chromeOf(context).lkgTitle,
            body: LkgPanel(
              controller: controller,
              onUseAsImport: _lkgUseAsImportSource,
            ),
            onClose: _closeLkg,
          ),
        ),
    ];
    // The status row: the loaded-from / last-command line and the
    // state chips. Shipped (pre-AISET-1, `85a4ead` :852/:853) directly
    // under the operation panels and directly ABOVE the search panel,
    // and the fallback arm below keeps exactly that sequence.
    final statusRows = <Widget>[
      _StatusLine(text: _statusMessage, isError: _statusIsError),
      _StatusChips(
        controller: controller,
        ownership: ownership,
        onConflictTap: _surfaceConflictBanner,
      ),
    ];
    // The conflict banner: the one surface that says
    // "your draft does not match the stored document": the one
    // surface whose two actions (adopt / keep staged) are
    // commands, and a command the reader has to scroll back for is
    // the defect this slice fixes. In the PINNED shape it
    // joins the capped band (its height is the document's, not the
    // reader's, and the band's cap plus its own scroll is what
    // keeps a big banner from taking the tree's viewport); in the
    // FALLBACK shape it keeps its shipped slot (:871), right after
    // the search panel.
    final conflictRows = <Widget>[
      if (showConflictBanner)
        _ConflictBanner(
          conflict: conflict,
          onAdopt: _adoptConflict,
          onKeepStaged: () => setState(() => _dismissedConflictKey = _conflictKey(conflict)),
        ),
    ];
    // Five row groups, two shapes. The PINNED shape puts the
    // command run, the capped band, the search FIELD bar and the
    // technical-details disclosure above the scrolling
    // tree, and that tree is `bodyRows` below; the FALLBACK shape
    // stacks all of the same groups in the SHIPPED order inside
    // one scroller. The relative order inside every group is the
    // shipped one in both shapes, so a reader sees the same editor in
    // either — one shape just keeps the entry points
    // on screen.
    //
    // The hit list of the pinned field (see
    // `editor_search.dart` for the documented
    // DECISION why the hits scroll with the tree while the
    // field is pinned). It is the FIRST scrolling row in the PINNED
    // shape — the list belongs under the field it answers — and it
    // keeps its shipped slot (inside the old `_SearchPanel`'s
    // position, right after the field) in the fallback shape.
    final resultsRow = <Widget>[
      _SearchResults(
        controller: controller,
        query: _search.value.text,
        resultsExpanded: _searchExpanded,
        onToggleResults: () => setState(() => _searchExpanded = !_searchExpanded),
        onReveal: _reveal,
        onSecretValueToggle: (path) => setState(() {
          if (!_revealed.remove(path)) _revealed.add(path);
        }),
        revealedValues: _revealed,
      ),
    ];
    // The document-state panels the shipped stack keeps BELOW the
    // search panel: the pending draft, the diagnostics list and the
    // invalid-document banner (pre-AISET-1 `85a4ead` :877, :884, :892).
    final documentRows = <Widget>[
      if (controller.isDirty)
        _DraftPanel(
          controller: controller,
          model: model,
          expanded: _draftExpanded,
          onToggle: () => setState(() => _draftExpanded = !_draftExpanded),
        ),
      if (diagnostics.isNotEmpty)
        _DiagnosticsPanel(
          controller: controller,
          entries: diagnostics,
          expanded: _diagnosticsExpanded,
          onToggle: () => setState(() => _diagnosticsExpanded = !_diagnosticsExpanded),
          onReveal: _reveal,
        ),
      if (bannerShowsInvalid) _DocumentBanner(reason: snapshot.invalidReason),
    ];
    // `proposal_1.md` VISUAL row 2's global technical-details
    // disclosure has NO row of its own any more:
    // `proposal_ui_update1.md` §7 moved the control into the toolbar's
    // command run (the `toolbar` widget above), where report2/AISET-5's
    // requirement — a view command must never scroll away — is
    // met by the ONE pinned row that was always on screen anyway.
    // The STATE is untouched (`_technicalDetails`, editor-owned, reset
    // by a reload and by a controller swap) and so are the keys:
    // `details-technical-toggle` on the control,
    // `details-technical-toggle-label` on its `Text`, and
    // `details-technical-hint` on the contract line that travels with it.
    // Its shipped RELATIVE slot inside the tree stack is therefore gone,
    // and the chrome-order contract names the new one.
    // The tree body itself: one node row per visible pointer,
    // the top-level containers among them marked as section headers.
    // report1/AISET-2 + report2/AISET-10 (A-I): the names the
    // SHARED column is measured from — one entry per VISIBLE row, in
    // the same `order` the rows are built from, so the column the
    // rows align to is exactly the column the reader's
    // titles need. Computed per build of the form; the cost is the
    // same single-line text metrics each of those titles is
    // laid out with anyway.
    final rowNames = <List<String?>>[
      for (final path in order)
        _aiseizedNameLines(
            controller, model[path]!, _technicalDetails, chromeOf(context)),
    ];
    final treeRows = <Widget>[
      // `proposal_1.md` VISUAL row 2 + `proposal_ui_update1.md` §5:
      // the tree reads as a form with clear section headings, and
      // every TOP-LEVEL CONTAINER's own row IS that heading — one
      // painted title, not a second line above the row.
      //
      // The header flag is keyed to the container ROW
      // itself — `_topLevelContainerPath(path) == path` is true
      // only for the container, never for its descendants — so a
      // descriptor with N top-level containers marks EXACTLY N
      // header rows, in the containers' own document order.
      //
      // DECISION(root-and-root-level-leaves-are-not-headers): the root
      // row (`''`) and a bare root-level LEAF (e.g. a
      // `pinned` string) are not section headers. The root's resolved
      // title IS the chrome `labelRoot` ("configuration") — a header
      // there is a document-label duplicate, not a section
      // name — and row 2 asks for the human SECTION names
      // ("Player", "Profile", "Appearance"), which are the
      // containers. A root-level leaf stays addressable by
      // its existing `node-row:` key; only a container's subtree
      // needs the accessible group header.
      for (final path in order)
        _NodeRow(
          key: ValueKey<String>('node-row:$path'),
          isSectionHeader: path.isNotEmpty &&
              _topLevelContainerPath(path) == path &&
              (model[path]?.isContainer ?? false),
          controller: controller,
          rowDecorator: widget.rowDecorator,
          binding: model[path]!,
          isOpen: openContainers.contains(path),
          staged: staged[path],
          structuralStaged: structural.contains(path),
          errors: errorsByPath[path] ?? const [],
          isEditing: _editingPath == path,
          isAdding: _addingPath == path,
          isRenaming: _renamingPath == path,
          isRevealed: _revealed.contains(path),
          isHighlighted: _highlightPath == path,
          showTechnicalDetails: _technicalDetails,
          canAddChild: _offersAdd(path, model),
          canRemoveRow: _offersRemove(path, model),
          canRenameRow: _offersRename(path, model),
          canMoveUp: _moveBounds(path, model).up,
          canMoveDown: _moveBounds(path, model).down,
          onToggle: () => setState(() => _toggleExpansion(controller, model, path)),
          onEdit: () => setState(() {
            _editingPath = path;
            _addingPath = null;
            _renamingPath = null;
          }),
          onEdited: () => setState(() => _editingPath = null),
          onAddStart: () => setState(() {
            _addingPath = path;
            _editingPath = null;
            _renamingPath = null;
          }),
          onAddSubmit: (key, value) => _submitAdd(path, model, key, value),
          onAddCancel: () => setState(() => _addingPath = null),
          onRemoveTap: () => _submitRemove(path),
          onRenameStart: () => setState(() {
            _renamingPath = path;
            _editingPath = null;
            _addingPath = null;
          }),
          onRenameSubmit: (newKey) => _submitRename(path, newKey),
          onRenameCancel: () => setState(() => _renamingPath = null),
          onMove: (delta) => _stageMove(path, delta),
          onRevealToggle: () => setState(() {
            if (!_revealed.remove(path)) _revealed.add(path);
          }),
        ),
    ];

    // The scrolling content BELOW the pinned chrome: the hit list,
    // the document-state panels and the tree rows. The PINNED
    // arm puts exactly this inside `aiset-editor-body`; the
    // FALLBACK arm stacks the same groups plus the disclosure and
    // the band groups in the shipped order inside one scroller
    // (see the sequence note there).
    //
    // The disclosure is NOT in this list: in the pinned shape it is
    // one of the pinned rows, so rendering it here as
    // well would give the tree two `details-technical-toggle` keys at
    // once. Each shape renders it EXACTLY once.
    final bodyRows = <Widget>[
      ...resultsRow,
      ...documentRows,
      ...treeRows,
    ];

    final searchField = _SearchFieldBar(
      text: _search,
      onQueryChanged: _setSearchQuery,
      revealMessage: _revealMessage,
    );

    return ensureHostBasics(
      // R5 (T-91c2): the paint AND the ambient default must
      // resolve INSIDE the host basics the editor injects — the
      // State's own `context` sits ABOVE a fallback [Theme]
      // `ensureHostBasics` may add, and a bare tree must
      // resolve the shipped scheme, not Material's internal
      // fallback theme. Under a host the `Builder`
      // resolves through the host's `Theme` exactly as before
      // (the injection is conditional), so nothing changes.
      Builder(
        builder: (context) => _withShellTextDefaults(
          context,
          // Pinning only means something INSIDE A VIEWPORT: the band's
          // ceiling is a share of the height the editor was
          // GIVEN, and the tree's `Expanded` child needs a bounded
          // parent, so both decisions come from
          // `LayoutBuilder`. Two cases keep the shipped
          // one-scroller shape (`aiset-editor-scroll` around
          // chrome AND content), because there pinning is impossible
          // rather than merely undesirable:
          //  * an UNBOUNDED height — a host that puts the editor in a
          //    `Column` inside its own page scroller. Its viewport is
          //    above the editor, and an `Expanded` here would be the
          //    classic Flutter overflow error, not a pinned header.
          //  * a surface too SHORT for the TWO uncapped pinned
          //    rows (the command run, which since §7 carries
          //    the technical-details disclosure, and the search
          //    field bar) plus a usable band and
          //    a readable tree strip (`_aisetUsePinnedChrome`): the same
          //    negative-free-space overflow. Scrolling the
          //    whole form is the honest answer there — the
          //    controls are still one flick away,
          //    and nothing is clipped or unreachable.
          LayoutBuilder(
            builder: (context, constraints) {
              final surfaceHeight = constraints.maxHeight;
              final surfaceWidth = constraints.maxWidth;
              final scale =
                  MediaQuery.maybeTextScalerOf(context)?.scale(1.0) ?? 1.0;
              // The width the pinned rows really wrap at: the
              // centered form caps it at `_kAisetFormMaxWidth`.
              final formWidth = surfaceWidth < _kAisetFormMaxWidth
                  ? surfaceWidth
                  : _kAisetFormMaxWidth;
              if (!surfaceHeight.isFinite ||
                  !_aisetUsePinnedChrome(surfaceHeight, formWidth, scale)) {
                return _formColumn(
                  names: rowNames,
                  // The pre-AISET-1 shape, unchanged: everything
                  // inside ONE `SingleChildScrollView`, so a host that
                  // scrolls the editor itself loses nothing.
                  child: SingleChildScrollView(
                    key: const ValueKey<String>('aiset-editor-scroll'),
                    child: Column(
                      key: const ValueKey<String>('aiset-editor-tree'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        toolbar,
                        _tapOutside(
                          Column(
                            key: const ValueKey<String>('aiset-editor-body'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // The SHIPPED pre-AISET-1 sequence, verified
                              // against
                              // `git show 85a4ead:packages/aiset_flutter/`
                              // `lib/src/widgets/aiset_editor.dart`:
                              // the operation panels (:781-851), the
                              // status line (:852) and chips (:853),
                              // the search panel (:858), the conflict
                              // banner (:871), the draft panel (:877),
                              // the diagnostics (:884), the document
                              // banner (:892), the technical-details
                              // disclosure (:900) and the rows. The
                              // only thing the split changes HERE is
                              // that the old single `_SearchPanel`
                              // is its two halves, field then
                              // results, in the very same slot.
                              ...panelRows,
                              ...statusRows,
                              searchField,
                              ...resultsRow,
                              ...conflictRows,
                              ...documentRows,
                              // §7: no disclosure row here — the
                              // technical-details control is a member of
                              // the `toolbar` row above, in BOTH shapes,
                              // so it renders EXACTLY ONCE.
                              ...treeRows,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return _formColumn(
                names: rowNames,
                // `proposal_1.md` VISUAL row 2's centered, capped
                // form is ONE `Column` again, and it is now the
                // whole pinned layout: `aiset-editor-tree` keeps
                // its meaning of "the width-capped form" (`
                // test/ui01_breakpoint_test.dart` and
                // `editor_row_alignment_test.dart` read its left
                // edge and its width, and the row-alignment
                // measures are taken relative to it).
                child: Column(
                  key: const ValueKey<String>('aiset-editor-tree'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Pinned row 1, never capped and never
                    // scrolled: the command run plus the inline
                    // `toolbar-operations` / `toolbar-document`
                    // lists that open under it (they are children
                    // of the toolbar's own `Column`), so an open `More`
                    // list is complete rather than clipped, and
                    // requirement 1's "the only way to
                    // Apply/Validate is lost" cannot come back
                    // through the back door.
                    toolbar,
                    // Pinned row 2: the chrome whose height the
                    // DOCUMENT decides — the §D0 operation panels,
                    // the status line and chips and the conflict
                    // banner — capped and self-scrolling.
                    _tapOutside(
                      _ChromeBand(
                        // The band is the chrome whose height the
                        // DOCUMENT decides: the §D0 operation
                        // panels, the status line and chips and, when
                        // one is up, the conflict banner.
                        rows: [...panelRows, ...statusRows, ...conflictRows],
                        maxHeight:
                            _aisetChromeBandHeight(surfaceHeight, formWidth, scale),
                      ),
                    ),
                    // Pinned row 3: the search FIELD, in its own
                    // uncapped row so it is on screen whatever the
                    // band and the tree hold (AISET-1's second half).
                    _tapOutside(searchField),
                    // §7: the pinned arm has THREE uncapped rows now
                    // (the command run, the band, the search field):
                    // the technical-details disclosure that used to be
                    // the fourth is a control OF THE COMMAND RUN, so
                    // it is pinned by sitting in the first row instead
                    // of by being a row of its own. The band's
                    // own scroll stays the safety valve for the rows the
                    // document can grow without limit (an open Doctor
                    // report or import review).
                    // The content: the ONLY thing that scrolls
                    // with a wheel or a drag. Its rows are the
                    // search HIT list, then the document-state
                    // panels (draft, diagnostics, invalid banner),
                    // then the tree — the shipped sequence under
                    // the search panel, minus the disclosure, which
                    // is the pinned row just above. Dropping any
                    // group from this arm would make a feature
                    // unreachable on every desktop surface, so
                    // `bodyRows` is built once and BOTH arms
                    // stack from the same groups.
                    Expanded(
                      child: _tapOutside(
                        SingleChildScrollView(
                          key: const ValueKey<String>('aiset-editor-scroll'),
                          child: Column(
                            key: const ValueKey<String>('aiset-editor-body'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: bodyRows,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The `proposal_1.md` VISUAL row 2 width wrapper, outside whichever
  /// layout shape [child] carries: "use a centered, width-limited
  /// form". The constraint is a MAXIMUM, not a fixed width, so a
  /// narrower surface still gets the whole viewport and the fluid
  /// reflow `ui01_breakpoint_test` pins keeps holding; on a wide
  /// desktop surface the form stops stretching its dividers across
  /// the viewport.
  ///
  /// `double.infinity` clamped by the max above: a `Column` with
  /// `CrossAxisAlignment.stretch` SHRINK-WRAPS its width under the
  /// loose constraints `Center` hands down, which would make every
  /// row and divider as wide as its own longest line instead of the
  /// form. The tight width is `min(surface, _kAisetFormMaxWidth)`, so
  /// a narrow surface still fills it and a wide one gets the
  /// capped, centered form.
  ///
  /// AISET-1 moved the wrapper OUT of the scroll view and
  /// above both layout shapes, so the pinned chrome and the scrolling
  /// tree share ONE capped width — the dividers and
  /// the columns of the rows line up across the
  /// chrome boundary, which is what "a centered form" means.
  /// The ui-2 round added the row GRID to this wrapper, for one
  /// reason: the shared name column and the content inset are
  /// properties of the FORM, so the one place that knows the form
  /// width is the place that must publish them (see
  /// `_RowGridScope` in `editor_rows.dart`). Both layout
  /// shapes go through here, so the tree rows of the pinned shape and
  /// of the fallback shape align to the same measured column.
  static Widget _formColumn(
          {required List<List<String?>> names, required Widget child}) =>
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _kAisetFormMaxWidth),
          // The row grid is installed INSIDE the cap so
          // the scope's own `LayoutBuilder` reads the FORM width
          // (the width every row and every pinned chrome
          // row wraps at), never an uncapped host surface.
          child: SizedBox(
            width: double.infinity,
            child: _RowGridScope(names: names, child: child),
          ),
        ),
      );

  /// The `toolbar-operations` tap-outside region (slice UI-1, §D0):
  /// a translucent pointer-down capture fires for every down inside it
  /// — including one that a row's own gesture wins — and changes no hit
  /// test of its own.
  ///
  /// AISET-1 keeps that rule EXACTLY: one `_tapOutside`
  /// per pinned area plus the tree, and the TOOLBAR deliberately
  /// outside all of them, so tapping `More` (or an entry of the
  /// open list) toggles through its own gesture instead of
  /// close-then-reopen. Because the chrome band and the search
  /// field are now separate rows instead of body rows of the
  /// one scroll view, a tap on either still closes the
  /// overflow, exactly as a tap on the old body column did.
  Widget _tapOutside(Widget child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onBodyPointerDown,
        child: child,
      );

  /// Scrolls the search-results panel to the top of the
  /// tree's viewport when the query changes
  /// (`local_aiset_bug_report1.md` AISET-1).
  ///
  /// The single pre-split panel sat ABOVE the rows in the one
  /// scroll view,
  /// so typing dragged the whole page back up to the field and the hits
  /// were simply what the reader saw next. With the field pinned
  /// and the hits tree content, that accidental coupling is gone: this
  /// restores the behavior deliberately, so a search typed at the
  /// bottom of a long tree answers where the reader can
  /// see it. A no-op while the field is empty (no panel), and
  /// `duration: Duration.zero` because no motion token for
  /// this exists to invent.
  void _scrollSearchResultsIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_search.text.trim().isEmpty) return;
      final panel = _elementByKey(const ValueKey<String>('search-results'));
      if (panel == null || panel.renderObject == null) return;
      Scrollable.ensureVisible(panel);
    });
  }

  /// The built element carrying [key], or `null` when none is
  /// mounted — the same plain element walk `_rowElement`
  /// uses (the library has no test-side `find`), done once per
  /// query change rather than per frame.
  Element? _elementByKey(Key key) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == key) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  /// The shell's OWN ambient `DefaultTextStyle` (T-90 / S4f,
  /// `SPEC_.md` amendment 48.1: text that names no style of its own
  /// MUST still resolve to readable standard text).
  ///
  /// `Text` merges its style INTO the nearest `DefaultTextStyle`,
  /// and `AisetSettingsApp`'s `MaterialApp` installs Flutter's PRIVATE
  /// `_errorTextStyle` as the app-wide one (`WidgetsApp.textStyle`,
  /// `flutter/lib/src/material/app.dart`): error red, monospace,
  /// 48 px, yellow double underline. Because `TextStyle.merge`
  /// takes every non-null property of the incoming style, even
  /// a line that named only a color and a weight still picked up
  /// the monospace family and the underline.
  ///
  /// So this installs a real default for the editor subtree:
  /// `fieldText` on the `field` shape plus an explicit no-decoration.
  /// It is deliberately local to the editor's own subtree and NOT a
  /// `DefaultTextStyle.merge` — merging would carry the error style's
  /// family, size and underline forward. A host that wraps the
  /// editor still controls everything outside it (amendment 16's
  /// "MUST NOT overwrite the host globally").
  static Widget _withShellTextDefaults(BuildContext context, Widget child) {
    final paint = AisetPaint.of(context);
    return DefaultTextStyle(
      style: paint.typography.field.merge(TextStyle(
            color: paint.primaryText,
            decoration: TextDecoration.none,
          )),
      child: child,
    );
  }

  // -- search and reveal (slice 3d) ------------------------------------

  /// Applies a new search query: the buffer, the live
  /// re-run the panel performs on the next build, and
  /// dropping the stale reveal feedback. The
  /// buffer assignment is value-equal-stable, so
  /// re-running the same query never rebuilds the field.
  ///
  /// AISET-1 adds the one thing the pinned field makes necessary:
  /// bringing the hits to the reader (see
  /// [_scrollSearchResultsIntoView]).
  void _setSearchQuery(String query) {
    if (_search.value.text != query) {
      _search.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    setState(() => _revealMessage = null);
    _scrollSearchResultsIntoView();
  }

  /// Reveal (`SPEC.md` amendment 15, `SPEC_.md` amendment 44's
  /// honest gate): resolve through the CONTROLLER —
  /// revealPath is the authorized answer and never a storage
  /// poke — then make the target visible in the tree and
  /// highlight it briefly.
  ///
  /// The expansion mechanics (documented, since the controller
  /// owns NO per-row expansion): the tree's open set comes
  /// from `_openContainerSet` — every container EXCEPT the
  /// widget-state `_collapsed` set (the default / after
  /// `expandAll`), or ONLY the widget-state `_openExplicitly`
  /// chain after `collapseAll`. Reveal therefore touches the
  /// widget sets only:
  ///
  ///  * after `collapseAll`: add every ANCESTOR of the target
  ///    that is a row of the current model (the same shape a
  ///    tap-into-a-collapsed-subtree already produces);
  ///  * otherwise: remove every ancestor AND the target itself
  ///    from `_collapsed` — removing the target from the set
  ///    is what reopens a leaf subtree the user had folded,
  ///    and an ancestor no longer in the set re-descends its
  ///    chain because visibility is per-ancestor.
  ///
  /// A target the PROJECTION hides (a secret subtree of
  /// a no-readSecret principal) has no expanded path to
  /// it — the snapshot's `secret_redacted` report owns
  /// that row, exactly like the tree does elsewhere — and the
  /// honest reason string answers instead of a reveal.
  void _reveal(String path) {
    final controller = widget.controller;
    final target = controller.revealPath(path);
    final model = target.found
        ? _buildTreeModel(
            snapshot: controller.snapshot!,
            descriptor: controller.descriptor,
            showAbsent: controller.showAbsent,
          )
        : null;
    final inTree = model != null && model.rowsByKey.containsKey(path);
    setState(() {
      if (!target.found) {
        _revealMessage = _revealFeedback(chromeOf(context), target);
        return;
      }
      if (!inTree) {
        // Found in the authorized view but NOT a row the
        // widget renders — the only way is an ancestor
        // the governance pruning keeps out of the model
        // (the same rule the tree itself applies).
        // Saying "not visible" is honest; claiming a reveal
        // of an invisible row would not be.
        final chrome = chromeOf(context);
        _revealMessage = '${chrome.revealNotVisible} '
            '(${path.isEmpty ? chrome.labelRoot : path})';
        return;
      }
      _revealMessage = null;
      _expandForReveal(path, model);
      _highlightPath = path;
      _highlightTimer?.cancel();
      _highlightTimer =
          Timer(AisetTheme.of(context).motion.revealHighlight, () {
        if (!mounted) return;
        setState(() => _highlightPath = null);
      });
    });
    // Finding S3D-SCROLL-01 CLOSED by `proposal_1.md` VISUAL row 2:
    // "visible after search/reveal" at 360 AND 1280 px. The expansion
    // above makes the row EXIST in the tree; this makes it exist ON
    // SCREEN — after the expansion has been laid out (the post-frame
    // callback is the first moment the new row geometry exists).
    //
    // `keepVisibleAtEnd` is the honest policy for a reveal: a row below
    // the fold is brought to the bottom edge, and a row that
    // is ALREADY visible — or that the reader has scrolled past — is not
    // yanked around. `duration: Duration.zero` is the shipped
    // no-motion default (`AisetMotion` carries no reveal-scroll duration,
    // so nothing is invented here).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = _rowElement(path);
      if (row == null) return;
      _scrollRowIntoView(row);
    });
  }

  /// Scrolls the revealed row into the tree's own viewport, in
  /// whichever direction it is out of view, and does nothing when it
  /// is already visible (`proposal_1.md` VISUAL row 2: "visible after
  /// search/reveal" at 360 and 1280 px).
  ///
  /// The framework's `ensureVisible` enforces ONE direction
  /// (`keepVisibleAtEnd` never scrolls back up past the top,
  /// `keepVisibleAtStart` never scrolls down past the bottom) but
  /// is a guaranteed no-op when the target is already
  /// fully on screen. Running BOTH in sequence is therefore
  /// the complete answer: each moves the target only if it lies
  /// outside the fold on ITS side, and the second reads a
  /// scroll-invariant content offset so it cannot over-correct the
  /// first. `duration: Duration.zero` (the default) jumps
  /// synchronously — no new motion token is invented.
  void _scrollRowIntoView(Element row) {
    if (row.renderObject == null) return;
    Scrollable.ensureVisible(row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    Scrollable.ensureVisible(row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
  }

  /// The built element of the row `node-row:<path>`, or `null` when no
  /// such row is mounted. A plain element walk (the library
  /// has no test-side `find`), done once per reveal, not per
  /// frame.
  Element? _rowElement(String path) {
    final target = ValueKey<String>('node-row:$path');
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == target) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  /// The expansion half of [_reveal]; see its
  /// doc for why this is widget state.
  void _expandForReveal(String path, _TreeModel model) {
    final controller = widget.controller;
    final ancestors = _ancestorRows(path, model);
    if (controller.allCollapsed) {
      _openExplicitly.addAll(ancestors);
      return;
    }
    _collapsed
      ..removeAll(ancestors)
      ..remove(path);
  }

  /// The model rows strictly above [path], innermost first; an
  /// ancestor the model does not hold (undeclared, pruned)
  /// addresses no row and is skipped.
  static List<String> _ancestorRows(String path, _TreeModel model) {
    final out = <String>[];
    try {
      for (final prefix in pointerPrefixes(path)) {
        if (prefix == path) continue;
        if (model.rowsByKey.containsKey(prefix)) out.add(prefix);
      }
    } on Object {
      return const [];
    }
    return out;
  }

  /// The conflict chip's action: re-surface the banner of
  /// the CURRENT conflict identity (the notice may be
  /// dismissed while the document state stands — amendment
  /// 8's "keeps the draft and offers reread" needs a reachable
  /// reminder). When the banner already shows this is
  /// a no-op.
  void _surfaceConflictBanner() {
    final conflict = widget.controller.conflict;
    if (conflict == null) return;
    if (_dismissedConflictKey == null) return;
    setState(() => _dismissedConflictKey = null);
  }

  // -- commands (all through the controller; HUI-09) ----------------------

  /// Stages and dry-runs, mirroring the 3b scalar loop: every
  /// affordance STAGES, the service re-checks the whole candidate,
  /// and NOTHING is applied per click — create-then-fill
  /// atomicity stays batch-level (amendment 8): the draft
  /// commits through one Apply.
  Future<void> _stageAndValidate(List<AisetOperation> operations) async {
    final staged = [for (final op in operations) if (!_incomplete(op)) op];
    if (staged.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _addingPath = null;
      _renamingPath = null;
    });
    try {
      await widget.controller.stageOperations(staged);
      try {
        // The check is the SERVICE's (HUI-09); its answer renders
        // as chips from the controller state.
        await widget.controller.validatePending();
      } on AisetFailure {
        // A refusal is the controller's state for the banner/panel;
        // the draft stands.
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Whether a staged submission is incomplete local input
  /// (amendment 17: an empty value buffer commits NOTHING;
  /// `set`/`add` carry their value in [AisetOperation.valueText],
  /// the pointer kinds carry paths and keys instead).
  bool _incomplete(AisetOperation op) =>
      (op.kind == AisetOperationKind.set || op.kind == AisetOperationKind.add) &&
      ((op.valueText ?? '').trim().isEmpty);

  /// Validates the current draft and shows feedback only for the checked editor and draft.
  Future<void> _validate() async {
    if (_busy) return;
    final controller = widget.controller;
    setState(() => _busy = true);
    try {
      final check = await controller.validatePending();
      if (!mounted || controller != widget.controller || !controller.validationIsCurrent(check)) return;
      final chrome = chromeOf(context);
      _setStatus(
        check.failure != null
            ? '${chrome.statusRefused} (${check.failure!.code})'
            : check.valid
                ? '${chrome.actionValidate}: ok'
                : '${chrome.actionValidate}: '
                    '${check.issues.length} issue(s)',
        isError: check.failure != null || !check.valid,
      );
    } on AisetFailure catch (failure) {
      if (!mounted || controller != widget.controller) return;
      final chrome = chromeOf(context);
      _setStatus('${chrome.statusRefused} (${failure.code})',
          isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.applyPending();
      // Remember the refused/failed outcome: the controller
      // cleared `lastValidation` on the refusal, so this capture is
      // what keeps the apply-origin issues in the diagnostics
      // panel (see [_lastApply]). A success drops it; a later draft
      // change drops it through the epoch wiring in
      // [_onControllerChanged].
      if (mounted) {
        setState(() {
          _lastApply =
              outcome.status == AisetApplyStatus.applied ? null : outcome;
        });
      }
      _setStatus(_applyStatusText(chromeOf(context), outcome),
          isError: outcome.status != AisetApplyStatus.applied);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    if (_busy) return;
    // Slice UI-1: a reload resets the overflow — the
    // Reload tap itself lands on the TOOLBAR (outside the
    // body's tap-outside region), so this is where
    // §D0's "a reload closes it" is implemented.
    // Slice UI-2a: the Doctor report describes the revision being
    // reloaded, so it closes with the same rule.
    setState(() {
      _busy = true;
      _toolsExpanded = false;
      _doctorRequestId++;
      _doctorExpanded = false;
      _doctorLoading = false;
      _doctorReport = null;
      _doctorFailure = null;
      // Slice UI-2b: the repair selection and outcome go with them.
      _doctorSelected = const <AisetDoctorFixClass>{};
      _doctorApplying = false;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
      // Slice UI-3: the Export panel closes with the same rule (its
      // own `State.dispose()` drops the copy + outcome).
      _exportExpanded = false;
      // Slice UI-4a: the Import panel closes with the same rule (its own
      // `State.dispose()` drops source + preview + commit answer).
      _importExpanded = false;
      // Slice UI-5: the LKG panel closes with the same rule (its own
      // `State.dispose()` drops the query result), and a handed recovered
      // copy closes with the Import panel it fed (§D0).
      _lkgExpanded = false;
      _lkgImportSource = null;
    });
    try {
      final result = await widget.controller.reload();
      final chrome = chromeOf(context);
      if (result.failure != null) {
        _setStatus('${chrome.statusReloadFailed} '
            '(${result.failure!.code})', isError: true);
      } else {
        _dismissedConflictKey = null;
        _setStatus(chrome.actionReload, isError: false);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The banner's adopt: reload through the controller. The
  /// draft is KEPT (amendment 8 — a reread never drops
  /// the user's work); the conflict state and the banner clear.
  Future<void> _adoptConflict() => _reload();

  // -- the `toolbar-tools` menu (slice UI-1's overflow, restructured by
  //    `proposal_ui_update1.md` §7; `SPEC.md` amendment 14, §D0) ----------

  /// Toggles the `Tools…` menu. Opening is pure presentation — no
  /// entry fetches anything, and the disabled ones hold no command at
  /// all — so there is no busy guard here, only the one open/closed bit.
  void _toggleTools() {
    setState(() => _toolsExpanded = !_toolsExpanded);
  }

  /// The seam's dismissal hook (`AisetChrome.presentMenu`'s `onClose`):
  /// the scrim/barrier tap, the system back gesture and the entry
  /// selection all end here, and the owner's only job is to
  /// stop asking. `presentMenu` deliberately does NOT call
  /// this when the OWNER hides the surface, so this never
  /// re-enters the teardown path.
  void _closeTools() {
    if (!_toolsExpanded) return;
    setState(() => _toolsExpanded = false);
  }

  /// Closes the menu on a pointer-down inside the editor body slot — §D0's
  /// tap-outside rule, implemented with a `Listener(behavior:
  /// translucent)` over the body columns only (`build`). The toolbar sits
  /// OUTSIDE that subtree, so the `Tools…` tap toggles and never races this
  /// handler.
  ///
  /// In the two FLOATING presentation modes this handler is not reached
  /// while the menu is open, and that is deliberate: the seam's own
  /// modal scrim is then the outside tap — it wins the hit test before any
  /// body widget is reached and it runs the surface's
  /// out-transition, ending in `onClose` — so §D0's rule is honoured by the
  /// scrim rather than by this listener. In the inline fallback (§2 path 3)
  /// the menu is a list in flow with NO scrim at all, so this listener is
  /// exactly what closes it there.
  void _onBodyPointerDown(PointerDownEvent event) {
    if (!_toolsExpanded) return;
    setState(() => _toolsExpanded = false);
  }

  void _setStatus(String text, {required bool isError}) {
    _statusMessage = text;
    _statusIsError = isError;
  }

  // -- the Doctor panel (slice UI-2a, `SPEC.md` amendment 14, §D3) --------------

  /// Toggles the read-only Doctor diagnosis panel. Opening starts the
  /// REPORT-ONLY diagnosis ([_fetchDoctor] with the core's default
  /// [AisetDoctorFixRequest.none]: zero writes, the source stays
  /// byte-identical); closing drops the report and the refusal
  /// buffers exactly like the 4d raw view (the §D0 close rule — a
  /// document-derived report never outlives its panel).
  void _openDoctor() {
    if (_doctorExpanded) {
      _closeDoctor();
      return;
    }
    final generation = ++_doctorRequestId;
    setState(() {
      _doctorExpanded = true;
      _doctorLoading = true;
      _doctorReport = null;
      _doctorFailure = null;
      // Slice UI-2b: a fresh OPEN starts the repair half clean.
      _doctorSelected = const <AisetDoctorFixClass>{};
      _doctorApplying = false;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
    unawaited(_fetchDoctor(generation));
  }

  /// Closes the Doctor panel and supersedes any in-flight
  /// diagnosis: the generation bump is what makes [_fetchDoctor]'s
  /// guard drop a reply that raced the close.
  void _closeDoctor() {
    _doctorRequestId++;
    setState(() {
      _doctorExpanded = false;
      _doctorLoading = false;
      _doctorReport = null;
      _doctorFailure = null;
      // Slice UI-2b: the repair selection and outcome lines are
      // per-document view state too — they close with the panel.
      _doctorSelected = const <AisetDoctorFixClass>{};
      _doctorApplying = false;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
  }

  // -- the editable raw source commands (round ui-r3, §8) --------------------

  /// `source-edit`: open the SAME panel as an editor (§8 R3), but only
  /// over an EMPTY draft.
  ///
  /// **The §8 dirty guard.** A raw save REPLACES the whole document
  /// through the import pipeline, so staged operations would be
  /// silently discarded by the very command that saved the text.
  /// The editor therefore refuses to open while
  /// [AisetEditorController.isDirty] and presents
  /// [AppLocalizations.sourceDirtyGuard] through the §2 seam
  /// (`AisetChrome.presentPanel`: a host with Material gets the host
  /// dialog, a bare host keeps the shipped inline rendering).
  /// Nothing else happens on this path: the body STAYS read-only,
  /// so there is no half-open editor to recover from.
  void _requestSourceEdit() {
    if (widget.controller.isDirty) {
      setState(() => _sourceGuardShowing = true);
      return;
    }
    final draft = _sourceText;
    if (draft == null) return; // No view, nothing to edit.
    setState(() {
      _sourceEditing = true;
      _sourceDraft = draft;
      _sourceProblems = const <String>[];
      _sourceStatus = null;
      _sourceStatusIsError = false;
    });
  }

  /// Drops the §8 guard presentation. The seam calls
  /// this from its close affordance, its barrier and the
  /// system back gesture alike; the owner's only job is to stop asking.
  void _dismissSourceGuard() {
    if (mounted) setState(() => _sourceGuardShowing = false);
  }

  /// The draft buffer changed. It invalidates any settled
  /// §8 review: a preview made over one text must never be the
  /// identity a commit replays for another (§D1's flag-change
  /// rule, applied to keystrokes).
  void _onSourceDraftChanged(String text) {
    if (_sourceDraft == text) return;
    setState(() {
      _sourceDraft = text;
      _sourceReview = null;
      _sourceProblems = const <String>[];
      _sourceStatus = null;
      _sourceStatusIsError = false;
    });
  }

  /// The `Validate` command (§8): the DRY RUN of the edited text.
  ///
  /// It is the SAME call shape the commit will use —
  /// `importDocument(..., mode: ImportMode.replaceDocument, dryRun:
  /// true)` — and deliberately NOT `validateDocumentSource`: that
  /// primitive is a pure read with no revision pair and no review
  /// token, so its answer is not the answer the commit acts
  /// on. A dry run IS: the token it answers with is what
  /// [_sourceSave] replays, so what the user sees checked and what the
  /// save commits are one and the same measurement (SPEC_.md #12).
  Future<void> _sourceValidate() async {
    final draft = _sourceDraft;
    if (draft == null || _sourceBusy) return;
    final generation = ++_sourceRequestId;
    setState(() {
      _sourceBusy = true;
      _sourceReview = null;
      _sourceProblems = const <String>[];
      _sourceStatus = null;
      _sourceStatusIsError = false;
    });
    final outcome = await _sourcePreview(generation, draft);
    if (!mounted || generation != _sourceRequestId) return;
    // A clean answer paints `doctorValid`; a dirty one lists
    // the problems. BOTH branches say something: a
    // Validate that rendered nothing on a bad draft would be the
    // silent-success failure mode this round forbids.
    setState(() {
      _sourceBusy = false;
      if (outcome == null) return;
      _sourceReview = outcome.review;
      _sourceProblems = outcome.valid ? const <String>[] : outcome.problems;
      _sourceStatus = outcome.valid
          ? chromeOf(context).doctorValid
          : chromeOf(context).doctorInvalid;
      _sourceStatusIsError = !outcome.valid;
    });
  }

  /// The one dry run, shared by `Validate` and by the
  /// first half of `Save`. Returns null when the reply was
  /// superseded or the call was refused outright.
  Future<({bool valid, List<String> problems, AisetImportReview? review})?>
      _sourcePreview(int generation, String draft) async {
    final controller = widget.controller;
    final AisetImportResult result;
    try {
      result = await controller.service.importDocument(
        controller.documentId,
        draft,
        principal: controller.principal,
        mode: ImportMode.replaceDocument,
        dryRun: true,
      );
    } on AisetFailure catch (failure) {
      if (!mounted || generation != _sourceRequestId) return null;
      setState(() {
        _sourceBusy = false;
        _setStatus('${chromeOf(context).statusRefused} (${failure.code})',
            isError: true);
      });
      return null;
    }
    if (!mounted || generation != _sourceRequestId) return null;
    final failure = result.failure;
    if (failure != null) {
      // A refused preview issues NO committable token: the field
      // stays whatever the caller cleared it to.
      return (
        valid: false,
        problems: <String>[
          '${chromeOf(context).importRefused}: ${failure.code}',
          for (final issue in failure.issues) _sourceIssueLine(issue),
        ],
        review: null,
      );
    }
    final validation = result.validation;
    final problems = <String>[
      if (validation != null)
        for (final issue in validation.issues)
          if (issue.severity == AisetSeverity.error) _sourceIssueLine(issue),
    ];
    final valid = (validation?.valid ?? true) && problems.isEmpty;
    // The token is stored HERE, at its one production site and
    // only for a CLEAN preview: `Save` commits the field
    // and nothing else, so a draft the pipeline did not accept can
    // never reach `_commit` even by a future caller that forgets to
    // check `valid`.
    if (valid) _sourceReview = result.review;
    return (
      valid: valid,
      problems: problems,
      review: valid ? result.review : null,
    );
  }

  /// One problem line: the stable rule, the POINTER and the core's own
  /// message. Never a configured value
  /// (amendment 26), and the three parts are the core's strings,
  /// not copies of them.
  String _sourceIssueLine(AisetIssue issue) =>
      '${issue.rule} ${issue.path}: ${issue.message}';

  /// The `Save` command (SPEC_.md #12, SPEC.md §15 + §12).
  ///
  /// Three steps and no new commit site:
  ///
  ///  1. the DRY RUN over the edited text — a save with an
  ///     invalid draft is refused before anything is asked for;
  ///  2. the review token that dry run answered with is HELD, exactly
  ///     as `ImportPanel` holds its `_preview`;
  ///  3. the real `importDocument(…, mode: replaceDocument,
  ///     review: that token)` with `dryRun` left at its `false`
  ///     default. The core drives its conditional write from
  ///     the token's base, so a store that moved since the review
  ///     answers `REVISION_CONFLICT` and writes nothing
  ///     (`proposal_1.md` item 1) — the raw save inherits the CAS
  ///     instead of re-implementing one.
  ///
  /// A stored save refreshes the editor through the
  /// controller's own reload affordance, the same way §D1 state 4
  /// does, and the editor drops back to the read view.
  /// A REFUSED save keeps the edited text on screen
  /// (SPEC.md §17) and names the code.
  Future<void> _sourceSave() async {
    final draft = _sourceDraft;
    if (draft == null || _sourceBusy) return;
    // A token held from `Validate` IS this draft's validation
    // (`_onSourceDraftChanged` drops it on every keystroke), so replaying
    // it is what makes the sequence "edit, Validate, the document moves
    // elsewhere, Save" answer `REVISION_CONFLICT` instead of silently
    // overwriting the other write. A Save with no held
    // token reviews first (the brief's validate-then-commit),
    // binding to the base that preview reads.
    final held = _sourceReview;
    final generation = ++_sourceRequestId;
    setState(() {
      _sourceBusy = true;
      _sourceProblems = const <String>[];
      _sourceStatus = null;
      _sourceStatusIsError = false;
    });
    if (held == null) {
      // Steps 1+2: the dry run that fills `_sourceReview`.
      final outcome = await _sourcePreview(generation, draft);
      if (!mounted || generation != _sourceRequestId) return;
      if (outcome == null) {
        setState(() => _sourceBusy = false);
        return;
      }
      if (!outcome.valid) {
        setState(() {
          _sourceBusy = false;
          _sourceProblems = outcome.problems;
          _sourceStatus = chromeOf(context).doctorInvalid;
          _sourceStatusIsError = true;
        });
        return;
      }
    }
    // THE token, read back from the FIELD: a commit may only replay
    // what this state actually holds, never a locally recomputed
    // one. With no token there is no commit at all —
    // a tokenless replace would bind to the base the commit itself
    // reads and clobber a concurrent write (SPEC_.md #12).
    final review = _sourceReview;
    if (review == null) {
      setState(() {
        _sourceBusy = false;
        _sourceStatus = chromeOf(context).doctorInvalid;
        _sourceStatusIsError = true;
      });
      return;
    }
    // Step 3: the commit, replaying the review it holds. NOTHING here
    // bypasses the pipeline: no `applyOperations`, no `setValue`, no
    // direct write, and the service keeps its three `_commit(`
    // occurrences.
    final controller = widget.controller;
    final AisetImportResult committed;
    try {
      committed = await controller.service.importDocument(
        controller.documentId,
        draft,
        principal: controller.principal,
        mode: ImportMode.replaceDocument,
        review: review,
      );
    } on AisetFailure catch (failure) {
      if (!mounted || generation != _sourceRequestId) return;
      setState(() {
        _sourceBusy = false;
        _setStatus('${chromeOf(context).statusRefused} (${failure.code})',
            isError: true);
      });
      return;
    }
    if (!mounted || generation != _sourceRequestId) return;
    final write = committed.write;
    if (committed.stored) {
      setState(() {
        _sourceBusy = false;
        _sourceEditing = false;
        _sourceReview = null;
        _sourceProblems = const <String>[];
        _sourceStatus = null;
        _sourceStatusIsError = false;
      });
      _setStatus(
          '${chromeOf(context).actionSave}: ok'
          '${write?.revision != null ? ' (${write!.revision})' : ''}',
          isError: false);
      // The saved document is the new stored source: re-read through
      // the controller so the tree, the snapshot and the read view all
      // adopt the committed bytes (the same amendment-8 refresh
      // `ImportPanel` fires after a stored import).
      unawaited(controller.reload());
      return;
    }
    // Refused: the edited text SURVIVES, untouched, and the
    // reason is the core's stable code.
    final failure = committed.failure;
    setState(() {
      _sourceBusy = false;
      _sourceReview = null;
      _sourceStatus =
          '${chromeOf(context).importRefused}: ${failure?.code ?? ''}';
      _sourceStatusIsError = true;
      _sourceProblems = [
        for (final issue in failure?.issues ?? const <AisetIssue>[])
          _sourceIssueLine(issue),
      ];
    });
  }

  /// The `Cancel` command: discard the edited text and
  /// return the panel to the READ view. The panel itself stays
  /// open — the way it was opened is the `Tools…` Source entry,
  /// and closing the panel is that entry's business, not
  /// Cancel's. The stored bytes come back from `_sourceText`,
  /// which the edit never mutated.
  void _sourceCancelEdit() {
    setState(() {
      _sourceEditing = false;
      _sourceDraft = null;
      _sourceReview = null;
      _sourceBusy = false;
      _sourceProblems = const <String>[];
      _sourceStatus = null;
      _sourceStatusIsError = false;
    });
  }

  // -- the Export/Import seam engagement (round ui-r4a, §9 + C1) ------------

  /// The sink the Export panel writes through: the host's
  /// [AisetEditor.exportSink] when it supplied one, and the browser
  /// default ONLY where the conditional import really provides a browser
  /// implementation.
  ///
  /// THE ORDER IS THE WHOLE RULE (`proposal_ui_update1.md` §9, resolution
  /// `C1`): a host-supplied seam always wins, and the web default exists
  /// so a web host gets a working built-in for free. On the VM the stub
  /// variant of `web_io_facade.dart` reports
  /// [webIoSupported] `false`, so this getter returns exactly what
  /// it returned before ui-r4a — `null` for a host that wired no seam — and §D0's
  /// "no seam means a disabled command, never a fake" entry stays
  /// disabled on desktop and Android. Those platforms cannot get a
  /// plugin-free default at all: a native save dialog needs a plugin and the
  /// library owns no host IO (§9).
  ///
  /// `late final` rather than a fresh call per build: the seam instance is
  /// part of the panel's widget identity, and a
  /// `AisetEditor` rebuild must not look like a new destination to a host.
  AisetExportSink? get _exportSink =>
      widget.exportSink ?? (webIoSupported ? _webExportSink : null);

  /// The reader the Import panel reads through, with the same engagement rule
  /// as [_exportSink]. It is the seam `ImportPanel` reads during its
  /// `initState`, so the memoized default also keeps that
  /// one-shot read pointed at one object.
  AisetImportSourceReader? get _importReader =>
      widget.importReader ?? (webIoSupported ? _webImportReader : null);

  /// The memoized browser default sink; only reachable when
  /// [webIoSupported] is `true`, so the VM never calls the stub factory that
  /// would throw [UnsupportedError].
  late final AisetExportSink _webExportSink = createWebExportSink();

  /// The memoized browser default reader; same laziness rule as
  /// [_webExportSink].
  late final AisetImportSourceReader _webImportReader = createWebImportReader();

  /// Opens/closes the inline Export panel (slice UI-3, §D2). The
  /// panel owns its own async state (`ExportPanel`'s
  /// `State`); removing it from the tree on close disposes it, so
  /// the §D0 close/drop rule is met structurally. Opening
  /// is reachable only when the owner passed an `exportSink`.
  void _openExport() {
    setState(() => _exportExpanded = !_exportExpanded);
  }

  /// Closes the Export panel.
  void _closeExport() {
    setState(() => _exportExpanded = false);
  }

  /// Opens/closes the inline Import panel (slice UI-4a, §D1). The
  /// panel owns its own async state (`ImportPanel`'s `State`);
  /// removing it from the tree on close disposes it, so the §D0
  /// close/drop rule is met structurally. With no host reader seam the entry
  /// is disabled and `_openImport` is unreachable, EXCEPT for the §D4
  /// LKG hand-off, which opens this panel through
  /// [_lkgUseAsImportSource] instead. The toggle-CLOSE route goes
  /// through [_closeImport] so the handed recovered copy is dropped by
  /// every way of closing the panel (§D0).
  void _openImport() {
    if (_importExpanded) {
      _closeImport();
      return;
    }
    setState(() => _importExpanded = true);
  }

  /// Closes the Import panel (the scaffold's Close affordance and the
  /// panel's own IO-06 cancel both route here). The recovered copy handed over
  /// by the §D4 LKG affordance goes with it: document-derived text never
  /// outlives the panel (§D0), and the next open is back on the host seam.
  void _closeImport() {
    setState(() {
      _importExpanded = false;
      _lkgImportSource = null;
    });
  }

  /// Opens/closes the inline Last-known-good panel (slice UI-5, §D4). The
  /// panel owns its own async state (`LkgPanel`'s `State`); removing it from
  /// the tree on close disposes it, so the §D0 close/drop rule is met
  /// structurally. Opening needs NO host seam: §D4 makes the command
  /// always available and run on demand, and a principal without
  /// `settings_load_lkg` gets the `FORBIDDEN` throw the panel renders.
  void _openLkg() {
    setState(() => _lkgExpanded = !_lkgExpanded);
  }

  /// Closes the LKG panel (the scaffold's Close affordance and the §D4
  /// hand-off both route here).
  void _closeLkg() {
    setState(() => _lkgExpanded = false);
  }

  /// §D4's ONE acted affordance: the recovered copy becomes the Import
  /// review's SOURCE and the LKG panel closes. This is deliberately NOT a
  /// restore — the text goes through the whole §D1 flow (the merge flags, the
  /// dry-run review, the diff, the explicit commit, the core's CAS), exactly
  /// like a host-picked file, so a recovered copy cannot bypass amendment 12's
  /// confirmation ladder by being dressed as a button.
  ///
  /// It is ONE `setState`: closing LKG and opening Import is a single
  /// transition, so no frame shows neither panel. The buffer itself is NOT
  /// dropped here — see [_lkgImportReader] for why, and
  /// [_closeImport] for where it goes.
  void _lkgUseAsImportSource(AisetImportSourceResult source) {
    setState(() {
      _lkgExpanded = false;
      _lkgImportSource = source;
      _importExpanded = true;
    });
  }

  /// The synthetic one-shot [AisetImportSourceReader] that serves the
  /// handed-over recovered copy to the Import panel in place of the host's
  /// seam (§D4: the OVERRIDE wins over the host seam while it is active).
  ///
  /// It reads nothing and opens nothing: the copy is already in hand from the
  /// LKG read, and the library owns no I/O. The buffer stays
  /// held for as long as the panel it fed is open, because
  /// `ImportPanel`'s `initState` invokes the reader DURING the build of
  /// the frame (an un-awaited call, not an async gap), so clearing it
  /// from inside the reader would be a `setState` in build — and would also
  /// unmount the panel for a host that wired no `importReader` seam, which is
  /// exactly the host §D4's escape hatch exists for. [_closeImport]
  /// and both lifecycle resets drop it instead, which is the §D0 rule
  /// ("none may outlive the panel") met at the panel boundary.
  AisetImportSourceReader _lkgImportReader(AisetImportSourceResult source) =>
      () async => source;

  /// Runs the report-only diagnosis THROUGH THE SERVICE (HUI-09: this
  /// widget calls and renders the answer; it re-checks nothing
  /// and grants nothing). The default report-only [AisetDoctorFixRequest]
  /// is deliberate — the repair half of §D3 is slice UI-2b.
  ///
  /// [AisetService.doctor] THROWS its caller errors (`NOT_FOUND`, and
  /// `FORBIDDEN` for a principal without `settings_read_effective`,
  /// `service.dart`'s `_require`), unlike `importDocument`/
  /// `exportDocument` which answer with a result `failure`. §D0's rule
  /// for a throwing surface is: catch it and render its stable
  /// code in the panel, never let it escape into the tree.
  ///
  /// Every fetch carries the [_doctorRequestId] [generation], so a
  /// superseded reply (a close/re-open, a controller swap) can never
  /// paint a report of a state other than the one the panel shows.
  Future<void> _fetchDoctor(int generation) async {
    final controller = widget.controller;
    final AisetDoctorReport report;
    try {
      report = await controller.service.doctor(
        controller.documentId,
        principal: controller.principal,
      );
    } on AisetFailure catch (failure) {
      if (!mounted || generation != _doctorRequestId) return;
      setState(() {
        _doctorFailure = failure;
        _doctorLoading = false;
      });
      return;
    }
    if (!mounted || generation != _doctorRequestId) return;
    setState(() {
      _doctorReport = report;
      _doctorLoading = false;
    });
  }

  /// Toggles one repair class of the selection (slice UI-2b). The
  /// selection is the panel's only write-path INPUT; applying still needs
  /// the explicit Apply command. Any outcome line shown is about the
  /// PREVIOUS selection, so it goes.
  void _toggleDoctorClass(AisetDoctorFixClass clazz, bool on) {
    setState(() {
      _doctorSelected = on
          ? <AisetDoctorFixClass>{..._doctorSelected, clazz}
          : _doctorSelected.difference(<AisetDoctorFixClass>{clazz});
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
  }

  /// The "Safe repair" preset: §D3 maps the baseline's `fix: true`
  /// (`AisetDoctorFixRequest.safe()`, i.e. `clamp` alone) onto one tap.
  /// It only changes the SELECTION; the batch still needs Apply.
  void _doctorSafeRepair() {
    setState(() {
      _doctorSelected = const <AisetDoctorFixClass>{AisetDoctorFixClass.clamp};
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
  }

  /// The panel's ONLY write path (§D3): the selected classes go to
  /// `AisetService.doctor` with the revision pair the REPORT NAMED, and
  /// the core delegates the batch to `applyOperations` itself. This
  /// widget never builds operations, never calls `applyOperations`,
  /// and re-checks nothing — `canWrite` is advisory chrome only.
  ///
  /// Like [_fetchDoctor], the reply is written only while its [generation]
  /// is still current (the close/swap/reload guards).
  Future<void> _doctorApply() async {
    if (_doctorApplying) return;
    final generation = _doctorRequestId;
    final controller = widget.controller;
    // The Apply control renders only with a report in hand, so a missing
    // report or revision token is a programming error, not a user state.
    final report = _doctorReport;
    if (report == null) return;
    final source = report.revision;
    final descriptor = report.descriptorRevision;
    setState(() => _doctorApplying = true);
    final AisetDoctorReport result;
    try {
      result = await controller.service.doctor(
        controller.documentId,
        principal: controller.principal,
        fix: AisetDoctorFixRequest.classes(_doctorSelected),
        expected: RevisionPair(source: source, descriptor: descriptor),
      );
    } on AisetFailure catch (failure) {
      // A caller-error throw of the revision-bound call: `REVISION_CONFLICT`
      // (the store moved since the diagnosis) or `FORBIDDEN`.
      // Nothing was written; §D0 renders the stable code.
      if (!mounted || generation != _doctorRequestId) return;
      setState(() {
        _doctorOutcomeErr = failure.code;
        _doctorApplying = false;
      });
      return;
    }
    if (!mounted || generation != _doctorRequestId) return;
    if (result.applied) {
      // One batch, all-or-nothing: the success line carries the new
      // revision token, the selection is spent, and the tree, chips and
      // open panels re-read the committed state through the reload. The
      // reload's revision-change branch drops `_doctorReport` and
      // re-diagnoses; `_doctorOutcomeOk` SURVIVES that drop by design.
      setState(() {
        _doctorOutcomeOk = result.newRevision;
        _doctorSelected = const <AisetDoctorFixClass>{};
        _doctorOutcomeErr = null;
        _doctorApplying = false;
      });
      unawaited(controller.reload());
      return;
    }
    // DOC-01 / refused-batch answer: a COMPLETE report with `applied:
    // false`, whose skip rows name why nothing was written.
    // Nothing changed on disk, so the report is refreshed IN PLACE
    // and no reload is fired (§D3).
    //
    // Finding T4-02 (HIGH, §D3): one refused-batch shape is NOT an
    // ordinary skip, and the `on AisetFailure` catch above can never see
    // it. The diagnosis carries the revision it READ
    // (`service.doctor` takes `_states[documentId]`, so a store that
    // moved under this service's cache still answers the
    // `expected` pair), and the conflict then surfaces INSIDE the
    // doctor's own one delegated `applyOperations` — which
    // reports a refusal as a VALUE. The skipped rows carry the core's
    // REVISION_CONFLICT reason, and the panel would render
    // them as just more skips: the §D3
    // REVISION_CONFLICT→reload-and-re-diagnose rung sat
    // UNREACHABLE, because the affordance is keyed on
    // `_doctorOutcomeErr` and this path left it null. So name the
    // conflict instead: the rows below say what was refused and
    // the outcome line plus "Reload & re-diagnose"
    // say how to recover. Nothing was written (DOC-01),
    // so the report is still refreshed in place and no reload is fired here.
    final conflict = result.skipped.any(
            (skip) => skip.reason == kDoctorConflictSkipReason);
    setState(() {
      _doctorReport = result;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr =
          conflict ? AisetErrorCode.revisionConflict : null;
      _doctorApplying = false;
    });
  }

  /// Re-runs the report-only diagnosis on demand (a stale report, or a
  /// diagnosis that was refused earlier).
  void _doctorReread() {
    final generation = ++_doctorRequestId;
    setState(() {
      _doctorLoading = true;
      _doctorReport = null;
      _doctorFailure = null;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
    unawaited(_fetchDoctor(generation));
  }

  /// The REVISION_CONFLICT recovery of §D3: reread the document through
  /// the controller so the panel re-diagnoses the revision the store
  /// actually holds. The revision-change branch of
  /// [_onControllerChanged] may already supersede this generation
  /// (it bumps the counter and re-fetches); the guard below
  /// makes that a no-op, and the same-revision case falls through to
  /// the explicit re-fetch.
  Future<void> _doctorReloadReread() async {
    final generation = ++_doctorRequestId;
    setState(() {
      _doctorLoading = true;
      _doctorReport = null;
      _doctorFailure = null;
      _doctorOutcomeOk = null;
      _doctorOutcomeErr = null;
    });
    await widget.controller.reload();
    if (!mounted || generation != _doctorRequestId) return;
    await _fetchDoctor(generation);
  }

  // -- the raw source view (slice 4d, `SPEC.md` amendment 14) ----------------

  /// Toggles the read-only source panel. Opening FETCHES both texts
  /// through the controller ([_loadSourceView]); closing DROPS both
  /// buffers so no source bytes linger in widget state after the
  /// view is hidden.
  Future<void> _toggleSource() async {
    final generation = ++_sourceRequestId;
    if (_sourceExpanded) {
      setState(() {
        _sourceExpanded = false;
        _sourceLoading = false;
        _sourceText = null;
        _descriptorText = null;
        // ui-r3 §8: the editor is per-view state exactly
        // like the buffers, so closing drops the draft AND
        // the review token with them (§D0: nothing document-derived
        // outlives the panel). A re-open is the read view.
        _sourceEditing = false;
        _sourceDraft = null;
        _sourceReview = null;
        _sourceBusy = false;
        _sourceProblems = const <String>[];
        _sourceStatus = null;
        _sourceStatusIsError = false;
      });
      return;
    }
    setState(() {
      _sourceExpanded = true;
      _sourceLoading = true;
      _sourceText = null;
      _descriptorText = null;
    });
    await _loadSourceView(generation);
  }

  /// Fetches the raw source and descriptor texts for an OPEN
  /// panel through the controller — the service's authorized
  /// projection is the only source of what renders (HUI-09: no
  /// widget-side read, no second redaction, no bypass).
  ///
  /// Every fetch carries the [_sourceRequestId] [generation]: a
  /// superseded reply (a close/re-open, a controller swap, a
  /// revision refresh racing an older reply) is dropped, so the panel
  /// can never show the source of a document other than the CURRENT
  /// snapshot.
  ///
  /// A fetch failure (a document that vanished) is reported on the
  /// toolbar status line with its stable code — the same pattern as
  /// every other command here — and the panel then honestly says the
  /// source is not available.
  Future<void> _loadSourceView(int generation) async {
    final controller = widget.controller;
    final String? source;
    final String? descriptor;
    try {
      source = await controller.loadSource();
      descriptor = await controller.loadDescriptorSource();
    } on AisetFailure catch (failure) {
      if (!mounted || generation != _sourceRequestId) return;
      setState(() => _sourceLoading = false);
      _setStatus('${chromeOf(context).statusRefused} (${failure.code})',
          isError: true);
      return;
    }
    if (!mounted || generation != _sourceRequestId) return;
    setState(() {
      _sourceText = source;
      _descriptorText = descriptor;
      _sourceLoading = false;
    });
  }

  // -- structural affordance gating ------------------------------------------

  /// Whether the row offers the inline ADD mini-form (slice 3c):
  ///
  ///  * a CONTAINER row whose container takes new entries —
  ///    an array with an item declaration (append `add /list/-`) or an
  ///    object with `additional_children` (dynamic key
  ///    `add /obj/key`) — gated by the controller's `canAdd`
  ///    RENDER hint;
  ///  * an ABSENT declared row (the 3b mount point): creating
  ///    the key is `add` AT the key's own pointer, governed by
  ///    the declared node itself plus the parent container hint.
  ///
  /// `canAdd` alone is NOT enough: the descriptor governs a hidden
  /// secret subtree (the projection only dropped its VALUES), so
  /// `canAdd` can answer true for a row the snapshot WITHHOLDS — the
  /// binding's `secretHiddenHere` (the snapshot's own redaction
  /// report, mirroring 3b's secret logic) removes every structural
  /// affordance from such a row. The service stays the true
  /// authority on apply (HUI-09) either way.
  bool _offersAdd(String path, _TreeModel model) {
    final binding = model[path];
    if (binding == null || binding.secretHiddenHere) return false;
    final node = binding.node;
    if (node == null) return false; // undeclared: drop vocabulary (3d+)
    if (binding.isContainer) {
      if (!widget.controller.canAdd(path)) return false;
      return switch (node.type) {
        'array' => node.itemNode != null,
        'object' => node.additionalChildren != null,
        _ => false,
      };
    }
    // The absent-keys-view row: the 3b placeholder mount point.
    if (!binding.absent || path.isEmpty) return false;
    if (node.readOnly || node.hasConst) return false;
    if (subtreeHasSecret(node) &&
        !widget.controller.principal.has(AisetPermission.editSecret)) {
      return false;
    }
    return widget.controller.canAdd(parentPointerText(path));
  }

  /// Whether the row offers remove: the `canRemove` hint AND not
  /// a withheld-secret row. `canRemove` already carries the
  /// authorized-view PRESENCE (a row that is absent or redacted has
  /// no view position), so the conjunction stays honest for both.
  bool _offersRemove(String path, _TreeModel model) {
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return false;
    return widget.controller.canRemove(path);
  }

  /// Whether the row offers rename: the `canRename` hint (which
  /// requires an OBJECT parent and a present, non-fixed, non-protected
  /// key in the authorized view) AND not a hidden row.
  bool _offersRename(String path, _TreeModel model) {
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return false;
    return widget.controller.canRename(path);
  }

  /// The move up/down availability of the row. The
  /// simple up/down PAIR is the documented choice for the
  /// multi-step move gesture (no drag machinery this slice):
  /// the `canMove` hint carries the write/secret/array gates and
  /// the authorized presence, the stored array length
  /// carries the neighbor bounds, and a hidden-secret row gets
  /// neither affordance.
  ({bool up, bool down}) _moveBounds(String path, _TreeModel model) {
    const none = (up: false, down: false);
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return none;
    if (!widget.controller.canMove(path)) return none;
    final split = _splitPointerSafe(path);
    final index = split == null ? null : int.tryParse(split.token);
    if (split == null || index == null) return none;
    final container = widget.controller.snapshot?.storedAt(split.parentPointer);
    final length = container is List ? container.length : 0;
    return (up: index > 0, down: index + 1 < length);
  }

  // -- structural staging (batch-level atomicity, amendment 8) ---------------

  /// Stages one ADD affordance submission. Three shapes:
  ///
  ///  * an ABSENT declared row (leaf or container, the 3b mount
  ///    point): `add` AT the row's own pointer — the key IS the
  ///    row, the form asks no key text. An empty value
  ///    buffer on an absent CONTAINER row creates the container's
  ///    empty literal (`{}` / `[]`) — the honest first half of a
  ///    create-then-fill batch;
  ///  * a present ARRAY container: append via the core's `/list/-`
  ///    marker (the same token `AisetOperation.add` documents and
  ///    `_authorizeAdd` requires);
  ///  * a present dynamic-keyed OBJECT container: `add /obj/<key>`
  ///    with the typed key.
  ///
  /// The value is RAW STORED text exactly like the 3b scalar
  /// editor, so a `${VAR}` token stays a token. Staging only — the
  /// SERVICE applies the whole draft atomically on Apply
  /// (`SPEC.md` amendment 8; never stage-and-apply per click).
  Future<void> _submitAdd(
      String rowPath, _TreeModel model, String key, String value) async {
    final binding = model[rowPath];
    if (binding == null) return;
    final node = binding.node;
    final String path;
    final DescriptorNode? valueNode;
    if (!binding.isContainer || binding.absent) {
      path = rowPath; // create the row itself
      valueNode = node;
    } else if (node?.type == 'array') {
      path = '$rowPath/$_appendMarker';
      valueNode = node?.itemNode;
    } else {
      if (key.isEmpty) return; // a dynamic object needs a key
      path = '$rowPath/${_escapeToken(key)}';
      valueNode = node?.additionalChildren;
    }
    final submitted = _addSubmission(valueNode, value);
    if (submitted == null && binding.isContainer && binding.absent) {
      // The empty-buffer container create described above.
      await _stageAndValidate([
        AisetOperation(
          kind: AisetOperationKind.add,
          path: path,
          valueText: node?.type == 'array' ? '[]' : '{}',
        ),
      ]);
      return;
    }
    await _stageAndValidate([
      AisetOperation(
        kind: AisetOperationKind.add,
        path: path,
        valueText: submitted,
      ),
    ]);
  }

  /// Stages a per-row REMOVE of the row's own pointer.
  Future<void> _submitRemove(String path) => _stageAndValidate([
        AisetOperation(kind: AisetOperationKind.remove, path: path),
      ]);

  /// Stages a per-row RENAME: the object member at [path]
  /// gets the new key (non-empty is the local contract; the key's
  /// governance is the SERVICE's, HUI-09). A rename of a
  /// DYNAMIC key is `rename` in place — never
  /// remove-plus-add (`SPEC.md` amendment 8).
  Future<void> _submitRename(String path, String newKey) async {
    final split = _splitPointerSafe(path);
    if (split == null || newKey.isEmpty || split.token == newKey) return;
    await _stageAndValidate([
      AisetOperation(kind: AisetOperationKind.rename, path: path, to: newKey),
    ]);
  }

  /// Stages a move of the array item at [path] one slot in [delta]
  /// (up = -1, down = +1) with the core's `move` vocabulary:
  /// `from` = the source item, `path` = the TARGET INDEX
  /// pointer; `applyMove` uses only the index token of the
  /// target and takes the item's comments with it.
  Future<void> _stageMove(String path, int delta) async {
    final split = _splitPointerSafe(path);
    if (split == null) return;
    final index = int.tryParse(split.token);
    if (index == null) return;
    final target = index + delta;
    if (target < 0) return; // the up affordance is bounded off
    await _stageAndValidate([
      AisetOperation(
        kind: AisetOperationKind.move,
        from: path,
        path: '${split.parentPointer}/$target',
      ),
    ]);
  }

  /// The `AisetOperation.valueText` of an add submission: the
  /// SAME stored-text rule as the 3b scalar editor — a string
  /// node submits JSON5-quoted text (a quoted `"${VAR}"`
  /// re-parses as a placeholder token), a container/other node
  /// submits the raw JSON5 text the user typed (`5`,
  /// `true`, `{}`, `[1, 2]`). `null` answers an empty
  /// buffer — incomplete local input stays the editing
  /// buffer (amendment 17); the service re-validates every
  /// submission (HUI-09).
  String? _addSubmission(DescriptorNode? node, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return switch (node?.type ?? 'any') {
      'string' => jsonEncode(value),
      _ => trimmed,
    };
  }

  ({String parentPointer, String token})? _splitPointerSafe(String path) {
    try {
      return splitPointer(path);
    } on Object {
      return null;
    }
  }

  // -- expansion ------------------------------------------------------------------

  /// The expansion model. The controller's flags are VIEW HINTS it
  /// stores (amendment 15's command list, served headlessly); the
  /// per-row taps are widget state layered on top:
  ///
  ///  * by default (and after [AisetEditorController.expandAll]) every
  ///    container is open EXCEPT the subtrees under [_collapsed];
  ///  * after [AisetEditorController.collapseAll] only the pointers in
  ///    [_openExplicitly] and their ancestor chains are open — a tap
  ///    in a collapsed tree reveals one level at a time down to
  ///    the tapped node;
  ///  * a hint TRANSITION resets the other layer, so
  ///    `collapseAll()` then `expandAll()` really shows every row
  ///    again.
  ///
  /// The sets can only name positions the CURRENT model holds, so a
  /// stale pointer from a removed subtree is inert.
  void _syncExpansionHints(AisetEditorController controller) {
    if (controller.allExpanded != _lastAllExpanded) {
      _lastAllExpanded = controller.allExpanded;
      if (controller.allExpanded) _collapsed.clear();
    }
    if (controller.allCollapsed != _lastAllCollapsed) {
      _lastAllCollapsed = controller.allCollapsed;
      if (controller.allCollapsed) {
        _openExplicitly.clear();
        _collapsed.clear();
      }
    }
  }

  Set<String> _openContainerSet(_TreeModel model) {
    final controller = widget.controller;
    if (controller.allCollapsed) {
      return {for (final path in model.order) if (_openExplicitly.contains(path)) path};
    }
    final open = <String>{for (final path in model.order) path};
    for (final path in _collapsed) {
      open.removeAll(_subtree(model, path));
    }
    return open;
  }

  void _toggleExpansion(
      AisetEditorController controller, _TreeModel model, String path) {
    if (controller.allCollapsed) {
      if (_openExplicitly.contains(path)) {
        _openExplicitly.removeAll(_subtree(model, path));
      } else {
        // Reveal the tapped node AND its ancestor chain: a
        // collapsed tree opens level by level down to it.
        _openExplicitly.addAll(
            pointerPrefixes(path).where(model.rowsByKey.containsKey));
      }
      return;
    }
    if (_collapsed.contains(path)) {
      _collapsed.remove(path);
    } else {
      _collapsed.add(path);
    }
  }

  static Set<String> _subtree(_TreeModel model, String path) {
    if (path.isEmpty) return {for (final candidate in model.order) candidate};
    final prefix = '$path/';
    return {
      for (final candidate in model.order)
        if (candidate == path || candidate.startsWith(prefix)) candidate,
    };
  }

  // -- host-environment minimum -----------------------------------------------------

  // Slice 3e-ii factored the Directionality/MediaQuery/chrome
  // injection and the chrome lookup out into
  // `aiset_host_basics.dart` (`ensureHostBasics`, `chromeOf`) so the
  // editor and the shells share one mechanism; DECISION(l10n-ancestor)
  // documents it there.
}

/// The placeholder while the first snapshot load runs.
class _StatusPlaceholder extends StatelessWidget {
  const _StatusPlaceholder();

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.all(paint.spacing.inset),
      // S4f: a plain status line names its role — the caption
      // shape in the secondary text role (amendment 48.1:
      // no line of the shell may fall back to the ambient style).
      child: Text(
        chromeOf(context).statusLoading,
        key: const ValueKey<String>('aiset-editor-status'),
        style: paint.typography.caption
            .merge(TextStyle(color: paint.secondaryText)),
      ),
    );
  }
}

/// The TOP-LEVEL container of [path]: the first pointer segment
/// with its token UNESCAPED (`/p~1layer/x` → `/p/layer`,
/// `''` → `''`).
///
/// This is the section key of `proposal_1.md` VISUAL row 2 as amended
/// by `proposal_ui_update1.md` §5: every row under `/player` belongs to the
/// `player` section, and the escaped token is what the section's OWN
/// row addresses by key, so an array index (`/tags/0`) yields
/// `/tags` exactly as an object member (`/ui/volume`) yields `/ui`.
String _topLevelContainerPath(String path) {
  if (path.isEmpty) return '';
  final cut = path.indexOf('/', 1);
  // `pointerOfTokens`/`unescapePointerToken` are the same pair
  // `parentPointerText` is built from, so the derived section
  // pointer is a well-formed pointer and not a raw token.
  final raw = cut < 0 ? path.substring(1) : path.substring(1, cut);
  return pointerOfTokens([unescapePointerToken(raw)]);
}

// `proposal_ui_update1.md` §7 retired the `_TechnicalDetailsToggle`
// line widget: the technical-details disclosure is a
// control of the toolbar's command run now (`editor_toolbar.dart`,
// the `details-technical-toggle` entry of `_ToolbarRow`),
// and its visible contract line
// (`details-technical-hint`, `hintTechnicalDetails`, amendment 40)
// travels with it. Both keys, the state owner
// (`_technicalDetails`) and the reset rules are unchanged; only the
// widget and its row are gone.

/// The capped, self-scrolling pinned CHROME BAND of AISET-1
/// (`local_aiset_bug_report1.md`): the operation panels of §D0's
/// "between the toolbar and the tree", the status line and its chips,
/// and the conflict banner.
///
/// Why a band at all: pinning chrome above a scrollable tree moves the
/// reported defect one level down unless the pinned area is bounded,
/// because these rows grow with the DOCUMENT — a Doctor report of a
/// document with hundreds of issues, an import review with a candidate
/// tree — and a pinned column that claims its content height leaves a
/// short viewport with no tree at all. So the band gets a ceiling
/// (`_aisetChromeBandHeight`) and scrolls its own content inside it.
///
/// Why exactly these rows, and not the command run or the search
/// field: `toolbar` and `_SearchFieldBar` are the two affordances
/// AISET-1 names ("the command run … and the search field stay
/// visible"), so both are pinned as their own uncapped rows — the
/// command run ABOVE the band, the field bar BELOW it — and the band's
/// cap can never hide them. `proposal_ui_update1.md` §7 removed the
/// third uncapped row, the technical-details disclosure,
/// by making that view command a control of the command run, which
/// serves report2/AISET-5's requirement from the row that is always on
/// screen. Everything inside the band is
/// document-derived state, and reaching the rest of it through the
/// band's own scroll is the trade the §D0 panels already make
/// inside `AisetEditorPanel`.
///
/// The layout is `ConstrainedBox(maxHeight)` over a
/// `SingleChildScrollView`: the band takes its content height while
/// the content fits (no open panel costs the tree nothing) and
/// switches to the ceiling plus an inner scroll once it does not. The
/// scroll view's `Clip.hardEdge` default is what keeps a half-scrolled
/// panel row out of the tree's pixels.
///
/// Owned keys: `aiset-editor-chrome` (the bounded box) and
/// `aiset-editor-chrome-scroll` (its viewport) — both new,
/// host-addressable surfaces of the pinned layout.
class _ChromeBand extends StatelessWidget {
  const _ChromeBand({required this.rows, required this.maxHeight});

  /// The band's rows, in the shipped order.
  final List<Widget> rows;

  /// The ceiling of the band; its content scrolls inside it.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      key: const ValueKey<String>('aiset-editor-chrome'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        key: const ValueKey<String>('aiset-editor-chrome-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
  }
}

/// The read-only raw source panel of slice 4d (`SPEC.md` amendment 14,
/// T-64): the lossless stored source text and, for a principal that
/// holds `settings_descriptor_raw`, the raw descriptor source text.
///
/// Contract:
///
///  * READ-ONLY presentation. There is no editor, no save, no write
///    path anywhere in this panel: it shows exactly what
///    [AisetEditorController.loadSource] and
///    [AisetEditorController.loadDescriptorSource] answered for the
///    CURRENT snapshot — the CST source text with its comments and
///    formatting, never a re-encode.
///  * NO second redaction. The bytes are the service's own authorized
///    `AisetSnapshot.sourceText`; a source the SEC-01
///    projection withholds answers `null` and renders the honest
///    [AppLocalizations.statusSourceHidden] line instead — the panel
///    never re-projects, placeholders or partially shows the text.
///  * `descriptorRaw`. The Descriptor sub-section renders ONLY when
///    [AisetEditorController.loadDescriptorSource] answered with text;
///    for a principal without the permission the section is ABSENT.
///
/// Layout: each body is a fixed-height scrollable viewport
/// so a long source neither resizes the tree nor pushes the toolbar
/// off-stage on narrow and wide surfaces alike (the fluid reflow of
/// amendment 16 is untouched: every panel line is inside the editor's own
/// vertical scroll).
class _SourcePanel extends StatelessWidget {
  const _SourcePanel({
    required this.loading,
    required this.sourceText,
    required this.descriptorText,
    required this.descriptorExpanded,
    required this.onToggleDescriptor,
    required this.editing,
    required this.canEdit,
    required this.busy,
    required this.onEdit,
    required this.onSourceChanged,
    required this.onValidateText,
    required this.onSaveText,
    required this.onCancelEdit,
    this.problems = const <String>[],
    this.statusText,
    this.statusIsError = false,
  });

  /// Whether a fetch is in flight for the CURRENT expansion.
  final bool loading;

  /// The loaded source text; `null` is the "no view" answer
  /// (withheld by SEC-01, ungated by `readSource`, or a failed read).
  final String? sourceText;

  /// The loaded descriptor source text; `null` renders NO descriptor
  /// section at all.
  final String? descriptorText;

  final bool descriptorExpanded;
  final VoidCallback onToggleDescriptor;

  // -- the editable raw source (round ui-r3, `proposal_ui_update1.md` §8) ----

  /// Whether the body is the EDITOR rather than the read view. The same
  /// panel is both (§8 R3: "the current panel being read-only is a gap"):
  /// this flag is the ONLY thing that flips `source-body`'s
  /// `readOnly`, and it starts false so every read-view contract of
  /// slice 4d keeps holding unchanged.
  final bool editing;

  /// Whether the actor may reach the editor at all: the same
  /// [AisetEditorController.canWrite] the commit itself is gated by.
  /// `false` keeps `source-edit` PRESENT and INERT with the
  /// `hintEditDisabled` reason (§D0: a disabled command, never a
  /// hidden one and never a fake).
  final bool canEdit;

  /// Whether a validate/save round trip is in flight: it disarms the
  /// three editor commands so a double tap cannot queue two commits.
  final bool busy;

  /// Asks the owner to open the editor (after the §8 dirty guard).
  final VoidCallback onEdit;

  /// Reports every edit of the buffer so the owner can hold the
  /// draft text across a tree rebuild (`SPEC.md` §17).
  final void Function(String text) onSourceChanged;

  /// The `Validate` command: the dry run of §8.
  final VoidCallback onValidateText;

  /// The `Save` command: §8's validate-then-review-then-commit.
  final VoidCallback onSaveText;

  /// The `Cancel` command: discard the edited text.
  final VoidCallback onCancelEdit;

  /// The problems the last dry run answered with, formatted by the
  /// OWNER (pointer and rule only, never a configured value —
  /// amendment 26). Empty renders nothing.
  final List<String> problems;

  /// The one-line outcome of the last
  /// validate/save: `chrome.doctorValid` when the draft is clean.
  final String? statusText;

  /// Whether [statusText] is a refusal rather than an all-clear.
  final bool statusIsError;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    // The descriptor section waits for the fetch to
    // settle, exactly like the source body.
    final descriptor = loading ? null : descriptorText;
    return Column(
      key: const ValueKey<String>('source-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
          child: Text(
            chrome.titleSourceSection,
            key: const ValueKey<String>('source-title'),
            // S4f: a panel header is PRIMARY text of its panel.
            style: paint.typography.sectionHeader
                .merge(TextStyle(color: paint.primaryText)),
          ),
        ),
        // The §8 command row, INSIDE the panel and never
        // in the `Tools…` menu: §7 pins that menu to exactly five entries,
        // so a sixth "Edit" entry would contradict the approved design.
        // These are the panel's OWN header controls, the same slot the
        // 4d panel always had for a command row (it simply had none).
        //
        // A `Wrap` with a right bias is the shape this round already
        // ships for a command run that may not clip (§7, ui-r1c):
        // Ahem advances every glyph at `fontSize`, so no case here
        // may claim "N controls on one line" — order, containment and
        // absence of overflow are what is pinned.
        Padding(
          padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: paint.spacing.buttonGap,
              runSpacing: paint.spacing.rowGap,
              alignment: WrapAlignment.end,
              children: [
                if (!editing)
                  // The disabled case keeps the command PRESENT and INERT
                  // with the reason as its hint (§D0): hiding it would leave a
                  // reader with no idea why the source cannot be edited, and
                  // enabling it would offer a commit the core refuses.
                  _FlatButton(
                    label: chrome.actionEdit,
                    keyName: 'source-edit',
                    hint: canEdit ? chrome.hintEdit : chrome.hintEditDisabled,
                    // NOT gated on [busy]: `busy` only exists WHILE the
                    // editor is open, so this branch can never race it,
                    // and opening a view is not a write.
                    onTap: canEdit ? onEdit : null,
                  )
                else ...[
                  _FlatButton(
                    label: chrome.actionValidate,
                    keyName: 'source-validate',
                    hint: chrome.hintSourceValidate,
                    onTap: busy ? null : onValidateText,
                  ),
                  _FlatButton(
                    label: chrome.actionSave,
                    keyName: 'source-save',
                    hint: chrome.hintSave,
                    onTap: busy ? null : onSaveText,
                  ),
                  _FlatButton(
                    label: chrome.actionCancel,
                    keyName: 'source-cancel',
                    hint: chrome.hintSourceCancel,
                    onTap: onCancelEdit,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (statusText case final String status)
          _DoctorLine(
            text: status,
            keyName: 'source-status',
            color: statusIsError ? paint.error : null,
          ),
        if (problems.isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
            child: Column(
              key: const ValueKey<String>('source-problems'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DoctorSectionHeader(headerText: chrome.doctorIssuesHeader),
                for (final problem in problems.indexed)
                  _DoctorLine(
                    text: problem.$2,
                    keyName: 'source-problem-${problem.$1}',
                    color: paint.error,
                  ),
              ],
            ),
          ),
        if (loading)
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: paint.spacing.gutter,
                vertical: paint.spacing.micro),
            child: Text(
              chrome.statusLoading,
              key: const ValueKey<String>('source-loading'),
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          )
        else if (sourceText case final String text)
          _RawTextBody(
            keyName: 'source-body',
            text: text,
            readOnly: !editing,
            onChanged: onSourceChanged,
          )
        else
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: paint.spacing.gutter,
                vertical: paint.spacing.micro),
            child: Text(
              chrome.statusSourceHidden,
              key: const ValueKey<String>('source-hidden'),
              // S4f: the honest "not available" line is a secondary
              // note; the PATH-level disclosure rule
              // (T2C-SECR-02) says a reason may be shown where a
              // value may not.
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          ),
        if (descriptor case final String text) ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
            child: _TapArea(
              keyName: 'descriptor-toggle',
              hint: chrome.hintDescriptorToggle,
              onTap: onToggleDescriptor,
              child: Text(
                '${descriptorExpanded ? chrome.glyphExpanded : chrome.glyphCollapsed} '
                '${chrome.titleDescriptorSection}',
                key: const ValueKey<String>('descriptor-title'),
                style: paint.typography.sectionHeader
                    .merge(TextStyle(color: paint.primaryText)),
              ),
            ),
          ),
          if (descriptorExpanded)
            _RawTextBody(keyName: 'descriptor-body', text: text),
        ],
      ],
    );
  }
}

/// One read-only raw-text body (slice 4d): the exact bytes the
/// controller answered, in a bounded scrollable viewport.
///
/// The read-only machinery is the widgets-layer `EditableText`
/// with `readOnly: true` — the same primitive the search field already
/// ships — so the text is selectable while typing can
/// change nothing: a readOnly `EditableText` rejects every text
/// mutation (only the selection updates) and paints no caret
/// (`showCursor` defaults to `!readOnly`). Material's
/// `SelectableText` is deliberately NOT used: the default UI owns
/// no Material leaf controls (`SPEC.md` amendment 17, see the library
/// doc).
///
/// The buffer mirrors [text] verbatim, so a revision change the editor
/// adopts replaces the view — it always shows what was just loaded,
/// never a stale splice.
class _RawTextBody extends StatefulWidget {
  const _RawTextBody({
    required this.keyName,
    this.text = '',
    this.readOnly = true,
    this.onChanged,
  });

  /// The widget-key token of the body (`source-body`,
  /// `descriptor-body`).
  final String keyName;

  /// The exact bytes to present.
  final String text;

  /// Whether typing can change nothing. `true` (the default,
  /// and every shipped caller but the raw editor) is the slice-4d
  /// read view; round ui-r3's `source-edit` is the one caller that
  /// passes `false` (§8: the SAME panel is the read view and the
  /// editor).
  final bool readOnly;

  /// Reports each edit while [readOnly] is `false`; ignored by the
  /// read view. It lets the owner hold the draft text for the commit
  /// without feeding it back as a fresh [text] on every
  /// keystroke (see [_RawTextBodyState.didUpdateWidget]).
  ///
  /// `EditableText.onChanged` is `ValueChanged<String>` and is NOT
  /// `@Deprecated` in the pinned SDK (verified against
  /// `editable_text.dart:1488` and by the analyzer budget staying
  /// at 26), so the buffer's text is handed to the owner
  /// directly and no `TextEditingController` has to be threaded
  /// through the panel.
  final void Function(String text)? onChanged;

  /// The maximum painted height of one body; the content scrolls
  /// inside it.
  static const double maxHeight = 240;

  @override
  State<_RawTextBody> createState() => _RawTextBodyState();
}

class _RawTextBodyState extends State<_RawTextBody> {
  late final TextEditingController _buffer;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _buffer = TextEditingController(text: widget.text);
    _focus = FocusNode(debugLabel: 'aiset-${widget.keyName}');
  }

  @override
  void didUpdateWidget(_RawTextBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The read view mirrors [text] verbatim, so a revision
    // change the editor adopts replaces what is shown. The
    // EDITOR must not: while it is writable the buffer is the
    // USER's draft, and `SPEC.md` §17's rule ("a snapshot refresh
    // MUST NOT destroy input") applies to it exactly as it
    // applies to a field.
    //
    // The flip BACK to the read view (Cancel, or a stored save) does
    // reset, and the transition has to be its own condition: Cancel
    // leaves [text] equal to the same stored bytes the editor was
    // opened from, so a `text != oldText` test alone would never fire
    // and the discarded draft would keep painting as if it were
    // the document.
    if (oldWidget.readOnly != widget.readOnly ||
        (widget.readOnly && oldWidget.text != widget.text)) {
      _buffer.value = TextEditingValue(text: widget.text);
    }
  }

  @override
  void dispose() {
    _buffer.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final chrome = chromeOf(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: paint.border)),
        // The copy affordance lives HERE, on the shared
        // read-only body, so every large raw-text surface
        // (the raw source `source-body`, the raw
        // descriptor `descriptor-body`) gets the affordance
        // without the caller knowing (`proposal_ui_update1.md` §3).
        //
        // The mechanism is a Unicode TEXT glyph (`chrome.glyphCopy` = `⧉`)
        // with the paired `chrome.copyAll` as its accessible name —
        // the exact precedent the round's `+/−` toggle and the
        // `severityError`/`severityWarning` chips already use, so
        // `SPEC.md` amendment 40 ("visible label + semantics value; no
        // icon-only control") is honored without a Material
        // `Icons.copy` widget (which is a widget-only icon AND
        // would add a `package:flutter/material.dart` import, the
        // 27th `deprecated_member_use` this package's baseline forbids).
        //
        // The affordance sits in the top-right corner of
        // the box via a Stack: the body's own
        // `EditableText` internal viewport keeps its scroll (a
        // second nested scrollable would fight it, and the
        // affordance must not push the first line of text
        // down). Its opaque hit box is the ≥44 square the AISET-8
        // chip floor already reaches, so the affordance
        // is a thumb-size target without growing its painted ink.
        child: Stack(
          children: [
            // The scrollable body itself (unchanged).
            SizedBox(
              height: _RawTextBody.maxHeight,
              child: Padding(
                padding: EdgeInsets.all(paint.spacing.fieldPadding),
                child: EditableText(
                  key: ValueKey<String>(widget.keyName),
                  controller: _buffer,
                  focusNode: _focus,
                  readOnly: widget.readOnly,
                  maxLines: null,
                  // §40's help duty is deliberately NOT
                  // attached here: an editable text INPUT is the
                  // one open interpretation of this round
                  // (finding UIR2C-F1, TODO.md T-118, a USER decision).
                  // Adding or omitting a tip silently would decide
                  // it, so the field stays unwrapped and T-118
                  // remains the user's call.
                  onChanged: widget.readOnly ? null : widget.onChanged,
                  style: paint.typography.caption
                      .merge(TextStyle(color: paint.primaryText)),
                  cursorColor: paint.primaryText,
                  backgroundCursorColor: paint.border,
                ),
              ),
            ),
            // The copy affordance: top-right, above the
            // body's own scroll viewport.
            Positioned(
              top: 0,
              right: 0,
              child: _TapArea(
                keyName: 'copy-${widget.keyName}',
                hint: chrome.copyAll,
                minHitTarget: const Size.square(_kAisetMinTouchTarget),
                // `Clipboard.setData` is async but its
                // failure is not user-actionable:
                // on platforms where the system clipboard
                // is unavailable the promise completes
                // without the value reaching anywhere.
                // Swallowing the Future is what
                // the rest of the file already does
                // for fire-and-forget clipboard-like calls.
                onTap: () => unawaited(Clipboard.setData(
                    ClipboardData(text: _buffer.text))),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: paint.spacing.glyphGap,
                      vertical: paint.spacing.micro),
                  child: Text(
                    chrome.glyphCopy,
                    // Same role as the `+/−` toggle: an
                    // interactive affordance in the accent role
                    // (`SPEC_.md` amendment 47 `accentColor`).
                    style: paint.typography.control
                        .merge(TextStyle(color: paint.accent)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The document-level invalid-on-disk banner. The reason text is the
/// SNAPSHOT's own `invalidReason` — rule names and pointers, never a
/// configured value (`SPEC.md` amendments 2 and 26).
class _DocumentBanner extends StatelessWidget {
  const _DocumentBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.inset, vertical: paint.spacing.rowGap),
      child: Text(
        reason,
        key: const ValueKey<String>('aiset-editor-banner'),
        // S4f: the banner names its shape, not only its color:
        // a color-only style used to take the ambient size.
        // T-91c2 (R5): the color resolves through the scheme
        // (`error`), the shape stays the extension's.
        style: paint.typography.caption
            .merge(TextStyle(color: paint.error)),
      ),
    );
  }
}

/// The inline Doctor panel of slice UI-2a (`SPEC.md` amendment 14,
/// acceptance DOC-01, `proposal_stage4_service_operations.md` §D3): the
/// read-only diagnosis report of the CURRENT document.
///
/// Contract:
///
///  * **Report-only, display-only.** It renders the answer of
///    the core's default [AisetDoctorFixRequest.none] call, which
///    writes nothing. The fix-class checkboxes, the confirmation list
///    and the repair command of §D3 are slice UI-2b and are
///    ABSENT here — there is no affordance in this panel that could
///    reach the store.
///  * **The core's data verbatim.** Pointers, rule names, messages,
///    severity, the fix class label and every skip reason are the
///    report's own strings, in the report's own order (the
///    validator's walk order — the panel never re-sorts). Only the
///    section headers, the status line, the busy line, the
///    report-only chip and the reveal hint are ARB chrome
///    (amendment 40).
///  * **A thrown refusal is rendered, not rethrown** (§D0):
///    [AisetService.doctor] throws `NOT_FOUND`/`FORBIDDEN`, so the owner
///    catches the [AisetFailure] and hands it here; the panel shows its
///    stable code plus the core's own message. Neither carries a
///    configured value (amendment 26), so this stays leak-safe.
///  * **Values-free reporting** (§D0): the panel shows revision
///    TOKENS, pointers, rules and codes. It never paints
///    [AisetDoctorIssue.before]/[after] — those are the clamp/coerce
///    endpoints and the repair confirmation that shows
///    them belongs to UI-2b, together with amendment 44's mask.
///
/// Layout: it is the shared [AisetEditorPanel] scaffold,
/// so it inherits the bounded self-scrolling viewport, the
/// `panelClose` affordance and the theme paint; this widget supplies
/// only the report body.
class _DoctorPanel extends StatelessWidget {
  const _DoctorPanel({
    required this.loading,
    required this.report,
    required this.failure,
    required this.onClose,
    required this.onReveal,
    required this.selected,
    required this.applying,
    required this.outcomeOk,
    required this.outcomeErr,
    required this.canWrite,
    required this.onToggleClass,
    required this.onSafeRepair,
    required this.onApply,
    required this.onReloadReread,
    required this.onReread,
  });

  /// Whether the report-only diagnosis is in flight.
  final bool loading;

  /// The loaded diagnosis, or `null` while it has not arrived or was
  /// refused.
  final AisetDoctorReport? report;

  /// The refusal of this diagnosis, or `null` when it ran.
  final AisetFailure? failure;

  /// The scaffold's close affordance; the owner drops the buffers
  /// (§D0's close rule).
  final VoidCallback onClose;

  /// Reveals an issue's or a skip's pointer in the tree, reusing the
  /// editor's existing 3d reveal mechanism (§D3: "reuse the mechanism,
  /// not the panel's data source").
  final void Function(String path) onReveal;

  // -- the repair half (slice UI-2b) -------------------------------------

  /// The selected repair classes (§D3's fix selection).
  final Set<AisetDoctorFixClass> selected;

  /// Whether a repair batch is in flight; every repair control
  /// is inert while it is set.
  final bool applying;

  /// The new revision token of a successful apply, or `null`.
  final String? outcomeOk;

  /// The stable code of a refused apply, or `null`.
  final String? outcomeErr;

  /// The advisory write permission of the actor (§D3: the service is
  /// the real gate; this only enables the command).
  final bool canWrite;

  /// Toggles one repair class of the selection.
  final void Function(AisetDoctorFixClass clazz, bool on) onToggleClass;

  /// The "Safe repair" (clamp-only) preset.
  final VoidCallback onSafeRepair;

  /// The Apply command: the panel's only write path.
  final VoidCallback onApply;

  /// The REVISION_CONFLICT recovery: reload and re-diagnose.
  final VoidCallback onReloadReread;

  /// Re-runs the report-only diagnosis.
  final VoidCallback onReread;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return AisetEditorPanel(
      titleText: chrome.doctorTitle,
      visible: true,
      onClose: onClose,
      body: Column(
        key: const ValueKey<String>('doctor-panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading)
            _DoctorLine(
              text: chrome.doctorBusy, keyName: 'doctor-loading')
          else if (failure case final AisetFailure refused)
            // `code` is the stable amendment-26 name and `message`
            // is the pipeline's own values-free reason: core data,
            // so it needs no chrome resource of its own.
            _DoctorLine(
              text: '${refused.code} — ${refused.message}',
              keyName: 'doctor-failure',
              color: paint.error,
            )
          else if (report case final AisetDoctorReport loaded) ...[
            _DoctorStatus(report: loaded),
            if (loaded.issues.isNotEmpty)
              _DoctorSection(
                keyName: 'doctor-panel-issues',
                headerText: chrome.doctorIssuesHeader,
                rows: [
                  for (final issue in loaded.issues.indexed)
                    _DoctorIssueRow(
                      key: ValueKey<String>('doctor-issue:${issue.$1}'),
                      index: issue.$1,
                      issue: issue.$2,
                      onReveal: onReveal,
                    ),
                ],
              ),
            if (loaded.skipped.isNotEmpty)
              _DoctorSection(
                keyName: 'doctor-panel-skips',
                headerText: chrome.doctorSkipsHeader,
                rows: [
                  for (final skip in loaded.skipped.indexed)
                    _DoctorSkipRow(
                      key: ValueKey<String>('doctor-skip:${skip.$1}'),
                      index: skip.$1,
                      skip: skip.$2,
                      onReveal: onReveal,
                    ),
                ],
              ),
            // Slice UI-2b: the fix selection and application, the
            // panel's only write path (§D3). It renders with a
            // report in hand and NOT while a batch is in
            // flight, so the selection the user confirmed is
            // the one the command sends.
            if (!applying)
              _DoctorSection(
                keyName: 'doctor-panel-repair',
                headerText: chrome.doctorConfirmIntro,
                rows: [
                  for (final clazz in AisetDoctorFixClass.values)
                    _DoctorClassRow(
                      clazz: clazz,
                      classLabel: _doctorClassLabel(chrome, clazz),
                      selected: selected.contains(clazz),
                      enabled: !applying,
                      onToggle: onToggleClass,
                    ),
                  _DoctorLine(
                      text: chrome.doctorClassNote,
                      keyName: 'doctor-class-note'),
                  if (selected.isNotEmpty) ...[
                    // The concrete repairs this selection plans,
                    // shown BEFORE the user confirms (§D3), and the DOC-01
                    // honest note under them.
                    _DoctorPlannedRepairs(report: loaded, selected: selected),
                    _DoctorLine(
                        text: chrome.doctorConfirmDoc01,
                        keyName: 'doctor-doc01-note'),
                  ],
                  Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: paint.spacing.gutter,
                        vertical: paint.spacing.micro),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FlatButton(
                          label: chrome.doctorSafeRepair,
                          keyName: 'doctor-safe-repair',
                          hint: chrome.doctorSafeRepair,
                          onTap: applying ? null : onSafeRepair,
                        ),
                        SizedBox(width: paint.spacing.chipGap),
                        _FlatButton(
                          label: chrome.doctorApplyRepairs,
                          keyName: 'doctor-apply',
                          hint: canWrite
                              ? chrome.doctorApplyRepairs
                              : chrome.doctorPermissionHint,
                          onTap:
                              (canWrite && selected.isNotEmpty && !applying)
                                  ? onApply
                                  : null,
                        ),
                      ],
                    ),
                  ),
                  if (!canWrite)
                    // The hint is a visible line, not only a
                    // hover/long-press label: the panel must read
                    // correctly to a screen reader and on a narrow viewport
                    // (amendment 40).
                    _DoctorLine(
                        text: chrome.doctorPermissionHint,
                        keyName: 'doctor-permission-hint'),
                ],
              ),
            // Slice UI-2b: the one outcome of the last repair run
            // (§D3: the batch is atomic, so there is never a partial line).
            if (outcomeOk case final String token)
              _DoctorLine(
                text: '${chrome.doctorAppliedOk} — $token',
                keyName: 'doctor-outcome',
              )
            else if (outcomeErr case final String code)
              // The stable code is the core's own name;
              // the chrome line says what it means for the document.
              _DoctorLine(
                text: '$code — ${chrome.doctorNotApplied}',
                keyName: 'doctor-outcome',
                color: paint.error,
              )
            else if (_doctorRanZeroWrite(loaded))
              // The DOC-01 / refused run: the report rendered
              // above came FROM an apply that wrote nothing. Its skip
              // rows carry the core's verbatim reason; this line keeps
              // the zero-write fact impossible to miss (§D3: never a
              // partial success).
              _DoctorLine(
                  text: chrome.doctorNotApplied, keyName: 'doctor-outcome')
            else if (!loaded.valid)
              // A stale report or a refused diagnosis the user may want to
              // re-run; the panel's revision-change guard does the rest.
              Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: paint.spacing.gutter),
                child: _FlatButton(
                  label: chrome.doctorReread,
                  keyName: 'doctor-reread',
                  hint: chrome.doctorReread,
                  onTap: applying ? null : onReread,
                ),
              ),
            if (outcomeErr == AisetErrorCode.revisionConflict)
              // §D3: a conflict is recovered by re-reading the state the
              // store holds, not by retrying the stale pair.
              Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: paint.spacing.gutter,
                    vertical: paint.spacing.micro),
                child: _FlatButton(
                  label: chrome.doctorReloadReread,
                  keyName: 'doctor-reload-reread',
                  hint: chrome.doctorReloadReread,
                  onTap: applying ? null : onReloadReread,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The chrome name of one repair class (the ARB gloss that
/// carries the core's own label verbatim).
String _doctorClassLabel(AppLocalizations chrome, AisetDoctorFixClass clazz) =>
    switch (clazz) {
      AisetDoctorFixClass.clamp => chrome.doctorClassClamp,
      AisetDoctorFixClass.coerce => chrome.doctorClassCoerce,
      AisetDoctorFixClass.dropUnknown => chrome.doctorClassDropUnknown,
    };

/// Whether this report came from a repair run that wrote nothing: the
/// DOC-01 gate or a refused batch. The report-only diagnosis
/// produces neither reason, so this never fires on a fresh report
/// (§B's wording is the cross-surface contract this keys on).
bool _doctorRanZeroWrite(AisetDoctorReport report) {
  if (report.applied) return false;
  for (final skip in report.skipped) {
    if (skip.reason.startsWith('the document would still be invalid:') ||
        skip.reason.startsWith('forbidden: ')) {
      return true;
    }
  }
  return false;
}

/// One repair-class checkbox row of the Doctor panel (slice UI-2b):
/// the Selected/Not selected chip and the class name as the tap
/// target (§D3: selection is BY CLASS, the row is the
/// class's control).
class _DoctorClassRow extends StatelessWidget {
  const _DoctorClassRow({
    required this.clazz,
    required this.classLabel,
    required this.selected,
    required this.enabled,
    required this.onToggle,
  });

  final AisetDoctorFixClass clazz;
  final String classLabel;
  final bool selected;
  final bool enabled;
  final void Function(AisetDoctorFixClass clazz, bool on) onToggle;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Row(
        children: [
          _ChipBox(
            label: selected ? chrome.doctorClassSelected : chrome.doctorClassUnselected,
            foreground: selected ? paint.accent : paint.secondaryText,
            keyName: 'doctor-class-state-${clazz.label}',
          ),
          SizedBox(width: paint.spacing.chipGap),
          Flexible(
            child: _FlatButton(
              label: classLabel,
              keyName: 'doctor-class-${clazz.label}',
              onTap: enabled ? () => onToggle(clazz, !selected) : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// The planned-repair confirmation list (§D3): the issues the current
/// class selection plans, rendered from the report's own annotation. The
/// list is a CONFIRMATION VIEW, not a per-item wire protocol — the core's
/// `fix` argument selects CLASSES, so un-checking one clamp row
/// un-checks the whole class and `doctorClassNote` says so.
class _DoctorPlannedRepairs extends StatelessWidget {
  const _DoctorPlannedRepairs({
    required this.report,
    required this.selected,
  });

  final AisetDoctorReport report;
  final Set<AisetDoctorFixClass> selected;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return Column(
      key: const ValueKey<String>('doctor-planned-repairs'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in report.issues.indexed)
          if (_planned(entry.$2))
            Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.gutter,
                  vertical: paint.spacing.micro),
              child: Wrap(
                spacing: paint.spacing.chipGap,
                runSpacing: paint.spacing.formGap,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ChipBox(
                    label: _doctorClassLabel(chrome, entry.$2.fix!),
                    foreground: paint.secondaryText,
                    keyName: 'doctor-planned-class:${entry.$1}',
                  ),
                  // The pointer and the before/after pair are CORE report
                  // data (amendment 40 restricts CHROME, not the values the
                  // core itself named for this repair). `hasValues` is the
                  // core's own rule for whether a row may name values, and a
                  // `drop_unknown` repair has none to show.
                  Text(
                    _planText(chrome, entry.$2),
                    key: ValueKey<String>('doctor-planned:${entry.$1}'),
                    style: paint.typography.caption
                        .merge(TextStyle(color: paint.secondaryText)),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  /// Whether this issue's repair is in the selection.
  bool _planned(AisetDoctorIssue issue) {
    final fix = issue.fix;
    return fix != null && selected.contains(fix);
  }

  String _planText(AppLocalizations chrome, AisetDoctorIssue issue) {
    final path = issue.repairTarget.isEmpty ? chrome.labelRoot : issue.repairTarget;
    if (!issue.hasValues) return path;
    return '$path: ${issue.before} → ${issue.after}';
  }
}

/// The Doctor status section: the validity line and, for an invalid
/// document, the revision pair the diagnosis was made at
/// (§D3 — tokens only, and the loaded-from/invalid-on-disk
/// provenance stays owned by the editor's existing status chips).
class _DoctorStatus extends StatelessWidget {
  const _DoctorStatus({required this.report});

  final AisetDoctorReport report;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    return Column(
      key: const ValueKey<String>('doctor-panel-status'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DoctorSectionHeader(headerText: chrome.doctorStatus),
        _DoctorLine(
          text: report.valid ? chrome.doctorValid : chrome.doctorInvalid,
          keyName: 'doctor-status-validity',
        ),
        if (!report.valid)
          // Both halves are revision tokens (a hash, values-free):
          // naming them is what lets a caller tell "the
          // document is invalid" from "this report is stale".
          _DoctorLine(
            text: '${report.revision} / ${report.descriptorRevision}',
            keyName: 'doctor-status-revisions',
          ),
      ],
    );
  }
}

/// One titled section of the Doctor report body.
class _DoctorSection extends StatelessWidget {
  const _DoctorSection({
    required this.keyName,
    required this.headerText,
    required this.rows,
  });

  final String keyName;
  final String headerText;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: ValueKey<String>(keyName),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DoctorSectionHeader(headerText: headerText),
        ...rows,
      ],
    );
  }
}

/// A Doctor report section header: a panel line is PRIMARY text of its
/// panel (S4f / amendment 48.1 — it names its shape and role).
class _DoctorSectionHeader extends StatelessWidget {
  const _DoctorSectionHeader({required this.headerText});

  final String headerText;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.micro),
      child: Text(
        headerText,
        style: paint.typography.sectionHeader
            .merge(TextStyle(color: paint.primaryText)),
      ),
    );
  }
}

/// One plain line of the Doctor report body.
class _DoctorLine extends StatelessWidget {
  const _DoctorLine({
    required this.text,
    required this.keyName,
    this.color,
  });

  final String text;
  final String keyName;

  /// The paint role; `null` is the ordinary secondary note.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Text(
        text,
        key: ValueKey<String>(keyName),
        style: paint.typography.caption.merge(TextStyle(
            color: color ?? paint.secondaryText)),
      ),
    );
  }
}

/// One Doctor issue row: the severity chip, the pointer, the
/// rule and the core's message, the repair-class annotation, and the
/// path-reveal affordance (§D3, reusing the
/// `hintIssueReveal` vocabulary of the diagnostics panel).
class _DoctorIssueRow extends StatelessWidget {
  const _DoctorIssueRow({
    super.key,
    required this.index,
    required this.issue,
    required this.onReveal,
  });

  final int index;
  final AisetDoctorIssue issue;
  final void Function(String path) onReveal;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final isError = issue.severity == AisetSeverity.error;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Wrap(
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _ChipBox(
            label: isError ? chrome.severityError : chrome.severityWarning,
            foreground: isError ? paint.error : paint.secondaryText,
            keyName: 'doctor-issue-severity:$index',
          ),
          // The `rule` and `message` are the validator's own
          // stable name and its values-free reason (amendment 26).
          Text(
            '${issue.path.isEmpty ? chrome.labelRoot : issue.path} '
            '${issue.rule}: ${issue.message}',
            key: ValueKey<String>('doctor-issue-text:$index'),
            style: paint.typography.caption
                .merge(TextStyle(color: paint.secondaryText)),
          ),
          // The repair class is the core's own wire label
          // (`clamp`/`coerce`/`drop_unknown`); no class is the honest
          // report-only chip (amendment 13: never fixed with an
          // invented value).
          _ChipBox(
            label: issue.fix?.label ?? chrome.doctorFixNone,
            foreground: paint.secondaryText,
            keyName: 'doctor-issue-fix:$index',
          ),
          _TapArea(
            keyName: 'doctor-issue-reveal:$index',
            hint: chrome.hintIssueReveal,
            onTap: () => onReveal(issue.path),
            child: _ChipBox(
              label: chrome.actionReveal.toUpperCase(),
              foreground: paint.accent,
              keyName: 'doctor-issue-reveal-label:$index',
            ),
          ),
        ],
      ),
    );
  }
}

/// One Doctor skip row: the pointer and the core's verbatim reason
/// (§D3: the wording is the cross-surface contract, so it is shown as the
/// core produced it; classifying it into chips is UI-2b's job).
class _DoctorSkipRow extends StatelessWidget {
  const _DoctorSkipRow({
    super.key,
    required this.index,
    required this.skip,
    required this.onReveal,
  });

  final int index;
  final AisetDoctorSkip skip;
  final void Function(String path) onReveal;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Wrap(
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${skip.path.isEmpty ? chrome.labelRoot : skip.path} — ${skip.reason}',
            key: ValueKey<String>('doctor-skip-text:$index'),
            style: paint.typography.caption
                .merge(TextStyle(color: paint.secondaryText)),
          ),
          _TapArea(
            keyName: 'doctor-skip-reveal:$index',
            hint: chrome.hintIssueReveal,
            onTap: () => onReveal(skip.path),
            child: _ChipBox(
              label: chrome.actionReveal.toUpperCase(),
              foreground: paint.accent,
              keyName: 'doctor-skip-reveal-label:$index',
            ),
          ),
        ],
      ),
    );
  }
}
