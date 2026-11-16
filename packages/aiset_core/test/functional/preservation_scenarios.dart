// The hostile-but-valid sources and the small batches of
// `preservation_pipeline_test.dart`.
//
// They live in their own library because the same data drives
// two things: the Dart test, and the scratch oracle script that
// pinned the expected bytes (see the doc-comment of the test for the
// provenance). Keeping one copy means the two sides cannot describe
// different documents.
//
// Nothing here depends on Python at runtime.
import 'package:aiset_core/aiset_core.dart';

/// One functional scenario: a stored source plus the small batch
/// applied to it.
class Scenario {
  /// Creates a scenario.
  const Scenario({
    required this.id,
    required this.title,
    required this.source,
    required this.operations,
  });

  /// Stable scenario name, used in test descriptions.
  final String id;

  /// What the scenario is about, for the test description.
  final String title;

  /// The stored source, verbatim.
  final String source;

  /// The staged batch, applied in order to one candidate
  /// (`SPEC.md` amendment 8).
  final List<AisetOperation> operations;

  /// The operation kinds the batch performs, for
  /// failure messages.
  String get batchSummary => operations.map((o) => '${o.kind.label} ${o.path}').join('; ');
}

/// The `set` kind, spelled once.
const AisetOperationKind set = AisetOperationKind.set;

/// The `add` kind.
const AisetOperationKind add = AisetOperationKind.add;

/// The `remove` kind.
const AisetOperationKind remove = AisetOperationKind.remove;

/// The `rename` kind.
const AisetOperationKind rename = AisetOperationKind.rename;

/// The descriptor every scenario is registered with.
///
/// It declares one node of each protected kind the rejection half addresses
/// (`read_only`, `const`, `required`, `secret`, a closed object) and names an
/// `apply` policy on every writable leaf, so the application state a batch
/// reports is declared rather than defaulted (`SPEC.md` amendment 8).
const String scenariosDescriptor = '''
{ descriptor_version: "1.0", project: "functional", config_version: "1",
  root: {
    type: "object",
    children: {
      port:         { type: "int", minimum: 1, maximum: 65535, apply: "live" },
      host:         { type: "string", apply: "reload" },
      label:        { type: "string", env: { allowed: true }, apply: "reload" },
      ro:           { type: "string", read_only: true, apply: "reload" },
      fixed:        { type: "string", const: "nope", apply: "reload" },
      need:         { type: "int", required: true, apply: "reload" },
      secret_token: { type: "string", secret: true, apply: "reload" },
      "\u{1F680}pad":      { type: "string", apply: "reload" },
      "spaced key": { type: "string", apply: "reload" },
      list:         { type: "array", children: { type: "int" }, apply: "reload" },
      obj:          { type: "object", additional_children: { type: "string" }, apply: "reload" },
      closed:       { type: "object", children: { a: { type: "int", apply: "reload" } }, apply: "reload" },
      deep:         { type: "object", additional_children: { type: "any" }, apply: "reload" },
      tail:         { type: "number", apply: "reload" },
    },
  },
}
''';

/// F1: a byte order mark, CRLF on every line, a tab-indented comment, a
/// hexadecimal number, an astral key and value, and a comment in
/// every ownership position: document leading/trailing, member leading,
/// member same-line trailing, block comment, nested container opening
/// and block end.
const Scenario f1 = Scenario(
  id: 'F1',
  title: 'BOM + CRLF + tab + hex + astral + a comment in every position',
  source: '\u{FEFF}// document leading\r\n'
      '{\r\n'
      '\t// owner leading\r\n'
      '  port: 0x10, /* same-line */\r\n'
      '  "\u{1F680}pad": "rocket \u{1F680}",  // owner trailing\r\n'
      '  ro: "keep", fixed: "nope", need: 7,\r\n'
      '  obj: {\r\n'
      '    // inner opening\r\n'
      '    a: "b",\r\n'
      '    // inner block end\r\n'
      '  },\r\n'
      '  tail: 1\r\n'
      '  // block end\r\n'
      '}\r\n'
      '// document trailing',
  operations: [
    AisetOperation(kind: set, path: '/port', valueText: '8080'),
    AisetOperation(kind: add, path: '/obj/created', valueText: '"v"'),
  ],
);

/// F2: two line-ending conventions in one document, single-quoted key and
/// value, an unresolved `${VAR:-default}` placeholder, and no final
/// newline.
const Scenario f2 = Scenario(
  id: 'F2',
  title: 'mixed CRLF/LF + single quotes + placeholder + no final newline',
  source: '// before the root\n'
      '{\r\n'
      '  host: \'localhost\', // same-line trailing\n'
      '  label: \${LABEL:-dflt},\r\n'
      '  ro: \'keep\',\n'
      '  fixed: "nope",\r\n'
      '  need: 7,\n'
      '  list: [\n'
      '    1, // item trailing\r\n'
      '    2,\n'
      '  ],\r\n'
      '  tail: 2.5,\n'
      '}',
  operations: [
    AisetOperation(kind: set, path: '/host', valueText: '"other"'),
    AisetOperation(kind: add, path: '/list/-', valueText: '3'),
  ],
);

/// F3: unquoted keys, no comments at all, and a key the descriptor declares but
/// the source does not carry, which the batch creates.
/// No final newline.
const Scenario f3 = Scenario(
  id: 'F3',
  title: 'unquoted keys + creating a declared key the source lacks',
  source: '{\n'
      '  port: 1,\n'
      '  ro: "keep",\n'
      '  fixed: "nope",\n'
      '  need: 7,\n'
      '  obj: { a: "b" },\n'
      '  list: [1, 2],\n'
      '  tail: 3\n'
      '}',
  operations: [
    AisetOperation(kind: set, path: '/tail', valueText: '3.5'),
    AisetOperation(kind: add, path: '/host', valueText: '"h"'),
  ],
);

/// F4: trailing commas in both container kinds, including a comment
/// between the last member and the closing brace of the root object.
const Scenario f4 = Scenario(
  id: 'F4',
  title: 'trailing commas + a root opening comment',
  source: '{ // opening trivia\n'
      '  port: 1,\n'
      '  ro: "keep",\n'
      '  fixed: "nope",\n'
      '  need: 7,\n'
      '  obj: { a: "b", },\n'
      '  closed: { a: 1, },\n'
      '  list: [1, 2,],\n'
      '  tail: 3,\n'
      '}',
  operations: [
    AisetOperation(kind: add, path: '/list/-', valueText: '3'),
    AisetOperation(kind: add, path: '/obj/k2', valueText: '"v"'),
  ],
);

/// F5: an astral key and an astral value, a BOM as string
/// content (not as a file mark), a block comment between a
/// key and its value, a spaced key, and an exponential number.
const Scenario f5 = Scenario(
  id: 'F5',
  title: 'astral key/value + BOM as content + mid colon comment',
  source: '{\n'
      '  "\u{1F680}pad": "\u{1F680} first \u{1F680} and \u{FEFF} inside",\n'
      '  port: 3,\n'
      '  ro: "keep",\n'
      '  fixed: "nope",\n'
      '  need: 7,\n'
      '  obj: {\n'
      '    // before the dynamic key\n'
      '    "a": "b",\n'
      '  },\n'
      '  "spaced key": /* mid */ "v",\n'
      '  tail: -0.5e2,\n'
      '}\n',
  operations: [
    AisetOperation(kind: set, path: '/port', valueText: '4'),
    AisetOperation(kind: add, path: '/obj/\u{1F680} key', valueText: '"\u{1F680}"'),
  ],
);

/// F6: two removals, the position where comment ownership is
/// observable. The array item carries its leading comment away and
/// leaves its same-line trailing comment behind; the removed member takes
/// its leading comment while the container's block-end comment and
/// the kept member's comments stay.
const Scenario f6 = Scenario(
  id: 'F6',
  title: 'removal: which comments leave and which stay',
  source: '{\n'
      '  port: 3,\n'
      '  ro: "keep",\n'
      '  fixed: "nope",\n'
      '  need: 7,\n'
      '  list: [\n'
      '    // leading of the first item\n'
      '    1, // trailing of the removed item\n'
      '    2,\n'
      '  ],\n'
      '  obj: {\n'
      '    // leading of the removed member\n'
      '    doomed: "x",\n'
      '    // leading of the kept member\n'
      '    kept: "y", // trailing of the kept member\n'
      '    // obj block end\n'
      '  },\n'
      '  tail: -0.5e2,\n'
      '}\n',
  operations: [
    AisetOperation(kind: set, path: '/port', valueText: '4'),
    AisetOperation(kind: remove, path: '/list/0'),
    AisetOperation(kind: remove, path: '/obj/doomed'),
  ],
);

/// F7: a write to one array item and the creation of a dynamic key two
/// levels down, with a comment owned by the entry the
/// batch addresses last.
const Scenario f7 = Scenario(
  id: 'F7',
  title: 'array item write + nested dynamic key creation',
  source: '{\n'
      '  port: 1,\n'
      '  ro: "keep",\n'
      '  fixed: "nope",\n'
      '  need: 7,\n'
      '  list: [\n'
      '    // first item\n'
      '    10,\n'
      '    20,\n'
      '  ],\n'
      '  deep: {\n'
      '    // opening of deep\n'
      '    nested: [1, 2],\n'
      '  },\n'
      '  tail: 0\n'
      '}\n',
  operations: [
    AisetOperation(kind: set, path: '/list/0', valueText: '11'),
    AisetOperation(kind: add, path: '/deep/extra', valueText: '"x"'),
  ],
);

/// F8: everything on one line — an inline nested object with an interior
/// block comment, a document-trailing comment, no final newline.
const Scenario f8 = Scenario(
  id: 'F8',
  title: 'single-line document with inline containers',
  source: '{ port: 1, ro: "keep", fixed: "nope", need: 7, '
      'obj: { /* inline */ a: "b" }, tail: 0 } // tail comment',
  operations: [
    AisetOperation(kind: set, path: '/port', valueText: '2'),
    AisetOperation(kind: add, path: '/obj/k', valueText: '"v"'),
  ],
);

/// Every scenario, in test order.
const List<Scenario> scenarios = [f1, f2, f3, f4, f5, f6, f7, f8];
