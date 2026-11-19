// The one smoke test of `examples/basic_editor` (stage-3
// slice 3f). It does NOT re-verify the library
// (aiset_flutter's own suite does that); it proves the
// example's own wiring:
//
//  * the shipped descriptor COMPILES and the shipped seed
//    validates against it (`SPEC.md` amendment 11's
//    seed path, over the example's REAL asset files);
//  * the host-glue path builds: seed → `AisetBootstrap` →
//    `AisetEditorController.fromBootstrap` → the host's own
//    MaterialApp embedding `AisetSettingsPage` renders the default
//    editor (LIB-01: zero overrides below the host shell,
//    T-91d2a design decision D1);
//  * a staged set applied through the controller reaches storage
//    and reads back after a reload — the in-process half of the
//    persistence story.
//
// Why the assets are read with `dart:io` instead of `rootBundle`:
// `flutter test` runs on the desktop VM and the widget-test
// zone is fake-async, where a first cold `rootBundle` load
// behind a second test starves the real IO reply
// (probed while writing this slice). The tracked files
// under `assets/` are byte-for-byte what `rootBundle` ships, so
// reading them directly is the stronger,
// deterministic check of the example's content. The native-FILE
// runtime, the restart persistence and the DEM-01
// byte-identity of `SPEC.md` 24a/STO-04 are
// verified by the headless `dart run` smoke over
// `aiset_storage_io` and by the 3g gates.
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:basic_editor/main.dart';
import 'package:basic_editor/runtime_types.dart';
import 'package:basic_editor/settings_connection.dart';
import 'package:flutter_test/flutter_test.dart';

/// The example's tracked seed asset, read from the package
/// root (`flutter test` runs with the package directory as the
/// working directory).
String asset(String name) =>
    File('assets/$name').readAsStringSync();

Future<AisetBootstrapResult> bootstrapOver(
  AisetStorage storage, {
  required String seedText,
  required String descriptorText,
}) =>
    AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: kSettingsDocumentId,
      principal: Principal.demo(),
      descriptorSource: descriptorText,
      seedText: seedText,
    ).run();

void main() {
  test('the shipped descriptor compiles and the seed validates',
      () async {
    final settings = asset('settings.json5');
    final descriptor = asset('settings_descriptor.json5');
    // A direct compile is the tightest assertion that the descriptor
    // is well-formed; the bootstrap then validates the seed
    // against it through the real registration path.
    final compiled = compileDescriptor(descriptor);
    expect(compiled.root.type, 'object');

    final result = await bootstrapOver(
      AisetMemoryStorage(absent: true),
      seedText: settings,
      descriptorText: descriptor,
    );
    expect(result.outcome, AisetBootstrapOutcome.seeded,
        reason: '${result.summary} ${result.failure ?? ''}');
    expect(result.isUsable, isTrue);
  });

  testWidgets('the zero-override app renders the default editor and '
      'persists one edit through the controller', (tester) async {
    final store = AisetMemoryStorage(absent: true);
    final bootstrap = await bootstrapOver(
      store,
      seedText: asset('settings.json5'),
      descriptorText: asset('settings_descriptor.json5'),
    );
    final session = bootstrap.session!;
    final controller = AisetEditorController.fromBootstrap(session);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      BasicEditorApp(
        connection: RuntimeConnection.connected(
          session,
          capabilities: bootstrap.capabilities,
          runtimeDescription: 'memory://example-smoke'),
      ),
    );
    await tester.pump();

    // The library page renders, driven purely by the
    // controller's bindings — no host widget below this line.
    // T-91d2a: structural re-pin only. The example's host became a
    // real MaterialApp embedding AisetSettingsPage (design decision
    // D1), so the shell widget to look for is the PAGE, not the
    // opt-in AisetSettingsApp.
    expect(find.byType(AisetSettingsPage), findsOneWidget);
    expect(find.byType(AisetEditor), findsOneWidget);

    // The example's edit path: stage → apply through
    // the service, then reload.
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/player/volume',
        valueText: '8'));
    final applied = await controller.applyPending();
    expect(applied.status, AisetApplyStatus.applied,
        reason: '${applied.failure}');
    expect(store.text, contains('volume: 8'));

    final reloaded = await controller.reload();
    expect(reloaded.snapshot, isNotNull, reason: '${reloaded.failure}');
    expect(controller.snapshot!.effectiveAtPointer('/player/volume'), 8);
  });
}
