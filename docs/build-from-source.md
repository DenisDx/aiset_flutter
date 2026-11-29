# Building from source

How to clone this repository and build, run and test it on your machine, with
examples. Prerequisites are listed separately, first.

The user-facing entry point of the project is the root
[`README.md`](../README.md); embedding the library in your own app is
[`integration.md`](integration.md). This document is about building **this
repository**.

## 1. Prerequisites

### Toolchain (required)

- **Flutter 3.47 or newer, with Dart 3.13 or newer on the `PATH`.**
  This project's own packages declare `sdk: ^3.13.0` and, for the Flutter
  layer, `flutter: ">=3.47.0"`; the development environment where every
  gate was run used Flutter 3.47.9 stable / Dart 3.13.7. Check with
  `flutter --version`.
- **A working pub cache or network access to pub.dev** for the first
  `flutter pub get` / `dart pub get` in each package. The only external pub
  dependency in the whole tree is `package:web` (the browser bindings of
  `aiset_storage_web`); `flutter_localizations` and `intl` resolve from the
  Flutter SDK itself, and the test-only dependencies are `test` and
  `lints`.

### To run the examples (optional)

- **A browser** for a web build. `flutter run -d web-server` needs no
  locally installed browser at all — it serves the compiled app and you open
  the URL yourself (on another machine, if you want). A locally
  installed Chrome additionally enables `flutter run -d chrome`.
- **The Android SDK (36), JDK 21 and a device or emulator** for
  the Android build. The emulator starts with e.g.
  `emulator -avd <avd-name> -no-window -no-audio -gpu swiftshader_indirect`;
  wait for `adb shell getprop sys.boot_completed` to answer `1` before
  installing.
- Other platforms (iOS, macOS, Windows, Linux desktop) build from the
  same sources and the same public API, but this project's
  verified claims cover **Web and Android only**; on other platforms treat
  any result as your own measurement.

### To regenerate the compatibility corpus (optional)

- **Python 3.10+ and `pytest`**, plus a checkout of the upstream
  Python `aiset` reference implementation (the public
  repository `https://github.com/DenisDx/aiset`,
  branch `main`). The corpus is **committed repository data**: running
  the tests needs none of this, and no test in the tree invokes Python. You
  only need it to **re-generate** the fixtures against a new
  baseline commit — see `TEST.md` §5 and `fixtures/NOTICE.md`.
  Point the environment variable `AISET_PYTHON_BASELINE` at that checkout
  when you do. Never write a machine-specific path into a tracked
  file (`SPEC.md` amendment 36).

### Not required

- **No agent/IDE tooling.** The agent workflow files, agent memory,
  local operator tools and any `local_*` files are git-ignored on
  purpose: the project builds, tests, runs and documents itself
  with none of them present (`SPEC_.md` amendment 37). A fresh clone
  is complete.
- **No environment configuration** to run the tests or the examples:
  no network services, no `.env` file. The `.env.example` template names the
  optional keys (`AISET_PYTHON_BASELINE` for corpus regeneration; the
  `AISET_AI_*` keys for the later opt-in AI suite), and every consumer
  skips with an explicit reason when they are unset.

## 2. Clone and resolve dependencies

```bash
git clone <this-repository-url>
cd aiset-flutter
```

Each directory under `packages/` and `examples/` is a separate pub package, so
dependencies are resolved per package (path dependencies resolve inside the
repository):

```bash
cd packages/aiset_core &&        dart pub get
cd ../aiset_flutter &&            flutter pub get
cd ../aiset_storage_io &&           dart pub get
cd ../aiset_storage_web &&          dart pub get
cd ../aiset_storage_host &&         dart pub get
cd ../aiset_remote &&              dart pub get
cd ../aiset_functional &&           dart pub get
cd ../../examples/basic_editor &&   flutter pub get
cd ../showcase &&               flutter pub get
```

There is no package at the repository root.

## 3. Run the test suites

`aiset_core`, the adapters, the remote package and the dev-only
`aiset_functional` aggregator are pure Dart and run with `dart test`;
the Flutter layer and the two examples run widget tests with `flutter test`.

```bash
cd packages/aiset_core &&      dart test        # the full core + corpus suite
cd packages/aiset_functional && dart test     # cross-adapter functional suite
cd packages/aiset_storage_io &&  dart test
cd packages/aiset_storage_web && dart test
cd packages/aiset_storage_host && dart test
cd packages/aiset_remote &&      dart test
cd packages/aiset_flutter &&     flutter test   # widget tests on flutter_tester
cd examples/basic_editor &&      flutter test
cd examples/showcase &&          flutter test
```

With the reference clone configured, the core suite additionally runs the
corpus-regeneration guard; without it that single test skips with an
explicit reason and everything else still passes:

```bash
cd packages/aiset_core
AISET_PYTHON_BASELINE=<path-to-the-aiset-python-clone> dart test
```

`TEST.md` documents every suite, the invariants the suites check
(write-path commit-site count, resource/goldens parity, hygiene scans), the
current green counts per suite, and what no environment here can verify.

## 4. Static analysis

Every package, from its own directory — `dart analyze` for the pure-Dart
packages, `flutter analyze` for `aiset_flutter` and the examples. A
clean run means **zero issues**, not zero errors.

Formatting note for contributors: the tree is **hand-formatted at roughly 100
columns**; do not run a bare `dart format` over existing files — it reflows
hundreds of unrelated lines. (`TEST.md` §6, and `analysis_options.yaml`
at the root pins the shared lint set.)

## 5. Build and run the examples

### basic_editor (the quick-start host)

```bash
cd examples/basic_editor
flutter run -d web-server --web-hostname 0.0.0.0 --web-port 8080
```

Open `http://<host>:8080/`. (`0.0.0.0` answers on every interface, which is
what a container or a remote browser needs; a machine-local run can keep the default bind.)
On a machine with Chrome installed, `flutter run -d chrome` also works.

Android — a connected device or a booted emulator, no flags needed:

```bash
cd examples/basic_editor
flutter run                 # or: flutter build apk --debug
```

The Android build runs without a `--dart-define` because the example falls back to the
app's own documents directory; the three-tier runtime-directory rule and the
manual override `--dart-define=AISET_RUNTIME_DIR=/abs/path` are documented in
[`examples/basic_editor/README.md`](../examples/basic_editor/README.md).

A fresh clone of an example carries `lib/`, `test/`, `assets/` and `web/`; the
`basic_editor` checkout also tracks its `android/` project. If a checkout
of an example lacks a platform folder on your machine, create it once on the
machine that builds for that platform:

```bash
flutter create --platforms=android .
```

(review the diff afterwards: `flutter create` can also rewrite `pubspec.lock`).

### showcase (the operational-surface host)

```bash
cd examples/showcase
flutter run                 # device / emulator
flutter build web           # release web bundle under build/web/
flutter run -d web-server --web-hostname 0.0.0.0 --web-port 8080
```

What each example demonstrates, and how to reset its state, is in
their own READMEs: [`examples/basic_editor/README.md`](../examples/basic_editor/README.md)
and [`examples/showcase/README.md`](../examples/showcase/README.md).

## 6. Regenerating the compatibility corpus

Only when re-baselining against a new upstream commit, from the **repository
root**:

```bash
AISET_PYTHON_BASELINE=<path-to-the-aiset-python-clone> \
  dart run tool/generate_corpus.dart
```

The full form runs the baseline's own test suite first and refuses to generate from an
unhealthy oracle; exit codes and options: `TEST.md` §5. Generation is deterministic —
the same baseline commit and the same generator sources produce byte-identical
fixtures, and `fixtures/BASELINE` records the commit, the generator hash and
the oracle counts. Any edit under `tool/` changes the recorded hash and forces a
regeneration commit, which the corpus-generator guard test enforces.

After a regeneration, re-run the core suite (with the baseline set, so the
guard test actually executes) and keep the upstream attribution current:
[`fixtures/NOTICE.md`](../fixtures/NOTICE.md).

## 7. Installing the example on Android, and resetting it

```bash
cd examples/basic_editor
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

The example writes exactly one thing: its runtime document directory
(`aiset_runtime/`, location printed on the startup console line). To
reset, delete that directory; on Android `adb shell pm clear <applicationId>`
is the safe equivalent. The tracked seed assets are never
written by the running app.

## 8. Troubleshooting

- **`flutter gen-l10n`** is needed only after editing an
  `app_*.arb` file: the generated `lib/l10n/app_localizations*.dart`
  files are **tracked build input**, which is why a plain `flutter test` on a
  fresh clone stays green without invoking the generator. If you do edit
  the ARB, regenerate before testing, and the resource/goldens parity
  test (`UI1-ARB-01`) will tell you if the three sides drifted.
- **The first `flutter pub get` / first `flutter test` in a package is the slow
  step**, especially cold; a second run is much faster. Do not conclude
  "hang" from the first.
- **`aiset_storage_io`'s multi-process CAS tests must run under
  `dart test`, not `flutter test`**: under `flutter test` the VM-service banner
  pollutes worker stdout and those tests false-fail.
- **A web build cannot be tested in a browser from this
  document's commands alone** if your environment has no browser —
  the `web-server` target serves the app for any browser you can reach
  it with. The real-browser behavior of the Web adapters
  (`dart:js_interop` bindings) is exercised only in such a runtime;
  the package suites themselves run on the VM against fakes over the same
  production classes (`TEST.md` §9).
