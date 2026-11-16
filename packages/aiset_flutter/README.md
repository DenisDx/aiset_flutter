# aiset_flutter

Flutter editor layer for Aiset: the
headless `AisetEditorController` over the `aiset_core` service
pipeline, and (in the next stage-3 slices) the ready
widget tree, the `AisetSettingsPage`/`AisetSettingsApp`
shells, theme tokens and the ARB localization scaffold.

The package depends on `aiset_core` and on Flutter, and on
nothing else: no AI package, no native file API, no HTTP client and
no storage adapter. The host constructs the storage adapter
and bootstraps it (`SPEC.md` amendments 1 and 11).

## Stage 3a: the controller is the whole package

There is no widget yet. What exists is the headless,
fully tested editor semantics that every later surface —
the default UI, a custom host UI, an assistant panel — will drive
(`SPEC.md` amendment 16). The planned minimal embedding once 3b
lands is exactly the amendment's shape:

```dart
// PLACEHOLDER — the AisetEditor widget arrives in slice 3b.
// AisetEditor(controller: controller)
```

## Controller usage (current, working API)

```dart
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';

// The host owns the connection: pick and construct an adapter
// (e.g. aiset_storage_io for a native file), then bootstrap.
final result = await AisetBootstrap(
  source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: doc)),
  documentId: 'cfg',
  principal: Principal.demo(),
  descriptorSource: descriptorText,
).run();

final controller = AisetEditorController.fromBootstrap(result.session!);
controller.addListener(rebuildTheSurface);

// Draft: stage, then the service re-checks everything (HUI-09).
await controller.stageOperation(const AisetOperation(
  kind: AisetOperationKind.set, path: '/volume', valueText: '7',
));
if (controller.isDirty) {
  final check = await controller.validatePending(); // pipeline dry run
  if (check.valid) {
    final applied = await controller.applyPending(); // one atomic batch
    if (applied.status == AisetApplyStatus.conflict) {
      // The document moved underneath the draft: the source
      // is untouched, the draft is preserved. Offer
      // reload / rebase / cancel (SPEC.md amendment 8).
      await controller.reload();
    }
  }
}

// Queries the widget layer renders from.
controller.canEdit('/volume');           // permission + descriptor rules
controller.search('volume');             // title/description/key/path/value
controller.revealPath('/volume');        // against the current snapshot only
controller.expandAll(); controller.showAbsent = true; // view hints
```

Command surface (`SPEC.md` amendment 15):
`stageOperation(s)`, `removeStaged`, `clearStaged`,
`validatePending`, `applyPending`, `revert`, `reload`,
`expandAll`, `collapseAll`, `showAbsent`, `valuesAsText`,
`search`, `revealPath`; state: `snapshot`,
`stagedOperations`, `isDirty`, `conflict`, `locale`, `translator`.
Draft/revision stamps: `draftEpoch` and
`validationIsCurrent(...)` make a stale green check visible.
`removeStaged(index)` addresses batch positions (the
staged list is an ordered batch); a per-row stable id
lands with the bindings in 3b.

## Building and testing

```sh
flutter pub get
flutter analyze
flutter test
```

`flutter test` runs the widget-free controller suites on the
`flutter_tester` VM: no Chrome is needed. The tests drive the
controller over `AisetMemoryStorage` with the real
bootstrap, so they exercise the full core pipeline.

## License

MIT — see `LICENSE`.
