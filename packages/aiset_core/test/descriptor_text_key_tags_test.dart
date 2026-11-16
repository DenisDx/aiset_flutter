import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The stable translation key of `SPEC_.md` amendment 46 and the
/// open-standard language-tag grammar of amendment 43.
///
/// The amendment-41 behavior these two amendments qualify stays pinned by
/// `descriptor_text_test.dart`, which runs unmodified; this file adds only
/// the `key` member, the resolution matrix around it, the tag grammar and
/// the RFC 4647 lookup chain. The shared corpus keeps its plain-wrapper
/// expectation
/// (`fixtures/python_compat/descriptor_validate/description_object_form.json`)
/// because the Python side learns `key` and the lenient grammar later:
/// `local_aiset_python_notes_1.md` F2/F3 record that in the compatibility
/// window the Python side follows the open standard adopted here.
void main() {
  /// A wrapper carrying a translation key.
  Map<String, Object?> keyedWrapper({
    String key = 'settings.retries',
    String defaultLanguage = 'en',
    Map<String, Object?> text = const {
      'en': 'Retry count',
      'ru': 'Число попыток',
    },
  }) =>
      {
        'default': defaultLanguage,
        'text': text,
        'key': key,
      };

  /// Reads [value] as descriptor text and fails on any diagnostic.
  DescriptorText readClean(Object? value) => readDescriptorText(
        value,
        path: '/root/children/a/description',
        report: (path, message, _) =>
            fail('unexpected diagnostic at $path: $message'),
      )!;

  /// The paths readDescriptorText reported for [value].
  List<String> issuesPathsOf(Object? value) {
    final reported = <String>[];
    readDescriptorText(
      value,
      path: '/root/children/a/description',
      report: (path, _, _) => reported.add(path),
    );
    return reported;
  }

  group('translation key (SPEC_.md 46)', () {
    test('key is an optional member of the wrapper', () {
      final text = readClean({
        'default': 'en',
        'text': {'en': 'Retry count'},
      });
      expect(text, isA<LocalizedText>());
      expect(text.translationKey, isNull);
    });

    test('a wrapper with key is read and carries it', () {
      final text = readClean(keyedWrapper()) as LocalizedText;
      expect(text.key, equals('settings.retries'));
      expect(text.translationKey, equals('settings.retries'));
      expect(text.defaultText, equals('Retry count'));
      expect(text.entries.keys, equals(['en', 'ru']));
    });

    test('a translation key is opaque and need not name a language', () {
      // A dot-separated dotted identifier, which is not a
      // well-formed language tag at all: `key` is read as text,
      // never normalized.
      final text = readClean(keyedWrapper(key: 'settings.retries@v2')) as LocalizedText;
      expect(text.key, equals('settings.retries@v2'));
      expect(text.entries.keys, isNot(contains('settings.retries@v2')));
      expect(normalizeLanguageTagOrNull(text.key!), isNull,
          reason: 'the member is a key, not a tag');
    });

    test('the recognized member set is exactly { default, text, key }', () {
      expect(DescriptorGrammar.localizedTextKeys,
          equals(const {'default', 'text', 'key'}));
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x'},
          }),
          isEmpty);
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x'},
            'key': 'k',
          }),
          isEmpty);
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x'},
            'keys': 'k',
          }),
          contains('/root/children/a/description/keys'));
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x'},
            'description_key': 'k',
          }),
          contains('/root/children/a/description/description_key'),
          reason: 'the member is `key` inside the wrapper, not `description_key`');
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x'},
            'defualt': 'en',
          }),
          contains('/root/children/a/description/defualt'),
          reason: 'amendment 41 R9 still refuses an unrecognized member');
    });

    test('a non-string key is one diagnostic at /key', () {
      var calls = 0;
      final text = readDescriptorText(
        {
          'default': 'en',
          'text': {'en': 'x'},
          'key': 5,
        },
        path: '/d',
        report: (path, message, wrongValueType) {
          calls++;
          expect(path, equals('/d/key'));
          expect(message, isNotEmpty);
          expect(wrongValueType, isFalse,
              reason: 'the wrapper is present but malformed inside, '
                  'exactly like a malformed default');
        },
      );
      expect(text, isNull);
      expect(calls, equals(1));
    });

    test('an empty key is one diagnostic at /key', () {
      final paths = issuesPathsOf({
        'default': 'en',
        'text': {'en': 'x'},
        'key': '',
      });
      expect(paths, equals(['/root/children/a/description/key']));
    });

    test('a bad key is an INVALID_STRUCTURE error with a source position', () {
      final diagnostic = validateDescriptor('{ descriptor_version: "1.0",'
          ' root: { type: "object", children: { a: { type: "int",'
          ' description: { default: "en", text: { en: "x" }, key: 5 } } } } }');
      final issue = diagnostic.issues.single;
      expect(issue.code, equals('INVALID_STRUCTURE'));
      expect(issue.severity, equals(DescriptorSeverity.error));
      expect(issue.path, equals('/root/children/a/description/key'));
      expect(diagnostic.valid, isFalse);
      expect(issue.line, isNotNull, reason: 'the diagnostic stays positioned');
      expect(issue.column, isNotNull);
    });

    test('a good key compiles and the node carries it', () {
      final compiled = compileDescriptor('''
{
  descriptor_version: "1.0",
  root: { type: "object", children: {
    retries: {
      type: "int",
      description: { default: "en", text: { en: "Retry count", ru: "Число попыток" },
                     key: "settings.retries" },
    },
  } },
}
''');
      final text = compiled.nodeAt('/retries')!.description!;
      expect(text.translationKey, equals('settings.retries'));
      expect(text.resolve(language: 'ru'), equals('Число попыток'));
    });

    test('the key identifies the text, not the node', () {
      // Two nodes under different paths MAY share one key
      // (one glossary entry, many fields), and a key carries no
      // path, so moving a node cannot orphan its translations.
      final compiled = compileDescriptor('''
{
  descriptor_version: "1.0",
  root: { type: "object", children: {
    a: { type: "int", description: { key: "glossary.count", text: { en: "Count" } } },
    b: { type: "object", children: {
      c: { type: "int", description: { key: "glossary.count", text: { en: "Count" } } },
    } },
  } },
}
''');
      final firstNode = compiled.nodeAt('/a')!;
      final secondNode = compiled.nodeAt('/b/c')!;
      final first = firstNode.description!;
      final second = secondNode.description!;
      expect(first.translationKey, equals('glossary.count'));
      expect(second.translationKey, equals('glossary.count'));
      expect(firstNode.path, isNot(equals(secondNode.path)),
          reason: 'the key is the same while the node paths differ');
      expect(first, equals(second));
    });

    test('a key survives the document default language choice', () {
      final text = readDescriptorText(
        {
          'text': {'ru': 'Число попыток'},
          'key': 'settings.retries',
        },
        path: '/d',
        report: (_, _, _) {},
        defaultLanguage: 'ru',
      )!;
      expect(text.translationKey, equals('settings.retries'));
      expect(text.defaultText, equals('Число попыток'));
    });
  });

  group('equality and hash carry the key', () {
    test('two wrappers differing only in key are unequal', () {
      final withKey = readClean(keyedWrapper());
      final withoutKey = readClean({
        'default': 'en',
        'text': {'en': 'Retry count', 'ru': 'Число попыток'},
      });
      expect(withKey, isNot(equals(withoutKey)));
      expect(withKey.hashCode, isNot(equals(withoutKey.hashCode)));
    });

    test('two wrappers with different keys are unequal', () {
      const a = LocalizedText(
          entries: {'en': 'x'}, defaultLanguage: 'en', key: 'k1');
      const b = LocalizedText(
          entries: {'en': 'x'}, defaultLanguage: 'en', key: 'k2');
      const noKey = LocalizedText(entries: {'en': 'x'}, defaultLanguage: 'en');
      expect(a, isNot(equals(b)));
      expect(a.hashCode, isNot(equals(b.hashCode)));
      expect(a, isNot(equals(noKey)));
      expect(noKey, equals(noKey));
    });

    test('the same text and key compare equal with a stable hash', () {
      LocalizedText make() => const LocalizedText(
          entries: {'en': 'x', 'ru': 'у'},
          defaultLanguage: 'en',
          declaredDefault: 'en',
          key: 'settings.retries');
      expect(make(), equals(make()));
      expect(make().hashCode, equals(make().hashCode));
      expect(make().toString(), contains('settings.retries'));
    });

    test('a wrapper without a key keeps its amendment-41 equality', () {
      final first = readClean({
        'default': 'en',
        'text': {'en': 'x', 'ru': 'у'},
      });
      final second = readClean({
        'default': 'en',
        'text': {'en': 'x', 'ru': 'у'},
      });
      expect(first, equals(second));
      expect(first.hashCode, equals(second.hashCode));
    });
  });

  group('resolution order (SPEC_.md 46)', () {
    test('step 1: the translation of the key beats the active-locale entry', () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({'settings.retries@ru': 'TRANSLATED'});
      expect(text.resolve(language: 'ru', translator: host.call),
          equals('TRANSLATED'));
      expect(host.calls, equals(['settings.retries@ru']));
    });

    test('step 2: a key miss falls through to the active-locale entry', () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({});
      expect(text.resolve(language: 'ru', translator: host.call),
          equals('Число попыток'));
      // The object entry ends the walk: the default language is
      // never offered to the translator afterwards.
      expect(host.calls, equals(['settings.retries@ru']));
    });

    test('step 3: with no active-locale entry the key beats the default entry',
        () {
      final text = readClean(keyedWrapper());
      final host =
          _FakeTranslator({'settings.retries@en': 'DEFAULT-TRANSLATED'});
      expect(text.resolve(language: 'de', translator: host.call),
          equals('DEFAULT-TRANSLATED'));
      expect(host.calls, equals(['settings.retries@de', 'settings.retries@en']));
    });

    test('step 4: a key with no translation at all falls to the default entry',
        () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({});
      expect(text.resolve(language: 'de', translator: host.call),
          equals('Retry count'));
      expect(host.calls, equals(['settings.retries@de', 'settings.retries@en']));
    });

    test('step 5: a plain string resolves unchanged with no translator', () {
      const text = PlainText('Retry count');
      expect(text.resolve(), equals('Retry count'));
      expect(text.resolve(language: 'ru'), equals('Retry count'));
    });

    test('step 2 uses the amendment-43 lookup chain for the locale', () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({});
      expect(text.resolve(language: 'ru-RU', translator: host.call),
          equals('Число попыток'));
      expect(text.resolve(language: 'en-GB', translator: host.call),
          equals('Retry count'));
    });

    test('a plain string with a translator attached to the literal text still '
        'works: the compatibility path amendment 46 keeps', () {
      const text = PlainText('Retry count');
      final host = _FakeTranslator({'Retry count@ru': 'Число попыток'});
      expect(text.resolve(language: 'ru', translator: host.call),
          equals('Число попыток'));
      expect(host.calls, equals(['Retry count@ru']));
      expect(text.resolve(language: 'de', translator: host.call),
          equals('Retry count'));
      expect(text.translationKey, equals('Retry count'));
    });

    test('an object without a key behaves exactly as under amendment 41', () {
      final text = readClean({
        'default': 'en',
        'text': {'en': 'Retry count', 'ru': 'Число попыток'},
      });
      final host = _FakeTranslator({'anything@ru': 'MUST NOT BE USED'});
      expect(text.resolve(language: 'ru', translator: host.call),
          equals('Число попыток'));
      expect(text.resolve(language: 'de', translator: host.call),
          equals('Retry count'));
      expect(host.calls, isEmpty,
          reason: 'the translator is addressed by key and this text has none');
    });

    test('a value produced at one step is never fed to a later step', () {
      // Step 1 returns exactly the text the `ru` object entry
      // holds; if the walk continued, the step-3 call would show.
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({
        'settings.retries@ru': 'Число попыток',
        'settings.retries@en': 'SECOND',
      });
      expect(text.resolve(language: 'ru', translator: host.call),
          equals('Число попыток'));
      expect(host.calls, equals(['settings.retries@ru']),
          reason: 'step 1 answered; steps 2, 3 and 4 do not run');
    });

    test('an empty translation is no answer and the walk continues', () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({'settings.retries@de': ''});
      expect(text.resolve(language: 'de', translator: host.call),
          equals('Retry count'));
      expect(host.calls, equals(['settings.retries@de', 'settings.retries@en']));
    });

    test('a locale-unaware reader gets the default-language text, untranslated',
        () {
      // Amendment 41 keeps this: a command-line tool or log line still gets a
      // plain string, and amendment 46 adds no translator step
      // before a locale exists.
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({'settings.retries@en': 'TRANSLATED'});
      expect(text.resolve(translator: host.call), equals('Retry count'));
      expect(text.defaultText, equals('Retry count'));
      expect(host.calls, isEmpty);
    });

    test('resolveDescription passes the translator through to the key', () {
      final text = readClean(keyedWrapper());
      final host = _FakeTranslator({'settings.retries@ru': 'TRANSLATED'});
      expect(
          resolveDescription(
              field: text,
              commentText: 'comment',
              language: 'ru',
              translator: host.call),
          equals('TRANSLATED'));
    });

    test('a comment is still never translated, even beside a keyed field', () {
      final host = _FakeTranslator({'How many times to retry@ru': 'TRANSLATED'});
      expect(
          resolveDescription(
              commentText: 'How many times to retry',
              language: 'ru',
              translator: host.call),
          equals('How many times to retry'));
      expect(host.calls, isEmpty);
    });
  });

  group('language tag grammar (SPEC_.md 43)', () {
    test('the required tag set is accepted and normalized', () {
      expect(normalizeLanguageTagOrNull('en'), equals('en'));
      expect(normalizeLanguageTagOrNull('ru'), equals('ru'));
      expect(normalizeLanguageTagOrNull('yue'), equals('yue'));
      expect(normalizeLanguageTagOrNull('zh-Hant'), equals('zh-Hant'));
      expect(normalizeLanguageTagOrNull('sr-Latn-RS'), equals('sr-Latn-RS'));
      expect(normalizeLanguageTagOrNull('x-priv'), equals('x-priv'));
      expect(normalizeLanguageTagOrNull('english'), equals('english'));
    });

    test('the required malformed tags are rejected', () {
      for (final tag in ['e', 'abcd', '9x', 'en-']) {
        expect(normalizeLanguageTagOrNull(tag), isNull,
            reason: 'accepted "$tag"');
      }
    });

    test('case is normalized per the standard', () {
      expect(normalizeLanguageTagOrNull('EN'), equals('en'));
      expect(normalizeLanguageTagOrNull('ENGLISH'), equals('english'));
      expect(normalizeLanguageTagOrNull('EN-us'), equals('en-US'));
      expect(normalizeLanguageTagOrNull('zh-hant'), equals('zh-Hant'));
      expect(normalizeLanguageTagOrNull('ZH-HANS-CN'), equals('zh-Hans-CN'));
      expect(normalizeLanguageTagOrNull('SR-lATN-rs'), equals('sr-Latn-RS'));
      expect(normalizeLanguageTagOrNull('X-PRIV'), equals('x-priv'));
      expect(normalizeLanguageTagOrNull('en_gb'), isNull,
          reason: 'an underscore is not a subtag separator');
    });

    test('a 5-8 letter primary is accepted and a 4-letter one is not', () {
      for (final tag in ['ab', 'abc', 'abcde', 'abcdefg', 'abcdefgh']) {
        expect(normalizeLanguageTagOrNull(tag), equals(tag),
            reason: '"$tag" is a well-formed primary subtag');
      }
      // RFC 5646 reserves the `4ALPHA` production for future use and
      // registers no subtag with it, so a four-letter primary names
      // nothing and is refused rather than silently accepted.
      expect(normalizeLanguageTagOrNull('abcd'), isNull);
      expect(normalizeLanguageTagOrNull('abcdefghi'), isNull);
      expect(normalizeLanguageTagOrNull('english-US'), equals('english-US'));
      expect(
          normalizeLanguageTagOrNull('english-Latn'), equals('english-Latn'));
    });

    test('script and region keep their structural rules', () {
      expect(normalizeLanguageTagOrNull('en-Latn-US'), equals('en-Latn-US'));
      expect(normalizeLanguageTagOrNull('en-419'), equals('en-419'),
          reason: 'a region may be three digits');
      expect(normalizeLanguageTagOrNull('en-19'), isNull,
          reason: 'two digits are neither a region nor a variant');
      expect(normalizeLanguageTagOrNull('en-Latn-Latn'), isNull,
          reason: 'only one script subtag exists, and a second '
              'four-letter subtag is neither a script nor a variant');
      expect(normalizeLanguageTagOrNull('en-Latn-US-US'), isNull);
    });

    test('private use follows the standard shape', () {
      expect(normalizeLanguageTagOrNull('x-priv'), equals('x-priv'));
      expect(normalizeLanguageTagOrNull('x-priv-FOO'), equals('x-priv-foo'));
      expect(normalizeLanguageTagOrNull('en-x-priv'), equals('en-x-priv'));
      expect(normalizeLanguageTagOrNull('x-privatetagtoolong'), isNull);
      expect(normalizeLanguageTagOrNull('x'), isNull,
          reason: 'a lone singleton is not a tag');
      expect(normalizeLanguageTagOrNull('x-'), isNull);
    });

    test('a variant and an extension still parse', () {
      expect(normalizeLanguageTagOrNull('de-1996'), equals('de-1996'));
      expect(normalizeLanguageTagOrNull('de-Latn-1901'), equals('de-Latn-1901'));
      expect(normalizeLanguageTagOrNull('en-a-bbb-x-a'), equals('en-a-bbb-x-a'));
      expect(normalizeLanguageTagOrNull('en-US-POSIX'),
          equals('en-US-posix'),
          reason: 'a 5-8 character variant is well-formed even '
              'unregistered: the standard separates well-formed from '
              'valid, and this product checks the syntax only');
    });

    test('normalizeLanguageTag throws for a malformed tag', () {
      expect(() => normalizeLanguageTag('abcd'), throwsFormatException);
      expect(() => normalizeLanguageTag('e'), throwsFormatException);
      expect(normalizeLanguageTag('ENGLISH'), equals('english'));
    });

    test('a malformed tag inside text is still a descriptor error', () {
      expect(
          issuesPathsOf({
            'default': 'en',
            'text': {'en': 'x', 'abcd': 'y'},
          }),
          contains('/root/children/a/description/text/abcd'));
      expect(
          () => compileDescriptor('{ descriptor_version: "1.0",'
              ' root: { type: "object", children: { a: { type: "int",'
              ' description: { default: "en", text: { abcd: "x" } } } } } }'),
          throwsA(isA<DescriptorException>()));
    });

    test('a lenient tag is accepted as a wrapper entry and as a default', () {
      final text = readDescriptorText(
        {
          'default': 'english',
          'text': {'english': 'Count', 'yue': '數'},
          'key': 'glossary.count',
        },
        path: '/d',
        report: (_, _, _) {},
        defaultLanguage: 'english',
      )!;
      expect(text.defaultText, equals('Count'));
      expect(text.resolve(language: 'ENGLISH'), equals('Count'));
      expect(text.resolve(language: 'yue-Hant'), equals('數'));
    });

    test('a tag written in a different case resolves to the same entry', () {
      final text = readClean({
        'default': 'EN',
        'text': {'ZH-HANS-CN': 'x', 'EN': 'Retry count'},
      });
      expect(text.resolve(language: 'zh-Hans-CN'), equals('x'));
      expect(text.resolve(language: 'ZH-Hans-cn'), equals('x'));
      expect(text.resolve(language: 'zh'), equals('Retry count'),
          reason: 'the chain goes down, never up: an entry for '
              'zh-Hans-CN does not answer a request for plain zh');
    });
  });

  group('lookup chain (SPEC_.md 43)', () {
    test('trailing subtags drop off one at a time', () {
      expect(lookupTags('ru-RU'), equals(['ru-RU', 'ru']));
      expect(lookupTags('zh-Hans-CN'), equals(['zh-Hans-CN', 'zh-Hans', 'zh']));
      expect(lookupTags('sr-Latn-RS'), equals(['sr-Latn-RS', 'sr-Latn', 'sr']));
      expect(lookupTags('en'), equals(['en']));
      expect(lookupTags('english'), equals(['english']));
      expect(lookupTags('EN-us'), equals(['en-US', 'en']));
    });

    test('nothing is inferred between a language and a script', () {
      // `yue` never resolves through `zh`, and `zh-Hant` is
      // not a stand-in for Cantonese.
      expect(lookupTags('yue'), equals(['yue']));
      expect(lookupTags('yue-Hant'), equals(['yue-Hant', 'yue']));
      expect(lookupTags('yue-Hant'), isNot(contains('zh-Hant')));
      expect(lookupTags('yue-Hant'), isNot(contains('zh')));
      expect(lookupTags('zh-Hant'), equals(['zh-Hant', 'zh']));
    });

    test('a truncation never lands on a singleton prefix', () {
      expect(lookupTags('en-a-bbb'), equals(['en-a-bbb', 'en']));
      expect(lookupTags('en-x-priv'), equals(['en-x-priv', 'en']));
    });

    test('a malformed locale has no lookup chain', () {
      expect(lookupTags('not a tag'), isEmpty);
      expect(lookupTags(''), isEmpty);
      expect(lookupTags('en-'), isEmpty);
    });

    test('Cantonese resolves only through its own subtags', () {
      final text = readClean({
        'default': 'zh',
        'text': {'zh-Hant': 'Traditional', 'zh': 'Chinese', 'yue': '廣東話'},
      });
      expect(text.resolve(language: 'zh-Hant-TW'), equals('Traditional'));
      expect(text.resolve(language: 'yue-Hant'), equals('廣東話'),
          reason: 'yue-Hant truncates to yue');
      expect(text.resolve(language: 'yue'), equals('廣東話'));
      expect(text.resolve(language: 'yue-Hans'), equals('廣東話'));
      // And the reverse never happens: a request for plain Chinese
      // does not pick up a Traditional-Chinese entry.
      expect(text.resolve(language: 'zh'), equals('Chinese'));
    });
  });

  group('revision input is untouched by the key', () {
    test('descriptorRevision is still the digest of the source bytes', () {
      // Amendment 46 must not perturb the compare-and-set token: the
      // revision is a hash of the source text, never of parsed
      // text objects, so adding `key` to the model changes
      // nothing about how a revision is computed.
      const source = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "int", description: { default: "en",'
          ' text: { en: "Retry count" }, key: "settings.retries" } } } } }';
      expect(descriptorRevision(source),
          equals('sha256:${sha256Hex(utf8.encode(source)).substring(0, 32)}'));
      expect(descriptorRevision(source),
          equals(compileDescriptor(source).revision));
      expect(
          descriptorRevision(source), matches(RegExp(r'^sha256:[0-9a-f]{32}$')));
    });

    test('a key change is a source change, and no key means no perturbation',
        () {
      const withKey = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "int", description: { default: "en",'
          ' text: { en: "Retry count" }, key: "k" } } } } }';
      const otherKey = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "int", description: { default: "en",'
          ' text: { en: "Retry count" }, key: "other" } } } } }';
      const noKey = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "int", description: { default: "en",'
          ' text: { en: "Retry count" } } } } } }';
      expect(
          descriptorRevision(withKey), isNot(equals(descriptorRevision(otherKey))));
      expect(
          descriptorRevision(withKey), isNot(equals(descriptorRevision(noKey))));
      // A descriptor without a key resolves exactly as before,
      // whether or not a host translator is attached.
      final host = _FakeTranslator({'anything': 'NOPE'});
      final text = compileDescriptor(noKey).nodeAt('/a')!.description!;
      expect(text.translationKey, isNull);
      expect(text.resolve(language: 'en', translator: host.call),
          equals('Retry count'));
      expect(text.defaultText, equals('Retry count'));
    });
  });
}

/// A host translator over a fixed table, recording every call as
/// `key@language` so the resolution order is observable.
final class _FakeTranslator {
  _FakeTranslator(this.table);

  final Map<String, String> table;
  final List<String> calls = [];

  /// Matches [DescriptorTranslator] as a method tear-off.
  String? call(String key, String language) {
    calls.add('$key@$language');
    return table['$key@$language'];
  }
}
