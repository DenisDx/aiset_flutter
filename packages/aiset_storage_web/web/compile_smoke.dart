/// The compile-smoke entrypoint of `aiset_storage_web`.
///
/// This file exists to be COMPILED, not run from the
/// VM: `dart compile js web/compile_smoke.dart` builds the whole
/// package against the REAL `package:web` bindings (the
/// conditional import resolves to `bindings_html.dart`
/// for a browser target), which is this slice's proof
/// that the browser layer is type-correct in a container
/// with no browser.
///
/// The entrypoint instantiates both adapters for a
/// document and issues one call on each
/// surface, so the compiler must type-check
/// every binding path: the localStorage
/// `getItem`/`setItem` pair, the IDB open/upgrade, the
/// transaction request chain and the `DOMException` error mapping.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';

void main() async {
  // The localStorage path: availability, read,
  // the per-context check-then-write.
  final local = AisetWebLocalStorageStorage.forDocument(
    namespace: 'demo-app',
    documentId: 'config',
  );
  await local.createIfAbsent('{ a: 1 }');
  final stored = await local.read();
  await local.compareAndSwap(
    expectedRevision: stored.revision,
    sourceText: '{ a: 2 }',
  );
  // The IndexedDB path: open/upgrade, a read transaction, and a
  // readwrite compare-and-swap transaction.
  final db = AisetWebIndexedDbStorage.forDocument(
    namespace: 'demo-app',
    documentId: 'config',
  );
  final created = await db.createIfAbsent('{ a: 1 }');
  if (created.isCommitted) {
    final now = await db.read();
    await db.compareAndSwap(
        expectedRevision: now.revision, sourceText: '{ a: 3 } // compiled');
  }
  final caps = <AisetStorageCapabilities>[local.capabilities, db.capabilities];
  print('aiset_storage_web compile smoke: $caps, document demo-app/config');
}
