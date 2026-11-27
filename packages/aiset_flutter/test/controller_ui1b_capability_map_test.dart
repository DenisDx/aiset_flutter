import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// The UI-1b capability-source migration
// (`proposal_stage4_service_operations.md` §D6 ESCALATE-1 / §A3 step
// (b)): once the controller holds a getTree snapshot, the `can*`
// queries answer from the core's authoritative per-node capability
// map — the copy of the write-path rules the controller used to keep is
// gone — and with NO snapshot cache (no tree read, or no
// load yet) the queries degrade to the compiled-descriptor logic, the
// documented fallback. These rows pin WHICH path answers:
// the `/api` row is the F-V2B-1 class where the map and the
// old descriptor copy DISAGREE, so a flip here proves the map path is
// really exercised (anti-vacuity: nulling the cache population
// reverts this row to the descriptor's `true` and goes RED).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('capability map source (UI-1b)', () {
    test('UI1B-MAP-01: after load() the map answers — the '
        'closed secret object /api flips to the map\'s false (F-V2B-1) '
        'while every agreed row keeps its value', () async {
      final controller = await openController();
      // Before any load/reload there is NO cache: the descriptor
      // copy answers, and this is the exact row where it disagrees
      // with the map. `canAdd('/api') == true` is what the old copy
      // says for a fixed declared object, and what the write path
      // REFUSES (scratch: `add /api/region` → batch invalid, the
      // closed-object creation gate).
      expect(controller.canAdd('/api'), isTrue,
          reason: 'no cache yet: the descriptor fallback answers (the old copy)');

      await controller.load();

      // The map is cached: /api answers add=false AND
      // addChild=false (all declared children stored, no
      // additional_children), and the write path backs the false
      // (applyOperations refuses a new key there), so the
      // migrated body flips to false.
      expect(controller.canAdd('/api'), isFalse,
          reason: 'the map (the write path\'s own answer) is the authority');
      // The rows where the copies agree keep
      // their answers through the map (the probe's 0-flip
      // census for edit/remove/rename/move on this fixture):
      expect(controller.canEdit('/volume'), isTrue);
      expect(controller.canAdd('/tags'), isTrue, reason: 'the map\'s array `add`');
      expect(controller.canAdd('/profiles'), isTrue, reason: 'the map\'s dynamic `addChild`');
      expect(controller.canRemove('/profiles/p1'), isTrue, reason: 'the map\'s `remove`');
      expect(controller.canRemove('/voice'), isFalse, reason: 'fixed declared child');
      expect(controller.canRename('/profiles/p1'), isTrue,
          reason: 'the rename mechanism: node `remove` && parent `addChild`');
      expect(controller.canMove('/tags/0'), isTrue, reason: 'the map\'s `reorder`');
      // Undeclared paths carry no map node: canDrop stays on its
      // descriptor rule (recorded in the method's doc), and the
      // absent-from-the-map /ghost falls through everywhere.
      expect(controller.canEdit('/ghost'), isFalse);
      expect(controller.canDrop('/ghost'), isFalse);
    });

    test('UI1B-VIEW-02: a principal without readSource falls back to the '
        'effective view — both views answer the same map', () async {
      final noSource =
          Principal.demo().withoutPermissions([AisetPermission.readSource]);
      final controller = await openController(principal: noSource);
      // getTree(source) would throw FORBIDDEN for this
      // principal (the probe finding); the documented chain retries the
      // effective view, whose capabilities are identical.
      await controller.load();
      expect(controller.canAdd('/api'), isFalse,
          reason: 'the effective-view cache answers with the map, as the source view does');
      expect(controller.canEdit('/volume'), isTrue);
      expect(controller.canRemove('/profiles/p1'), isTrue);
    });

    test('UI1B-DEGRADE-03: a principal with no tree read at all keeps the descriptor '
        'answers — an absent cache is a legitimate degraded state', () async {
      final demo = await openController();
      final noRead = Principal('no-tree-read', {
        AisetPermission.write,
        AisetPermission.editSecret,
        AisetPermission.validate,
      });
      // Same service/document, this principal's own controller
      // (openController cannot bootstrap it: the bootstrap itself
      // requires the effective read).
      final controller = AisetEditorController(
        service: demo.service,
        documentId: demo.documentId,
        principal: noRead,
        snapshot: demo.snapshot!,
      );
      // Neither getTree view is reachable for this principal,
      // so a map is never cached — and a load attempt is
      // the service's own FORBIDDEN, propagated, not swallowed.
      await expectLater(controller.load(), throwsA(isA<AisetFailure>()));
      // The can* queries keep answering from the descriptor — the
      // F-V2B-1 `/api` row shows the OLD copy is what
      // answers in the degraded state (the map would say false).
      expect(controller.canAdd('/api'), isTrue,
          reason: 'degraded fallback: the pre-UI-1b descriptor logic, unchanged');
      expect(controller.canEdit('/volume'), isTrue);
      expect(controller.canRemove('/voice'), isFalse);
    });
  });
}
