# proposal_ui_update1 — settings-editor UI polish pass

Status: in_progress
Approval: user 2026-12-08 — answered every open question; scope approved to
implement, with the three technical corrections in §2/§6/§9 below routed
back to the user as confirmations (they do not block starting the
uncontested items).

Basis: user UI notes 2026-12-08 (list/field fixes, top-toolbar redesign, host theming).
This is a scoped sub-specification. Protected-spec implications are named as `SPEC_.md`
amendments to be recorded before that code lands; this proposal does not itself
edit `SPEC.md`.

---

## 0. Ground rules established by the user's answers

- **R1 — Adaptive chrome, not a forced dependency.** Use real Material popup/dialog/menu
  controls **only when the host provides the needed scope**
  (`MaterialApp`/`Navigator`/`Overlay` + `MaterialLocalizations`). Otherwise the
  same panels **slide out as an overlay from the bottom** (or fall
  back to the current inline-expanding panel), so a bare host still works and
  `SPEC.md §17` ("MUST NOT require specific Material controls") and the "renders bare" rule
  stay intact. The user's judgment — "double code is very small if done right" — is
  confirmed below (§2): it is small **because** the panel *content* is one widget;
  only the *presentation wrapper* varies.
- **R2 — Sticky header.** Toolbar + search row stay pinned (already implemented in `ui-1`);
  add a clear visual separation from the scrolling tree.
- **R3 — The raw-source editor stays.** It is mandated by `SPEC.md §15` ("raw source
  editor") and the current panel being read-only is a *gap*, not the requirement. It becomes
  editable with validate-before-save, shown as a popup when
  available, else the current slide-out/inline panel.
- **R4 — Reload stays a normal toolbar button (final user decision 2026-12-08, after §6's
  code check).** Reload and Discard are different operations (Discard clears the local draft
  synchronously; Reload re-reads storage without clearing the draft), so Reload earns its own
  place: the primary row becomes `Validate · Apply · Discard · Reload · Details` + `Tools…`.
  The earlier `kDebugMode`-visibility idea is dropped.
- **R5 — No host-IO dependency.** See §9: a file picker cannot be pulled into the
  `aiset_flutter` **library** (it is publishable and owns no host IO); the
  "built-in picker where the platform allows it" is delivered through the **existing seam +
  the example hosts**, and the web download/upload path is
  the only place the library itself may act.

---

## 1. Re-test against the current build first

The bug reports and these notes are written against vendored revision `6955131`, which
predates the `ui-1`/`ui-2` rounds the user has now committed (`7b66ee0`, `615294e`). Already done,
to be *verified* rather than rebuilt:

- **Sticky toolbar + search** — `ui-1` pinned chrome (`_aisetUsePinnedChrome`, `_ChromeBand`).
- **Search-field focus/Tab/semantics** — `report2/AISET-9` fixed in `ui-1`.
- **Value column aligned across depths; no fixed-260 dead column; phone content inset** —
  `report1/AISET-2`, `report2/AISET-10/11` fixed in `ui-2`.

The genuinely-new scope is §3–§9 below.

---

## 2. The adaptive-overlay design (the core mechanism behind R1)

**Why the double code is small.** Flutter's `Overlay`/`OverlayEntry` and
`CompositedTransformTarget`/`Follower` live in `package:flutter/widgets.dart` — **not** Material.
So a bottom slide-out that floats over the tree *without* pushing content down does **not**
require Material at all. The panel bodies (Source editor, Doctor list, Import
review, LKG confirm, Export) are plain widget trees already. The design:

- A single presentation seam, e.g. `AisetChrome.presentPanel(context, {header, body, actions})`
  and `AisetChrome.presentMenu(context, anchor, items)`, chosen at runtime:
  1. **Material path** — if an `Overlay` **and** a `Navigator` **and** `MaterialLocalizations`
     are found in context, use `showDialog`/`PopupMenuButton`/`Tooltip`. Full Material look,
     reads the host `ThemeData` for free.
  2. **Widgets-overlay path** — else if the editor's own subtree has an `Overlay` (the editor may
     **install one around itself** via a bare `Overlay` — no Material, no `MaterialApp`),
     present the same content as a bottom slide-out / anchored menu.
     This is the "выезжают снизу" fallback the user asked for, and it is Material-free.
  3. **Inline path** — else keep today's inline-expanding panel (last-resort for the
     strictest bare hosts and for widget tests).
- The **content widget is written once**; the seam only wraps it (dialog vs
  `OverlayEntry` vs `Column` child). This is why it is not three copies of every panel.
- `AisetUiDelegate`/`AisetUiOverrides` are the **named-but-unimplemented** presentation seam in
  `SPEC.md §17`; this proposal is the natural place to finally give that seam
  code, so `SPEC.md §17` is *honored*, not amended.
- **SPEC impact:** none required for §2 itself (it *adds* optional Material use
  and keeps the bare path — exactly what §17 permits). If a host wants the popup path
  without a `Navigator`, the library-installed bare `Overlay` covers it.

---

## 3. Source / Descriptor / large read-only text: select + copy

- Current: `_RawTextBody` is a multiline `EditableText(readOnly: true)` (`aiset_editor.dart:3199`,
  used at `source-body` `:3142`, `descriptor-body` `:3176`). It is already selectable and its toolbar
  already offers Copy (long-press on touch). Verify by test and pin.
- Add a small **copy icon button** (icon, not a text label — user's wording) to every large read-only
  text surface: the Source panel, the Descriptor panel, the Import review's raw candidate,
  the Doctor report body, and the (now editable) raw Source editor's header.
- Localize the button's tooltip/semantics via one new ARB key (`chrome.copyAll`), surfaced as
  a hover/long-press hint once the overlay tooltip path (§2/§5) exists.

---

## 4. Row action buttons → right side, wrap right-biased, never off-screen

- Current: `_actionLine` chips are appended as their **own wrapped line under** the row
  (`editor_rows.dart:288`, `row-actions:<path>` `Wrap` `:450`), never to the right of the value.
- Change: give the row's first line a **trailing** right-aligned slot for the action chips (inside the value
  `Expanded` group's end), and when they do not fit, let them **wrap to a second line but right-aligned**
  (user answer Q8: "wrap, hug the right edge, nothing sticks past the screen").
- Hard invariants to preserve: the `ui-2` value-column x (must not move when chips relocate — pin with a
  geometry test), and **no horizontal overflow** at any width/scalar (this is a `RenderFlex` overflow the acceptance
  grid must stay free of; the same grid that surfaced the pre-existing overflows in `ui-1`).

---

## 5. Group heading vs row title — remove the duplicate

- Current: a top-level container renders **both** a `_SectionHeading` (`aiset_editor.dart:1366`, class `:2857`)
  using `_resolvedTitle` **and** its own row name cell using the same `_resolvedTitle` → the same text twice.
- Change (user answer Q9, the "second variant" he meant): **drop the extra heading widget**; the container's own row
  becomes the single header line (name + expand/collapse toggle + a short value/summary), children indented beneath. Body stays
  as-is apart from the §4 button move. This literally removes the second widget rather than hiding it.
- Help/reference on **long-press (touch) / hover (web)**: the `description` text is available; render it
  through the §2 overlay **Tooltip** path. This is the previously-deferred HLP-02 tooltip slice — **pulled forward into this
  round** because the overlay mechanism (§2) now exists to carry it.

---

## 6. Expand/collapse (+/−) button + the Discard-vs-Reload question

- **Toggle:** render as a **filled circle** with a **thicker `+`/`−` glyph** and a **≥44×44 logical
  px hit area** (transparent expansion around the painted circle). Keep key `row-toggle:<path>`, keep the
  `toggleSlot` alignment invariant from `ui-2`, and let the painted circle's visual size stay density-token-driven so it remains
  themeable. Pairs with `report2/AISET-8` (chip hit targets) — do both in one round.
- **Discard vs Reload — CONFIRMED DIFFERENT, so do NOT merge them** (this is the correction to Q2):
  - **Discard** (`clearStaged`/`revert`, `controller.dart:568`) is **synchronous and local**: it removes
    the staged draft operations (keeping in-flight ones), bumps the draft epoch, clears last validation. It
    **does not** touch the snapshot and **does not** read storage.
  - **Reload** (`reload()`, `controller.dart` — calls `service.reread(...)`) is an **async storage re-read**:
    it replaces `_snapshot` and clears the conflict, and **does not** clear the staged draft.
  - Therefore: **Discard stays** (it is exactly "отбросить грязный черновик" and the "Cancel" primitive used
    in §7/§8). "Перечитать после прерванной записи" is **already automatic** — `_onExternalChange`→`reload()`
    (`controller.dart:288`) reloads on a change event when the editor is not dirty — so a manual Reload button is
    not needed for it. The only cases a human reaches for Reload are the **multi-window/tab** race and **debugging**.
  - **Conclusion (final, user 2026-12-08):** **Reload stays a visible first-class
    toolbar button** alongside Validate/Apply/Discard. It is not redundant with Discard:
    Discard drops the local draft and never touches storage, while Reload re-reads the stored
    document (and clears a conflict banner) without dropping the draft — so a user who wants
    "show me what is actually on disk / get me out of a stale-revision state" needs it.
    The `kDebugMode`-only idea from the earlier draft is **dropped**. Both operations stay
    available in the controller; `SPEC.md §15` ("Apply, Validate, Revert and Reload") remains
    satisfied by the visible button set.

---

## 7. Toolbar / Tools redesign

Target top row (all equal width; size the group to the widest label): **`Validate` · `Apply` · `Discard` ·
`Reload` · `Details`/`Hide details`** plus a distinct **`Tools…`** button. Emphasis stays on `Apply` via
**color, not size**, so widths remain uniform.
The two current inline overflows (`toolbar-document`, `toolbar-operations`) are removed; their entries move into
`Tools…`, presented through the §2 adaptive seam. `Details`/`Hide details` **moves the technical-details toggle out of the tree body
into this row** and renames it (user note).

`Tools…` menu (presented as Material menu if available, else §2 overlay/inline):
- **Source** → §8 editable raw editor.
- **Export JSON5** → save; §9.
- **Import JSON5** → pick + validate + load, list problems on failure; §9.
- **Doctor** → full output in a §2 panel with a close control.
- **Last Known Good** → §10.

(Reload is **not** in this menu — it is a primary-row button, §6/§7.)

Header stays pinned (§0/R2) and gains a divider/elevation from the tree.

---

## 8. Editable raw Source

- Full-screen (or slide-out) **editable** raw text of the current document, with
  **`Validate`** (check text, show problems — may render over the panel), **`Cancel`** (discard edits, close),
  **`Save`** (validate first; if clean, commit the new document and refresh).
- **Save must reuse the existing commit pipeline** (the same validate + conditional-write/revision
  path the staged operations use) — a raw save must never bypass descriptor validation or the CAS/revision check.
  This keeps `_commit(` at **3** (the load-bearing invariant): the raw-save commit goes through the same
  `applyOperations`/`importDocument` commit sites, not a new one.
- **Dirty guard (user's addition):** editing raw text requires the document to have **no pending draft**. If
  `controller.isDirty` (staged ops exist), attempting to open the raw editor shows a message ("you must save or
  discard your changes before editing the raw source") via the §2 popup path (or inline fallback).
  `isDirty` already exists (`controller.dart:401`), so this is a check + a localized message, not new state.

---

## 9. Export / Import — built-in picker vs host seam

- **Constraint (must be stated, not discovered late):** `aiset_flutter` is a
  **publishable library** and per `SPEC.md`/`ARCHITECTURE` the library **owns no host file IO** — export/import are
  deliberately host **seams** (`AisetExportSink`/`AisetImportSourceReader`), already wired in the example hosts.
  Pulling a file-picker **plugin** into the library would add a third-party platform dependency and break that posture
  (and the "renders bare / no forced dependency" principle).
- So "built-in picker where the platform allows it" is delivered as:
  - **Web**: the library **may** implement a default sink/reader using browser download/upload (a plain
    `AnchorElement`/`FileUploadInputElement` behind the existing conditional-import web/io split
    already used by `aiset_storage_web`). This is dart:html, not a plugin, and only compiles for web.
  - **Desktop/Android**: no plugin → provide **default in-app text save/load** (copy to clipboard / paste-in for
    Import) OR require the host to supply the seam. A native file dialog on desktop needs a plugin and is therefore **host territory**, not library.
- **Recommendation:** keep the seams (R5) and add a **web default** sink/reader so a web host gets a
  working built-in for free; the host can still override. **Confirm** which platform default (if any) beyond web you want, since the others cannot be plugin-free.

---

## 10. Last Known Good — keep "route through Import review"

- User answer Q11: keep the current semantics — LKG presents the recovered copy and hands it to the
  **Import review** flow (full merged-import validate/flags/diff/CAS), shown via the §2 panel with a
  confirm/decline. **Not** a one-tap overwrite: a direct restore would be a **third `_commit`
  site**, which the two-commit-site invariant forbids while `4e-core-rollback` remains **unapproved**. If you later want a true
  one-tap restore, that is its own approved proposal + `SPEC_.md` amendment, out of scope here.

---

## 11. Theming (largely already in place)

- `AisetTheme` **already** extends `ThemeExtension<AisetTheme>` (`aiset_theme.dart:272`), six facets
  (`colors`/`typography`/`spacing`/`radii`/`density`/`motion`), each with `fallback`, read via
  `Theme.of(context).extension<T>()` (`:367`) and `AisetTheme.of(context)` (`:353`), bare-safe.
  A host already supplies `ThemeData` and `AisetEditor` follows it; `toColorScheme()`/`toTextTheme()` project
  aiset→Material (`:454`, `SPEC.md §48.1`).
- **Coordinator re-investigation (2026-12-09) — this "gap" is mostly already closed, and by a
  better mechanism than the proposed factory.** `AisetPaint.of(context)`
  (`theme_resolve.dart:86-128`) reads the **ambient** `Theme.of(context).colorScheme` LIVE for the six
  standard roles: `primaryText=scheme.onSurface`, `secondaryText=scheme.onSurfaceVariant`,
  `error=scheme.error`, `accent=scheme.primary`, `border=scheme.outline`, `disabledText=scheme.outlineVariant`.
  Only the two aiset-only roles (`revealHighlight`, `pageBackground`) come from the extension, because
  `ColorScheme` has no analogue for them. Every editor widget paints through `AisetPaint`, so **a host's
  `ColorScheme` already drives aiset with zero mapping** — and it re-tracks automatically on any
  scheme/brightness change. This is **proven in-test**: `theme_resolver_test.dart:226` pumps the editor
  under a foreign `hostScheme` and asserts the painted row title == host `onSurface`, the secondary line ==
  host `onSurfaceVariant`, and the expand glyph == host `primary`; `:248` proves the host `Theme` is never
  shadowed by a second fallback wrap; `:268` proves the two extension-only roles survive a foreign scheme.
- **Consequence for the user's sketch:** the requested
  `AisetEditorTheme.fromColorScheme(scheme)` factory would let a host populate the `AisetColors.*`
  **token fields** from a scheme, but the editor's own rendering does not depend on those fields (it
  reads `scheme` live). Adding the factory therefore risks creating **two sources of truth** for the same
  role (`theme.colors.accent` vs `scheme.primary`) — precisely the §11 "one source of truth" rule. **Recommendation
  (coordinator): do NOT add `fromColorScheme`; the host-tracking behavior is already implemented and
  tested.** The genuinely useful, non-duplicative follow-ups if the user wants them are small:
  (a) document the (already-true) "host `ColorScheme` is picked up for free" behavior
  in `docs/integration.md`/`README.md` so host authors know; (b) optionally a `fromThemeData` that maps the two
  aiset-only roles when a host wants to theme `revealHighlight`/`pageBackground` from its `ColorScheme`
  (these are NOT derivable today without editing the extension). Neither is a code necessity for §6's stated goal.
- **This requires no `SPEC_.md` amendment** — it is already consistent with `SPEC.md §48.1`
  ("Standard elements use ambient Material `ThemeData` (`ColorScheme`, `TextTheme`)...
  A host-supplied `ThemeData` governs standard elements").
- **OPEN (for the user, non-blocking):** confirm whether the "already works + tested" answer
  closes §6 for you, or whether you specifically want (b) the `revealHighlight`/`pageBackground` theming
  hook. I did not build `fromColorScheme` on the strength of the original proposal text, because
  the code showed it would be a redundant second source of truth.

---

## 12. Sequencing

- This UI pass partially **replaces/supersedes** the planned `ui-3`/`ui-4`/`ui-5`:
  - §6 toggle growth + §4 chip right-allocation subsume much of **ui-4** (`report2/AISET-8` hit targets).
  - §5 de-duplication + the `Tools…` restructure overlap **ui-3** (report2/AISET-6 expand/collapse
    toolbar) — expand/collapse-all belong in the new `Tools…` menu.
  - **ui-5** (report2/AISET-7 per-cell selection) stays a distinct item; §3 only adds the copy *button*, not
    per-cell selection of every tree value.
- The bug-report queue is **not dropped** — the user's closing instruction is to do this UI pass
  **first**, then finish the bug-report docs. Track both in `TODO.md`.
- Execution: bounded rounds, **one writer per file set**, **core and flutter suites never run concurrently**; each round
  ends stable for the user to commit (one commit per round).

---

## 13. Resolved confirmations (all answered by the user 2026-12-08)

- **C1 (§9) — RESOLVED:** user chose "built-in picker where the platform allows it, but keep the host
  hook". Implemented as: web gets a library default sink/reader (browser download/upload,
  dart:html behind the existing conditional-import split — no plugin); desktop/Android keep the
  `AisetExportSink`/`AisetImportSourceReader` **seams** host-supplied, because a native dialog there
  needs a plugin and a publishable library must not own host IO.
- **C2 — RESOLVED:** Reload stays visible in the main row (§6). Design consequence to handle during
  implementation: five equal-width buttons (`Validate · Apply · Discard · Reload · Details`) + `Tools…` are
  wider than the four the note assumed, so the row needs a compact-width behavior (icons-with-hint, or a
  second right-biased line as in §4) below some width — an implementation-round decision, not a spec question.
- **C3 (§11) — RESOLVED:** user said "keep as is" for theming → the scope is only adding
  `AisetTheme.fromColorScheme(...)` (+ optional `fromThemeData`) on the existing single extension; no
  second parallel extension, no `SPEC_.md` amendment.

---

## 15. Implementation rounds (each ends stable → user commits → next)

Rounds are ordered to deliver maximum value before any blocker is reached.
The `+/−` toggle's ≥44 hit rect is **deferred to ui-r1a-T** (a `spacing.toggleSlot`
theme-token decision with wide test-geometry blast radius); it does not block the rest.

| round | content | depends on | protected-spec touch |
|---|---|---|---|
| **ui-r1a** ✅ DONE | §6 **visual** round +/− circle + report2/AISET-8 **chip** hit targets ≥44×44 | ui-2 committed | none |
| **ui-r1a-T** ⏸ deferred | the SAME ≥44 hit-target mechanism applied to the +/− toggle itself | `spacing.toggleSlot` 26→44 (a theme-token surgery) | **a theme-token decision** — the token is also `export_panel.dart:601`'s checkbox indent AND every test pin that hardcodes 26 (`theme_aiset_test.dart:142`, all `editor_row_alignment_test` / ui-2 `layout_ui2` name/value-x assertions) |
| **ui-r1b** | §3 copy affordance (Unicode **glyph** `⧉` inside a `Semantics(label: chrome.copyAll)` wrapper) on every large read-only text surface — `source-body`, `descriptor-body`, the Import raw candidate, the Doctor report | ui-r1a | **§40 interpretation, NOT a violation**: the product's precedent for a "small control" is a **text glyph + a semantics label** (`+`/`−` toggle is `Text(chrome.glyphExpanded/Collapsed)` + `Semantics(label: hint)` = the round's `_ToggleCircle` we just added ships the exact same pattern). A **Material `Icons.copy`** (a widget, not a `Text`) WOULD be an icon-only control and would require a `SPEC_.md` §40 amendment + `material.dart` import (a 27th `deprecated_member_use`, forbidden by the round's baseline-26 invariant). The path chosen is the one that honors §40 without amending it. |

| **ui-r1c** | §4 action chips → right side of first line (currently on their own second `Wrap` line); wrap right-biased, no overflow, ui-2 value-x preserved | ui-r1a, ui-r1b | none (the ui-2 value-x tests are the guard) |
| **ui-r1d** | §5 remove the duplicate container title (drop the `_SectionHeading` widget; the container's own row IS the header, matching user's "the second variant, the one I did not quite understand") | ui-r1c | none. Blast radius already measured: **32 `_SectionHeading` assertions in 5 test files** (`editor_row_layout_ui2`, `editor_tree_rendering`, `editor_form_layout`, `editor_details_disclosure`, `editor_form_layout_tb`). Retargeting these is a legitimate adopt of the new invariant, not "rewrite to be green". |
| **ui-r2** | §2 adaptive presentation seam (a widgets-`Overlay`/`OverlayEntry` bottom slide-out that works with NO `MaterialApp`; a Material `showDialog`/`PopupMenuButton` path only when `MaterialLocalizations` is in context) + §7 toolbar restructure to the 5-button row + a single `Tools…` menu that presents through §2 | ui-r1d | none — §17 is **honored** by the adaptive path, not amended |
| **ui-r3** | §8 editable raw Source + validate-before-save + `isDirty` guard + Save via the existing `applyOperations`/`importDocument` CAS commit sites (keeps `_commit(` = **3**) | ui-r2 | `SPEC_.md` amendment recording that a raw-save MUST reuse the existing commit pipeline (never a new commit site) — protects the two-`_commit`-site invariant while satisfying §15 "raw source editor" |
| **ui-r4** | §9 Export/Import popups + web default sink/reader behind the existing seams; §10 LKG presented through §2, still routed via Import review (semantics unchanged) | ui-r2, ui-r3 | none (seams already spec'd) |
| **ui-r5** | §11 **NO CODE REQUIRED** (re-investigated 2026-12-09: `AisetPaint.of` already reads the ambient `ColorScheme` LIVE for 6 of 8 color roles; `theme_resolver_test.dart:226` already pins that a foreign `hostScheme` drives the painted title, the secondary line and the expand glyph). What is missing is only: (a) user-facing docs in `docs/integration.md` / `README.md` saying "a host `ColorScheme` is picked up for free", and (b) **optionally** a small hook for the two aiset-only roles (`revealHighlight`, `pageBackground`) that `ColorScheme` has no analogue for and which today only the extension can set. Neither is required for the user's stated goal. | independent | none |
| after | return to the bug-report queue: **ui-3** (report1/AISET-3 `showAbsent` UI + report2/AISET-6 expand/collapse → these will now live inside `Tools…` from ui-r2) → **ui-4** → **ui-5**, minus whatever ui-r1a/r1c/r1d already absorbed | — | — |

---

### Round execution report (rolling — I update this after each round)

**ui-r1a — COMPLETE, verified by the coordinator 2026-12-08/09 (awaiting the user's commit).**

The dispatched session `ses_da89c8c3…` returned an empty `background-result` but its own
progress log ended with an honest **BLOCKED** on the toggle ≥44 half — the coder explicitly refused
to fake a 44 px hit rect via `OverflowBox` (which the round brief forbade as
"the tautology"), and correctly escalated for a theme-token + scope decision.

**What I (coordinator) recovered personally — NOT accepted on the coder's word:**

- **Chip hit targets (AISET-8) — real mechanism, verified.**
  `_TapArea.minHitTarget` parameter + new `_MinHitTarget` widget (`ConstrainedBox(min)+Column`
  centred inside the existing `GestureDetector(HitTestBehavior.opaque)`). The **keyed** box
  grows to ≥44×44; the painted `_ChipBox` keeps its density-token size; the `opaque` GestureDetector makes
  the whole grown box answer taps. All five `_actionLine` chips
  (`row-action-add/remove/rename/up/down:<path>`) use it.
- **Toggle §6 visual (the round circle) — real, geometry preserved.**
  `_ToggleCircle` was referenced by the coder at `editor_rows.dart:568` but the class
  was NOT YET WRITTEN at time of death (the file DID NOT COMPILE). I completed it from his log's own
  design description: `Row[DecoratedBox(BoxShape.circle, fill: paint.accent.withValues(alpha:.12),
  size = toggleSlot − glyphGap = 16×16), gap(glyphGap)]`. Total width = 26 (= old `toggleSlot`),
  height = 16 (existing first-line height). **ALIGN-02 shared leading edge, name-column x,
  value-column x and row height are all UNCHANGED.** Bold glyph (`fontWeight: bold`) inside the
  circle; the SIZE stays `typography.control` so `theme_painted_text_test` keeps pinning the fontSize.
  I checked the SDK for defaults (`/opt/flutter/packages/flutter/lib/src/widgets/basic.dart:5313` `Flex`
  constructor: `mainAxisAlignment = MainAxisAlignment.start`, `crossAxisAlignment = CrossAxisAlignment.center`
  — both `Row` and `Column` inherit those via `super.crossAxisAlignment`), so the coder's
  `crossAxisAlignment: CrossAxisAlignment.center` I removed in `_MinHitTarget`'s Column and my own `_ToggleCircle`
  Row is genuinely redundant (`avoid_redundant_argument_values` was the extra analyze info
  after removing the probe).
- **Toggle §6 ≥44 hit rect — NOT shipped.** Correctly deferred to ui-r1a-T.
- **Anti-vacuity I ran myself (two mutation classes, deliberately different signatures):**
  * `MUT-DEFECT` (`minHit=zero`, i.e. reintroduce the AISET-8 defect): HT-01, HT-02, HT-03 ALL
    RED (box < 44, the guard assertion inside HT-03 also fires). ✓
  * `MUT-TAUTOLOGY` (`HitTestBehavior.opaque` → `deferToChild`, i.e. the forbidden tautology — box
    grows to 44 but taps in the transparent margin FALL THROUGH): **only HT-03 RED**;
    HT-01/HT-02 GREEN. That's the discriminating signature HT-03 exists to catch. ✓
  * Both restores byte-exact (md5 `d1fbe4a0…` before/after).
- **New regression test file I wrote myself** (the coder's "tested" claim was NOT supported by a real suite test — his tree only had a transient probe `test/uir1a_minprobe_test.dart` which his own header said "deleting before the report"). I removed that transient and wrote `test/editor_row_hit_targets_test.dart` with HT-01/02/03 as described above.
- **Gates I measured serially, after the coder's session was confirmed idle by `/proc` scan of our cwd:**
  `flutter analyze` = **26** issues, all `deprecated_member_use`, 0 errors/0 warnings (= baseline). ARB = **239** (no new strings).
  `flutter test -j2` = **+463 All tests passed** (baseline 460 + 3 my HT-* cases). Isolated:
  `editor_row_alignment_test` 8/8 ✓, `editor_row_layout_ui2_test` 9/9 ✓, `editor_form_layout_test` 15/15 ✓
  (all value-x/name-x guards unchanged under the circle+chip growth). Examples serially:
  `basic_editor` +47, `showcase` +9. l10n clean. `fixtures/` clean. `_commit(`=3. Python clone 0 porcelain.
- **Tree state at this moment (uncommitted; porcelain 2):** `M packages/aiset_flutter/lib/src/widgets/editor_rows.dart`
  + `?? packages/aiset_flutter/test/editor_row_hit_targets_test.dart`. `proposal_ui_update1.md` was also committed by you as
  `615294e`, so this proposal file will be a NEW modification when it lands.
- **I do not commit; you do.** If you want ui-r1a in its own commit while I continue with the remaining
  rounds, say "commit ui-r1a now" and I will produce a pre-commit gate report (the same shape I gave for
  ui-1 and ui-2) so you can commit with the RED-map confidence you already have from those two rounds.

**ui-r1b — COMPLETE, verified by the coordinator (2026-12-09).**

User's instruction: "делайте так, как Вы предлагаете. Единственное что идите по простому пути — посмотрим что получится, и исправим потом. Продолжайте работу."

**Simple path taken (§3 + §40 reading):** copy affordance is a **Unicode TEXT glyph** (`chrome.glyphCopy` = `⧉`) with a `chrome.copyAll` semantics label — the same precedent the product already uses for the `+/−` toggle (`Text(chrome.glyphExpanded/Collapsed)` + `Semantics(label: hint)`) and for `severityError`/`severityWarning` chips (`SPEC_.md` 40's own words: "the full word IS the icon so the meaning never rides on a color alone"). This **honors** `SPEC.md` §40 ("visible label + semantics value; no icon-only control") without a `SPEC_.md` amendment and without a `package:flutter/material.dart` import (which would be the 27th `deprecated_member_use` and the round's baseline-26 forbids it). If the user later wants a real `Icons.copy` Material widget, that becomes a §40 amendment after the fact.

**Design (the "simplest path that scales"):** the affordance was added **inside `_RawTextBody`** (the shared read-only body used by both `source-body` and `descriptor-body`), so both surfaces get it for free and no caller had to change. Placement: a `Positioned(top: 0, right: 0, child: _TapArea(minHitTarget: 44×44, …))` inside a `Stack` over the body's own `SizedBox > Padding > EditableText`. The affordance's key is `copy-<bodyKey>` (`copy-source-body`, `copy-descriptor-body`) so a test can address it and so the mechanism is uniform with the ui-r1a `_MinHitTarget` path. Tapping calls `Clipboard.setData(ClipboardData(text: _buffer.text))` via `unawaited(...)` (the copy is fire-and-forget; the framework completes the future even when the platform has no clipboard, and swallowing that async is what a `Copy all` affordance does in every OS).

**ARB prep done by me personally (per my own rule: ARB+gen-l10n+goldens+UI1-ARB-01 = coordinator's, not coder's):**
1. `packages/aiset_flutter/lib/l10n/app_en.arb`: +2 keys, `glyphCopy` = `"\u29c9"` (⧉) and `copyAll` = `"Copy all"`, both with amendment-40 self-describing `@`-metadata (the amendment-40 rule "every resource names itself", pinned by `UI1-ARB-02`). Total now **241** (was 239).
2. `flutter gen-l10n`: regenerated the tracked `app_localizations.dart` and `app_localizations_en.dart` — 241 getters, `ARB == getters` set-equality verified in-test.
3. `packages/aiset_flutter/test/test_utils/l10n_goldens.dart`: added the two golden entries (`glyphCopy = "\u29c9"`, `copyAll = "Copy all"`) so `AisetEditorStrings.glyphCopy/.copyAll` exist for tests to assert against (the amendment-40 "chrome strings come from ARB, not literals" rule — tests reuse the goldens, they do not retype the string).
4. `packages/aiset_flutter/test/editor_ui1_scaffold_test.dart`: bumped `UI1-ARB-01` from `239` to `241` (the test name's key breakdown, the `expect(arbKeys.length, 241, ...)`, the `expect(getters.length, 241, ...)` and the `expect(goldenNames.length, 241, ...)` — all four numbers together). The test now says "241 (132 baseline + 11 UI-1 + 10 UI-2a + 21 UI-2b + 13 UI-3 + 27 UI-4a + 14 UI-5 + 4 import-review row-3 keys + 4 toolbar-emphasis keys + 3 technical-details keys + 2 copy-affordance keys)". Green.

**`_RawTextBody` code (my own implementation, not from a coder):**
`packages/aiset_flutter/lib/src/widgets/aiset_editor.dart`:
- `import 'package:flutter/services.dart' show Clipboard, ClipboardData, …` (added Clipboard + ClipboardData to the existing `show` list; `unawaited` was already imported from `dart:async`).
- Build method now uses `chromeOf(context)` to get the AppLocalizations for `chrome.glyphCopy` (the text token) and `chrome.copyAll` (the semantics label).
- Body wrapped in a `Stack(children: [<existing SizedBox(height: _RawTextBody.maxHeight)>, Positioned(top: 0, right: 0, child: _TapArea(keyName:'copy-${widget.keyName}', hint: chrome.copyAll, minHitTarget: Size.square(_kAisetMinTouchTarget), onTap: () => unawaited(Clipboard.setData(ClipboardData(text: _buffer.text))), child: Padding(... Text(chrome.glyphCopy, style: paint.typography.control.merge(TextStyle(color: paint.accent)))))>])`.
- Comment in the code explains the §40 precedent and why Material Icons is not chosen (27th lint violation).

**My own stash incident (recorded honestly):** while I was doing the ARB prep I ran a small analysis snippet that started with `git stash --keep-index`. The intent was a no-op but `git stash` without a staged index actually **stashed all tracked modifications**, which at that moment was the whole ui-r1a code + my just-added ARB edits. I caught it immediately (`git stash list` showed a single entry, `editor_rows.md5` returned to HEAD, `String get glyphCopy` was gone, `_kAisetMinTouchTarget = 44` was gone, and the two untracked test files that survived were the fingerprint of a stash operation, not a coder overwriting them). I ran `git stash pop` which restored everything cleanly (the stash didn't touch `aiset_editor.dart`, where my post-stash ui-r1b code edit already lived, so there was no conflict). `git stash list` is now empty; the working tree state I report below is the **post-recovery state**, verified by direct grep, not by memory.

**Tests I wrote for the round (in `packages/aiset_flutter/test/editor_raw_source_test.dart`, appended at the end as a new `group('the copy affordance on the large read-only surfaces (ui-r1b, §3)', ...)`):**
- **CP-01** asserts `copy-source-body` and `copy-descriptor-body` both render, that the visible token equals `AisetEditorStrings.glyphCopy` (not a hardcoded literal), and that the semantics `Semantics(label: ...)` (an **ancestor** of the key, because `_TapArea` puts the key on a `KeyedSubtree` **inside** its `Semantics` wrapper — I got this wrong on my first attempt as `find.descendant` and had to switch to `find.ancestor`; the initial mistake is a valuable data point about `_TapArea`'s structure for any future test author).
- **CP-02** installs a mock `SystemChannels.platform` MethodCallHandler that records every `Clipboard.setData` call, then taps the affordance and asserts **exactly one** call whose `arguments['text']` equals the current source buffer. This is the real "does copy actually copy?" assertion — the mock framework channel is Flutter's standard approach (I did not invent a pattern).
- **CP-03** is the decisive **anti-tautology** test: asserts the copy affordance's own box is ≥44×44 (the AISET-8 floor the same round's `_MinHitTarget` mechanism delivers), then taps the box's top-left **corner** — a point in the transparent margin, NOT on the painted glyph — and asserts the Clipboard call still fires. Without `HitTestBehavior.opaque` on the enclosing GestureDetector, this tap would fall through to the `EditableText` underneath and the clipboard would remain empty.
- **CP-04** asserts the affordance does NOT render on the SEC-01 hidden panel (a principal without `readSecret` sees `statusSourceHidden` with no body at all, and therefore no copy button either), which is the negative case that stops a "always render the affordance" implementation that would otherwise invite a failed action.

**Anti-vacuity I ran myself (three mutation classes, deliberately different signatures):**
- `MUT-NOCOPY` (make `onTap: () {},` i.e. the copy silently does nothing) → CP-02 and CP-03 RED, CP-01 and CP-04 GREEN. ✓ Caught, and CP-01/CP-04 correctly stay green (they don't test the copy semantics).
- `MUT-NOHIT` (remove the `minHitTarget: Size.square(44)`) → CP-03 RED only, all others GREEN. ✓ The 44 floor is real.
- `MUT-TAUTOLOGY` (change `_TapArea`'s `HitTestBehavior.opaque` to `deferToChild`, i.e. the box still grows but margin taps fall through) → CP-03 RED only, CP-01/02/04 GREEN. ✓ This is the exact tautology the brief forbade, and CP-03 catches it precisely because the corner-tap needs `opaque` to fire.
All three mutations restore byte-exact (md5 verified before/after: editor `50615146…`, rows `d1fbe4a0…`), and the script `/tmp/dev-probe/uir1b-antivac.py` is preserved as the reference.

**Gates I measured on the FINAL tree after all of the above (serially, no writers):**
`flutter analyze` = **26** issues, all `deprecated_member_use`, 0 errors/0 warnings. ARB = 241, getters = 241, goldens = 241, three-way set-equality `ARB==getters==goldens` verified. `flutter test -j2` = **+467 All tests passed** (baseline 460 + 3 HT-* from ui-r1a + 4 CP-* from ui-r1b). Isolated: `editor_raw_source_test` 11/11 (was 7, +4 CP), `editor_row_hit_targets_test` 3/3, `editor_chrome_contract_ui1_test` 11/11, `editor_chrome_reserve_ui1_test` 4/4. Examples serially: `basic_editor` +47, `showcase` +9. l10n generated files show as `M` (intentionally, they now carry the 2 new getters), which is different from the transient-DELETE hazard and I verified the content matches the ARB via the test that just passed. `_commit(`=3. `packages/aiset_core` porcelain EMPTY, `fixtures/` EMPTY, Python clone 0 porcelain.

**Working tree at this moment (uncommitted; porcelain 7 M + 2 ??):**
```
M packages/aiset_flutter/lib/l10n/app_en.arb
M packages/aiset_flutter/lib/l10n/app_localizations.dart
M packages/aiset_flutter/lib/l10n/app_localizations_en.dart
M packages/aiset_flutter/lib/src/widgets/aiset_editor.dart
M packages/aiset_flutter/lib/src/widgets/editor_rows.dart
M packages/aiset_flutter/test/editor_ui1_scaffold_test.dart
M packages/aiset_flutter/test/test_utils/l10n_goldens.dart
?? packages/aiset_flutter/test/editor_row_hit_targets_test.dart
?? proposal_ui_update1.md
```
This is ui-r1a (chips + toggle circle) **and** ui-r1b (copy affordance) merged into a single stable state, since both rounds touch overlapping files (`editor_rows.dart`, `l10n`, `UI1-ARB-01`) and are logically one commit's worth of work in the same visual area. If you want them split into two commits, say so and I will produce a per-round gate summary.

**ui-r1c — COMPLETE, verified by the coordinator (2026-12-09, committed by the user as `51a0c37` alongside ui-r1a+b).**

§4 (user decision 2026-12-08): "давайте попробуем сделать все справа... если места не хватает - можно сделать перенос, но со сдвигом направо... за границы экрана ничего не должно вылезать. Но прижимаются направо, чтобы визуально не ломать дерево как сейчас."

- **What moved:** the row's structural action chips (`row-actions:<path>` — add/remove/rename/up/down) were on their own `Wrap` line pinned to the row's LEFT depth edge (`Padding(left: depthSlot)` + start-aligned Wrap). They now **hug the RIGHT edge of the content box**, wrapping to additional right-aligned runs when they cannot fit, never crossing the content inset on either side.
- **Mechanism (and the trap I had to reason through):** an `Align(alignment: Alignment.centerRight)` wraps the `Wrap`, and the `Wrap` gets `alignment: WrapAlignment.end`. `Align` alone is NOT enough: the outer row `Column` has `crossAxisAlignment.start`, so a bare `Wrap` gets a LOOSE cross-axis constraint and shrink-wraps to its widest single run — at that collapsed width `WrapAlignment.end` == `start`, so the chips would visually stay on the LEFT. `Align` with the default `widthFactor: null` fills the incoming `maxWidth` and THEN places the shrink-wrapped Wrap at its right edge; on the multi-run case the Wrap fills `maxWidth` and `WrapAlignment.end` right-aligns every run inside it. The right edge is the padded content box's right (== the `row-separator:<path>` right edge), so it is **depth-independent** — deep rows do NOT shift left, which is the "не ломать дерево" requirement.
- **Test retarget (legitimate design change, marked in-file):** `editor_row_alignment_test.dart` ALIGN-01 case "the action line ... sits on that row's content edge" pinned the OLD left-edge contract. Retargeted to "hugs the RIGHT content edge at every depth": asserts `row-actions:<path>.right == row-separator:<path>.right` for a depth-1 container, a depth-2 array item, and a depth-2 dynamic key (3 depths), that the cluster stays inside `[contentLeft, contentRight]` (the "nothing past the screen" half), and that a two-chip run is contiguous (one chip gap) on one center line. I first wrote an over-specific adjacency assertion that failed on chip width (not on the §4 invariant) and replaced it with the robust right-edge/containment/contiguity assertions — documented so a future reader does not re-add the brittle version.
- **Anti-vacuity (coordinator-run, `/tmp/dev-probe/uir1c-antivac.py`):** `MUT-LEFTPIN` (revert to `centerLeft` + `WrapAlignment.start`, the old defect) → the retargeted RIGHT-edge test goes RED, and crucially **ALIGN-02/ALIGN-03 (value-x across depths) stay GREEN** — proving the §4 change did not couple the chip cluster to the value column. `MUT-DEPTHLEFT` (restore `Padding(left: depthSlot)`) — correctly did NOT move the right edge under the new Align (a real property: Align keeps filling to the right edge regardless of a left pad), so this second mutation is only meaningful against the OLD layout; recorded honestly rather than as a caught mutation. Byte-exact restore (md5 `25e41877…`).
- **Gates (serially):** `flutter analyze` 26 (= baseline), `flutter test -j2` **+467 All tests passed** (retarget replaced a case, added none — total unchanged from ui-r1b), `editor_row_alignment_test` 8/8 isolated, ui-1 contract 11 / reserve 4, examples basic_editor +47 / showcase +9. `_commit(`=3, core/fixtures untouched, Python clone pristine, l10n untouched (ui-r1c adds no strings).
- Files touched: `lib/src/widgets/editor_rows.dart` (the `_actionLine` return + the caller site), `test/editor_row_alignment_test.dart` (retarget).

**ui-r1d — NEXT (no blocker): §5 remove the duplicate container title.**




## 14. Acceptance and verification (to be detailed per round)
- Bare-render test stays green; `Overlay`-free path exercised in widget tests (a host with and without `MaterialApp`).
- `_commit(` remains **3**; no raw-save or LKG commit bypasses the existing pipeline.
- ARB parity bumped for new chrome strings and re-pinned in `UI1-ARB-01`/`TEST.md`; `SPEC.md`/`AGENTS.md` untouched; any
  §15/§17 implication recorded in `SPEC_.md` before that code lands.
- No horizontal/vertical `RenderFlex` overflow introduced at any width/scalar (reuse the `ui-1` grid).
