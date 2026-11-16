/// The bindings facade: a conditional export that resolves
/// to the real `package:web` browser bindings when the compiler
/// supports them, and to the VM stub otherwise.
///
/// `dart.library.js_interop` is the right test: the real
/// bindings import `dart:js_interop` + `package:web`, which exist
/// and are usable only in a browser build. On
/// the VM (and in `dart analyze` for a VM test run)
/// the stub variant is used, so the package
/// resolves and its storage LOGIC tests on the VM with fakes, while
/// the real binding layer is proven type-correct by a
/// `dart compile js` of the smoke entrypoint.
library;

export 'bindings_stub.dart'
    if (dart.library.js_interop) 'bindings_html.dart'
    show createLocalStorageBackend, createIndexedDbBackend;
