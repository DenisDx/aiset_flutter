import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// Search over title/description/key/path/value
// (`SPEC_.md` amendment 42) and the controller-level secret
// read-gate (SEC-01, `SPEC_.md` amendment 44's minimal gate),
// plus revealPath against the authorized view.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('search fields (amendment 42)', () {
    test('a term matching the key, the path, the localized '
        'description and the value text all return the row',
        () async {
      final controller = await openController();

      expect(controller.search('voice').hits.map((hit) => hit.path),
          contains('/voice'), reason: 'key');
      expect(controller.search('/voice').hits.map((hit) => hit.path),
          contains('/voice'), reason: 'path');
      expect(controller.search('amy').hits.map((hit) => hit.path),
          contains('/voice'), reason: 'value text');
      expect(controller.search('Playback').hits.map((hit) => hit.path),
          contains('/volume'), reason: 'english description (current locale)');
      expect(controller.search('loudness').hits, isEmpty,
          reason: 'the source comment is NOT a description (R6)');

      // The current-locale MUST tier: a Russian reader finds
      // the row by the Russian entry.
      final russian = await openController(locale: 'ru');
      final byRu = russian.search('Gromkost').hits;
      expect(byRu.map((hit) => hit.path), contains('/volume'));
      expect(byRu.firstWhere((hit) => hit.path == '/volume').description,
          'Gromkost', reason: 'the row shows the current-locale text');
      // The SHOULD tier: the descriptor default language also matches.
      expect(russian.search('Playback').hits.map((hit) => hit.path),
          contains('/volume'));
    });

    test('the MAY tier is opt-in', () async {
      final strict = await openController();
      expect(strict.search('Gromkost').hits, isEmpty,
          reason: 'a non-default language does not match by default');
      final wide = await openController(
          locale: 'de', languageMode: AisetSearchLanguageMode.allLanguages);
      expect(wide.search('Gromkost').hits.map((hit) => hit.path), contains('/volume'));
    });

    test('a placeholder is searchable as its token and '
        'never as a resolved value', () async {
      final store = AisetMemoryStorage(
          initialText: kDocument.replaceFirst('voice: "amy"', 'voice: "\${VOICE_NAME}"'));
      final controller = await openController(store: store);
      expect(controller.search('VOICE_NAME').hits.map((hit) => hit.path), contains('/voice'));
      expect(controller.search('amy').hits.map((hit) => hit.path), isNot(contains('/voice')),
          reason: 'the resolver answered nothing here, and the search shows no answer');
    });
  });

  group('SEC-01 at the controller surface', () {
    test('a principal without settings_read_secret gets NO secret '
        'value on any search surface', () async {
      final restricted = Principal.demo()
          .withoutPermissions([AisetPermission.readSecret]);
      final controller = await openController(principal: restricted);

      // The snapshot itself already hides the value.
      final rendered = [
        controller.search('Vkk'),
        controller.search('token'),
        controller.search('api'),
        controller.search('secret'),
      ].map(renderSearchRows).join();
      for (final needle in [kSecretMarker, ...markerPrefixes(kSecretMarker)]) {
        expect(rendered, isNot(contains(needle)),
            reason: 'the secret value or a prefix of it surfaced: $needle');
      }
      // Non-vacuity: the open values of the SAME document
      // are still found, so the scan above is not passing on an
      // empty result set.
      expect(controller.search('amy').hits.map((hit) => hit.path), contains('/voice'));
      expect(controller.snapshot!.rawSourceVisible, isFalse,
          reason: 'the projection hid the source; the search still ran');
    });

    test('the permitted principal sees the value but the row is '
        'flagged secret, which is amendment 44\'s mask cue', () async {
      final controller = await openController();
      final rows = controller.search('Vkk').hits;
      expect(rows.map((hit) => hit.path), contains('/api/token'));
      expect(rows.firstWhere((hit) => hit.path == '/api/token').secret, isTrue);
      final byKey = controller.search('token').hits;
      expect(byKey.firstWhere((hit) => hit.path == '/api/token').secret, isTrue);
    });
  });

  group('revealPath (never a storage poke)', () {
    test('an open path resolves to identity and source position', () async {
      final controller = await openController();
      final reveal = controller.revealPath('/voice');
      expect(reveal.found, isTrue);
      expect(reveal.declared, isTrue);
      expect(reveal.identity, isNotNull);
      expect(reveal.line, isNotNull);
      expect(reveal.snapshotRevision, controller.snapshot!.sourceRevision);
    });

    test('a path inside a hidden secret answers redacted with the '
        'stable reason, and an absent/undeclared path says so', () async {
      final restricted =
          Principal.demo().withoutPermissions([AisetPermission.readSecret]);
      final controller = await openController(principal: restricted);
      final hidden = controller.revealPath('/api/token');
      expect(hidden.found, isFalse);
      expect(hidden.redacted, isTrue);
      expect(hidden.reason, AisetRevealReason.redactedSecret);
      expect(hidden.identity, isNull, reason: 'no source position is exposed');

      final absent = controller.revealPath('/extra');
      expect(absent.found, isFalse);
      expect(absent.declared, isTrue);
      expect(absent.redacted, isFalse);
      expect(absent.reason, AisetRevealReason.absent);
      final undeclared = controller.revealPath('/ghost');
      expect(undeclared.found, isFalse);
      expect(undeclared.declared, isFalse);
      expect(undeclared.reason, AisetRevealReason.undeclared);
    });

    test('reveal resolves against the CURRENT snapshot only: a path that '
        'disappeared with an external edit reports absent, and '
        'nothing was read', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      store.writeExternally(kDocument.replaceFirst('voice: "amy",', ''));
      expect(controller.revealPath('/voice').found, isTrue,
          reason: 'the controller still sits on its snapshot');
      await controller.reload();
      expect(controller.revealPath('/voice').found, isFalse);
      expect(controller.revealPath('/voice').reason, AisetRevealReason.absent);
    });
  });
}
