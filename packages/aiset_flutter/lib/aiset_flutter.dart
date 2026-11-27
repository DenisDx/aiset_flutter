/// The Flutter editor layer for Aiset.
///
/// Two public surfaces so far:
///
///  * [AisetEditorController] — the headless editor semantics
///    (`SPEC.md` amendment 16: snapshots, staged operations,
///    dirty state, validation, conflicts, permissions, commands).
///    Every command is re-checked by the [AisetService] pipeline
///    (HUI-09); it performs no rendering and reads no storage of
///    its own.
///  * [AisetEditor] — the default tree rendering over that
///    controller (`SPEC.md` amendments 15/16/17, stage-3
///    slice 3b): sections/nodes, the indicator set, the six
///    leaf states, the minimal editable scalar path, the per-path
///    validation chips and the absent-keys
///    view. The minimal embedded shape
///    `AisetEditor(controller: controller)` creates
///    NO MaterialApp, router or theme (amendment 16) and renders
///    bare.
///  * [AisetTheme] — the semantic design tokens of
///    `SPEC.md` amendment 20 (palette, typography, spacing, radii,
///    density, motion) as a `ThemeExtension` family. `of`
///    falls back to the shipped defaults, so the editor
///    renders bare with the same pixels as before the
///    extraction, and a host restyles by registering the
///    extension (or one facet of it) in its own
///    theme — nothing here ever installs one.
///  * [AisetStyleTokens] and [aisetThemeFromTokens] — the
///    declarative style layer of `SPEC_.md` amendment 47
///    (stage-4 slice S4a). The parser accepts amendment 47's flat
///    token vocabulary and resolves it, per token, over a base
///    [AisetTheme]:
///
///    - colors (`#RRGGBB` or `#AARRGGBB`): `backgroundColor`,
///      `textColor`, `secondaryTextColor`, `accentColor`,
///      `highlightColor`, `errorColor`, `borderColor`;
///    - type: `fontSize` (the base, which scales the sized roles
///      proportionally) plus the absolute per-role overrides
///      `titleFontSize`, `labelFontSize`, `captionFontSize`,
///      `fieldFontSize`, `controlFontSize`,
///      `sectionHeaderFontSize`;
///    - geometry: `indent`, `edge`, `inset`, `gutter`, `chipGap`,
///      `radius` (non-negative; `radius` sets both corner roles);
///    - `density`: `compact` | `comfortable` | `expanded`
///      ([AisetDensityLevel]).
///
///    Unknown keys are ignored and every ignored or malformed value
///    is listed in [AisetStyleTokens.diagnostics] — the parser
///    itself never prints, never throws and never rejects the
///    document; the caller reports. See
///    `src/theme/aiset_style_tokens.dart` for the exact message
///    formats and the typography merge rules.
///  * [AisetSettingsPage] — the ready
///    page (title bar + editor body, amendment 16's
///    `AisetSettingsPage(controller: controller)`), rendering
///    embedded OR bare, and [AisetSettingsApp] — the
///    opt-in standalone shell (the ONE MaterialApp in the
///    package, for examples and simple apps).
///  * The stage-4 host seams are public contract types:
///    [AisetExportSink]/[AisetExportRequest]/[AisetSinkOutcome]
///    (§D2, wired through `AisetEditor.exportSink`) and
///    [AisetImportSourceReader]/[AisetImportSourceResult]
///    (§D1, wired through `AisetEditor.importReader`). A host
///    implements the reader/sink and passes it
///    to the editor; the panel widgets themselves stay internal —
///    the editor mounts them (§D0: no seam, no command).
///
/// ### Localization (stage-3 slice 3e-i)
///
/// Every user-facing chrome string of the default editor is an
/// ARB resource (`lib/l10n/app_en.arb`, English template) compiled
/// by `flutter gen-l10n` into the generated `AppLocalizations`
/// under `lib/l10n/` — `SPEC_.md` amendment 40's "no
/// literal user-facing string in library code". The interim
/// `lib/src/l10n_strings.dart` of `DECISION(interim-l10n)`
/// is now CLOSED and deleted; the generated
/// resources are tracked build input.
///
///  * The widget tree reads chrome through
///    `AppLocalizations.of(context)` with an editor-side
///    ancestor guarantee — see DECISION(l10n-ancestor)
///    in `src/widgets/aiset_editor.dart`. A host
///    that embeds the editor under its own MaterialApp with an
///    `AppLocalizations.delegate` gets its
///    host locale and its own instance; a bare tree gets
///    the editor's injected scope.
///  * The generated `AppLocalizations` is reachable at
///    `package:aiset_flutter/l10n/app_localizations.dart`, NOT
///    re-exported from this barrel: a host app generates its OWN
///    `AppLocalizations` for its own chrome, and a barrel
///    re-export would collide with it on every host that
///    imports both.
///  * Adding a language is ARB-only: create
///    `lib/l10n/app_<locale>.arb`, re-run `flutter gen-l10n`,
///    no widget-code change (`SPEC_.md` amendment 40). The
///    `l10n.yaml` options are verified against Flutter 3.47:
///    `relax-syntax` keeps the literal `{…}` / `${VAR}`
///    chrome strings intact, and the non-synthetic
///    (default) layout is what that SDK accepts.
///  * `flutter gen-l10n` must be re-run after editing any
///    `.arb` file (the generated Dart is committed,
///    so a plain `flutter test` on a fresh clone stays green
///    without invoking the generator).
///  * The per-control HINT strings exist as resources
///    (the `hint*` keys), and every interactive control
///    already publishes a semantics label. The full
///    amendment-40 hint surface — a hover/long-press
///    `Tooltip` on every control plus the accessibility
///    publishing per control — is a later slice (stage-5
///    accessibility/theme pass); `TODO(l10n-hints)` markers in
///    `src/widgets/editor_rows.dart` and `src/widgets/editor_toolbar.dart`
///    own the interactive controls that still need the
///    tooltip widget (the tooltip needs an `Overlay`, which arrives
///    with the 3e-ii shells).
///
/// The package depends on [aiset_core] and on Flutter, and on
/// nothing else: no AI package, no native file API, no server
/// (`SPEC.md` amendment 1). The host constructs the storage adapter
/// and runs [AisetBootstrap] itself, then builds
/// [AisetEditorController.fromBootstrap] over the returned
/// [AisetBootstrapSession].
library;

export 'src/controller/controller.dart';
export 'src/shells/aiset_settings_app.dart';
export 'src/shells/aiset_settings_page.dart';
export 'src/theme/aiset_style_tokens.dart';
export 'src/theme/aiset_theme.dart';
export 'src/widgets/aiset_editor.dart';
// The stage-4 host seams (4e-ui §D1/§D2). The
// EDITOR is already exported and its `exportSink`/`importReader`
// parameters NAME these types, so a host that wires a real
// reader or sink must be able to say them without importing
// an implementation path (SPEC.md 24a: examples are "glue over the
// public API"). Only the seam CONTRACT types are published,
// not the panel widgets — the editor owns when those mount.
export 'src/widgets/export_panel.dart'
    show AisetExportSink, AisetExportRequest, AisetSinkOutcome;
export 'src/widgets/import_panel.dart'
    show AisetImportSourceReader, AisetImportSourceResult;
