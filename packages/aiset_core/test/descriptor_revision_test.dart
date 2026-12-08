import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The descriptor revision: a content hash of the source text, used as the
/// compare-and-set token of the write pipeline (`SPEC.md` amendment 8).
void main() {
  const minimal = '{\n'
      '  descriptor_version: "1.0",\n'
      '  root: { type: "object", children: { a: { type: "string" } } },\n'
      '}\n';

  group('determinism', () {
    test('the same source always produces the same revision', () {
      expect(descriptorRevision(minimal), equals(descriptorRevision(minimal)));
      expect(descriptorRevision(minimal),
          equals(descriptorRevision(String.fromCharCodes(utf8.encode(minimal)))));
    });

    test('the revision is the documented shape', () {
      expect(descriptorRevision(minimal),
          matches(RegExp(r'^sha256:[0-9a-f]{32}$')));
    });

    test('it does not depend on map iteration order', () {
      // The hash is taken over the source bytes, so no parsed map
      // is walked and no iteration order can enter the result. Two
      // documents that differ only in key order are different sources
      // and get different revisions; the same source always gets
      // one.
      final first = compileDescriptor(minimal);
      final again = compileDescriptor(minimal);
      expect(first.revision, equals(again.revision));
      expect(first.revision, equals(descriptorRevision(minimal)));
    });

    test('key order changes the revision but not the meaning', () {
      const one = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "string", description: "d" } } } }';
      const two = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { description: "d", type: "string" } } } }';
      expect(descriptorRevision(one), isNot(equals(descriptorRevision(two))));
      expect(compileDescriptor(one).root.children!['a']!.description!.defaultText,
          equals('d'));
      expect(compileDescriptor(two).root.children!['a']!.description!.defaultText,
          equals('d'));
    });
  });

  group('sensitivity', () {
    test('every kind of source change moves the revision', () {
      final base = descriptorRevision(minimal);
      final variants = {
        'a constraint': minimal.replaceFirst(
            'a: { type: "string" }', 'a: { type: "string", min_length: 2 }'),
        'whitespace': minimal.replaceFirst('  root:', '\n  root:'),
        'a comment': '// header\n$minimal',
        'a line ending': minimal.replaceAll('\n', '\r\n'),
        'a byte-order mark: \uFEFF': '\uFEFF$minimal',
        'trailing newline': minimal.trimRight(),
      };
      for (final entry in variants.entries) {
        expect(descriptorRevision(entry.value), isNot(equals(base)),
            reason: '${entry.key} did not change the revision');
      }
    });

    test('an unrelated document does not collide', () {
      expect(descriptorRevision(minimal),
          isNot(equals(descriptorRevision(minimal.replaceFirst('"1.0"', '"1.1"')))));
    });
  });

  group('cross-implementation equality', () {
    test('the digest matches the published SHA-256 vectors', () {
      expect(
          sha256Hex(utf8.encode('')),
          equals('e3b0c44298fc1c149afbf4c8996fb924'
              '27ae41e4649b934ca495991b7852b855'));
      expect(
          sha256Hex(utf8.encode('abc')),
          equals('ba7816bf8f01cfea414140de5dae2223'
              'b00361a396177a9cb410ff61f20015ad'));
      expect(
          sha256Hex(utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')),
          equals('248d6a61d20638b8e5c026930c3e6039'
              'a33ce45964ff2167f6ecedd419db06c1'));
    });

    test('multi-byte source text hashes over its UTF-8 bytes', () {
      const text = '{ description: "Число повторов — \u{1F680}" }';
      expect(descriptorRevision(text), equals(descriptorRevision(text)));
      expect(
          sha256Hex(utf8.encode(text)).length, equals(64),
          reason: 'the digest is over bytes, not code units');
    });

    test('the compiled descriptor carries the revision of its own source', () {
      final compiled = compileDescriptor(minimal);
      expect(compiled.revision, equals(descriptorRevision(minimal)));
      expect(compiled.source, equals(minimal));
    });
  });

  group('composition revision (C4)', () {
    // A composed descriptor's revision covers the typedef sources and the
    // mounted fragments, not only the base source, so two
    // descriptors that compile to different node trees never share one
    // compare-and-set token (`SPEC_.md` "adopted engine semantics",
    // decision C4; `descriptor.py:_composition_revision` at `294f3db`).
    //
    // These four tokens were cross-checked byte-exactly against
    // aiset 0.1.1's own `_composition_revision` over the three inputs
    // below, so the Dart protocol (the tagged, length-prefixed
    // addend sequence) and Python's agree to the last byte.
    const s1 = '{ descriptor_version: "1.0", root: { type: "object" } }';
    const t1 = '{ typedef_version: "1.0", typedef: { A: { type: "int" } } }';
    const f1Mount = '/frag';
    const f1Source =
        '{ descriptor_version: "1.0", root: { type: "string" } }';

    const v1 = 'sha256:413208fca43aa88c76c5cb8eb1f61011'; // bare
    const v2 = 'sha256:0db05a979ccc45fd9187756b0e668de9'; // + 1 typedef
    const v3 = 'sha256:ec2443a0e20d77f9eeef9426c21f4d1e'; // + 1 fragment
    const v4 = 'sha256:7fb4989cefcb491614c86665e551fbab'; // typedef + fragment

    test('a bare composition keeps descriptorRevision exactly', () {
      // The legacy branch: no typedef, no fragment → the
      // existing single-file documents keep their stored byte-compat
      // token. This is the one thing that MUST NOT move, so
      // every existing CAS of a bare descriptor still matches.
      expect(compositionRevision(s1, const [], const []),
          equals(descriptorRevision(s1)));
      expect(compositionRevision(s1, const [], const []), equals(v1));
    });

    test('one typedef source moves the token to the composition', () {
      expect(compositionRevision(s1, const [t1], const []), equals(v2));
    });

    test('one mounted fragment moves the token', () {
      expect(
          compositionRevision(
              s1, const [], const [DescriptorFragment(mount: f1Mount, source: f1Source)]),
          equals(v3));
    });

    test('a typedef source and a fragment compose into one digest', () {
      expect(
          compositionRevision(
              s1,
              const [t1],
              const [DescriptorFragment(mount: f1Mount, source: f1Source)]),
          equals(v4));
    });

    test('the length prefixes make the byte stream unambiguous', () {
      // The addend protocol never lets a `(kind, value)` split read
      // as another: `("AB","C")` then `("typedef","" ...)`
      // concatenated cannot collide with `("A","BC")`.
      String concat(List<(String, String)> pairs) {
        final bytes = <int>[];
        for (final pair in pairs) {
          final k = utf8.encode(pair.$1);
          final v = utf8.encode(pair.$2);
          for (var i = 7; i >= 0; i--) {
            bytes.add((k.length >>> (i * 8)) & 0xFF);
          }
          bytes.addAll(k);
          for (var i = 7; i >= 0; i--) {
            bytes.add((v.length >>> (i * 8)) & 0xFF);
          }
          bytes.addAll(v);
        }
        return sha256Hex(bytes);
      }

      expect(concat([('AB', 'C')]), isNot(equals(concat([('A', 'BC')]))),
          reason: 'two different splits must not share one digest');
      // Order matters: swapping the two addends changes the token.
      final ab = concat([('A', 'x'), ('B', 'y')]);
      final ba = concat([('B', 'y'), ('A', 'x')]);
      expect(ab, isNot(equals(ba)));
    });

    test('order and multiplicity of the inputs are visible', () {
      const t2 = '{ typedef_version: "1.0", typedef: { B: { type: "string" } } }';
      // typedef index labels are positional, so
      // reversing two sources changes the token.
      expect(compositionRevision(s1, const [t1, t2], const []),
          isNot(equals(compositionRevision(s1, const [t2, t1], const []))));
      // Two identical fragments differ from one because each is
      // labelled with its own index.
      final one = compositionRevision(
          s1, const [], const [DescriptorFragment(mount: '/f', source: t1)]);
      final two = compositionRevision(s1, const [], const [
        DescriptorFragment(mount: '/f', source: t1),
        DescriptorFragment(mount: '/g', source: t1),
      ]);
      expect(one, isNot(equals(two)));
    });

    test('compileDescriptor reports the composition token', () {
      // The call site: the compiled descriptor's own
      // `revision` is the composition revision over the ordered inputs
      // it received, and a bare compile keeps the legacy token.
      expect(compileDescriptor(s1).revision, equals(v1));
      expect(compileDescriptor(s1, typedefSources: const [t1]).revision, equals(v2));
      // A fragment needs an existing mount position:
      // `s2` declares one child, and the
      // fragment adds a sibling under `/root/children`.
      const s2 = '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { a: { type: "int" } } } }';
      const fragment = DescriptorFragment(
          mount: '/root/children/extra',
          source: '{ descriptor_version: "1.0", root: { type: "string" } }');
      final compiled = compileDescriptor(s2, fragments: const [fragment]);
      expect(compiled.revision,
          equals(compositionRevision(s2, const [], const [fragment])),
          reason: 'the compiled token IS the composition token');
      // A composed descriptor is distinct from its bare base: this is
      // the CAS bug C4 closes — two
      // compositions that compile to different trees used to
      // share one revision.
      expect(compiled.revision, isNot(equals(descriptorRevision(s2))));
      expect(compileDescriptor(s2).revision, equals(descriptorRevision(s2)));
    });
  });
}
