/// The web IO bindings facade: a conditional export that resolves to
/// the real `package:web` browser bindings when the compiler supports them,
/// and to the VM stub otherwise.
///
/// `dart.library.js_interop` is the right test and it is the same
/// conditional-import split `aiset_storage_web/lib/src/bindings/facade.dart`
/// uses: the real layer imports `dart:js_interop` + `package:web`, which
/// exist and are usable only in a browser build. On the VM (and in a
/// `dart analyze` of a VM test run) the stub variant is used, so this package
/// resolves, analyzes, and its seam LOGIC tests on the VM with a fake
/// [AisetWebIoChannel], while the real binding layer is proven
/// type-correct by a `dart compile js` of `web/compile_smoke.dart`.
///
/// [webIoSupported] is the part callers branch on. The two factories
/// THROW [UnsupportedError] on the VM rather than pretending to
/// download, so a caller must not ask for a default it cannot
/// have: the editor engages the web default for
/// `AisetEditor.exportSink`/`importReader` only where this flag is
/// `true` (`proposal_ui_update1.md` §9, `C1`). Without it, "no seam
/// supplied" could not both stay a disabled command on the VM (§D0) and be a
/// working default on the Web.
///
/// This facade is deliberately NOT exported from
/// `lib/aiset_flutter.dart`: the host seams are the published contract, and a
/// host that wants the browser default gets it by simply not supplying
/// a seam. See the posture of `src/widgets/chrome_presentation.dart`.
library;

export 'web_io_stub.dart'
    if (dart.library.js_interop) 'web_io_html.dart'
    show webIoSupported, createWebExportSink, createWebImportReader;
