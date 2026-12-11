part of 'aiset_editor.dart';

// The search field, the results panel and the reveal feedback of the
// default editor (`SPEC.md` amendment 15 "search … reveal/focus",
// `SPEC_.md` amendment 42, slice 3d).
//
// SEC-01 discipline (memory T2C-SECR-02, ACCEPTED): the
// controller's `search` IS the authorized surface — rows are built
// only from the projected tree and descriptor text, so a secret
// subtree this principal may not read has NO row at all,
// and a pointer may be shown where its value may not. This panel
// therefore renders the controller's output verbatim and adds NO second
// filtering and NO bypass. The only presentation decision it
// makes is amendment 44's mask on the value text of a row
// flagged `secret` (the value the READER may already see shows
// behind the same explicit reveal action the tree row uses, and
// the two surfaces share the one revealed-pointer set, so "every display
// surface" stays consistent).
//
// Interaction choice (documented): LIVE-AS-YOU-TYPE. Every keystroke
// re-runs the controller's synchronous `search` over the loaded
// snapshot — no storage access, no debounce. Submit (IME action)
// re-runs the same query.
//
// The query text lives in a [TextEditingController] owned by the editor
// STATE, so a controller notification (stage/validate) rebuilds the
// tree without clearing the buffer (amendment 17's input preservation).

/// The pinned search FIELD bar: the label, the query field, the clear
/// command and the reveal feedback line.
///
/// AISET-1 (`local_aiset_bug_report1.md`) split the
/// old single `_SearchPanel` into this bar and [_SearchResults] so the
/// field can be pinned chrome while the hit list keeps
/// its own room. In the PINNED shape (a surface tall enough for the
/// measured reserve: `AisetEditor`'s `_aisetUsePinnedChrome`)
/// the bar stays on screen while the tree scrolls, so a query is
/// refined without scrolling back to the top. In the
/// FALLBACK shape (a short surface, or an
/// unbounded host) both halves scroll with the form — reachable
/// with one flick rather than clipped, which is the honest answer
/// there. Either way [AisetEditor] stacks the two halves in the
/// shipped order (bar above results, the old single panel's
/// slot): pinned puts the bar in the chrome and the results at the
/// top of the scrolling tree; the fallback puts the bar immediately
/// above the results inside the one scroller.
///
/// The reveal feedback line belongs to the BAR: it is the answer to the
/// reveal the reader just asked for, and an answer that scrolls off
/// screen is no answer.
///
/// Pointer and keyboard access (report2/AISET-9). `EditableText`
/// focuses itself on a tap INSIDE its own box, so the field was always
/// tappable; what it never had was a tap target for the
/// rest of the bar — the label, the padding, the run gap — so a
/// click that MISSED the 240 × 30 box did nothing. The whole bar is
/// therefore an opaque `GestureDetector` that requests the field's
/// focus. The field deliberately gets
/// NO `Focus` wrapper of its own: `EditableText` builds
/// `Focus(focusNode: widget.focusNode, …)` inside itself
/// (`flutter/lib/src/widgets/editable_text.dart`), so the node handed
/// to it is ALREADY the traversal stop, and wrapping it again with the
/// SAME node is the framework's "a node cannot be its own
/// parent" assertion. See
/// `editor_search_focus_ui1_test.dart` for the traversal contract.
/// The field's own semantics ANCESTOR also states
/// `textField: true, enabled: true` (report2/AISET-9's third
/// symptom: "the accessibility tree reports the textbox as
/// disabled"). Measured mechanism:
/// `EditableText` publishes `enabled: _hasInputConnection`
/// (`flutter/lib/src/widgets/editable_text.dart`) and an input
/// connection never exists in a widget test, so the merged node of
/// the field carried `isTextField` but NOT `isEnabled` — an
/// assistive technology read a disabled box. `MergeSemantics`
/// cannot help (the flag lives on a descendant render object), so
/// the ancestor that already owns the label owns the enabled
/// state too, and `editor_search_accessibility_ui1_test.dart`
/// asserts exactly that flag pair.
///
/// Keys owned by THIS widget: `search-panel` (the bar root — the
/// part that is always addressable, so a host that addressed the old
/// panel keeps addressing the thing it can act on),
/// `search-field` (the `EditableText`), `search-clear`
/// (mounted only while the query is non-blank) and
/// `reveal-message` (mounted only while a reveal feedback line
/// exists). Every other `search-*` key — the results
/// header, the empty line and the hit rows with their
/// path/key/title/value/match/secret/reveal parts — belongs to
/// [_SearchResults] below.
class _SearchFieldBar extends StatefulWidget {
  const _SearchFieldBar({
    required this.text,
    required this.onQueryChanged,
    required this.revealMessage,
  });

  /// The query buffer, owned by the editor state.
  final TextEditingController text;

  final ValueChanged<String> onQueryChanged;

  /// The last reveal feedback line, or `null`.
  final String? revealMessage;

  @override
  State<_SearchFieldBar> createState() => _SearchFieldBarState();
}

class _SearchFieldBarState extends State<_SearchFieldBar> {
  /// The field's focus owner: `EditableText`'s
  /// own node, lifted into a `Focus` so the field is a
  /// traversal stop and the tap handler can request it.
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _focus = FocusNode(debugLabel: 'search-field');
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final query = widget.text.text;
    final hasQuery = query.trim().isNotEmpty;
    return GestureDetector(
      // The whole bar is the tap target (report2/AISET-9, the one
      // gap a MEASUREMENT confirmed): `EditableText` focuses itself
      // on a tap inside its OWN 240 × 30 box, but a click on the
      // label, on the run gap or on the padding of the bar did
      // nothing. `opaque` is what makes that empty space hit-testable.
      //
      // The field needs no `Focus` wrapper of its own:
      // `EditableText` builds `Focus(focusNode: widget.focusNode, …)`
      // inside itself (flutter/lib/src/widgets/
      // editable_text.dart), so the node handed to it is ALREADY a
      // traversal stop — the walk reaches it from the command
      // run — and wrapping it again in a `Focus` with the SAME
      // node is the framework's `'child != this'`
      // assertion (`FocusManager: a node cannot be its own parent`).
      // A wrapper with a SECOND node would only add a tab stop
      // that focuses nothing, so the shipped single node stays.
      behavior: HitTestBehavior.opaque,
      onTap: () => _focus.requestFocus(),
      child: Column(
        key: const ValueKey<String>('search-panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: paint.spacing.edge, vertical: paint.spacing.rowGap),
            child: Wrap(
              spacing: paint.spacing.controlGap,
              runSpacing: paint.spacing.rowGap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ExcludeSemantics(
                  child: Text(chrome.searchHint, style: paint.typography.label
                      .merge(TextStyle(color: paint.primaryText))),
                ),
                Semantics(
                  label: chrome.searchHint,
                  textField: true,
                  // Report2/AISET-9's third symptom ("the accessibility
                  // tree reports the textbox as disabled") is
                  // MEASURED here: `EditableText` publishes
                  // `enabled: _hasInputConnection`
                  // (`flutter/lib/src/widgets/editable_text.dart`
                  // :5904), so the flag is only claimed
                  // while an input connection exists. Without this
                  // line the merged node of the field carried
                  // `isTextField` and NOT `isEnabled`,
                  // unfocused and focused alike; with it the node
                  // states an enabled text input from the first
                  // frame. The field's own semantics ANCESTOR
                  // carries the role, the label and the enabled state
                  // (the flag EditableText publishes lives on its
                  // descendant render object, so
                  // nothing above it can be assumed to
                  // re-derive it), and
                  // `editor_search_accessibility_ui1_test.dart` asserts
                  // exactly this flag pair.
                  enabled: true,
                  // §40/LOC-02 (ui-r2c): the search FIELD is an
                  // interactive control and its accessible name is the
                  // `searchHint` resource the node above publishes, so
                  // the tip is that SAME expression. Attached to the
                  // field's own subtree and NOT to the surrounding bar,
                  // on purpose: a bar-level trigger would own the
                  // pointer through the nesting marker and make
                  // the `search-clear` button further down decline its
                  // own `hintSearchClear` — i.e. a container-level tip
                  // would COST the help of a distinct command.
                  child: AisetChromeTip.attach(
                    context,
                    tip: chrome.searchHint,
                    debugName: 'search-field',
                    child: SizedBox(
                      width: paint.spacing.fieldWidth,
                      height: paint.spacing.fieldHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            border: Border.all(color: paint.border)),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: paint.spacing.fieldPadding,
                              vertical: paint.spacing.fieldVertical),
                          child: EditableText(
                            key: const ValueKey<String>('search-field'),
                            controller: widget.text,
                            focusNode: _focus,
                            style: paint.typography.field
                                .merge(TextStyle(color: paint.primaryText)),
                            cursorColor: paint.primaryText,
                            backgroundCursorColor: paint.border,
                            onChanged: widget.onQueryChanged,
                            onSubmitted: widget.onQueryChanged,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (hasQuery)
                  _FlatButton(
                    label: chrome.actionSearchClear,
                    keyName: 'search-clear',
                    hint: chrome.hintSearchClear,
                    onTap: () => widget.onQueryChanged(''),
                  ),
              ],
            ),
          ),
          if (widget.revealMessage case final String message)
            Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.gutter,
                  vertical: paint.spacing.formGap),
              child: Text(
                message,
                key: const ValueKey<String>('reveal-message'),
                style: paint.typography.caption
                    .merge(TextStyle(color: paint.error)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The search results panel: the collapsible header with the
/// hit count, the hit rows, and the "nothing found" line.
///
/// DECISION(AISET-1, `local_aiset_bug_report1.md`): the FIELD is
/// chrome and the RESULTS scroll with the tree. The
/// report allows either shape for the list and asks for the simpler
/// coherent one, and a hit list has no bound on its height: pinning
/// it would push the tree out of a short viewport — AISET-1's defect
/// inverted — while pinning a box that is 40 % of the screen leaves
/// a phone with a tree strip nobody can read. So the list is
/// ordinary tree content above the first section heading, and the
/// editor scrolls it into view whenever the query changes
/// (`AisetEditor._scrollSearchResultsIntoView`), which is what the
/// single pre-split panel got by accident (typing dragged the
/// whole page back up to the field). Net effect: the field never
/// leaves the screen, the hits are brought to it, and a revealed row
/// stays readable UNDER a field that is still on screen.
///
/// The panel re-runs [AisetEditorController.search] on every build,
/// exactly as the single pre-split panel did: the query buffer is
/// the editor state's, and the controller's loaded snapshot is
/// the only data (SEC-01 — no second filtering, no bypass).
///
/// Keys owned by THIS widget: `search-results` (the panel root,
/// new with the split), `search-results-toggle`,
/// `search-results-title`, `search-empty`, and per hit
/// `search-row:<path>:<i>`, `search-row-tap:<path>`,
/// `search-path:<path>`, `search-key:<path>`,
/// `search-title:<path>`, `search-value:<path>`,
/// `search-match-<field>:<path>`, `search-chip-secret:<path>`
/// and `search-reveal-value:<path>`. The field bar owns the
/// rest (`search-panel`, `search-field`,
/// `search-clear`, `reveal-message`).
///
/// The header line is a `Wrap`, NOT a `Row`: the title is one
/// string that grows with the text scale, and a `Row` gives its
/// children an unbounded main axis, so it overflowed
/// horizontally (measured: the header alone overflowed a 360 px
/// form at 2× and above). `Wrap` reflows
/// instead of overflowing, and the keys are unchanged.
class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.controller,
    required this.query,
    required this.resultsExpanded,
    required this.onToggleResults,
    required this.onReveal,
    required this.onSecretValueToggle,
    required this.revealedValues,
  });

  /// The editor controller whose [AisetEditorController.search] answers.
  final AisetEditorController controller;

  /// The query buffer, read-only here; the field owns editing.
  final String query;

  /// Whether the results list is expanded (the header stays).
  final bool resultsExpanded;

  final VoidCallback onToggleResults;

  /// Tapping a result row reveals that pointer in the tree below.
  final void Function(String path) onReveal;

  /// The explicit amendment-44 value reveal for a secret-flagged
  /// result row (the same pointer set the tree row toggles).
  final void Function(String path) onSecretValueToggle;

  /// The pointers whose secret VALUE is currently revealed.
  final Set<String> revealedValues;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final hasQuery = query.trim().isNotEmpty;
    if (!hasQuery) return const SizedBox.shrink();
    final results = controller.search(query);
    final hits = results.hits;
    return Column(
      key: const ValueKey<String>('search-results'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
          // The header was ONE line of text in a `Row`, and a
          // `Row` hands its children an UNBOUNDED main-axis
          // constraint: the title could never shrink to the width
          // the form has, so it took its natural single-line width.
          // At 1× on a desktop that fits; once the
          // title plus the hit count outgrew the surface the
          // framework reported `RenderFlex overflowed by N pixels
          // on the RIGHT` from exactly this Row — MEASURED on this
          // same header at `85a4ead`: 464 px over a 360 px form
          // at 2×, 696 px at 4×, and 216 px at the 840 px form cap
          // at 4× (worst chrome state, a typed query).
          // That is the horizontal sibling of review findings
          // UI1-01/UI1-02, and it is what kept the acceptance sweep
          // from being exception-free at ≥2× compact / ≥4× wide.
          //
          // `Wrap` is the overflow-safe shape this library already
          // uses for the toolbar command run and for the search bar:
          // it constrains its children to its own width, so the
          // title breaks onto further lines instead of painting past
          // the edge. Same child, same keys
          // (`search-results-toggle`, `search-results-title`).
          // Reverting this to a `Row` turns
          // `the search results HEADER wraps instead of overflowing`
          // in `editor_chrome_contract_ui1_test.dart` red, which is
          // what keeps this claim checked rather than asserted.
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _TapArea(
                keyName: 'search-results-toggle',
                hint: chrome.hintSearchResultsToggle,
                onTap: onToggleResults,
                child: Text(
                  '${resultsExpanded ? chrome.glyphExpanded : chrome.glyphCollapsed} '
                  '${chrome.searchResultsTitle} (${hits.length})',
                  key: const ValueKey<String>('search-results-title'),
                  // S4f: the panel header is PRIMARY text (the
                  // barrier's "a panel header resolves to a
                  // themed color" case).
                  style: paint.typography.sectionHeader
                      .merge(TextStyle(color: paint.primaryText)),
                ),
              ),
            ],
          ),
        ),
        if (hits.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: paint.spacing.gutter,
                vertical: paint.spacing.formGap),
            child: Text(
              chrome.searchNoResults,
              key: const ValueKey<String>('search-empty'),
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          ),
        if (resultsExpanded)
          for (var index = 0; index < hits.length; index++)
            _SearchResultRow(
              key: ValueKey<String>('search-row:${hits[index].path}:$index'),
              hit: hits[index],
              mayReadSecret: controller.principal.has(AisetPermission.readSecret),
              valueRevealed: revealedValues.contains(hits[index].path),
              onReveal: onReveal,
              onValueToggle: onSecretValueToggle,
            ),
      ],
    );
  }
}

/// One result row: `key/path/title` text plus the
/// matched-field chips and the masked-or-shown value text; tapping
/// the row reveals the pointer in the tree.
class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    super.key,
    required this.hit,
    required this.mayReadSecret,
    required this.valueRevealed,
    required this.onReveal,
    required this.onValueToggle,
  });

  final AisetSearchHit hit;

  /// Whether this principal may read declared secrets — the gate for
  /// OFFERING the value reveal at all (amendment 44: a reader without
  /// `settings_read_secret` MUST NOT be able to reveal).
  final bool mayReadSecret;

  final bool valueRevealed;

  final void Function(String path) onReveal;
  final void Function(String path) onValueToggle;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final pathLabel = hit.path.isEmpty ? chrome.labelRoot : hit.path;
    final title = hit.title;
    final keyLabel = hit.key.isEmpty ? null : hit.key;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.formGap),
      child: Wrap(
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _TapArea(
            keyName: 'search-row-tap:${hit.path}',
            hint: chrome.hintSearchResultReveal,
            onTap: () => onReveal(hit.path),
            child: Wrap(
              spacing: paint.spacing.chipGap,
              runSpacing: paint.spacing.formGap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  pathLabel,
                  key: ValueKey<String>('search-path:${hit.path}'),
                  // S4f: the result's path is the PRIMARY line of
                  // the row, so it takes the primary role; the
                  // shape stays `captionEmphasized` (the row is a
                  // caption-tier line, and the accent
                  // role is reserved for the affordances).
                  style: paint.typography.captionEmphasized
                      .merge(TextStyle(color: paint.primaryText)),
                ),
                if (keyLabel != null && keyLabel != pathLabel)
                  Text(
                    keyLabel,
                    key: ValueKey<String>('search-key:${hit.path}'),
                    style: paint.typography.caption
                        .merge(TextStyle(color: paint.secondaryText)),
                  ),
                if (title != null && title != keyLabel)
                  Text(
                    title,
                    key: ValueKey<String>('search-title:${hit.path}'),
                    // S4f: the descriptor title beside the path is
                    // a secondary line.
                    style: paint.typography.caption
                        .merge(TextStyle(color: paint.secondaryText)),
                  ),
                if (_valueDisplay(chrome) case final String value)
                  Text(
                    value,
                    key: ValueKey<String>('search-value:${hit.path}'),
                    style: paint.typography.caption
                        .merge(TextStyle(color: paint.secondaryText)),
                  ),
              ],
            ),
          ),
          for (final field in hit.matchedOn)
            _ChipBox(
              label: _matchFieldLabel(field, chrome),
              foreground: paint.secondaryText,
              keyName: 'search-match-${field.name}:${hit.path}',
            ),
          if (hit.secret)
            _ChipBox(
              label: chrome.indicatorSecret,
              foreground: paint.secondaryText,
              keyName: 'search-chip-secret:${hit.path}',
            ),
          if (hit.secret && hit.valueText != null && mayReadSecret)
            _TapArea(
              keyName: 'search-reveal-value:${hit.path}',
              hint:
                  valueRevealed ? chrome.actionHide : chrome.actionReveal,
              onTap: () => onValueToggle(hit.path),
              child: Text(
                valueRevealed ? chrome.actionHide : chrome.actionReveal,
                style: paint.typography.caption
                    .merge(TextStyle(color: paint.secondaryText)),
              ),
            ),
        ],
      ),
    );
  }

  /// The value text of the row, honoring amendment 44: a
  /// secret-flagged row renders the fixed mask until the same
  /// explicit reveal the tree row uses is tapped; every other row
  /// renders the controller's value text verbatim. `null`
  /// (containers, no value) renders nothing.
  String? _valueDisplay(AppLocalizations chrome) {
    final value = hit.valueText;
    if (value == null) return null;
    if (hit.secret && !valueRevealed) return chrome.hiddenSecretMask;
    return value;
  }
}

/// The chip label of one matched field (`SPEC_.md` amendment 42's
/// searchable fields).
String _matchFieldLabel(AisetSearchField field, AppLocalizations chrome) =>
    switch (field) {
      AisetSearchField.key => chrome.matchOnKey,
      AisetSearchField.path => chrome.matchOnPath,
      AisetSearchField.title => chrome.matchOnTitle,
      AisetSearchField.description => chrome.matchOnDescription,
      AisetSearchField.value => chrome.matchOnValue,
    };

/// The honest reveal feedback of a non-found
/// [AisetRevealTarget]: the localized reason for the
/// controller's stable reason token, plus the pointer itself
/// (a pointer is not a value — the accepted T2C-SECR-02
/// reading — and the service's own `secret_redacted`
/// reports already name it to this principal). An
/// unmapped token renders the fallback plus the token, so the
/// surface never guesses and never stays silent.
String _revealFeedback(AppLocalizations chrome, AisetRevealTarget target) {
  final path = target.path.isEmpty ? chrome.labelRoot : target.path;
  if (target.found) {
    return '${chrome.revealNotVisible} ($path)';
  }
  final base = switch (target.reason) {
    AisetRevealReason.withheld => chrome.revealReasonWithheld,
    AisetRevealReason.redactedSecret => chrome.reasonSecretHidden,
    AisetRevealReason.absent => chrome.revealReasonAbsent,
    AisetRevealReason.undeclared => chrome.revealReasonUndeclared,
    AisetRevealReason.noSnapshot => chrome.revealReasonNoSnapshot,
    null => chrome.revealReasonUnknown,
    final String token => '${chrome.revealReasonUnknown} ($token)',
  };
  return '$base ($path)';
}
