# basic_editor

The quick-start example of `aiset_flutter`: a runnable settings editor whose host writes only
the *connection* — bootstrap parameters, seed assets, storage selection — and **no editor UI
code at all** (acceptance LIB-01, LIB-02, STO-04, DEM-01). It has also grown into the
demonstration of `SPEC_.md` amendment 48: the example IS a full host application — its own
`MaterialApp`/`Scaffold`/`AppBar`, its own resolved light and dark themes, a persisted
day/night toggle — with the library's `AisetSettingsPage` embedded under it (`SPEC_.md` 48.3).

## Two integration flavors, side by side

The minimal path is the library's opt-in standalone shell — the one place in the package that
creates a `MaterialApp` (`packages/aiset_flutter/lib/src/shells/aiset_settings_app.dart`):

```dart
final controller = AisetEditorController.fromBootstrap(session);
runApp(AisetSettingsApp(controller: controller));
```

This example instead demonstrates the full-host path (condensed from `lib/main.dart`):

```dart
final controller = AisetEditorController.fromBootstrap(session); // the host owns it
return MaterialApp(
  theme: _theme.toThemeData(),         // resolved LIGHT variant
  darkTheme: _darkTheme.toThemeData(), // resolved DARK variant
  themeMode: themeModeForMode(_mode),  // from /appearance/mode
  home: Scaffold(
    appBar: AppBar(actions: <Widget>[_appearanceToggle()]),
    body: AisetSettingsPage(controller: controller),
  ),
);
```

The example no longer uses `AisetSettingsApp`; the one-liner stays a valid alternative. The whole
connection is `lib/settings_connection.dart` (read the seed assets, open the platform's `local`
storage through one conditional seam, run `AisetBootstrap` once); `lib/main.dart` is the host
shell, `lib/style.dart`/`lib/appearance.dart` the style and day/night glue, and the
`lib/runtime_source*.dart` files the platform seam.

## Visual style (amendments 47 and 48)

Two inputs resolve into one token set through the library's declarative style layer
(`AisetStyleTokens`, `aisetThemeFromTokens`, `AisetTheme`):

1. **The host's style file**, `assets/style.json5` — tracked, never written at runtime, read once
   at startup (`readStyleDocument()` in `lib/style.dart`). Its keys are the token vocabulary: colors
   (`accentColor`, `textColor`, `secondaryTextColor`, `backgroundColor`, `highlightColor`,
   `errorColor`, `borderColor`), font sizes (`fontSize` plus per-role overrides), spacing
   (`indent`, `edge`, `inset`, `gutter`, `chipGap`), `radius`, `density` (`compact` |
   `comfortable` | `expanded`). Colors use the `#RRGGBB` / `#AARRGGBB` grammar.
2. **The user's settings**, the `theme` section of the settings document (the descriptor group
   titled *Appearance*): this demo exposes `accentColor`, `textColor`, `fontSize`, `density`.

**Precedence, per token: library defaults < style file < settings section** — decided by the
host in `resolveStyle()` (`lib/style.dart`). The shipped pair makes it visible: the file supplies
the page, text, error and border colors and the radius, the stored settings override
`accentColor`, `fontSize` and `density`. The `theme` children deliberately declare **no descriptor
`default`**: a materialized default would enter the effective tree and outrank the file for a key
nobody ever touched.

**The theme is installed the Flutter-typical way (amendment 48.1):** each resolved variant becomes a
standard Material 3 `ThemeData` through `AisetTheme.toThemeData()`, whose `colorScheme`
and `textTheme` *are* the token projection, and the editor's rows paint from
`Theme.of(context).colorScheme` (`packages/aiset_flutter/lib/src/widgets/theme_resolve.dart`). The
host's own app bar, scaffold and buttons therefore take the same look as the generated tree, and a
host that brings its own `ThemeData` keeps it.

**Live restyle:** a successful Apply re-derives both theme variants from the controller's current
snapshot, so editing `theme/accentColor` and pressing Apply restyles the running app without a
restart (pinned in `test/style_integration_test.dart`).

**The dark-variant rule (design decision D5):** a COLOR token from the file or the settings applies
to the **light** variant only; brightness-neutral tokens (font sizes, `density`, spacing, `radius`)
apply to **both**, over the library's shipped `AisetTheme.defaultDark` palette — a light-tuned
accent stored in settings can never contaminate the dark scheme (`withoutColorTokens`).

Parsing is lenient and reported: unknown keys are ignored, a malformed value falls back to the
layer beneath it, an unreadable style document leaves the defaults standing — each reason
printed once to the dev console as a `basic_editor: style: …` line.

## Day/night switch (amendment 48.2)

The state is one settings value, `/appearance/mode`, an enum `system | light | dark` (descriptor
group *Day/Night*, seed `system`, declared `default: "system"`). The value maps onto
`MaterialApp`'s `themeMode` through `themeModeForMode()` (`lib/appearance.dart`); an absent or
out-of-enum stored value degrades to `system` rather than crashing the shell.

`system` means "the user has not chosen; the platform decides", and the example does not
special-case a platform: `lib/main.dart` contains no `kIsWeb` or `Platform` check, so the same
three-value round trip runs everywhere. On Android, iOS and desktop `themeMode: system` follows the
OS brightness setting — the amendment's default rule there. On Web the signal is weaker: the engine
reports the browser's `prefers-color-scheme` preference where the browser has one and light
where it does not, which is why amendment 48.2 asks for an explicit switch there instead. The
app-bar icon button IS that switch: it is visible on every platform, its icon names the current
mode, and it cycles system → light → dark → system, so a Web user reaches a
forced light or dark look in one or two taps.

The toggle is not cosmetic state: each tap writes the new mode through a real
`AisetService.applyOperations` round trip — the same pipeline as an editor Apply, with a fresh
revision pair from the current snapshot (`_cycleAppearanceMode` in `lib/main.dart`) — then
reloads, so the UI shows the stored truth. A concurrent external commit therefore answers
`REVISION_CONFLICT`: the app re-reads the authoritative state instead of overwriting, and the
next tap cycles from the fresh value. Restart the app and it opens on the persisted mode.

The same section is editable in the tree like any other setting: change
`appearance/mode` or a `theme/*` value and press Apply, and the shell repaints from the
stored document.

## Run it

Web:

```bash
cd examples/basic_editor
flutter run -d web-server --web-hostname 0.0.0.0 --web-port <port>
# or, on a machine with Chrome: flutter run -d chrome
```

`0.0.0.0` answers on every interface, which is what a container or a remote browser needs; a
machine-local run can keep the default bind.

Android needs no flags — the writable default explained below covers it:

```bash
cd examples/basic_editor
flutter run                 # a connected device or emulator
flutter build apk --debug   # an APK that runs as built
```

A fresh clone carries the example's `lib/`, `test/`, `assets/` and `web/` but no generated
platform project folder. If the checkout has no `android/`, create it once on the machine that
builds for Android (`flutter create --platforms=android .` — note that it can also rewrite
`pubspec.lock`, so review that diff). A desktop build compiles the same native
seam and needs no define there either.

### Where the runtime document lives

The native seam (`lib/runtime_source_io.dart`) resolves its runtime directory in three tiers, and
prints the winner plus the tier that answered to the dev console
(`basic_editor: runtime directory [tier] -> …`):

1. `--dart-define=AISET_RUNTIME_DIR=/absolute/path` — the explicit host override, which wins over
   the platform default. Optional; a build with no define is a normal build.
2. `aiset_runtime` under **this app's own documents directory**, asked from `path_provider` —
   the writable default on Android, iOS and the desktops (the platforms the plugin registers a
   native implementation for). This closed finding T-88: an Android build now runs with no
   `--dart-define`. `path_provider` is a dependency of THIS example only and the library
   packages ban it outright, so nothing under `packages/` gains a plugin.
3. `aiset_runtime` under the process working directory — the last resort for a target where
   the plugin answers nothing, which is what a `flutter test` run on the VM sees. On
   Android the working directory is `/`, which an unprivileged app cannot write: that is exactly the
   case tier 2 exists to catch.

The three printed tier names are `dart-define AISET_RUNTIME_DIR`,
`path_provider documents directory` and `working directory fallback`. An empty define value counts
as no define, and a failing plugin call never breaks the demo; both rules are pinned in
`test/runtime_source_resolution_test.dart`.

The directory may not exist yet — the adapter creates it on the first committed write. The other
define is optional everywhere:

- `AISET_DEMO_VAR` — default unset; the placeholder's inline fallback resolves to `anonymous`.
  The value injected for the `${AISET_DEMO_VAR:-anonymous}` placeholder in the seed: the stored
  source keeps the `${…}` token verbatim while the editor's effective view shows your value. An
  empty define value counts as unset, so the inline fallback answers.

The document id is `basic_editor.settings`; the file name inside the runtime directory
(`settings.json5`) is the example seam's own choice, not something the bootstrap dictates.

### Resetting state

Mobile and desktop: the runtime document is plain app files, so clearing the app's data or
uninstalling the app resets it. Without a reinstall, delete the directory the startup line
`runtime location:` names — the tier that answered decides which that is, so the
`rm -rf` of the tier-3 working-directory case (`rm -rf ./aiset_runtime`) only applies
where the plugin answered nothing or a define pointed elsewhere. Web: clear the page's site data
(DevTools → Application → Local Storage → remove the
`aiset/basic-editor/basic_editor.settings` key), or use a throwaway profile.

The next start re-seeds because the runtime document is then confirmed absent. Editing a seed asset
changes what a *first* run starts with — never an existing runtime document (DEM-01). The tracked
assets (`assets/settings.json5`, `assets/settings_descriptor.json5`, `assets/style.json5`) are
read-only for the running app: every write goes to the runtime document through the adapter.

## What the demo config exercises

The seed + descriptor pair is an "every type and case" gallery (amendment 48.3):

| Feature | Where |
| --- | --- |
| int with range | `player.volume` (seed `3`, default `5`, min 0 / max 10) |
| bool | `player.muted` — stored `false`, one of the six leaf states |
| enum | `player.speed` (`slow`/`normal`/`fast`) |
| array of string, with add/remove | `player.subtitle_languages` (`["en", "de"]`): a container row, so the editor offers the append (`/list/-`) and each item a remove |
| number with range | `advanced.prefs.ui.zoom` (min 0.5 / max 3) |
| `${VAR}` placeholder | `profile.name`: `${AISET_DEMO_VAR:-anonymous}`, `env: { allowed: true }` |
| `const` value | `profile.buildChannel` (`const: "beta"`): the pipeline refuses a different value; the row carries a `const` chip and opens no editor |
| `read_only` | `profile.installDirectory`: same treatment through the `read-only` chip |
| secret | `api.token` (`secret: true`): masked row, explicit reveal in the UI (amendment 44) |
| declared default | `api.endpoint` is not stored, so its effective value is the default |
| union (`children_options`) | `advanced.layout`: string preset or `{ columns, theme }` |
| open dynamic object (`key_pattern`) | `advanced.limits`: keys are the user's, values governed |
| closed dynamic object (`key_enum`) | `advanced.presets`: `morning`/`evening` only |
| `required` | `advanced.displayName`: the pipeline refuses to remove it |
| `nullable` + explicit null | `advanced.notes`: the seed stores `null`, its own leaf state |
| nested groups | `advanced.prefs.ui` (`zoom` number, `lastTab` string) — a group inside a group, so the tree's indent and expand affordance have something to fold |
| style section | `theme/*` (see *Visual style*) |
| day/night section | `appearance.mode` (see *Day/night switch*) |

The three governance shapes: `advanced.layout` is a **union** (`children_options`) — either a
`classic`/`modern` string or the structured object (the seed stores the object form);
`advanced.limits` is an **open dynamic object** — keys are the user's, matched against
`key_pattern`, values governed by `additional_children`, and an off-pattern key is refused when
the batch is applied; `advanced.presets` is the **closed** variant — `key_enum` fixes the
vocabulary (and requires `additional_children`), so unstored legal names — `evening` —
enumerate as absent rows and an unlisted key is refused.

The **six leaf states** of `SPEC.md` amendment 2 are one pointer each, rendered distinctly:
absent — `advanced.telemetryId` (declared, stored nowhere; its row appears only in the
absent-keys view); explicit null — `advanced.notes`; false — `player.muted`; 0 —
`advanced.retries`; `""` — `advanced.workspace`; default-applied — `advanced.prefs.ui.lastTab`
(declared with `default: "home"`, not stored, so the effective value is the default while the
stored tree holds nothing).

## Storage backends (STO-04)

Native (desktop/mobile) uses the `aiset_storage_io` native-file adapter; the browser uses the
`aiset_storage_web` `web_local_storage` adapter; the choice is the one conditional export in
`lib/runtime_source.dart`. The app prints the chosen adapter's declared capabilities and the
runtime location to the dev console at startup (`_logConnection` in `lib/main.dart`) —
that printout is the authoritative guarantee list.

The native adapter (`packages/aiset_storage_io/lib/src/native_file_storage.dart`): CAS under a
cross-process **sidecar lock**; **fsync of the candidate before the atomic rename** (plus
best-effort parent-directory sync where the platform supports it); a `.back` **backup chain,
default depth 5**; **last-known-good load** from the chain; verbatim source preservation. It
honestly declares `crossContextConcurrency: false` (isolates of one process share one adapter per
document) and `changeNotifications: false` (external edits are adopted by re-read).

The localStorage adapter persists per browser profile under the key
`aiset/basic-editor/basic_editor.settings`, stores the source verbatim, and has no backup chain.
It declares `conditionalWrite: false` — the HTML spec tells authors to assume no locking between
same-origin tabs — so the example registers the document in the pipeline's explicitly limited
**single-writer mode** (`allowSingleWriterStorage: true`): one browsing context per document, the
limitation stated in the printed capabilities note rather than hidden. For a multi-tab Web
document the transaction-backed option is `web_indexed_db`.

A build for a target with neither `dart:io` nor `dart:js_interop` gets the declining stub: the app
compiles and shows an honest information screen instead of faking persistence (`SPEC.md` 24a).

## Tests

```bash
cd examples/basic_editor
flutter analyze
flutter test
```

The tests read the very `assets/` files the app boots, so the demo config is gated there:
descriptor validity, distinct rendering of the six leaf states, the style precedence and D5 rules,
the day/night toggle's real write round trip — including the conflict path — and the
three-tier runtime-directory resolution order of *Run it*, all on the VM.

## Not shown here

- Remote HTTP backends (`aiset_service`, `document_api`): see `packages/aiset_remote`.
- The host-bridge storage mode (`host_api`): see `packages/aiset_storage_host`.
- The IndexedDB Web adapter: `AisetWebIndexedDbStorage` in `packages/aiset_storage_web`.
- Import and Export: the library renders both commands §D0-disabled until a host
  wires an `AisetImportSourceReader` / `AisetExportSink`; this quick-start example deliberately
  wires neither, so both stay disabled here. `examples/showcase` is the
  example that wires them for real. (The raw-source editor, the Doctor and
  the Last-known-good panel ARE available here — they need no host seam.)
- Visual hover/long-press tooltips and chrome localization beyond English: the hint strings
  already exist and are published to the accessibility tree, the tooltip presentation and the
  other languages are stage 5 work.
- The AI assistant panel: planned for stage 6.
