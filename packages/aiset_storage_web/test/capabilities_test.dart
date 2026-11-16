import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';

/// The declared capabilities of both Web adapters, asserted AS
/// DATA. `SPEC.md` amendment 11: an adapter reports only
/// the guarantees it honors, and amendment 10 makes the two Web
/// modes DIFFERENT on purpose. A future change to any
/// flag fails a test HERE, deliberately, with the reason
/// written next to the flag — that is the point of this file
/// (the behavioral proof each flag rests on lives in
/// `compare_and_swap_test.dart` and `anti_inflation_test.dart`).
void main() {
  final local = AisetWebLocalStorageStorage.withBackend(
    backend: FakeLocalStorageBackend(),
    storageKey: 'aiset/ns/doc',
  );
  final db = AisetWebIndexedDbStorage.withBackend(
    backend: FakeIndexedDbBackend(),
    documentKey: 'doc',
  );

  group('web_local_storage', () {
    final caps = local.capabilities;

    test('the whole table, with the reason for each flag', () {
      expect(caps.mode, StorageMode.local,
          reason: 'SPEC.md 10: a built-in local backend on the browser');
      expect(caps.persistent, isTrue,
          reason: 'localStorage outlives the document and the session by '
              'spec; it is browser-profile storage a user can '
              'clear, which the note states instead of hiding');
      expect(caps.conditionalWrite, isFalse,
          reason: 'the port CAS is read-compare-write and the HTML storage '
              'spec tells authors to assume there is NO LOCKING between '
              'same-origin windows; the anti-inflation test reproduces the '
              'lost update, so claiming true would be a lie');
      expect(caps.crossContextConcurrency, isFalse,
          reason: 'nothing coordinates two browsing contexts on this backend');
      expect(caps.sourcePreservation, isTrue,
          reason: 'the text rides verbatim in the envelope; the '
              'round-trip test pins BOM-as-content, CRLF, astral and empty');
      expect(caps.backup, isFalse,
          reason: 'a chain of separate setItem writes cannot rotate atomically; '
              'building one would be the emulation amendment 11 forbids');
      expect(caps.history, isFalse, reason: 'no per-change log exists here');
      expect(caps.loadLkg, isFalse, reason: 'no chain, no last-known-good');
      expect(caps.changeNotifications, isFalse,
          reason: 'this slice subscribes to nothing; a storage event is '
              'not a lock (amendment 10) and its delivery is unspecified');
      expect(caps.validationAuthority, ValidationAuthority.none,
          reason: 'the browser stores what it is given; local validation is not '
              'server-side protection (amendment 10)');
      expect(caps.note, contains('web_local_storage'));
    });

    test('the table equals the core reference profile', () {
      // The core ships AisetStorageCapabilities.webLocalStorage
      // as the profile this mode must present. Comparing the
      // fields (the core class has no operator==) keeps
      // the reference constant honest against the
      // adapter that implements it.
      final reference = AisetStorageCapabilities.webLocalStorage;
      expect(caps.mode, reference.mode);
      expect(caps.persistent, reference.persistent);
      expect(caps.conditionalWrite, reference.conditionalWrite);
      expect(caps.crossContextConcurrency, reference.crossContextConcurrency);
      expect(caps.sourcePreservation, reference.sourcePreservation);
      expect(caps.backup, reference.backup);
      expect(caps.history, reference.history);
      expect(caps.loadLkg, reference.loadLkg);
      expect(caps.changeNotifications, reference.changeNotifications);
      expect(caps.validationAuthority, reference.validationAuthority);
    });
  });

  group('web_indexed_db', () {
    final caps = db.capabilities;

    test('the whole table, with the reason for each flag', () {
      expect(caps.mode, StorageMode.local,
          reason: 'SPEC.md 10: a built-in local backend on the browser');
      expect(caps.persistent, isTrue,
          reason: 'IndexedDB is durable origin storage; clearing '
              'and eviction are stated in the note, not hidden');
      expect(caps.conditionalWrite, isTrue,
          reason: 'the CAS runs INSIDE one readwrite transaction: get, '
              'compare and put on the same transaction object, and the '
              'commit waits for the transaction event — the code path is '
              'web_indexed_db_storage.dart:_writeConditionally, pinned by the '
              'interleaved two-writer test');
      expect(caps.crossContextConcurrency, isTrue,
          reason: 'the backend serializes readwrite transactions per object '
              'store across the WHOLE origin (other tabs included); the test '
              'proves the refusal through a SECOND adapter '
              'instance over the same database — no in-isolate mutex '
              'is involved anywhere in the adapter');
      expect(caps.sourcePreservation, isTrue,
          reason: 'the same verbatim envelope as localStorage; the round-trip '
              'test pins it through this adapter too');
      expect(caps.backup, isFalse,
          reason: 'one key, one document: a browser chain design is a separate '
              'decision, and amendment 11 forbids imitating one');
      expect(caps.history, isFalse, reason: 'no per-change log exists here');
      expect(caps.loadLkg, isFalse, reason: 'no chain, no last-known-good');
      expect(caps.changeNotifications, isFalse,
          reason: 'no BroadcastChannel/storage-event plumbing exists here; the '
              'concurrency promise is transactional, so nothing needs it');
      expect(caps.validationAuthority, ValidationAuthority.none,
          reason: 'the browser stores what it is given');
      expect(caps.note, contains('web_indexed_db'));
    });

    test('the two Web modes really differ where the backend differs',
        () {
      // Amendment 10: "different guarantees". If a future
      // refactor makes both adapters claim the same thing, this
      // fails: the difference is the point.
      expect(local.capabilities.conditionalWrite, isNot(db.capabilities.conditionalWrite));
      expect(
          local.capabilities.crossContextConcurrency,
          isNot(db.capabilities.crossContextConcurrency));
      // And where they AGREE, they agree for the same
      // backend-independent reasons.
      for (final caps in [local.capabilities, db.capabilities]) {
        expect(caps.persistent, isTrue);
        expect(caps.sourcePreservation, isTrue);
        expect(caps.backup, isFalse);
        expect(caps.history, isFalse);
        expect(caps.loadLkg, isFalse);
        expect(caps.changeNotifications, isFalse);
        expect(caps.validationAuthority, ValidationAuthority.none);
      }
    });
  });
}
