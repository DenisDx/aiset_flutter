/// Stage-4 slice 4d: the raw descriptor view primitive
/// `AisetService.descriptorSourceOf` (`SPEC.md` amendment 14's
/// "raw descriptor view", the `settings_descriptor_raw` binding of
/// T-64/R2-07).
///
/// What is pinned here is the primitive and nothing else:
///
/// * **The answer is the registered SOURCE text.** The exact bytes the
///   host passed to `AisetDocumentRegistration.descriptorSource` —
///   comments and formatting included, never a re-encode of the
///   compiled descriptor.
/// * **The permission is enforced.** `settings_descriptor_raw` was
///   declared and unenforced since stage 2 (T-64); a principal without
///   it gets the same `FORBIDDEN` every other denied permission gets,
///   thrown before any answer. The descriptor is metadata (titles,
///   defaults, pointers — never a configured value), so a principal
///   WITHOUT the secret-read permission still gets it when it HOLDS
///   `descriptorRaw`: the two permissions are independent.
/// * **Caller errors keep their precedence**, exactly like every other
///   service surface: an unregistered document id is `NOT_FOUND` even
///   for a fully permitted principal, and the id check runs BEFORE
///   the permission check, so an unknown document never tells the
///   caller which permissions would have sufficed.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python, no
/// `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The descriptor source text, verbatim. The comment and the
/// multi-line shape are the point: a re-encode carries neither.
const String descriptorSource = '''
{
  // registered bytes must survive verbatim
  descriptor_version: "1.0",
  project: "s4d",
  config_version: "1",
  root: {
    type: "object",
    children: { a: { type: "int", default: 1, title: "A" } },
  }
}
''';

const String storedSource = '{ a: 2 }';

/// The service over one memory store, as the Export suite builds it:
/// nothing is pre-loaded — the descriptor source is registration data,
/// not document state.
AisetService harness() => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: AisetMemoryStorage(initialText: storedSource),
    descriptorSource: descriptorSource,
  ));

/// The principal holding exactly [keep] permission names.
Principal principalWith(List<String> keep) => Principal('s4d', keep.toSet());

/// Runs [body] expecting the typed [AisetFailure] with [code].
void expectFailure(void Function() body, String code) {
  try {
    body();
    fail('expected an AisetFailure with code $code');
  } on AisetFailure catch (failure) {
    expect(failure.code, code);
  }
}

void main() {
  group('descriptorSourceOf (SPEC.md amendment 14, settings_descriptor_raw)',
      () {
    test('the permitted principal gets the registered source verbatim', () {
      final service = harness();
      expect(service.descriptorSourceOf(doc, principal: Principal.demo()),
          descriptorSource,
          reason: 'the comment and the multi-line shape survive: this is '
              'the registration data, not a re-encode of the compiled '
              'descriptor');
      // The compiled descriptor is a DIFFERENT shape; pinning
      // that the answer is not derived from it.
      expect(service.descriptorOf(doc).revision, isNotEmpty);
    });

    test('a principal without settings_descriptor_raw is refused with '
        'FORBIDDEN and gets no text', () {
      final service = harness();
      final withoutRaw = principalWith([
        AisetPermission.readSource,
        AisetPermission.readEffective,
        AisetPermission.validate,
      ]);
      expectFailure(
          () => service.descriptorSourceOf(doc, principal: withoutRaw),
          AisetErrorCode.forbidden);
    });

    test('the permission is independent of the secret read: a reader '
        'WITHOUT settings_read_secret still gets the descriptor '
        'source when it holds settings_descriptor_raw', () {
      final service = harness();
      final reader = principalWith([
        AisetPermission.readSource,
        AisetPermission.readEffective,
        AisetPermission.descriptorRaw,
      ]);
      expect(reader.has(AisetPermission.readSecret), isFalse);
      expect(service.descriptorSourceOf(doc, principal: reader),
          descriptorSource,
          reason: 'a descriptor declares titles, defaults and pointers and '
              'holds no configured value, so the SEC-01 projection does not '
              'apply to it');
    });

    test('an unregistered document id is NOT_FOUND before the permission '
        'check, so an unknown document never leaks a permission hint',
        () {
      final service = harness();
      final none = Principal.none('s4d-anon');
      expectFailure(() => service.descriptorSourceOf('ghost', principal: none),
          AisetErrorCode.notFound);
      // And the permitted-formatted caller of an unknown id too.
      expectFailure(
          () => service.descriptorSourceOf('ghost', principal: Principal.demo()),
          AisetErrorCode.notFound);
    });

    test('the read is read-only: it changes neither the stored bytes nor '
        'the cached snapshot', () async {
      final service = harness();
      final before = await service.load(doc, principal: Principal.demo());
      service.descriptorSourceOf(doc, principal: Principal.demo());
      final after = await service.load(doc, principal: Principal.demo());
      expect(after.sourceText, before.sourceText);
      expect(after.sourceRevision, before.sourceRevision);
      expect(after.descriptorRevision, before.descriptorRevision);
    });
  });
}
