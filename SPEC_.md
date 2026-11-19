# SPEC_.md — aiset-flutter specification overlay

Accumulated approved amendments intended for later consolidation into `SPEC.md` by the user or an external
process. An explicitly identified approved amendment takes precedence over the corresponding `SPEC.md`
provision; every unaffected baseline provision stays in force. Agents never merge this file into
`SPEC.md` and never delete it as part of a merge.

Status: **twelve amendments recorded (37–48).** Created 2026-11-10 on the user's
authorization, after the previous overlay was consolidated into `SPEC.md` (commit `f7bb62b`).

## 37. Repository neutrality toward other authors and their tools
Affected: `SPEC.md` "Repository and packages", "Deliverables and documentation", "Test matrix".
Approval: user instruction 2026-11-10 — operator and agent-system tooling is excluded because the project
builds and runs without it, and, in the user's words, other authors may have their own tools.
State: confirmed requirement (not yet implemented)
Change:
- The repository is **tool-neutral and author-neutral**. Files that serve one developer's agent system,
  editor, shell helper or operating environment MUST NOT be required to build, test, run or document the
  project, and are kept out of version control.
- Formally: a fresh clone MUST build and pass its test suite with none of `AGENTS.md`, `memory/`,
  `.opencode/` or `local_tools/` present. No build script, test, fixture, `pubspec.yaml` or documented
  command may depend on them. The check applies to executable content and to commands a user is
  told to run; project prose MAY name these paths in order to state the exclusion policy, because naming a path
  is not depending on it.
- Where a development convenience exists only outside the repository, the tracked documentation
  describes the **policy it implements**, not the private path, and states that other authors may satisfy
  the policy with their own tools.
- This does not weaken reproducibility: everything that defines correct behavior — the
  generated corpus, fixtures, the recorded baseline commit, and the commands that run the checks —
  stays versioned.
- **LIB-04 is a new acceptance ID**, absent from the consolidated `SPEC.md` matrix, which
  currently ends at LIB-03. On consolidation the matrix grows from 55 to 56 IDs. Agents do not edit
  `SPEC.md`, so the ID is requested here rather than added there.
Reference: `SPEC.md` amendment 1 (package boundaries), amendment 25 (test matrix);
`ROADMAP.md` §1 rule 14.


## 38. Python defects are never reproduced; they are reported upstream
Affected: `SPEC.md` "Compatibility"; qualifies amendments 24, 30 and 32.
Approval: user instruction 2026-11-10 — the project does not attempt to repeat Python `aiset`, still less
its errors or poor decisions; the product is compatible with it and reproduces its
functionality. Where the baseline is wrong, `aiset-flutter` does it correctly, and a notice and a
request are written to the handoff notes for the Python developers. The same applies to every future
divergence of this kind.
State: confirmed requirement (not yet implemented)
Change:
- A defect, crash path, misleading error or bad decision in the Python baseline MUST NOT be
  reproduced in `aiset-flutter`. "The baseline does it this way" is never a reason to copy the behavior;
  it is a reason to file a report.
- When the compatibility corpus records a baseline output that is wrong, the case keeps the baseline
  bytes as evidence, carries a `divergence` block naming the report entry, and **asserts the corrected
  behavior**. A divergence is never left as a skipped test once the correct behavior is known, and
  an expectation is never weakened to match a broken baseline.
- Each such finding is written up as a notice and a request in the handoff notes for the `aiset`
  Python team — a local, unversioned file named in `memory/context.md`, because it is
  correspondence about another project, not a source of this one.
- The report entry must be reproducible by executing the baseline, and must
  state the call, the actual result, why it is wrong and the requested change.
- Tier 1 compatibility is unaffected: descriptor and configuration formats, and the observable semantics
  of valid input, still have to match.
Reference: `ROADMAP.md` §1 rule 4; amendments 24, 32; acceptance IDs DSC-01, SRC-01.

## 39. User documentation is in-app help plus three documents in `docs/`
Affected: `SPEC.md` "Deliverables and documentation"; extends amendment 27.
Approval: user instruction 2026-11-11 — user documentation consists of the in-program help system
(through ARB files) and Markdown user documents in `docs/`; the three named documents live in `docs/`
and the documenter works on them.
State: confirmed requirement (not yet implemented)
Change:
- User-facing documentation has exactly two channels: **in-app help**, rendered from the library's
  localization resources (amendment 40), and **Markdown user documents** under `docs/`.
- `docs/` MUST contain these three documents:
  1. **`docs/overview.md`** — a human-readable description of how the system is built and behaves:
     the readable counterpart of `SPEC.md` and `ARCHITECTURE.md`. It links to them for
     normative detail instead of restating it, and it is written for a person who will use the library,
     not for an agent that implements it.
  2. **`docs/build-from-source.md`** — how to clone the repository and build and run it locally, with
     examples. Prerequisites — toolchain versions, Android SDK and emulator, browser access, Python for
     the corpus — are described in their own section, separately from the build steps.
  3. **`docs/integration.md`** — how to integrate the library into a host project: the three storage
     modes, bootstrap, embedding the editor, permissions, localization hookup and extensions.
- The **documenter** agent owns these three documents. Other agents report errors,
  gaps or stale statements in them; they do not rewrite them.
- `README.md` remains the short entry point and links to the three documents rather than duplicating them.
- `docs/grammars.md` is a technical record of accepted grammar subsets and limits, not user documentation,
  and stays outside this set.
- Originals are written in English. Translations follow the existing rule and are named
  `docs/<name>.<lng>.md`; whether all three are translated into every shipped language at the first stage
  is an open question recorded in `memory/context.md`, not a silent decision.
Reference: acceptance IDs HLP-01, HLP-02; amendment 27.

## 40. Built-in localization and a hint on every interactive control
Affected: `SPEC.md` "UI, themes and localization"; extends amendment 20 and acceptance ID LOC-01.
Approval: user instruction 2026-11-11 — built-in localization and ARB files are required, and every
button must have a hint shown on long tap.
State: confirmed requirement (not yet implemented)
Change:
- `aiset_flutter` ships its own localization resources in ARB format. The primary language is
  **English**; the first-stage language set is **English, Chinese (Simplified), Cantonese and Russian**.
  Adding a language must not require editing library code.
- **No user-facing string literal may live in library code.** Every label, hint, error text,
  confirmation prompt and empty-state message comes from the resources, and a
  missing translation is a build-time or check-time finding, not a runtime English fallback in a
  localized build.
- **Every interactive control in the generated UI MUST expose a hint.** The hint appears on
  long-press on touch devices and on hover with a pointer device, using the platform tooltip
  mechanism, and is additionally published to accessibility so it is available to screen readers.
- A hint is never the only carrier of meaning: the control also has a visible label and a semantics
  value, and disabling, errors and progress remain perceivable without discovering a hint.
- Locale selection order: an explicit host parameter, then the platform locale, then English. When the
  requested locale is unavailable, the fallback is reported through the library diagnostics and
  the UI states that content is shown in another language; it is never silent.
- Language tags are normalized to BCP-47. The tag used for Cantonese and whether a
  separate Traditional Chinese resource is also required is an open question
  recorded in `memory/context.md`; the implementation must not hardcode a choice that
  forecloses it.
Reference: acceptance IDs LOC-01, LOC-02, LOC-03, HLP-02; amendment 20.

## 41. Multilingual descriptions of settings elements
Affected: `SPEC.md` "Descriptor grammar and Flutter extensions", "UI, themes and localization";
extends amendments 5 and 40.
Approval: user instruction 2026-11-11 — descriptions of UI elements must be multilingual;
this does not exist in Python `aiset`, so the invented design is also written up as a request
to the Python team.
State: confirmed requirement (not yet implemented)
Change:
- The descriptor `description` field accepts **two forms**:
  1. a **string**;
  2. an **object** mapping a normalized language tag to a string, for example
     `{"en": "Retry count", "ru": "Число повторов"}`.
- **String form.** The text doubles as the lookup key for the active locale, so an untranslated
  descriptor still displays its own text. When no translation is found, the string is shown
  verbatim; this is the documented behavior and not an error.
- **Object form.** The entry for the active locale is used. If it is absent, the entry for the
  descriptor's declared default language is used. The object MUST contain that default-language
  entry; an object without it is a descriptor error with a diagnostic pointing at the field.
- **Resolution order** for the description shown to a user: the object entry for the active locale;
  otherwise a host-supplied translation for the string key in the active locale; otherwise the
  default-language entry of the object; otherwise the string itself. A resolved value is never
  re-translated again.
- **A locale-unaware reader still gets a string.** A command-line tool, a health endpoint, a log line or a
  legacy consumer resolves the object to its default-language text; `description` is a string after
  resolution in every such path.
- **Comments stay a single-language source.** A source comment may still provide a
  description, as in the baseline, but it is treated as default-language text and is never translated.
  Where both a `description` field and a comment exist, the field wins, matching the baseline.
- **Host translation hook.** A host may supply a translator callback so descriptor text can come from
  its own resource store. The library's own ARB resources cover library chrome — labels, buttons,
  hints, errors — and are not a place to put descriptor content.
- **Compatibility.** The Python implementation will reproduce this capability — confirmed by
  the user on 2026-11-11 — so the object form is a **shared grammar extension**, not a one-sided
  deviation. The cross-project design note, including the error table and the test matrix both
  implementations must share was delivered as item **F1** of `local_aiset_python_notes_1.md` on 2026-11-11.
  Until the Python side lands, the object form is not mutually readable, so descriptors intended for the
  current Python release stay in the string form; the compatibility corpus keeps its present baseline
  pin and gains object-form cross-implementation cases on the normal re-baseline path after the
  upstream change. Export to legacy mode flattens a multilingual description to its
  default-language string in an exported copy, never in the original file.
- **Concrete shape of the object.** A bare language map is ambiguous with a legitimate
  object-valued setting and offers no way to name a default language, so the accepted form is a
  wrapper with `text` and an optional `default`, and a bare map is rejected:
  `{ default: 'en', text: { en: '…', ru: '…' } }`. Unknown keys inside the wrapper are a descriptor
  error, so a misspelled `default` cannot silently disable the default-language rule. This refines the
  shape proposed by the user and **confirmed by the user on 2026-11-11**.
- The same two-form treatment applies to `title`, so the mechanism is uniform for user-facing
  descriptor text.
Reference: acceptance IDs DSC-02, DSC-03, LOC-04; amendments 5, 20, 40; delivered feature
request F1 in `local_aiset_python_notes_1.md`.

## 42. User help and developer documentation are separate channels for separate audiences
Affected: `SPEC.md` "Deliverables and documentation", "Default UI", "UI, themes and localization";
qualifies amendments 15, 39, 40.
Approval: user instruction 2026-11-13 — the markdown documents in `docs/` are documentation FOR
DEVELOPERS integrating the library (how the system works, how to embed it,
examples, and a minimal working example of a few lines); hints and ARB files are help for
the USERS of the program, so that they can understand what each config parameter is
responsible for; these are completely different things for different users and travel
different paths; a browser of md articles can never exist — those articles are not for users and
will not be present in a product release at all; "no browsers, and there will not be any"; the
Python editor does it right: search over title, description and value; contextual mini-help is a
good thing and is needed, with English as the base language and an English fallback acceptable
for now, everything to be translated in the ideal.
State: confirmed requirement (not yet implemented)
Change:
- `docs/` documents are developer and integrator documentation: system principles, integration
  guide, runnable examples, and a minimal working example that MUST fit in a few lines.
  They MUST NOT be treated as user-facing help, and a product release is complete without
  them.
- The application MUST NOT contain a browser, viewer, renderer or search over `docs/`
  markdown, and MUST NOT load or package those files into the running app. This prohibition is
  permanent, not a phase: user help travels only the ARB channel (amendment 40).
- User-facing help is exactly three layers: chrome strings and hints on every interactive control
  (amendment 40), and **contextual mini-help** — short localized explanations for each
  screen, section, primary action, and each error class, drawn only from ARB resources.
- Mini-help language scope for the first stage: English is the base; a missing translation
  falls back to English explicitly rather than silently omitting help. Full translation of help
  strings remains a requirement, just not a blocker.
- Search scope is clarified to match the Python editor: search MUST match the node
  `title`, the `description`, the key/path and the stored value text. Matching text of the
  current locale MUST match; matching the descriptor's default language in
  addition SHOULD match; matching all available localized languages MAY be implemented if
  it is not complex. Secret values remain excluded (amendment 15).
Reference: acceptance HLP-01, HLP-02; `ROADMAP.md` D-12 resolved.

## 43. Language tags follow the open standard, parsed leniently, resolved with fallback
Affected: `SPEC.md` "Descriptor grammar", "UI, themes and localization"; qualifies
amendments 40 and 41.
Approval: user instruction 2026-11-13 — follow the standard rules, not Flutter-narrow rules (a general
strategy); match more freely when parsing (`RU`, `ru`, and better to understand
more complex codes), basing on ISO 639; understanding extended tags like `yue` and `zh-Hant` is
very good.
State: confirmed requirement (not yet implemented)
Change:
- Tag grammar follows the open standard (BCP-47 / RFC 5646 syntax over
  ISO 639 language subtags), not any platform's narrower subset. Parsing is lenient
  within the standard grammar and case-normalized per the standard; complex
  registered-style tags (`yue`, `zh-Hant`, `sr-Latn-RS`) MUST be understood. A
  syntactically valid 5–8 letter primary subtag (the `english` case of cross-project item F2)
  is accepted per RFC 5646, closing F2 on our side; the request to upstream to
  adopt the same standard grammar stays in the handoff notes.
- Lookup uses the standard truncation fallback chain (`ru-RU` → `ru`),
  then the descriptor default language, then the literal string
  (amendment 41 precedence).
- Cantonese is tagged `yue` (script variants like `yue-Hant` resolve through truncation);
  `zh-Hant` is a Traditional-Chinese script tag and MUST NOT be used as a stand-in for
  Cantonese. This closes the open language-tag question recorded in amendment 40 (D-10).
Reference: `ROADMAP.md` D-10 resolved; handoff notes item F2; amendments 40, 41.

## 44. Secret values are masked in the UI by default
Affected: `SPEC.md` "Generated Flutter editor" (amendment 15) and "UI, themes and localization"
(amendment 20); extends amendments 5, 9.
Approval: user instruction 2026-11-13 — when the descriptor marks a node `secret: true`, the UI
must show the value masked by default.
State: confirmed requirement (not yet implemented)
Change:
- A field whose node has `secret: true` displays its stored value **masked by
  default** (a fixed number of placeholder characters, not the value length, so the mask
  does not leak length).
- Reveal is an explicit user action, never the default, and MUST respect the
  existing permissions: a principal without `settings_read_secret` MUST NOT be able to
  reveal at all (SEC-01), not merely be prompted to.
- Masking applies to every display surface of that value — the field, the values-as-text
  view, search results, diffs and change previews — and never to the authoritative
  stored source, which keeps the real bytes.
- The mask is presentation only: editing a masked field still edits the real
  value through the normal `edit_secret` path, and the mask MUST NOT change what is saved.

## 45. Export omits secret fields entirely unless `export_secrets` is set
Affected: `SPEC.md` "Save As, Export and Import" (amendment 12); qualifies amendment 12's
"excludes them or replaces them per a confirmed scheme".
Approval: user instruction 2026-11-13 — add an `export_secrets` flag, default `false`; when it
is not `true`, `secret` fields are not exported at all — the field is **absent**, not redacted —
so a later merge-import will not overwrite the user's local secrets. Arrays are replaced by
merge, so a secret inside an array is still overwritten; this limitation is acknowledged,
array-merge is a possible future revision.
State: confirmed requirement (not yet implemented)
Change:
- Export (both the file form and the JSON form) takes a boolean `export_secrets`, **default
  `false`**.
- When `export_secrets` is `false`, a node with `secret: true` and its whole subtree are
  **omitted from the exported document** — the key is absent, not replaced by a placeholder,
  star string or null. This is precisely so that merging the exported file back later
  does not overwrite or erase the user's local secret: under base-or-update merge an absent
  key is not a write to that key.
- When `export_secrets` is `true`, secret values are exported; this still requires the separate
  secret-export permission of amendment 12 and never bypasses a remote source or secret
  read ban.
- Omission can make the exported document incomplete for the descriptor (a `required`
  secret is now absent). The export MUST be labeled a **secret-stripped copy**, and import
  of such a copy MUST NOT treat the absent secret as "delete my secret" — base-or-update
  merge preserves the existing value; explicit whole-document replacement still warns, per
  amendment 12.
- Acknowledged limitation, recorded and not hidden: merge **replaces** arrays wholesale
  (`SPEC.md` amendment 7: no element-wise or by-id array merge), so a secret stored
  **inside an array** is overwritten by an import merge even under this
  rule, because omission cannot express "keep my array item". Making arrays
  merge (element-wise or by an id field) is a candidate future revision the user flagged
  for reconsideration — see `ROADMAP.md` deferred directions. It is **not** part of this
  requirement, and this limitation MUST be surfaced in the export UI
  warning text rather than left implicit.
Reference: acceptance IDs SEC-01, IO-02; new requested IDs **SEC-03** (secret masking) and
**IO-07** (secret-omission export round-trip preserves the local secret).

## 46. Stable translation key for localized descriptor text
Affected: `SPEC.md` "Descriptor grammar" (amendment 5) and `SPEC_.md` 41 (two text forms);
qualifies amendment 41's resolution order.
Approval: user instruction 2026-11-13 — use a translation key (`description_key`, or just
`key` inside the localized-text object, which is self-evident from context); compatibility is
preserved: a plain string (not an object) means exactly a text string in the descriptor default
language (English default), and a translation MAY be attached to it, but that is not the
recommended path — the key is.
State: confirmed requirement (not yet implemented)
Change:
- The localized-text wrapper (amendment 41) recognizes one additional optional member `key`:
  a non-empty string identifying this text for translation lookup. The recognized member set
  becomes `{ default, text, key }`; any other member stays an error (amendment 41 R9).
- `key` identifies the **text**, not the node: two nodes MAY share one `key` deliberately (one
  glossary entry, many fields), and moving a node in the tree MUST NOT orphan its
  translations because the key does not embed the path.
- Resolution order for user-facing descriptor text becomes: (1) if `key` is present, the host
  translator's entry for `key` in the active locale; (2) the object's entry for the active locale
  (amendment 43 tag matching and fallback); (3) if `key` is present, the translator's entry for
  `key` in the descriptor default language; (4) the default-language entry (amendment 41
  R3); (5) the plain string itself, unchanged (amendment 41 R2). A value produced at one step is
  never fed to a later step.
- Plain strings keep working exactly as before: a plain string IS the default-language text
  (English when the descriptor declares no default) and a host translator MAY attach to that
  literal text — supported for compatibility, **not recommended**; new descriptors SHOULD
  carry `key`, and every descriptor this product generates or scaffolds
  includes it.
- The one residual weakness of the literal-text path is named rather than
  hidden: editing a plain string orphans translations attached to the old text. That is why
  `key` is the recommended path, not why the literal path is removed.
- Legacy export (the copy for consumers that cannot read the Flutter extension, amendment 5) drops
  `key` like other extension metadata; the exported default-language text remains a valid
  plain-string `description`.
- Compatibility window (the F1 pattern again): the current Python validator rejects `key`
  inside the wrapper as an unknown member. Requested from the Python team as handoff item
  **F3**; the user decided on 2026-11-13 that on grammar questions of this kind
  Python follows the open standard adopted here, so the extension is expected to
  converge on both sides.
Reference: acceptance DSC-02, DSC-03, LOC-04; amendments 5, 41, 43; handoff notes F2/F3.

## 47. Declarative visual style: token file plus optional settings-driven overrides
Affected: `SPEC.md` "UI, themes and localization" (amendments 16, 20) and
"Generated Flutter editor" (amendment 15); extends amendments 17, 40, 44.
Approval: user instruction 2026-11-16 — the running UI has no visual design; separate
styles must be configurable in separate files so integrating `aiset_flutter`
into a site or app can quickly bring it to the project's look; and key colors and
font sizes can be set through configuration; add a section with these keys
to the test configuration.
State: implemented (2026-11-19; token layer + parser S4a, AA default palette S4c,
example style-file + settings-theme round trip S4d; visually verified in the T-92 UI QA —
host `#7A3FA0` accent paints the editor under both light and dark). Verification:
`packages/aiset_flutter/test/` (style/theme), `examples/basic_editor/test/`
(round trip), `qa_evidence/t92_*`.
Change:
- **Two style inputs, one resolved theme.** A host can drive
  the editor's appearance without writing code, from two places that
  resolve into the SAME `AisetTheme` token object:
  1. **A style token document** (JSON5/JSON, host- or
     app-supplied), and
  2. **Optional user settings** that may carry the same keys (the
     example demonstrates this; a real host may expose
     or omit it).
  When both are present, the resolution order is documented and deterministic
  (the host declares precedence at construction).
- **The token vocabulary** is a flat, versioned key set covering at
  minimum: background/page color, text color, secondary (dim)
  text, accent/primary color, selection/highlight, error color, border
  color; base font size and a per-role scale (title,
  label, caption, field, control, section header); spacing (indent, edge, inset,
  gutter, chip gap); control radius; and density (compact/comfortable/
  expanded). The names are stable identifiers, not display text.
- **Parsing is lenient at the edges and honest in failure.** Unknown keys are
  ignored; a malformed value falls back to its default and the whole style
  still applies (never rejects the whole document); a total parse failure yields the
  built-in default theme, and the fallback is reported through the
  library diagnostics/log channel, not silently.
- **Host integration stays code-light.** `AisetTheme.fromTokens(Map)` builds a
  theme from the parsed map; `AisetSettingsApp(theme: ...)` and `AisetSettingsPage`
  accept it. A host wanting to match its site loads its own style file,
  passes the map, and the editor adopts the look — no forked
  widget, no copied renderer (consistent with amendment 16's customization
  levels; this is the **Theme** level, made declarative).
- **The default style must actually look designed.** The current fallback is
  functionally correct but visually bare; the default token set must give a clear,
  accessible hierarchy (contrast ratios meet WCAG AA for text,
  obvious interactive affordances, sensible spacing). "No design" is not an
  acceptable default.
- **Settings-driven style is a demonstration, not a mandate.** The
  example config gains a `theme` section (primary color, text color, base font
  size, density) so the round trip settings→theme→editor is visible and testable.
  A host may disable reading style from settings entirely.
- Secret masking (amendment 44) and the search rules (amendment 42) are unaffected:
  a style token NEVER carries or reveals a secret value; masks stay
  fixed-length.
Reference: acceptance HUI-* theme rows; `docs/integration.md` (developer
documentation, amendment 39) will document the token file format;
`ROADMAP.md`.

## 48. Flutter-typical theming; the host's design; the demo app's look
Affected: `SPEC.md` "UI, themes and localization" (amendments 16, 20); redirects part of
amendment 47: `AisetTheme` tokens MUST project into standard Material properties.
Approval: user instruction 2026-11-16, answers to the open questions from the fix-map
investigation: (1) add a dedicated subsection about the demo
application's design; the theme MUST be settable in a way convenient for host-app
developers and typical for Flutter; the design of standard elements MUST come from
the host application (in our case the example app IS the host); take the most basic
design from a Flutter demo app, but it must look good; a day/night switch — on
Android/iPhone follow the system, on Web toggle by a button; some theme parameters
(base design colors) must be added to the configuration as changeable parameters; the
resulting application must look like a decent application. (2) For the demo
example (not `aiset_flutter` itself) introduce as many fields as needed — a dozen is
fine — to show and test these mechanisms. (3) On the remaining choices: "do as you think
right".
State: implemented (2026-11-19; T-90 explicit themed text + non-merge
DefaultTextStyle, T-91a–c `toColorScheme`/`toTextTheme`/`toThemeData`
projection + widget resolver reading `Theme.of(context).colorScheme` with
`AisetTheme` fallback, defaultDark AA token set, host-propagation painted tests;
T-91d demo-as-full-host — Material 3 shell + AppBar, `appearance` settings section,
day/night toggle (system default non-Web, explicit Web cycle) persisted via the
real Apply round trip, a-dozen+ rich demo config, path_provider Android runtime
dir example-only). Visually verified in the T-92 QA on web (light/dark) and Android
(light/dark) — `qa_evidence/t92_*`, `packages/aiset_flutter/test/theme_*`.

Change:
### 48.1 The theme is set the Flutter-typical way
- The standard elements of the editor (text, fields, chips, buttons, panels) MUST take
  their appearance from the standard Flutter mechanism — the ambient `ThemeData`
  (`Theme.of(context).colorScheme` / `.textTheme`) — and not from a private token
  layer that only some elements read. The root defect behind the red/monospace
  screenshots is ruled out structurally, not case by case: text inside the editor
  that sets no explicit style MUST still resolve to readable standard text.
- `AisetTheme` remains for what it genuinely adds over Material 3: semantic roles
  Material does not have (secret mask, validation states, tree indentation, density,
  reveal highlight) plus the declarative token vocabulary of amendment 47.
- New obligation: `AisetTheme` MUST project its common tokens into a standard
  `ColorScheme` and `TextTheme` (Material 3 seed-colors pattern). The theme the
  shell installs MUST be a normal Material theme; a host that passes its own
  `ThemeData` gets its design used by standard elements (the host's design
  is the source of truth; the editor conforms to it, amendment 16's Theme
  level, no forked renderers).
### 48.2 Day/night switch with platform-appropriate rules
- Light and dark variants exist; following the platform brightness is the
  default on Android/iOS/desktop (`themeMode: system`).
- On Web, where there is no system theme, the application MUST offer an
  explicit switch (an icon in the editor header or the host app bar). The switch
  state is a user choice and MUST be stored in the settings document (an `appearance`
  section with fields such as `mode: system|light|dark`, plus the amendment-47 color/
  density/size keys) — completing the round trip: switch → settings → theme → repaint,
  persistent across restarts via the existing storage.
### 48.3 The demo example is a full host application
- `examples/basic_editor` is a decent-looking app, not a connection stub: base Material 3
  design (seed color scheme, app bar, sensible spacing, readable typography), it IS the
  host: it supplies its own `ThemeData` + brightness and reads the
  `appearance`/`theme` settings section.
- The demo is encouraged to carry as many settings fields as needed to exercise the
  mechanisms (a dozen and more): all type families (int/string/bool/enum/array/object),
  placeholders `${VAR}`, secrets (masked, amendment 44), read-only/const, union types,
  nested groups, and the design fields (base color, text color, font size, density,
  day/night mode) — so the demo doubles as a live check of amendment 24a ahead of `showcase`.
- The library keeps neutral, correct defaults; the visual richness of the interface
  is the host's responsibility — except for what amendment 47 already demands: the
  default look is tidy and accessible (WCAG AA), never "bare" and never red monospace.
- Android runtime directory (finding ANDROID-RUNTIME-CAVEAT): the demo fixes its
  default to a real writable platform path (`path_provider` is allowed in the example; the
  ban applies to the library); the README documents the rule and
  `--dart-define=AISET_RUNTIME_DIR` as a manual override.
Reference: acceptance IDs HUI-02 (no implicit inherited styles — this time
about the framework error style), UI-01, STO-04; amendments 16, 20, 44, 47;
`proposal_stage3_editor_vertical_slice.md` slice track S4g; `ROADMAP.md`.

## Recording rules

- One `##` section per amendment, in the format defined in `AGENTS.md`: `Affected`, `Approval`, `State`,
  `Change`, `Reference`.
- Numbering continues the baseline sequence, so the first entry recorded here is **amendment 37**.
- Record only implemented approved changes, or product requirements that the user explicitly confirmed.
  Development plans and idea backlogs belong to `ROADMAP.md` and `proposal_*.md`, not here.
- `Approval` must cite the user's instruction or the accepted proposal, not an agent's reasoning.
- When an amendment changes behavior described in an existing `spec_<name>.md`, that specification is
  updated with it.
- Implementation alone does not establish approval, and unimplemented behavior recorded
  here is a confirmed requirement, never a claim that it ships.
