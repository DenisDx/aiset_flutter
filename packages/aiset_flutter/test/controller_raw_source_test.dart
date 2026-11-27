import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// Slice 4d (`SPEC.md` amendment 14, T-64): the headless half of the
// raw source view — `AisetEditorController.loadSource` and
// `AisetEditorController.loadDescriptorSource`.
//
// The rules pinned here:
//  * The source answer is the authorized snapshot's
//    LOSSLESS `sourceText` — the stored bytes with their comment
//    and formatting, verbatim, not the JSON5 candidate
//    re-encode the validate surface reports.
//  * The read is READ-ONLY and permission-honest:
//    `includeSecrets` never adds or removes a read (SEC-01:
//    both spellings answer from the principal's own projection), a
//    withheld source answers `null`, and the view never
//    introduces a second redaction.
//  * The descriptor answer is the REGISTERED source text and only
//    for a principal holding `settings_descriptor_raw` (the T-64
//    binding); without it, `null` — the section is absent upstream.
//  * A caller failure propagates as the service's
//    typed failure; a disposed controller throws like
//    every other command.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// [AisetPermission.all] without [drop]: the shapes the
  /// surfaces gate on.
  Principal without(List<String> drop) =>
      Principal('s4d-controller', AisetPermission.all.difference(drop.toSet()));

  group('loadSource (raw source view, SPEC.md amendment 14)', () {
    test('a fully-permitted reader gets the stored bytes verbatim, '
        'comment and formatting included', () async {
      final controller = await openController();
      final source = await controller.loadSource();
      expect(source, kDocument,
          reason: 'the answer is the lossless CST source text of the '
              'snapshot, not a re-encode');
      expect(source, contains('// the loudness knob'),
          reason: 'the source comment survives — the proof against '
              'a JSON5 candidate re-encode, which carries none');
      expect(source, contains(kSecretMarker),
          reason: 'a principal that may read the secret sees the real '
              'value in the source (the positive direction of the '
              'SEC-01 scan below)');
    });

    test('includeSecrets does NOT make the read permissionless and '
        'does NOT strip: both spellings answer identically '
        'for the same principal', () async {
      final reader = without([AisetPermission.readSecret]);
      final withheld = await (await openController(principal: reader))
          .loadSource(includeSecrets: true);
      expect(withheld, isNull,
          reason: 'even asked WITH secrets, a principal that may not read '
              'them gets no source — SEC-01 holds on this surface');

      final demo = await openController();
      expect(await demo.loadSource(includeSecrets: true),
          await demo.loadSource(),
          reason: 'for a secret reader both spellings answer from the '
              'same authorized snapshot');
    });

    test('a reader without readSecret gets NO source for '
        'a document that declares a secret — the redacted '
        'projection answer, not a local edit of the text', () async {
      final controller =
          await openController(principal: without([AisetPermission.readSecret]));
      final source = await controller.loadSource();
      expect(source, isNull);
      expect(controller.snapshot!.rawSourceVisible, isFalse,
          reason: 'the null mirrors the snapshot projection the service '
              'already produced (no new redaction mechanism)');
      // The trees still answer the open paths: the view is
      // gated, the document is not hidden whole.
      expect(controller.snapshot!.storedAt('/voice'), 'amy');
    });

    test('a reader WITH readSource but WITHOUT readSecret sees the open '
        'subtree source of a secret-free document — the '
        'withholding is per the projection, not per permission spelling',
        () async {
      // kDocument declares a secret, so the redacted projection
      // applies; a document WITHOUT any secret stays fully
      // visible to the same principal. Prove the
      // latter half with an open document over the same harness.
      final store = AisetMemoryStorage(initialText: '{ voice: "amy" }');
      final openDocDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { voice: { type: "string" } } } }
''';
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(store),
        documentId: 'open',
        principal: without([AisetPermission.readSecret]),
        descriptorSource: openDocDescriptor,
      ).run();
      final session = result.session;
      expect(session, isNotNull, reason: result.outcome.label);
      final controller = AisetEditorController.fromBootstrap(session!);
      expect(await controller.loadSource(), '{ voice: "amy" }');
    });

    test('a principal without readSource gets null even though the '
        'bootstrap loaded the document (the source surface gates like '
        'Export, not like the effective read)', () async {
      final effectiveReader = Principal('s4d-no-source', {
        AisetPermission.readEffective,
        AisetPermission.validate,
      });
      final controller = await openController(principal: effectiveReader);
      expect(controller.snapshot, isNotNull,
          reason: 'the editor itself loaded through readEffective');
      expect(await controller.loadSource(), isNull);
    });

    test('the source is the CURRENT snapshot, not a live store '
        'poke: an external rewrite only reaches the view through a '
        'reload', () async {
      // Pinned deliberately: the view shows "what was just
      // loaded" (the amendment-14 raw source contract), so an
      // external change cannot slip into the panel between two
      // reads without the editor's own Reload command.
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      store.writeExternally(kDocument.replaceFirst('voice: "amy"', 'voice: "finn"'));
      expect(await controller.loadSource(), isNot(contains('finn')),
          reason: 'the stale snapshot stands until the user reloads');
      final reloaded = await controller.reload();
      expect(reloaded.failure, isNull);
      expect(await controller.loadSource(), contains('voice: "finn"'),
          reason: 'and the reload is what adopts the external bytes');
    });

    test('a caller failure on the descriptor surface propagates the '
        'service NOT_FOUND typed failure — never a silent null',
        () async {
      // The reachable propagation shape: a bare-wired controller
      // whose documentId the service does not know. (The source method's
      // lazy-load branch is defensive only: both public ctors start with
      // a snapshot.)
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: AisetMemoryStorage(initialText: kDocument),
          descriptorSource: kDescriptor,
        ));
      final loaded = await service.load('cfg', principal: Principal.demo());
      final mismatched = AisetEditorController(
        service: service,
        documentId: 'ghost',
        principal: Principal.demo(),
        snapshot: loaded,
      );
      await expectLater(
          mismatched.loadDescriptorSource(),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.notFound)));
    });
  });

  group('loadDescriptorSource (settings_descriptor_raw binding, T-64)', () {
    test('the permitted principal gets the registered descriptor text '
        'verbatim', () async {
      final controller = await openController();
      expect(await controller.loadDescriptorSource(), kDescriptor,
          reason: 'the registration source, comment and formatting intact — '
              'not a re-encode of the compiled descriptor');
    });

    test('a principal without descriptorRaw gets null and nothing throws — '
        'the section is absent upstream', () async {
      final controller = await openController(
          principal: without([AisetPermission.descriptorRaw]));
      expect(await controller.loadDescriptorSource(), isNull);
    });

    test('the permission is independent of the secret read: without '
        'readSecret but with descriptorRaw the descriptor still '
        'answers, and the source still does not', () async {
      final controller = await openController(
          principal: without([AisetPermission.readSecret]));
      expect(await controller.loadDescriptorSource(), kDescriptor,
          reason: 'a descriptor holds no configured value (SEC-01 does not '
              'apply to metadata)');
      expect(await controller.loadSource(), isNull,
          reason: 'the two views gate independently');
    });

    test('after dispose every raw-view command throws like the rest of '
        'the controller', () async {
      final controller = await openController();
      controller.dispose();
      await expectLater(
          controller.loadSource(),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.badRequest)));
      await expectLater(
          controller.loadDescriptorSource(),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.badRequest)));
    });
  });
}
