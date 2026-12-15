// The machine-derived expectation table of
// `preservation_pipeline_test.dart`.
//
// Every value here was read out of the running pipeline and cross-checked
// against the executed Python baseline; the doc-comment of the test names the
// scratch probes and their output summaries. Do not edit by
// hand: fix the scenario, regenerate the table, and review the diff.
//
// Byte offsets are UTF-8 byte offsets into the document text, which is the
// offset space `SPEC.md` amendment 3 binds the splice model to.

import 'package:aiset_core/aiset_core.dart';

/// One comment of a document: its verbatim text, the ownership role the
/// parser assigned, the JSON Pointer of the owner (`<document>` for the
/// document itself, the empty string for the root value), and the comment span
/// in UTF-8 byte offsets.
class Trivia {
  /// Creates a comment row.
  const Trivia(this.text, this.role, this.owner, this.startByte, this.endByte);

  /// The comment text, delimiters included.
  final String text;

  /// The ownership role: `documentLeading`, `documentTrailing`, `opening`,
  /// `leading`, `mid`, `trailing`, `blockEnd`.
  final String role;

  /// The pointer of the node that owns the comment.
  final String owner;

  /// UTF-8 byte offset of the first byte of the comment.
  final int startByte;

  /// UTF-8 byte offset just past its last byte.
  final int endByte;

}

/// The pinned expectation of one functional scenario: what the acceptance
/// batch must produce, and what the rejection batch must be answered with.
class Pin {
  /// Creates a pin.
  const Pin({
    required this.resultText,
    required this.resultBytes,
    required this.sourceBytes,
    required this.commonPrefixBytes,
    required this.commonSuffixBytes,
    required this.revision,
    required this.application,
    required this.changedPaths,
    required this.sourceTrivia,
    required this.resultTrivia,
    required this.removedTrivia,
    required this.addedTrivia,
    required this.movedTrivia,
    required this.paths,
    required this.format,
    required this.spotChecks,
    required this.refusal,
    required this.refusalPrincipal,
    required this.refusalCode,
    required this.refusalRules,
    required this.refusalHasCandidate,
  });

  /// The exact stored text after the acceptance batch.
  final String resultText;

  /// Its UTF-8 length.
  final int resultBytes;

  /// The UTF-8 length of the source the batch started from.
  final int sourceBytes;

  /// Bytes the source and the result share at the head, i.e. everything the
  /// batch did not touch on the left.
  final int commonPrefixBytes;

  /// Bytes the source and the result share at the tail.
  final int commonSuffixBytes;

  /// The revision the batch committed.
  final String revision;

  /// The application state the batch reported.
  final String application;

  /// The changed paths the batch reported.
  final List<String> changedPaths;

  /// The comment table of the source.
  final List<Trivia> sourceTrivia;

  /// The comment table of the result.
  final List<Trivia> resultTrivia;

  /// Comments that left with a node the batch removed.
  final List<String> removedTrivia;

  /// Comments a submitted value brought in.
  final List<String> addedTrivia;

  /// Comments whose byte span changed, as
  /// `[oldStart, oldEnd, newStart, newEnd]`.
  final Map<String, List<int>> movedTrivia;

  /// The pointers present in the result.
  final List<String> paths;

  /// The format label of the result.
  final String format;

  /// Substrings the result must contain verbatim.
  final List<String> spotChecks;

  /// The batch of the rejection half.
  final List<AisetOperation> refusal;

  /// The principal that submits it.
  final String refusalPrincipal;

  /// The stable code it must be answered with.
  final String refusalCode;

  /// The issues it must report, as `rule@path`.
  final List<String> refusalRules;

  /// Whether the pipeline reports a candidate text for it.
  final bool refusalHasCandidate;
}

/// The principal named by a pin's `refusalPrincipal`.
Principal refusalPrincipalOf(String name) => switch (name) {
      'noSecretEdit' => Principal.demo(id: 'secretless')
          .withoutPermissions(const [AisetPermission.editSecret]),
      _ => Principal.demo(),
    };


/// The pinned expectations, keyed by scenario id.
const Map<String, Pin> pins = {
  "F1": Pin(
    resultText: "\u{feff}// document leading\r\n{\r\n\t// owner leading\r\n  port: 8080, /* same-line */\r\n  \"\u{1f680}pad\": \"rocket \u{1f680}\",  // owner trailing\r\n  ro: \"keep\", fixed: \"nope\", need: 7,\r\n  obj: {\r\n    // inner opening\r\n    a: \"b\",\n    created: \"v\",\r\n    // inner block end\r\n  },\r\n  tail: 1\r\n  // block end\r\n}\r\n// document trailing",
    resultBytes: 307,
    sourceBytes: 289,
    commonPrefixBytes: 54,
    commonSuffixBytes: 84,
    revision: "sha256:6a4db952960c2fb8864bea38aded6ffb",
    application: "reload_required",
    changedPaths: <String>["/obj/created", "/port"],
    sourceTrivia: <Trivia>[
      Trivia("// document leading", "documentLeading", "<document>", 3, 22),
      Trivia("// owner leading", "leading", "/port", 28, 44),
      Trivia("/* same-line */", "trailing", "/port", 60, 75),
      Trivia("// owner trailing", "trailing", "/\u{1f680}pad", 106, 123),
      Trivia("// inner opening", "leading", "/obj/a", 178, 194),
      Trivia("// inner block end", "blockEnd", "/obj", 213, 231),
      Trivia("// block end", "blockEnd", "", 252, 264),
      Trivia("// document trailing", "documentTrailing", "<document>", 269, 289),
    ],
    resultTrivia: <Trivia>[
      Trivia("// document leading", "documentLeading", "<document>", 3, 22),
      Trivia("// owner leading", "leading", "/port", 28, 44),
      Trivia("/* same-line */", "trailing", "/port", 60, 75),
      Trivia("// owner trailing", "trailing", "/\u{1f680}pad", 106, 123),
      Trivia("// inner opening", "leading", "/obj/a", 178, 194),
      Trivia("// inner block end", "blockEnd", "/obj", 231, 249),
      Trivia("// block end", "blockEnd", "", 270, 282),
      Trivia("// document trailing", "documentTrailing", "<document>", 287, 307),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
      "// inner block end": [213,231,231,249],
      "// block end": [252,264,270,282],
      "// document trailing": [269,289,287,307],
    },
    paths: <String>["", "/port", "/\u{1f680}pad", "/ro", "/fixed", "/need", "/obj", "/obj/a", "/obj/created", "/tail"],
    format: "json5",
    spotChecks: <String>["// owner leading", "/* same-line */", "// owner trailing"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/obj/created", valueText: "\"w\""),
      AisetOperation(kind: AisetOperationKind.set, path: "/ro", valueText: "\"changed\""),
    ],
    refusalPrincipal: "demo",
    refusalCode: "FORBIDDEN",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
  "F2": Pin(
    resultText: "// before the root\n{\r\n  host: \"other\", // same-line trailing\n  label: \${LABEL:-dflt},\r\n  ro: 'keep',\n  fixed: \"nope\",\r\n  need: 7,\n  list: [\n    1, // item trailing\r\n    2,\n    3,\n  ],\r\n  tail: 2.5,\n}",
    resultBytes: 199,
    sourceBytes: 196,
    commonPrefixBytes: 30,
    commonSuffixBytes: 22,
    revision: "sha256:798e4c0fd88c1d9ae23bb3ee10e0a1f7",
    application: "reload_required",
    changedPaths: <String>["/host", "/list", "/list/0", "/list/1", "/list/2"],
    sourceTrivia: <Trivia>[
      Trivia("// before the root", "documentLeading", "<document>", 0, 18),
      Trivia("// same-line trailing", "trailing", "/host", 43, 64),
      Trivia("// item trailing", "trailing", "/list/0", 151, 167),
    ],
    resultTrivia: <Trivia>[
      Trivia("// before the root", "documentLeading", "<document>", 0, 18),
      Trivia("// same-line trailing", "trailing", "/host", 39, 60),
      Trivia("// item trailing", "trailing", "/list/0", 147, 163),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
      "// same-line trailing": [43,64,39,60],
      "// item trailing": [151,167,147,163],
    },
    paths: <String>["", "/host", "/label", "/ro", "/fixed", "/need", "/list", "/list/0", "/list/1", "/list/2", "/tail"],
    format: "json5-template",
    spotChecks: <String>["// before the root", "\${LABEL:-dflt}", "ro: 'keep'"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/host", valueText: "\"kept\""),
      AisetOperation(kind: AisetOperationKind.set, path: "/fixed", valueText: "\"broken\""),
    ],
    refusalPrincipal: "demo",
    // C7f adoption (`SPEC_.md` "Compatibility sync with aiset 0.1.1:
    // adopted engine semantics"): a write that would CHANGE a `const` value
    // is refused by the write gate with FORBIDDEN, so the batch stops there
    // and never reaches the validator's `const` issue. F2 is therefore the
    // exact analogue of F1, the `read_only` boundary of the same
    // `SPEC.md` §12 list. The retired reading pinned VALIDATION_ERROR with
    // `const@/fixed` and a reported candidate.
    refusalCode: "FORBIDDEN",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
  "F3": Pin(
    resultText: "{\n  port: 1,\n  ro: \"keep\",\n  fixed: \"nope\",\n  need: 7,\n  obj: { a: \"b\" },\n  list: [1, 2],\n  tail: 3.5,\n  host: \"h\"\n}",
    resultBytes: 116,
    sourceBytes: 101,
    commonPrefixBytes: 99,
    commonSuffixBytes: 2,
    revision: "sha256:569e273cc45023562ad3bb4597c3d7be",
    application: "reload_required",
    changedPaths: <String>["/host", "/tail"],
    sourceTrivia: <Trivia>[
    ],
    resultTrivia: <Trivia>[
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
    },
    paths: <String>["", "/port", "/ro", "/fixed", "/need", "/obj", "/obj/a", "/list", "/list/0", "/list/1", "/tail", "/host"],
    format: "json5",
    spotChecks: <String>["list: [1, 2]"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/tail", valueText: "4"),
      AisetOperation(kind: AisetOperationKind.remove, path: "/need"),
    ],
    refusalPrincipal: "demo",
    refusalCode: "FORBIDDEN",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
  "F4": Pin(
    resultText: "{ // opening trivia\n  port: 1,\n  ro: \"keep\",\n  fixed: \"nope\",\n  need: 7,\n  obj: { a: \"b\", k2: \"v\", },\n  closed: { a: 1, },\n  list: [1, 2, 3,],\n  tail: 3,\n}",
    resultBytes: 155,
    sourceBytes: 143,
    commonPrefixBytes: 90,
    commonSuffixBytes: 16,
    revision: "sha256:8f23002303b82d9ae14e8802ad904da6",
    application: "reload_required",
    changedPaths: <String>["/list", "/list/0", "/list/1", "/list/2", "/obj/k2"],
    sourceTrivia: <Trivia>[
      Trivia("// opening trivia", "opening", "", 2, 19),
    ],
    resultTrivia: <Trivia>[
      Trivia("// opening trivia", "opening", "", 2, 19),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
    },
    paths: <String>["", "/port", "/ro", "/fixed", "/need", "/obj", "/obj/a", "/obj/k2", "/closed", "/closed/a", "/list", "/list/0", "/list/1", "/list/2", "/tail"],
    format: "json5",
    spotChecks: <String>["// opening trivia", "list: [1, 2, 3,]"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/tail", valueText: "4"),
      AisetOperation(kind: AisetOperationKind.add, path: "/closed/extra", valueText: "1"),
    ],
    refusalPrincipal: "demo",
    refusalCode: "VALIDATION_ERROR",
    refusalRules: <String>["operation@/closed/extra"],
    refusalHasCandidate: false,
  ),
  "F5": Pin(
    resultText: "{\n  \"\u{1f680}pad\": \"\u{1f680} first \u{1f680} and \u{feff} inside\",\n  port: 4,\n  ro: \"keep\",\n  fixed: \"nope\",\n  need: 7,\n  obj: {\n    // before the dynamic key\n    \"a\": \"b\",\n    \"\u{1f680} key\": \"\u{1f680}\",\n  },\n  \"spaced key\": /* mid */ \"v\",\n  tail: -0.5e2,\n}\n",
    resultBytes: 233,
    sourceBytes: 209,
    commonPrefixBytes: 57,
    commonSuffixBytes: 57,
    revision: "sha256:bc3694a5517f2fafed64ef196e74f1c3",
    application: "reload_required",
    changedPaths: <String>["/obj/\u{1f680} key", "/port"],
    sourceTrivia: <Trivia>[
      Trivia("// before the dynamic key", "leading", "/obj/a", 115, 140),
      Trivia("/* mid */", "mid", "/spaced key", 176, 185),
    ],
    resultTrivia: <Trivia>[
      Trivia("// before the dynamic key", "leading", "/obj/a", 115, 140),
      Trivia("/* mid */", "mid", "/spaced key", 200, 209),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
      "/* mid */": [176,185,200,209],
    },
    paths: <String>["", "/\u{1f680}pad", "/port", "/ro", "/fixed", "/need", "/obj", "/obj/a", "/obj/\u{1f680} key", "/spaced key", "/tail"],
    format: "json5",
    spotChecks: <String>["// before the dynamic key", "\u{1f680} first"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/port", valueText: "5"),
      AisetOperation(kind: AisetOperationKind.set, path: "/secret_token", valueText: "\"stolen\""),
    ],
    refusalPrincipal: "noSecretEdit",
    refusalCode: "SECRET_ACCESS_DENIED",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
  "F6": Pin(
    resultText: "{\n  port: 4,\n  ro: \"keep\",\n  fixed: \"nope\",\n  need: 7,\n  list: [\n    2,\n  ],\n  obj: {\n    // leading of the kept member\n    kept: \"y\", // trailing of the kept member\n    // obj block end\n  },\n  tail: -0.5e2,\n}\n",
    resultBytes: 210,
    sourceBytes: 336,
    commonPrefixBytes: 10,
    commonSuffixBytes: 125,
    revision: "sha256:0421fd6d634b74e29b7c4381c0821080",
    application: "reload_required",
    changedPaths: <String>["/list/0", "/obj/doomed", "/port"],
    sourceTrivia: <Trivia>[
      Trivia("// leading of the first item", "leading", "/list/0", 69, 97),
      Trivia("// trailing of the removed item", "trailing", "/list/0", 105, 136),
      Trivia("// leading of the removed member", "leading", "/obj/doomed", 162, 194),
      Trivia("// leading of the kept member", "leading", "/obj/kept", 216, 245),
      Trivia("// trailing of the kept member", "trailing", "/obj/kept", 261, 291),
      Trivia("// obj block end", "blockEnd", "/obj", 296, 312),
    ],
    resultTrivia: <Trivia>[
      Trivia("// leading of the kept member", "leading", "/obj/kept", 90, 119),
      Trivia("// trailing of the kept member", "trailing", "/obj/kept", 135, 165),
      Trivia("// obj block end", "blockEnd", "/obj", 170, 186),
    ],
    removedTrivia: <String>["// leading of the first item", "// trailing of the removed item", "// leading of the removed member"],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
      "// leading of the kept member": [216,245,90,119],
      "// trailing of the kept member": [261,291,135,165],
      "// obj block end": [296,312,170,186],
    },
    paths: <String>["", "/port", "/ro", "/fixed", "/need", "/list", "/list/0", "/obj", "/obj/kept", "/tail"],
    format: "json5",
    spotChecks: <String>["// obj block end", "// trailing of the kept member"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/port", valueText: "6"),
      AisetOperation(kind: AisetOperationKind.remove, path: "/fixed"),
    ],
    refusalPrincipal: "demo",
    refusalCode: "FORBIDDEN",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
  "F7": Pin(
    resultText: "{\n  port: 1,\n  ro: \"keep\",\n  fixed: \"nope\",\n  need: 7,\n  list: [\n    // first item\n    11,\n    20,\n  ],\n  deep: {\n    // opening of deep\n    nested: [1, 2],\n    extra: \"x\",\n  },\n  tail: 0\n}\n",
    resultBytes: 190,
    sourceBytes: 174,
    commonPrefixBytes: 88,
    commonSuffixBytes: 19,
    revision: "sha256:bbb65a703ed54f60bf6c5cdd24bf22bb",
    application: "reload_required",
    changedPaths: <String>["/deep/extra", "/list/0"],
    sourceTrivia: <Trivia>[
      Trivia("// first item", "leading", "/list/0", 69, 82),
      Trivia("// opening of deep", "leading", "/deep/nested", 118, 136),
    ],
    resultTrivia: <Trivia>[
      Trivia("// first item", "leading", "/list/0", 69, 82),
      Trivia("// opening of deep", "leading", "/deep/nested", 118, 136),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
    },
    paths: <String>["", "/port", "/ro", "/fixed", "/need", "/list", "/list/0", "/list/1", "/deep", "/deep/nested", "/deep/nested/0", "/deep/nested/1", "/deep/extra", "/tail"],
    format: "json5",
    spotChecks: <String>["// first item", "// opening of deep"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/deep/extra", valueText: "\"y\""),
      AisetOperation(kind: AisetOperationKind.set, path: "/list/1", valueText: "\"text\""),
    ],
    refusalPrincipal: "demo",
    refusalCode: "VALIDATION_ERROR",
    refusalRules: <String>["type@/list/1"],
    refusalHasCandidate: true,
  ),
  "F8": Pin(
    resultText: "{ port: 2, ro: \"keep\", fixed: \"nope\", need: 7, obj: { /* inline */ a: \"b\", k: \"v\" }, tail: 0 } // tail comment",
    resultBytes: 110,
    sourceBytes: 102,
    commonPrefixBytes: 8,
    commonSuffixBytes: 30,
    revision: "sha256:4943b2253e4da5d9e84b97c4cf0c3757",
    application: "reload_required",
    changedPaths: <String>["/obj/k", "/port"],
    sourceTrivia: <Trivia>[
      Trivia("/* inline */", "trailing", "/obj", 54, 66),
      Trivia("// tail comment", "documentTrailing", "<document>", 87, 102),
    ],
    resultTrivia: <Trivia>[
      Trivia("/* inline */", "trailing", "/obj", 54, 66),
      Trivia("// tail comment", "documentTrailing", "<document>", 95, 110),
    ],
    removedTrivia: <String>[],
    addedTrivia: <String>[],
    movedTrivia: <String, List<int>>{
      "// tail comment": [87,102,95,110],
    },
    paths: <String>["", "/port", "/ro", "/fixed", "/need", "/obj", "/obj/a", "/obj/k", "/tail"],
    format: "json5",
    spotChecks: <String>["/* inline */", "// tail comment"],
    refusal: <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.set, path: "/port", valueText: "3"),
      AisetOperation(kind: AisetOperationKind.rename, path: "/need", to: "wanted"),
    ],
    refusalPrincipal: "demo",
    refusalCode: "FORBIDDEN",
    refusalRules: <String>[],
    refusalHasCandidate: false,
  ),
};
