// The VM-side proof of the example's WEB wiring (stage-3
// slice 3g). The browser itself is the 3g Playwright
// gate's job; a `flutter test` run has no localStorage. What this
// file CAN pin on the VM is everything the example
// itself contributes to that path, over the production
// `AisetWebLocalStorageStorage` adapter (via its public
// withBackend seam) and the example's real
// `settings_connection.dart` bootstrap code:
//
//  * the seam answer [RuntimeWebSource] is wired to
//    `allowSingleWriterStorage: true` — the amendment 10
//    limited mode the pipeline REQUIRES for an adapter that
//    declares `conditionalWrite: false` — and a write through the
//    connected session actually commits to the backend
//    (a connection that compiled but refused every Apply would
//    be the very dishonesty the flags exist to prevent);
//  * DEM-01 on this backend: the seed lands through
//    `createIfAbsent` ONLY on a confirmed absence (a null
//    `getItem`); a present document is adopted untouched; a
//    FAILED read — the blocked-storage class — is a
//    reported failure, and zero write operations prove the read
//    error never authorized a seed (`SPEC.md` 11, STO-05);
//  * the capability printout `main.dart` shows is the
//    adapter's honest declaration, single-writer
//    caveat included (STO-04 "backend guarantees are shown").
//
// The fake backend mirrors the platform's declared semantics; it
// lives here, in the example's test, rather than reaching into
// `aiset_storage_web`'s private test utils — and the package
// is untouched by this slice, as required.
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:basic_editor/main.dart';
import 'package:basic_editor/runtime_source.dart';
// The RuntimeSource/… types arrive through runtime_source.dart,
// which conditionally exports runtime_types.dart.
import 'package:basic_editor/runtime_source_web.dart' show kSettingsNamespace;
import 'package:basic_editor/settings_connection.dart';
import 'package:flutter_test/flutter_test.dart';

/// The example's own in-test localStorage fake:
/// one synchronous map, `getItem` null exactly when the key is
/// absent, a failed read by exception (never a null),
/// `setItem` atomic with respect to this document
/// (`kv_backend.dart` documents the contract this models).
final class _FakeWebBackend implements AisetWebStorageBackend {
  _FakeWebBackend();

  final Map<String, String> state = {};

  @override
  bool available = true;

  /// When set, the next `getItem` throws it instead of
  /// answering — the "a read the platform refused is an
  /// exception, never an absent key" rule.
  Object? failNextGet;

  /// Every served operation, in order, so a test can
  /// PROVE that a read failure issued no write.
  final List<String> ops = [];

  @override
  String? getItem(String key) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'blocked storage');
    }
    ops.add('getItem $key');
    final failure = failNextGet;
    if (failure != null) {
      failNextGet = null;
      if (failure is AisetWebStorageException) throw failure;
      throw AisetWebStorageException(AisetWebStorageProblem.failure,
          detail: '$failure');
    }
    return state[key];
  }

  @override
  void setItem(String key, String value) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'blocked storage');
    }
    ops.add('setItem $key');
    state[key] = value;
  }

  @override
  void removeItem(String key) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'blocked storage');
    }
    ops.add('removeItem $key');
    state.remove(key);
  }
}

/// The example's tracked seed asset, read from the package root
/// (`flutter test` runs with the package directory as the working
/// directory). Like `smoke_test.dart` this
/// deliberately avoids the async `rootBundle` inside a
/// fake-async zone (the cold-load starvation probed in slice 3f):
/// the files under `assets/` are byte-for-byte what
/// `rootBundle.loadString` ships in the built bundle — and
/// the 3g browser pass exercises the real `rootBundle`
/// read against the built `flutter_assets/`.
String asset(String name) => File('assets/$name').readAsStringSync();

void main() {
  Future<RuntimeConnection> connectOn(_FakeWebBackend backend) async {
    final storage = AisetWebLocalStorageStorage.withBackend(
      backend: backend,
      storageKey: webStorageKey(
          namespace: kSettingsNamespace, documentId: kSettingsDocumentId),
    );
    return connectRuntimeSource(
      RuntimeWebSource(
        storage: storage,
        locationDescription: 'test fake localStorage',
      ),
      settingsText: asset('settings.json5'),
      descriptorText: asset('settings_descriptor.json5'),
    );
  }

  testWidgets('the web seam answer connects over the REAL '
      'web_local_storage adapter and commits an Apply', (tester) async {
    final backend = _FakeWebBackend();
    final connection = await connectOn(backend);
    expect(connection.status, RuntimeStatus.connected,
        reason: connection.detail);
    final session = connection.session!;

    // STO-04 "guarantees are shown": the example logs exactly
    // the adapter's honest declaration, including the limitation
    // the single-writer opt-in accepts.
    final caps = connection.capabilities!;
    expect(caps.mode, StorageMode.local);
    expect(caps.persistent, isTrue);
    expect(caps.conditionalWrite, isFalse,
        reason: 'the web_local_storage adapter declares no '
            'cross-context conditional write');
    expect(caps.crossContextConcurrency, isFalse);
    expect(caps.note, contains('single-writer'));

    // The amendment-10 limited mode is REGISTERED as such: the
    // pipeline refuses every write without the host's
    // explicit acceptance, so a green commit here
    // proves `allowSingleWriterStorage: true` reached the
    // registration through the example's own glue.
    final controller = AisetEditorController.fromBootstrap(session);
    addTearDown(controller.dispose);
    await tester.pumpWidget(BasicEditorApp(connection: connection));
    await tester.pump();
    // T-91d2a: structural re-pin only. The example's host is now a
    // real MaterialApp embedding AisetSettingsPage (design
    // decision D1), so the shell widget to look for is the PAGE,
    // not the opt-in AisetSettingsApp.
    expect(find.byType(AisetSettingsPage), findsOneWidget);

    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/player/volume',
        valueText: '8'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied,
        reason: '${applied.failure}');

    // The candidate really landed in the backend, under the
    // namespace+document key of the production
    // construction path.
    final stored = backend.state[webStorageKey(
        namespace: kSettingsNamespace, documentId: kSettingsDocumentId)]!;
    expect(stored, contains('volume: 8'));
    expect(stored, contains('// '),
        reason: 'source preservation: the stored text is the '
            'edited SOURCE, comments included');

    // A second connect over the same origin storage LOADS
    // the committed document instead of re-seeding it: this is the
    // reload-persistence story the 3g browser pass replays live.
    final again = await connectOn(_sharing(backend));
    expect(again.status, RuntimeStatus.connected);
    expect(again.session!.snapshot.loadedFrom, 'web_local_storage');
    expect(again.session!.snapshot.storedAt('/player/volume'), 8,
        reason: 'the edit survived the "reload"');
  });

  test('DEM-01: the seed writes only on a confirmed absence', () async {
    // Confirmed absence (getItem null): one create, then a load.
    final fresh = _FakeWebBackend();
    final seeded = await connectOn(fresh);
    expect(seeded.status, RuntimeStatus.connected,
        reason: seeded.detail);
    expect(fresh.ops.where((op) => op.startsWith('setItem')), hasLength(1),
        reason: 'the first run creates the document exactly once');

    // Present document: zero writes, the stored bytes stand.
    final present = _FakeWebBackend();
    await connectOn(present);
    final before = Map.of(present.state);
    final reopened = await connectOn(present);
    expect(reopened.status, RuntimeStatus.connected);
    expect(reopened.session!.snapshot.loadedFrom, 'web_local_storage');
    expect(present.state, equals(before),
        reason: 'a reopen never re-seeds or rewrites (DEM-01)');
  });

  test('a failed read is a reported failure and never '
      'authorizes a seed write (STO-05)', () async {
    final blocked = _FakeWebBackend();
    blocked.failNextGet = const AisetWebStorageException(
        AisetWebStorageProblem.unavailable,
        detail: 'storage blocked for this context');
    final connection = await connectOn(blocked);
    expect(connection.status, RuntimeStatus.failed,
        reason: 'an unavailable storage is not an absent document');
    expect(blocked.ops.where((op) => op.startsWith('setItem')), isEmpty,
        reason: 'a read error never licenses a write (SPEC.md 11)');
  });

  test('on the VM the conditional seam resolves to the '
      'native-file variant, never the stub or the web variant', () async {
    // The VM/mobile path is the io variant via `dart.library.io`;
    // the declining stub is the fallback for UNKNOWN targets
    // only, and the web variant never compiles here. Constructing
    // the adapter performs no I/O, so this touches no files.
    // T91d2d: the seam is async (the writable-directory
    // default is a platform call); on the VM `path_provider`
    // has no implementation, so this resolves through the
    // working-directory tier — see
    // `runtime_source_resolution_test.dart` for the order itself.
    // T91d2d: the io variant answers a [Future] (its
    // writable-directory default is a plugin call), the other
    // variants stay synchronous. This analysis context sees the
    // stub (the conditional export resolves with the test
    // runner's defines), so `Future.value` — it takes
    // `FutureOr` — keeps the await legal on both shapes.
    final source = await Future.value(openRuntimeSource());
    expect(source, isA<RuntimeFileSource>(),
        reason: 'flutter test runs on the VM: dart.library.io '
            'must win the conditional export');
    expect((source as RuntimeFileSource).path, endsWith('settings.json5'));
  });

  test('the unavailable seam answer still declines honestly',
      () async {
    final connection = await connectRuntimeSource(
      const RuntimeUnavailable(reason: 'no local storage on this target'),
      settingsText: '{}',
      descriptorText: '{}',
    );
    expect(connection.status, RuntimeStatus.unavailable);
    expect(connection.detail, 'no local storage on this target');
  });
}

/// A second "tab" on the same origin: a backend sharing [backend]'s
/// state map, so a reconnect sees what the first
/// connect committed.
_FakeWebBackend _sharing(_FakeWebBackend other) {
  final twin = _FakeWebBackend();
  twin.state.addAll(other.state);
  return twin;
}
