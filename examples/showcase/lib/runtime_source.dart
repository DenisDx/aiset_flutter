/// The conditional export of `examples/showcase`'s runtime seam
/// (stage-4 slice 4g, `SPEC.md` amendment 27).
///
/// The example runs on a native device AND in the browser, and each
/// platform gets the real adapter for its storage, never a fake one:
///
///  * the native variant (`runtime_source_io.dart`) binds
///    the `aiset_storage_io` `local`/native-file adapter — a pure
///    `dart:io`/`dart:ffi` library that `flutter build web` cannot compile,
///    which is exactly why the import lives behind this
///    conditional export instead of a top-level one;
///  * the web variant (`runtime_source_web.dart`) binds the
///    `aiset_storage_web` `local`/`web_local_storage` adapter over the
///    browser's own localStorage (`SPEC.md` amendment 10:
///    localStorage support is mandatory as one Web option). It is selected
///    where `dart:io` is absent and `dart:js_interop` is present — the
///    same selector pattern the storage-web package uses for its
///    bindings facade;
///  * the declining stub (`runtime_source_stub.dart`) remains the fallback
///    for every OTHER target — one with neither `dart:io` nor
///    `dart:js_interop`: it imports no platform code at all, so the
///    example still compiles there, and it declines honestly
///    because neither local backend exists.
///
/// With the two conditions mutually exclusive on real targets (a VM has
/// `dart.library.io`, a browser has `dart.library.js_interop`, never
/// both), the choice is deterministic.
///
/// The showcase's two stage-4 additions ride this same seam, because
/// both ARE the platform's storage story:
///
///  * the last-known-good seam of `SPEC.md` amendment 11 — only the
///    native adapter owns a `.back` backup chain, so only its variant
///    can answer `lastKnownGood`; the web variant answers `null` and
///    the LKG panel then honestly reports `unavailable`
///    (`SPEC.md` amendment 11's capability-honesty rule);
///  * the real `AisetExportSink` destination — a file in
///    the resolved runtime directory natively, a separate localStorage
///    key in the browser.
///
/// The shared code imports only the platform-neutral
/// names both variants declare (`openRuntimeSource`, `installShowcaseRuntime`,
/// `showcaseRuntime`, `openShowcaseRuntime`, `buildExportWriter` and
/// the [RuntimeSource] types). The example demonstrates no
/// persistence it does not really have (`SPEC.md` 24a: examples run
/// standalone on SUPPORTED platforms; README.md spells which backend
/// answers on which platform).
library;

export 'runtime_source_stub.dart'
    if (dart.library.io) 'runtime_source_io.dart'
    if (dart.library.js_interop) 'runtime_source_web.dart';
export 'runtime_types.dart';
