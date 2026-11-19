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

/// The search bar, its live results panel and the reveal feedback line.
class _SearchPanel extends StatefulWidget {
  const _SearchPanel({
    required this.controller,
    required this.text,
    required this.onQueryChanged,
    required this.resultsExpanded,
    required this.onToggleResults,
    required this.onReveal,
    required this.onSecretValueToggle,
    required this.revealedValues,
    required this.revealMessage,
  });

  /// The editor controller whose [AisetEditorController.search] answers.
  final AisetEditorController controller;

  /// The query buffer, owned by the editor state.
  final TextEditingController text;

  final ValueChanged<String> onQueryChanged;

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

  /// The last reveal feedback line, or `null`.
  final String? revealMessage;

  @override
  State<_SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<_SearchPanel> {
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _focus = FocusNode();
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
    final results = hasQuery ? widget.controller.search(query) : null;
    final hits = results?.hits ?? const <AisetSearchHit>[];
    return Column(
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
              // The accessible NAME of the field (amendment
              // 40: every interactive control carries a hint): an
              // outer Semantics label merges onto the
              // EditableText's own text-field node. The field has
              // no permanent visible label of its own, so
              // the hint must live somewhere — the
              // semantics tree is where the 3b/3c pattern
              // puts it.
              Semantics(
                label: chrome.searchHint,
                child: SizedBox(
                  width: paint.spacing.fieldWidth,
                  height: paint.spacing.fieldHeight,
                  child: DecoratedBox(
                    decoration:
                        BoxDecoration(border: Border.all(color: paint.border)),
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
        if (results != null)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
            child: Row(
              children: [
                _TapArea(
                  keyName: 'search-results-toggle',
                  hint: chrome.hintSearchResultsToggle,
                  onTap: widget.onToggleResults,
                  child: Text(
                    '${widget.resultsExpanded ? chrome.glyphExpanded : chrome.glyphCollapsed} '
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
        if (results != null && hits.isEmpty)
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
        if (results != null && widget.resultsExpanded)
          for (var index = 0; index < hits.length; index++)
            _SearchResultRow(
              key: ValueKey<String>('search-row:${hits[index].path}:$index'),
              hit: hits[index],
              mayReadSecret: widget.controller.principal.has(AisetPermission.readSecret),
              valueRevealed: widget.revealedValues.contains(hits[index].path),
              onReveal: widget.onReveal,
              onValueToggle: widget.onSecretValueToggle,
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
