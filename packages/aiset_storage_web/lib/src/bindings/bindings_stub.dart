/// The VM/non-browser variant of the bindings facade.
///
/// A build compiled for a browser resolves the conditional export
/// in `facade.dart` to `bindings_html.dart` instead; this file
/// exists so the package resolves, analyzes and its logic tests on
/// the VM, where no browser storage exists. Using a backend from
/// this variant is a configuration error — building an adapter for
/// the real browser storage outside a browser — and it fails
/// loudly rather than pretending to store.
library;

import '../kv_backend.dart';
import '../object_store_backend.dart';

/// Unavailable outside a browser; see the library doc.
Never _notAWebBackend(String what) {
  throw UnsupportedError(
    '$what is only available in a browser build: this is the VM '
    'variant of the aiset_storage_web bindings. Compile the app for '
    'the Web (dart compile js / dart2js, or `flutter build web`) so '
    'the conditional import resolves to the real bindings.',
  );
}

/// The platform localStorage backend. Throws [UnsupportedError]
/// on this platform.
AisetWebStorageBackend createLocalStorageBackend() =>
    _notAWebBackend('browser localStorage');

/// The platform IndexedDB backend for [databaseName]. Throws
/// [UnsupportedError] on this platform.
AisetWebStoreBackend createIndexedDbBackend({required String databaseName}) =>
    _notAWebBackend('browser IndexedDB');
