# basic_editor

The **zero-override quick start** for `aiset_flutter`: a runnable
settings editor where the host writes only the *connection* —
bootstrap parameters, seed assets, storage selection — and **no UI
code at all**. This is the path `SPEC.md` amendments 16 and 24a call the
primary quick start, not a reduced demo mode (acceptance LIB-01,
LIB-02, STO-04, DEM-01).

## What it demonstrates

- **LIB-01 — connection via packages only.** The app
  depends on `aiset_core`, `aiset_flutter`, `aiset_storage_io` and
  `aiset_storage_web` and imports only their public APIs. Nothing is
  copied from `packages/`.
- **The minimal connection.** `lib/settings_connection.dart` is the
  whole integration: read the two seed assets, open the platform's
  `local` storage through one conditional seam, run
  `AisetBootstrap` once. `lib/main.dart` then builds
  `AisetEditorController.fromBootstrap(session)` and renders
  `AisetSettingsApp(controller: controller)` — the library's opt-in
  standalone shell. No theme override, no custom builder, no
  presentation code.
- **STO-04 — real persistence, per platform.** On a native
  target the document lives in a native file through the
  `local`/native-file adapter of `aiset_storage_io` (cross-process
  CAS, `.back` backup chain, last-known-good). In a browser it lives
  in **localStorage** through the `local`/`web_local_storage`
  adapter of `aiset_storage_web` (see *Web* below). The backend
  guarantees the chosen adapter declares are printed to the dev
  console at startup; edit a value, press Apply, restart the app (or
  reload the page) — the value is still there.
- **The basic types, in one small config.** `assets/settings.json5`
  + `assets/settings_descriptor.json5` cover int, bool, enum, string
  array, a nested object, a `${AISET_DEMO_VAR}` placeholder
  (resolved through the host-injected resolver layer), one secret, one
  read-only and one const value — so the editor's indicator
  states all render.
- **DEM-01 — the seed is a seed.** The tracked assets are
  copied into the runtime document **only when that document is
  confirmed absent** (the bootstrap's `createIfAbsent` over the
  storage port — on the Web, `localStorage` answering
  `null` for the key; a *failed* read is a reported error,
  never an absence, so a blocked storage never gets a
  seed written over it). A running example never modifies
  `assets/settings.json5` or the descriptor: the library reads those
  bytes only through `rootBundle`, and every write goes to the
  runtime document through the storage adapter. Deleting the runtime
  directory (or clearing the browser's site data) brings the
  seed back on the next start.

## Run it

Native platforms (desktop/mobile):

```bash
cd examples/basic_editor
flutter run -d <device> \
  --dart-define=AISET_RUNTIME_DIR=/tmp/aiset-basic-editor \
  --dart-define=AISET_DEMO_VAR=hello-from-define
```

Both defines are optional:

| Define | Default | Meaning |
| --- | --- | --- |
| `AISET_RUNTIME_DIR` | `aiset_runtime/` under the current working directory | Where the runtime settings file lives. An absolute path is strongly recommended — that is the whole point of persistence — and the directory may not exist yet: the adapter creates it on the first write. |
| `AISET_DEMO_VAR` | unset; the placeholder's inline fallback resolves to `anonymous` | The value the resolver injects for the `${AISET_DEMO_VAR:-anonymous}` placeholder in the seed. Watch the stored source keep the `${...}` token verbatim while the editor's effective view shows your value. |

The document id is `basic_editor.settings` (the user-facing
identifier the pipeline addresses; the physical `settings.json5`
name inside the runtime directory is the adapter's business).

### Web

```bash
cd examples/basic_editor
flutter build web            # or: flutter run -d chrome
```

The browser build is a **real editor backed by localStorage**
(`SPEC.md` amendment 10's `web_local_storage` mode, the mandatory
Web storage option): the same connection code, the same seed assets,
the same library shell — only the adapter differs,
chosen by one conditional export (`lib/runtime_source.dart`:
`dart:io` → the native file, `dart:js_interop` → localStorage).

What that means for the stored document:

- **Per-origin, per-browser-profile.** The settings live under
  one localStorage key of the serving origin
  (`aiset/basic-editor/basic_editor.settings`), in the
  browser profile that served the page. They survive reloads and
  browser restarts.
- **Clearing browser data clears the settings.** That is not
  impossible data loss — the next load re-seeds from the tracked
  assets. The export path (amendment 12) is the backup route,
  exactly as for a file the user can delete.
- **Single browsing context per document.** The adapter honestly
  declares `conditionalWrite: false`: the HTML storage spec tells
  authors to assume there is **no locking between two tabs of
  the same origin**, so opening the same document in two tabs
  can lose one tab's write. This example therefore
  runs the documented **single-writer mode** of amendment 10:
  the host registers the document with `allowSingleWriterStorage:
  true`, and the limitation rides in the adapter's capabilities
  note that the app prints at startup instead of being
  hidden. For a multi-tab Web document, `web_indexed_db`
  (`aiset_storage_web`'s other adapter) is the backend with a real
  per-origin transaction.
- `AISET_RUNTIME_DIR` means nothing on the Web — there is no file.
  `AISET_DEMO_VAR` is a compile-time define on every platform
  and works in a browser build too.

## Reset the state

Native: delete the runtime directory (or just the file inside it):

```bash
rm -rf /tmp/aiset-basic-editor   # or: rm -rf ./aiset_runtime
```

Web: clear the site data for the page (DevTools → Application →
Local Storage → remove the `aiset/...` key), or run the app in a
throwaway profile.

The next start re-seeds from `assets/settings.json5` because the
runtime document is confirmed absent. Editing the seed asset changes what
a *first* run starts with — it never changes an
existing runtime document (that is DEM-01, in one sentence).

## Platform coverage (honest)

- **VM / desktop / mobile** — native-file adapter
  (`aiset_storage_io`): full guarantees, backup chain, cross-process
  CAS. `AISET_RUNTIME_DIR` steers the location on desktop.
- **Browser** — `web_local_storage` adapter
  (`aiset_storage_web`): persistent per profile, source-preserving,
  single-writer mode as described above (no backup chain —
  that is what the printed capabilities say).
- **Any other target** — a build
  with neither `dart:io` nor `dart:js_interop` gets the declining
  stub: the app compiles and shows an honest information screen
  instead of faking persistence (`SPEC.md` 24a: examples run
  standalone on SUPPORTED platforms).
