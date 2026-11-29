# showcase

A runnable settings editor whose host wires the library's import/export
seams for real: Import from a file, Export to a file or browser download,
plus the Doctor, the Last-known-good query, and the live change-event
subscription.

This example is the stage-4 operational surface (`SPEC.md` amendment 27;
acceptance **APP-01**). Unlike `basic_editor`'s zero-override quick start, showcase wires the
**real** host seams the library exposes:

- a **file reader** for Import (`AisetImportSourceReader` + `AisetImportSourceResult`)
  and a **file / web download sink** for Export (`AisetExportSink` + `AisetExportRequest`
  + `AisetSinkOutcome`);
- the **Doctor** panel, the **Last-known-good** panel, the **subscription** live-update path
  (amendment 8 / REV-01), and the honest **APP-01** pair — a stored commit whose application step failed
  reports BOTH `stored:true` and `apply_failed` (the demo wires a throwing `onApplication`
  callback so the failure is real, never faked).

## Runtime location

Same resolution as `basic_editor` (T-91d2d, `SPEC_.md` amendment 48.3):
1. `--dart-define=AISET_RUNTIME_DIR=/abs/path` (explicit host override), or
2. `aiset_runtime/` under the app's own documents directory (`path_provider`), or
3. `aiset_runtime/` under the process working directory (test / CLI fallback).

On Android the second tier is what makes a no-`--dart-define` build
runnable (`/` is not writable for an unprivileged app).

## Resetting state

Delete the resolved `aiset_runtime/` directory (path printed on the
example's startup log line: `showcase: runtime directory [<tier>] -> <path>`).
On Android the app files tree is the default; `adb shell pm clear
hk.emertech.showcase` is the safe reset.

## Build and run

- Android: `flutter run -d android` (or the emulator on
  the CI); `flutter build apk` produces `build/app/outputs/flutter-apk/app-release.apk`.
- Web: `flutter run -d web-server --web-hostname 0.0.0.0 --web-port "$PORT"`;
  `flutter build web` produces `build/web/`.

On the Web target `aiset_storage_web` (`web_local_storage`) declares
`load_lkg: false`, so the LKG panel honestly reports "unavailable"
(`SPEC.md` amendment 11 capability-honesty rule). On native the
`aiset_storage_io` `.back` backup chain is real and LKG recovers.

## Freshness of an exported copy

`exportDocument` reads the SAVED version through the running
`AisetService`. When ONE service instance is shared
across multiple editors or controllers (the multi-window
pattern the live subscription in this example supports),
a commit in one editor is visible to the
other's next export immediately.

When TWO INDEPENDENT `AisetService` instances write to the same underlying
storage (the cross-process/remote scenario), the service's own
cache is per-instance: `exportDocument` on service M exports
whatever M last loaded, which may be older than what service T just
wrote. Write paths refuse stale commits through the
amendment-8 CAS; read surfaces (export, load, get, doctor's
report) answer from the current instance's cached state, and the
toolbar's Reload — routed through `AisetService.reread` — is the only
forced fresh read.

For V1.0.0 this is a **documented freshness limitation of the multi-service
shape**, not a code change: the example supports one service
per storage and multiple editors/controllers sharing it.

## Tests

`flutter test` runs the example's own smoke suite (bootstrap over
`AisetMemoryStorage`, Import / Export round-trips through the file seams in
`test/`, Doctor repair, LKG outcomes, and the APP-01
live pair over the subscription). Tracked fixtures under `assets/`
are never written.

## Not this example

- No AI surface (stage 6, post-V1.0.0).
- No remote Python backend (stage 7).
- No `aiui` host integration (`SPEC.md` amendment 35).
- No Material widgets from the library itself — `AisetEditor` ships its own chrome,
  and this example embeds it under a plain `MaterialApp` (the amendment-16
  host pattern, the same `AisetSettingsApp` uses internally).
