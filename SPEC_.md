# Specification overlay

Current amendments pending consolidation into `SPEC.md`. Agents record approved
changes here; the user or an external process performs consolidation. Where a
provision here is explicitly identified as approved, it takes precedence over the corresponding
baseline `SPEC.md` provision; all unaffected baseline provisions remain in force.

---

## Optional import policy: undeclared keys may be dropped or kept by host choice

Affected: SPEC.md §12 (Save As, Export and Import), the bullet
"Checked on import: supported version, allowed keys, types, limits, required values,
references, and `read_only`, `const`, `secret` boundaries."

Approval: user instruction 2026-12-02: "сделаем доработку, в которой
ОПЦИОНАЛЬНО (в зависимости от параметров, переданных хостом функции)
будет 1) отброшены или приняты ключи вне description (по умолчанию отброшены, как
сейчас)". Follow-up 2026-12-02 clarified the compatibility obligation
("при умолчании вновь добавляемых флагов вызова процедуры хостом —
должно сохраняться старое поведение"). See `proposal_2.md` P1.

State: implemented (2026-12-02, `aiset_core` `importDocument(unknownNodes:)`;
pinned by `packages/aiset_core/test/functional/import_policies_test.dart`; symmetric
Python request filed as F5 in `local_proposal_aiset_python2.md`)

Change: the import operation gains an optional named parameter controlling what
happens to document nodes the registered descriptor does not declare. The
parameter's default value MUST keep the current behavior exactly:
the strict check refuses the whole import when the incoming document
contains an undeclared key. The host may explicitly pass one of two
non-default policies:

- **drop**: the import removes the undeclared nodes before constructing the candidate.
  For a `replaceDocument` this is a splice on the incoming bytes; for a
  `merge` it covers the undeclared nodes on both sides of the merged
  result, because "keys outside the descriptor are dropped" would otherwise leave the
  stored side's drift keys in the committed candidate. A stored-side removal is
  refused if the position's governing node is `read_only` or `secret` (without `editSecret`),
  and every removed top-level key joins the changed-paths set so the application policy considers it,
  exactly as an equivalent batch would. Source fidelity of the
  remaining content (comments, CRLF, formatting) is preserved by the CST splice.
  The operation reports which pointers it dropped, by pointer only, never by value.
- **keep**: the import proceeds and stores the undeclared nodes as part of the candidate
  document. The operation reports which pointers were kept.

The descriptor's protections for the declared part of the document
are not weakened: `read_only`, `const` and `secret` boundaries still apply to every
node the descriptor does declare, regardless of the policy value. The
chosen policy value participates in the review binding: the preview and the confirmation
agree on the policy, and a mismatch is refused without writing.

## Optional import policy: host map fills missing required and defaulted nodes

Affected: SPEC.md §12 (Save As, Export and Import), the same bullet
("required values … boundaries") and the bullet
"If the revision goes stale after review, a reread and re-review are required" — which
establishes the general "preview is what you get" contract this extension reuses.

Approval: user instruction 2026-12-02: "2) недостающие обязательные узлы —
тоже по параметру, дефолт как сейчас, но можно сделать чтобы недостающие добавлялись с
дефолтом". Follow-up 2026-12-02 defined the fallback shape: "недостающие значения
заменяются тем, что передал хост при вызова, а если он не передал — то заполняются
дефолтом. Это будет если вызван соотвествующий необязательный параметр. При
умолчании вновь добавляемых флагов вызова процедуры хостом — должно сохраняться старое
поведение (обеспечение совместимости)". See `proposal_2.md` P1.

State: implemented (2026-12-02, `aiset_core` `importDocument(fillMissing:)`;
pinned by `packages/aiset_core/test/functional/import_policies_test.dart`; symmetric
Python request filed as F6 in `local_proposal_aiset_python2.md`)

Change: the import operation gains a second optional named parameter
whose default value preserves the current behavior: when the parameter is absent (default), a
required node missing in the incoming document causes a refusal, and an optional node missing
from the document stays missing and resolves only through the effective view; nothing
is silently materialized into the stored document.

When the host explicitly supplies the parameter, it is a host-provided map of
pointers to JSON5 value texts. A fill targets the **candidate** the import will store:
for `replaceDocument` the candidate is the (post-drop) incoming document; for a `merge`
the candidate is the result of merging the stored and incoming documents after the drop
policy has cleaned both sides. A node the candidate already holds is therefore not
refilled — this is why the subject is the candidate and not the incoming
document. The import applies the following fill rules:

- A required node the candidate omits is filled with the value from the host map at its
  pointer, if the host supplied one. A host-map entry whose target node the candidate
  already holds is refused with `BAD_REQUEST` and nothing is written: a fill only
  **creates** a missing declared node — it never overrides a present value and is never
  silently ignored (ratified decision F-P2-01).
- If the host map has no entry for that node's pointer, the node is filled with the value
  from its descriptor node's `default` field, if it has one; in a `merge` only when the node
  is absent from **both** the stored and incoming sides (the same both-sides scope as
  the drop policy, ratified decision F-P2-02).
- An optional node (not required) the candidate omits follows the same rule:
  host map first, then descriptor `default`, under the same creation-only condition.
- Nodes that are neither in the host map nor carry a descriptor `default`
  stay missing; their required/optional status is unchanged from the current behavior.
- Fill of a node whose descriptor governs it as `read_only` or `const` is refused
  with the established `FORBIDDEN` code (pointer-only, no value in the detail). Fill of
  a node governed as `secret` requires the `editSecret` permission exactly as an ordinary secret
  write does; without that permission the import is refused with `SECRET_ACCESS_DENIED`.
- A filled node MUST be one that the descriptor declares; a host map key that does not
  address a declared node is reported as an error (the parameter's
  shape does not admit filling undeclared keys — the previous
  amendment covers undeclared nodes).
- The operation reports which pointers were filled from the host map and which from the descriptor
  default, by pointer only, never by value.

The host map's exact content participates in the review binding: the preview's `AisetImportReview`
token binds the map (or its absence), and a confirmation presenting
a different map is refused with no write.

## Import/compatibility update: Python-specific host capabilities are out of scope for aiset-flutter

Affected: the compatibility handoff `proposal_aiset_flutter_update1.md` (and the
original `spec_aiset_extensions.md` it digests) — specifically its "Tenant-aware remote
documents" and "Layered composition and editing" requirements, which correspond to the
Python A-P2 (per-principal document resolution), A-P3 (user/published/private layered
documents with per-layer revisions, snapshot re-validation and mixed-layer rejection) and
A-P4 (principal-specific descriptor views).

Approval: user instruction 2026-12-05 — "нужно будет реализовать всё, но несколькими
стадиями … нет, не нужен [tenant/layered core]. снимаем эти пункты, но в SPEC_.md
пропишите что эти пункты были проигнорированы и мы их не повторяем потому что они python
специфичные и не нужны в нашей версии".

State: confirmed requirement (a deliberate, permanent scope exclusion — not
yet-implemented work and not a defect).

Change: aiset-flutter does NOT reproduce the Python host-integration capabilities
A-P2/A-P3/A-P4 (per-principal/tenant document resolution, the user/published/private
layered-document composition model with independent per-layer revisions and
mixed-layer batch rejection, and principal-specific descriptor views that flip a subtree
between `read_only` and writable). In the Python implementation these live in the host
integration layer (`hosted.py`), not in the core `aiset` engine; they are therefore
Python/host-specific and are not promoted into the `aiset_core` public contract. A Dart host
that needs multi-tenant routing, layered composition or per-principal descriptor
views composes them from existing primitives (register a distinct `AisetStorage` per
tenant/principal; use the existing `SPEC.md` §7 mounted-layers model with its
base-preferred merge and per-layer documents; model read-only-ness in the descriptor).
This exclusion is limited to those host-integration capabilities; every
other item of the compatibility handoff (the source-only JSON5 seam, opaque/byte storage with
`validation authority = none`, and the sensitive-source policy) remains in scope and is
scheduled in the coordinator's staged plan.

Reference: `proposal_aiset_flutter_update1.md` "Coordinator sync plan" (P4 and P5 removed);
`spec_aiset_extensions.md` §§ A-P2, A-P3, A-P4, D1.

## Compatibility sync with aiset 0.1.1: adopted engine semantics

Affected: SPEC.md §5 (key governance and numeric range), §7 (merge conflicts and
application policy), §12 (write-path diagnostics), the `key_pattern`
and `exact_range` provisions, and the capability projection in §12/§49.

Approval: user decisions 2026-12-06 on the five questions raised by the
`proposal_aiset_flutter_update1.md` P0 analysis ("по D-1–D-4 следуем вашим рекомендациям.
По D-5: нужно убрать несогласованность, внедряем edit:true"), on the coordinator's
recommendations.

State: implemented (2026-12-07, `aiset_core`/`aiset_flutter`), including the
last former exception. C7a/D-6 and C8
landed in the P0-1 stage (user commit `85a4ead`, reviewer-accepted); D-1, D-2,
D-3 and D-5 landed in the P0-2a/P0-2b stages (reviewer p0-2b: no behavior bugs, a
doc-comment/cleanup follow-up landed the same day); C4 and C7h are likewise
implemented. C3's `bool` rule landed with the rest; C7f (a
write that CHANGES a `const` value is refused `FORBIDDEN` by the write gate, retiring the
validator-`VALIDATION_ERROR` reading) landed in p0-3d and was finalized in p0-3e
(user commit `8f7b139`, 2026-12-15): the "changed" test at both const gates is the value
node's SOURCE BYTES (`_fixedValueRespelled`, the user's D-3 ruling of 2026-12-15 — an
identical-value re-spelling such as `'nope'` for `"nope"` or `1.0` for `1` is refused,
while padding around the node stays trivia and stores), the gate is SILENT for a
submission the splice itself refuses (tri-state `_changesFixedValue`; unparseable text stays
`VALIDATION_ERROR` + `operation`), authorization reads the RUNNING document per operation
(`SPEC.md` §12 batch semantics), and all six refusal sites share `_refuseFixedValue`.
Pinned by the `C7f` group (U1..U6 + U1b/U-batch/U-spell/U-pad) in
`test/functional/adopted_engine_semantics_test.dart`. C3's
**numeric-spelling** rule (the last bullet below) landed in p0-3a
(user commit `e07cdca`, 2026-12-14): `valuesDiffer` now treats a pair of
numerics of different stored kinds as a conflict resolved by `preference`,
pinned kind-aware in `test/functional/merge_scalar_conflict_test.dart` (the
corpus cannot witness this rule — its leaf comparison is
representation-blind). The compatibility-corpus re-baseline (P0-c)
still lags: until it runs, the committed expectation data
pins the retired baseline for these cases.

Change:
- `key_pattern` governance uses **fullmatch**, uniformly at every site that asks
  "which keys does this object govern" (validation, node lookup, resolver, write gate). The
  previous Dart prefix predicate (`matchAsPrefix`) is retired, together with
  the registered corpus divergence A25 that recorded it.
- The exact-representability range check applies to **integer-valued `number`** nodes as
  well as `int`: a whole number outside the exactly-representable range is refused. This narrows
  acceptance and aligns the two engines on which documents load.
- Exceeding the structural depth limit on a write is reported as a **pre-write operation veto** at the
  governed container (rule `operation`, path = the operation's container), not as a post-splice
  `max_depth` issue at the deep path.
- A `read_only` node that is **absent** from the document is creatable (the
  established permissive reading: immutable once present), and the tree
  capability map now reports `edit: true` for it, so the capability hint agrees
  with the write gate. The previous split (gate allows creation, tree says `edit: false`)
  is removed.

- Merge scalar conflict (`SPEC.md` §7): every scalar pair whose values
  differ is a conflict, and `preference` selects the winner. A pair that
  differs only in numeric **spelling** (`1` against `1.0`) is therefore also a
  conflict: `merge(1, 1.0, update)` returns the `double`
  `1.0` and `merge(1, 1.0, base)` returns the `int` `1`, and the mirror
  case `merge(1.0, 1, update)` returns the `int`. This is Python 0.1.1 parity
  (its `_merge` leaf branch holds no equality test at all, so the
  preferred side always wins) and it **supersedes the `d4adb45` reading**,
  under which weak numeric equality made such a pair one value and
  kept the base representation. A `bool` against a non-`bool` is likewise a
  conflict resolved by `preference` (the ratified C3/D-6 adoption). The
  relaxation is confined to the merge conflict branch: the
  shared `sameScalarValue`/`sameTreeValue` equality used by changed-paths,
  import diff and secret identity keeps its existing weak numeric equality,
  which `SPEC.md` §49.3 pins separately.
  *Verification constraint:* the compatibility corpus cannot watch this rule,
  because its leaf comparison is representation-blind (Dart `==`, so
  `1 == 1.0`); both `merge_int_vs_double_base` and `merge_int_vs_double_update`
  pass under either reading. This behavior is pinned by unit
  tests, and any future corpus-side check of it must compare numeric
  representations explicitly rather than through the existing comparator. (C3.)
- Descriptor composition revision: a compiled descriptor's
  revision covers the **whole composition** — the descriptor source plus
  the ordered `typedef_sources` plus, per fragment, its mount and its source
  (Python's tagged length-prefixed TLV protocol, `descriptor.py`
  `_composition_revision`). A bare descriptor (no typedefs, no fragments)
  keeps the legacy `sha256:` over the source bytes, byte-for-byte, so existing
  documents retain their revision tokens; adding or reordering a typedef
  or a fragment moves the token. This closes a Dart CAS
  weakness where two different composed descriptors shared
  one `descriptor_revision` and a client's `expected_descriptor_revision` could
  pass against the wrong schema (`SPEC.md` §7: changing the resulting
  descriptor changes the revision). (C4.)
- Provenance record shape: when several placeholders contribute to one
  resolved value, the provenance emits a per-occurrence record list
  `variables: [{name, source}, …]` (text order, repeated names kept)
  plus a level `source` naming the highest-precedence contributing source, and no singular
  `variable`. A value with a **single** contributing reference keeps the
  singular `{kind, variable[, source]}` shape unchanged. The
  multi-reference case had been a registered Dart divergence (A22)
  asserting a string-list shape; Python 0.1.1 converged on the
  record-list shape upstream, so the A22 divergence blocks are closed and the
  emission follows Python exactly. (C7h.)
- Write-boundary `const` (`SPEC.md` §12): a write that changes a fixed value is
  refused by the authorization gate with `FORBIDDEN`, not downstream by the validator's
  `const` issue under `VALIDATION_ERROR`. "Changed" means the fixed value's SOURCE BYTES
  moved (user ruling 2026-12-15, matching the reference's `source_of` byte comparison); a
  submission the splice cannot interpret is not the gate's question; and in a batch each
  operation is authorized against the document as it stands at that point, so a fixed value an
  earlier operation created is already protected. The `read_only`/`secret`
  descendant exemption remains VALUE-based — the difference against the reference's byte
  test is registered as a divergence below, not silently unified. (C7f.)
- JSON5 grammar accept/reject (C6): the parser follows **standard JSON5**,
  as Python 0.1.1 now does. Trivia (whitespace or a comment) before a `:`
  or before a `,` is **accepted** and preserved verbatim in the CST (key-side gap
  owned as `mid`, separator gap as `trailing`); a missing `,` between object
  members or array items is **rejected** (message
  `Expected ',' between object members` / `… array items`, positioned at the
  offending token). This supersedes the retired `d4adb45` reading
  (no-gap required, comma-less members accepted) and removes
  two over-accepting Dart defects (the dangerous direction).
  *Scope notes:* the corpus-visible flipped set is **five** fixtures
  (`comment_before_colon`, `space_before_colon`, `space_before_comma` reject→accept;
  `members_without_commas`, `remove_array_item_no_comma_middle` accept→reject)
  whose committed expectations lag until the P0-c re-pin. A further 0.1.1
  reference move (brace-depth template scanning, so `${A:-${B}}` nests) is
  **NOT adopted**: it is not corpus-visible and changes where a placeholder
  token ends, which reaches the resolver and the
  descriptor-text layer — it needs its own decision. Message text,
  positions and exception types are tier-3 and were matched to the reference
  only where free to move; the truncated-input divergence
  (positioned rejection instead of Python's `IndexError`) and the
  whitespace set stay as registered. Pinned by
  `test/json5_grammar_c6_test.dart` (38 cases: 23 `test` + 15 `characterize`,
  counted by a `-j1` run) and the retargeted `test/errors_test.dart` (19). (C6.)

- Source-preservation on structural edits (C7a/D-6): the CST removal
  keeps a same-line comment attached to the entry it follows, so the
  comment **leaves with its own removed entry** rather than being re-owned onto the
  next member; a removed entry's own leading comment goes with it; a last entry
  without its own separator may borrow the previous separator only when
  nothing but whitespace lies between it and the removed line (so a neighbour's
  trailing comment is never swallowed); and a re-submitted comment is never
  duplicated. This retires the `d4adb45` behavior in which an orphan comment was
  left on a de-indented own line or a comment was silently deleted.
  `SPEC.md` §3 rule 2 ("Comments keep their ownership of the corresponding
  field or element") is satisfied by the new rule; the
  user-committed pins that recorded the retired behavior
  were retargeted to the adopted bytes. (C7a/D-6.)
- Array move is confined to one array (C8): a `move` whose
  target is in a **different** array is refused with the
  established `BAD_REQUEST` family; reordering items within the target array is
  unchanged and carries the item's comments with it (`SPEC.md` §3 rule 3). The
  previous `d4adb45`/Dart behavior silently ignored the target's container and
  resolved the target index inside the **source** array, so a cross-array move
  became a no-op — a write the engine accepted without doing what it was asked.
  (C8.)

Reference: `proposal_aiset_flutter_update1.md` (P0 decision set D-1, D-2, D-3, D-5,
plus the C3/C4/C7h/D-6/C8 adoptions); Python `src/aiset/validator.py`,
`descriptor.py`, `service.py`, `merge.py`, `resolver.py`, `jsonsrc.py` at `294f3db`.

## Compatibility sync with aiset 0.1.1: deliberate divergence on union drift-drop

Affected: SPEC.md §12 (the `read_only` boundary on writes); the
divergence mechanism of `SPEC_.md` amendment 38.

Approval: user decision 2026-12-06 ("по D-4 следуем вашей рекомендации") — keep the strict
Dart behavior and register the divergence rather than adopt the relaxation.

State: implemented — Dart already refuses strictly (the `read_only`/`const`
union fence is HEAD code, not modified by this stage); the divergence is REGISTERED
in the compatibility corpus catalog (case `op_drop_union_drifted_key`, id
`PIPE-UNION-DRIFT-DROP-STRICT`, report anchor `PENDING-A51`) as of 2026-12-07;
the upstream Python defect report is still to be filed (A51 is reserved for it).

Change: dropping an undeclared (drift) key inside a **union** whose non-active alternative is
governed `read_only` or `const` stays **refused** (`FORBIDDEN`) in aiset-flutter. Aiset 0.1.1
permits this write; the divergence is registered in the compatibility corpus
catalog with the baseline evidence preserved, on the ground that a `read_only`/`const`
fence of any alternative of the governed node protects that subtree, consistent with the
ratified both-sides boundary rule for imports.

Reference: `proposal_aiset_flutter_update1.md` (decision D-4); corpus case
`op_drop_union_drifted_key`; Python `src/aiset/service.py` drop path at `294f3db`.

## Import fill policy: deliberate divergence from Python 0.1.1 ordering

Affected: the "Optional import policy: host map fills missing required and defaulted
nodes" amendment above (its candidate-subject and creation-only rules),
SPEC.md §12 (Save As, Export and Import).

Approval: user decision 2026-12-06 on the coordinator's escalation of the Python
compatibility deviation (Q1, "вариант A. Как договорились - так и делаем").

State: confirmed requirement (Dart behavior is already implemented and unchanged;
this amendment records the divergence and the reporting obligation).

Change: aiset-flutter keeps the ratified rule that a fill is judged against the
**candidate the import will store** (the post-drop incoming document for a
`replaceDocument`, the merged tree for a `merge`), and that a host map entry for a
node the candidate already holds is refused with `BAD_REQUEST` — never an
override, never a silent no-op. Aiset 0.1.1 applies its `fill_missing` to the incoming
tree BEFORE merging and judges presence against that tree, which allows a host
value to overwrite a stored value (update direction) or to be reported as filled
while nothing was filled (base direction). This divergence is deliberate,
recorded in the compatibility corpus catalog as a registered divergence with
the baseline evidence preserved, and reported to the Python maintainers as a
defect against the agreed request (`local_proposal_aiset_python2.md` F6 explicitly asked
for the creation-only rule and warned against an override variant).

Reference: `proposal_aiset_flutter_update1.md` (P0 decision log); Python
`src/aiset/merge.py` (`_fill_missing` applied to `imported_loaded` before `merge`);
Dart `packages/aiset_core/lib/src/pipeline/import_policies.dart` (merge-candidate fill,
finding P2-03).

## Union null governance: the union's own `nullable` flag is honored

Affected: the "Compatibility sync with aiset 0.1.1: adopted engine semantics" entry
above (decision C7d), SPEC.md §5 (nullable constraint and union alternatives).

Approval: user decision 2026-12-07 — variant A (Python-0.1.1 parity), confirmed
on the coordinator's recommendation after reviewer finding P02A-02.

State: implemented (p0-2c, 2026-12-13; `validate.dart` union branch, pinned by
`packages/aiset_core/test/functional/adopted_engine_semantics_test.dart` UNION-NULL group —
A1/A2/A3/A4/A5 + the array-item boundary case).

Change: a `null` value at a `union` node is admitted when the union node itself
declares `nullable: true`, regardless of whether any alternative admits null;
the union's own flag is checked before the alternatives are considered
(the same short-circuit order the descriptor-default check and the Python validator
already use). This removes Dart's self-contradiction where such a descriptor
compiles (the default check honors the flag) but its own `default: null` fails validation.
Accepted side effect: admission widens — a document storing `null` at a nullable union
whose alternatives would each refuse null becomes valid, matching Python 0.1.1.
For a non-null value, or a union without its own `nullable` flag,
nothing changes: the alternatives decide, and the "no alternative admits null"
issue keeps the rule name `union` (decision C7d).

Reference: reviewer finding P02A-02; Python `src/aiset/validator.py`
(`value is None and node.nullable` short-circuits before the union branch);
Dart `packages/aiset_core/lib/src/validator/validate.dart` (~:100-112, :328-360).

## UI chrome: the toolbar command run may re-flow onto more than one row

Affected: SPEC.md §20 (UI adaptive for compact, medium and expanded widths).

Approval: RATIFIED by the user 2026-12-18 ("Ратифицируем всё" — all three PROVISIONAL entries were put to the user with their exact text and are now confirmed). Recorded over the coordinator decision of 2026-12-10, which the user had
delegated ("Разрешите конфликт так, как считаете более
правильным, пометив выборы в SPEC_ как предварительные"). This entry now takes
precedence over the corresponding `SPEC.md` §20 wording.

State: implemented (the re-flow shipped in round ui-r2b; this entry
records the interpretation of §20 it relies on).

Change: the editor's primary command row is a set of equal-width controls that
keeps ONE width for the whole group, sized to the widest label. §20's
adaptivity requirement for this row is satisfied by: no overflow at
any supported width, the command ORDER preserved across the
re-flow, every control reachable and visible, and the wrapped runs
right-biased inside the form. §20 does NOT require the group to occupy a single
row at any particular width, and a test MUST NOT assert "these commands share
one line": the row's shared width is driven by the widest localized label
plus its own padding, so a wider translation legitimately re-flows the group.

Reference: `proposal_ui_update1.md` §7 (equal width, the wrap + right-bias
fallback the user chose 2026-12-09) and §0/R4; finding UIR2B-M4.

## UI chrome: keyboard operability of a transient presented surface

Affected: SPEC.md §20 (usable with mouse, keyboard and touch).

Approval: RATIFIED by the user 2026-12-18 ("Ратифицируем всё" — all three PROVISIONAL entries were put to the user with their exact text and are now confirmed). Recorded over the coordinator decision of 2026-12-10 (same delegation as
the entry above). This entry now takes precedence over the corresponding
`SPEC.md` §20 wording. The substance was already shipped and pinned
(`chrome_presentation_seam_test.dart` KB-01..KB-12); what the user confirmed is the
*interpretation* of §20, not new behavior.

State: implemented (round ui-r2b-c, committed `3efa306`): the
seam's chrome controls are focusable, an open surface takes the keyboard,
ENTER/SPACE activate the focused row, a disabled row is not a traversal stop,
`Escape` dismisses on the floating paths and focus returns to the opener
— pinned by `chrome_presentation_seam_test.dart` cases KB-01..KB-12.

Change: when the library presents a transient chrome surface — a menu
opened from the toolbar, or a panel with a close affordance — that
surface is itself keyboard-operable, and this is a §20 obligation on the
surface, not only on the control that opened it. Specifically: focus enters the
surface when it opens; the enabled entries are traversal
stops and one entry is focused at a time; ENTER or SPACE activates the
focused entry; a disabled entry is presented as disabled and is not a traversal
stop; Escape dismisses the surface; and on dismissal focus returns to the
control that opened it, so a keyboard user does not lose their place. A
visible focus indicator is required for every focusable chrome
control, using existing theme tokens. An
operating system gesture or a pointer tap remains a sufficient
alternative dismissal, and a surface may be dismissed by a tap outside it.

Reference: `proposal_ui_update1.md` §2 and §7; findings UIR2B-M1
(the seam mounted no focusable control at all) and the shipped
keyboard suite `test/editor_toolbar_keyboard_tb_test.dart`.

## AisetTheme constructed from a host ColorScheme or ThemeData

Affected: SPEC.md §48.1 (Flutter theme integration), the sentence that
`AisetTheme` projects common tokens into a normal Material 3 color scheme and
text theme.

Approval: user instruction 2026-12-09 — the user directed that the
inward construction be built, overruling the coordinator's recommendation
that no code was needed.

State: implemented.

Change: in addition to projecting its tokens outward into a Material 3
`ColorScheme` and `TextTheme`, `AisetTheme` can be built FROM a host theme:
`AisetTheme.fromColorScheme(ColorScheme, {Brightness})` and
`AisetTheme.fromThemeData(ThemeData)`. The mapping is the exact
inverse of the outward projection for every role the projection publishes, so
a host that already owns a palette gets the library's UI in its own
colors with no configuration. Roles the outward projection does not publish
keep the built-in defaults, and a value that cannot be derived honestly from a
`ColorScheme` uses the brightness-selected shipped default rather than a
guessed approximation — that choice is what makes the inverse law exact.

Reference: `proposal_ui_update1.md` §17 decision and the ui-r5 round
ledger; `packages/aiset_flutter/lib/src/theme/aiset_theme.dart`.

## Host Material theme governs color and typography, not the library's own surface shape

Affected: SPEC.md §48.1 (a host-supplied `ThemeData` governs standard
elements).

Approval: RATIFIED by the user 2026-12-18 ("Ратифицируем всё" — all three PROVISIONAL entries were put to the user with their exact text and are now confirmed). Recorded over the coordinator decision of 2026-12-10, which was the accepted
consequence of the user's adaptive-seam posture of 2026-12-09
(`proposal_ui_update1.md` §17, "B with nuances"). This entry now takes precedence over the
corresponding `SPEC.md` §48.1 wording.
Scope note verified at ratification time (coordinator, `2049947`): the sentence's
"TYPOGRAPHY" half is the OUTWARD projection (`AisetTheme.toTextTheme()` at
`aiset_theme.dart:584`, applied inside `themeDataWith` at `:634`) reaching host-owned
Material surfaces; the row tree's painted text keeps taking its SHAPES from the
library theme (`theme_resolve.dart:140`), while its COLORS come from the ambient
`Theme.of(context).colorScheme` (`theme_resolve.dart:87`, `:99`, `:103`). Reading the host's
`Theme.textTheme` INTO the row tree is therefore NOT part of this contract, and `AisetTheme
.fromThemeData` reads only `data.colorScheme` (`aiset_theme.dart:540-542`). The user was
shown this asymmetry and accepted it as the contract (decision F-2, option (a)).

State: implemented.

Change: a host Material theme governs the library's standard elements in COLOR
and TYPOGRAPHY. It does not govern the library's own transient surfaces'
elevation, shape, or inset padding: those come from the library theme,
so a surface looks the same whether the host supplies Material or not. This
is a deliberate narrowing of §48.1 for library-owned surfaces: reusing
the host's Material dialog geometry would require the library to
depend on Material widget classes it currently avoids by design. Host dialogs
still receive the host's `ColorScheme` and `TextTheme`, and a host that wants
its own dialog geometry keeps the option of hosting the editor in its
own dialog.

Reference: `proposal_ui_update1.md` §2 (the three presentation paths) and
§17; `packages/aiset_flutter/lib/src/widgets/chrome_presentation.dart`.

## Raw-save of the editable source reuses the existing import commit pipeline

Affected: SPEC.md §15 (the "raw source editor" clause of the ready UI),
SPEC.md §12 (conditional write / revision check), SPEC.md §17 (a snapshot
refresh MUST NOT destroy input).

Approval: user-approved `proposal_ui_update1.md` §8 (2026-12-08, including the
dirty guard recorded there as "user's addition"); the queue position is
T-115 (user, 2026-12-08); the round was started on the user's
"Продолжайте" of 2026-12-11.

State: implemented (round ui-r3, 2026-12-11, coordinator-verified): the raw
editor's Save replays the held `importDocument(mode: replaceDocument)` review token through
the existing commit site; `_commit(` remains 3; core untouched.

Change: the editable raw-source view saves through the existing whole-document
import pipeline and nothing else — validation (syntactic, descriptor,
semantic), the review/confirmation the pipeline requires, the conditional
write (compare-and-swap against the current stored revision), and the post-write
notification, exactly as an Import does. A raw save MUST NOT add a new engine
commit site (the service keeps its three `_commit(` occurrences), MUST NOT
bypass descriptor validation or the revision check, and MUST NOT silently
overwrite a document that changed after the text was loaded: a refused save
keeps the edited text and presents the honest failure.
The editable raw source is reachable only while the draft is empty; with staged
operations the attempt shows a localized message telling the user to save or discard
first, because a raw save replaces the whole document and would otherwise silently
discard the draft. While the raw editor is open, a refresh of the surrounding
tree MUST NOT destroy its editing buffer (same rule §17 sets for fields).

Reference: `proposal_ui_update1.md` §8 and §6 (dirty guard), §2 (the presentation
seam); the existing commit sites are `applyOperations` and `importDocument`
in `packages/aiset_core/lib/src/pipeline/service.dart`.

## §40 amendment: icon-only quick/tool buttons are allowed where the label is reachable by tooltip

Affected: SPEC.md §40 ("Every interactive control MUST expose a localized platform
tooltip on long press and hover and publish its hint to accessibility. **It also has a
visible label and semantics value**; disabled state, errors and progress remain
perceivable without the hint.").

Approval: user instruction 2026-12-12, verbatim intent — "иконки
используем если материал подключен, иначе - просто символы. Мы так уже
делали"; and "Внесите в SPEC_.md поправку к §40: допустимы 'быстрые
кнопки' / tool buttons в панелях, для них можно использовать только иконку, и
текст должен быть доступен в tooltip (при лонг тап или hover в зависимости от
платформы)."

State: implemented (ui-3, committed `aa47b6c`). Recorded first as a
confirmed requirement before the ui-3 code that uses it, per the round rule;
the shipped branch is the plain text-glyph fallback (`⊞`/`⊟`), so
condition 2's optional Material-icon path is permitted but unused (the user's
explicit analyzer-budget and §17 choice — see `proposal_ui_update1.md` §15 ui-3 ledger).

Change: a small class of controls — **quick buttons ("tool buttons") inside a
panel or the command chrome, whose meaning is a single common verb and
whose text label would dominate the row** — MAY present an icon as their ONLY
visible content. This is a narrow exception to §40's "It also has a visible label" clause
and to nothing else in §40. It holds ONLY when every one of these is true:

1. **The label text exists and is always reachable**, even when nothing is hovered or
   pressed: through the localized platform tooltip on long press (touch) and on hover
   (pointer) — §40's own tooltip duty — AND published to accessibility as the control's
   semantics label/value. A screen-reader user and a keyboard user get the text without
   any pointer gesture; only a purely visual user ever sees icon-alone.
2. **The icon is adaptive, mirroring the §17 presentation seam**: where a Material
   theme/host is present the control MAY use a Material icon glyph; where it is
   absent (a bare widgets host) it falls back to a plain localized text glyph
   (the shipped precedent: `⧉` for copy, `+`/`−` for expand/collapse), so the
   library never REQUIRES Material to render the control (SPEC.md §17).
3. **Semantics and hit target are unchanged**: the control still
   meets the ≥44 logical px touch floor and the disabled/error/state
   rules of §40 that are NOT about the label.

The exception does NOT extend to: primary/diagnostic commands whose wording is the
information, any control where an icon would be ambiguous without a sentence, or the
main content rows. Where a row can afford a word, §40's visible-label default
still applies. Concretely authorized by this amendment for ui-3: the duplicate
"Expand all"/"Collapse all" quick buttons in the editor command chrome (the
full-word commands remain in the `Tools…` menu and in the panel headers).

Reference: `proposal_ui_update1.md` §40 ruling + §7/§15 (ui-3 view-command placement);
shipped adaptive-glyph precedents `lib/l10n/app_en.arb` `glyphCopy`/`glyphExpanded`/`glyphCollapsed`
and `test/editor_chrome_tooltip_test.dart`; the seam's host-capability probe
`AisetChrome.modeOf` (`lib/src/widgets/chrome_presentation.dart`).

## Direct write at a declared-but-absent `const`: Dart refuses creation where the reference creates

Affected: `SPEC.md` §12 (the `const` boundary on writes); the C7f bullet of
"Compatibility sync with aiset 0.1.1: adopted engine semantics" (that bullet is about a
CHANGED fixed value and does not cover this case).

Approval: coordinator registration under the standing P0 decision rule (user set
2026-12-06, recorded in `proposal_aiset_flutter_update1.md`: each cluster is either adopted or
registered as a divergence with evidence). The registered direction keeps the
implemented behavior; it matches the D-4 precedent (strict fence kept) and the ratified D-5
scoping, whose `edit: true` relaxation covers `read_only` alone.

State: implemented (the behavior this registers is HEAD code; anchor `PENDING-A52`).

Change: a `set` whose governed node declares `const` and is ABSENT from the
document is refused `FORBIDDEN` in aiset-flutter (creation of a fixed value is not an editable slot).
Python 0.1.1 creates the node when the submitted value MATCHES the fixed value and answers a
mismatch with the validator's `const` issue. The capability surface already
promises the refusal (an absent `const` child reports `add: false`, `edit: false`),
so the strict answer keeps the tree and the write gate telling one story. Measured on the clone
at `294f3db` (fresh store per case): matching → stored; mismatching → ValidationError.
Not corpus-visible (no fixture sets a `const` at an absent pointer). Pinned on the Dart side
by the `PENDING-A52` group of `test/functional/adopted_engine_semantics_test.dart`
(p0-3e6, 2026-12-16): `A52-1` a MATCHING creation is refused `FORBIDDEN` with the
source unchanged, `A52-2` a MISMATCHING submission is refused by the GATE (`FORBIDDEN`,
`rules` empty) rather than by the validator's `const` issue, `A52-3` an absent NON-`const`
sibling still stores (the byte-exact control that keeps the pair non-vacuous).
The pins were proven RED by deleting the `node.hasConst && !addressesNode(document,
pointer)` rung (and, under a polarity mutation, together with `U1`/`U1b`/`U-pad`),
then restored byte-exact. The CAPABILITY half of the promise (`edit:false` for an absent
`const`) is pinned separately by the D-5 group's const case
(`adopted_engine_semantics_test.dart`:795); D-5 itself ratifies `read_only`
creatability only, and the write gate's own doc comment now says exactly that.
`authorization.dart` cites this entry (its former "PRE-EXISTING, UNREGISTERED" note was
corrected in p0-3e6).

## getTree `remove_child` describes the container's KEYS, not the container's own removability

Affected: `SPEC.md` §12/§5 capability surface (`SPEC.md` does not define the
field — verified: no `add_child`/`remove_child` occurrence in `SPEC.md`);
the C7f bullet above (same family: a capability must not promise what the write
path refuses).

Approval: coordinator registration under the standing P0 decision rule (user set
2026-12-06 in `proposal_aiset_flutter_update1.md`: each cluster is adopted or registered as a
divergence with evidence), keeping the implemented behavior. Precedent: D-4 (keep strict,
register) and the F-V2B-2 line of fixes, which reshaped `add_child` for exactly this reason.

State: implemented (HEAD code; anchor `PENDING-A54`).

Change: on an object/union container, aiset-flutter's `remove_child` answers
"does this container have at least one key the write path would remove"
(`_containerHasRemovableKey`). Python 0.1.1 answers a DIFFERENT question for the same
field name — "is this CONTAINER itself removable from its parent"
(`tree.py` `_parent_allows_removal`), so a top-level pointer has no parent and reports
`remove_child: false` there. Measured on the clone at `294f3db`: one
`key_enum` + `additional_children` container reports `remove_child: false` at `/levels`
and `true` at `/box/levels`, and `false` when `required` even though its keys stay
removable; the installed fixture `pipeline_views/tree_dyn_enum_subtree` records
`remove_child: false` with `add_child: true` and `remove: false` on its top-level
`/levels` container. The Dart field keeps its own documented meaning (the
projection in `get_tree.dart`), and the container's own removability stays
reported by the SAME row's `remove`. This entry exists because the two readings are
easily confused: the installed `/levels` row is NOT evidence that Dart's
`remove_child` mirrors the baseline, and a doc comment must not present it as such.

Reference: `proposal_aiset_flutter_update1.md` (P0 decision rule);
`packages/aiset_core/lib/src/pipeline/get_tree.dart` (the projection, whose comment
now states the measured difference); pinned rows in
`packages/aiset_core/test/functional/get_tree_test.dart` (tests 8, 10, 18 — the Dart-side
meaning, attested against `applyOperations`); Python `src/aiset/tree.py`
(`_parent_allows_removal`) at `294f3db`.

## Unchanged-value re-spelling of a protected descendant: Dart stores where the reference refuses

Affected: `SPEC.md` §12 ("the restrictions of … `read_only`, `secret` …
carry over to all affected descendants when a write replaces a whole container";
the project's amendment-8 both-sides reading); the C7f bullet above.

Approval: coordinator registration under the same standing rule, keeping the implemented
behavior; the user committed this entry in `67bd3f6` and the coordinator ruled
option (b) on 2026-12-16 (see `proposal_aiset_flutter_update1.md`, the
PENDING-A53 item, for the withdrawn option (a) and why). Supporting readings,
each with its exact force: the committed fixture
`op_set_container_untouched_readonly_child` records `ok: true`, but it submits a
BYTE-IDENTICAL protected descendant, so it passes under either basis — it evidences only
that an untouched `read_only` child does not block a container write. The
capability map's `edit` projection is presence-based, not
value-based (`get_tree.dart`: `!(declared.readOnly && !isMissing(stored))`;
`sameTreeValue` occurs nowhere in that file), so it neither supports nor
opposes this registration. What decides it is the standing rule plus cost: adopting the
reference's byte test would narrow acceptance for hosts
that re-serialize a whole object with different quoting or number spelling —
a product-level change deliberately NOT taken; it would need the user's explicit
ruling as a new requirement (the D-3 ruling of 2026-12-15 was scoped to the `const` boundary).

State: implemented (the behavior this registers is HEAD code; anchor `PENDING-A53`).

Change: for a container `set`, a descendant governed `read_only` (or `secret` without
`editSecret`) is engaged only when the write changes its VALUE; a submission that rewrites the
same value with different source bytes (e.g. `'keep'` for `"keep"`)
stores. Python 0.1.1 compares the value node's source BYTES for every changed path and refuses the
same submission `FORBIDDEN`. The `const` boundary deliberately does NOT
share this exemption: a fixed value is protected byte-wise (C7f above), so the two gates answer
different questions on purpose — "did the protected VALUE change" for
read_only/secret, "did the fixed value's BYTES move" for const.

## Inline-container splice layout after the C6 gaps: Dart keeps the pre-C6 comma
placement where Python 0.1.1 moves it

Affected: `SPEC.md` §3 (the source-preservation contract: unrelated bytes stay
byte-identical and the result re-parses); the C6 bullet of "Compatibility sync with
aiset 0.1.1: adopted engine semantics" (that bullet decides the accept/reject frontier
and does NOT decide this layout).

Approval: coordinator registration under the standing P0 decision rule (user set
2026-12-06 in `proposal_aiset_flutter_update1.md`: each cluster is either adopted or
registered as a divergence with evidence), keeping the implemented layout. Adopting the
reference's arrangement is a preservation-semantics change and needs the user's explicit
ruling; it is deliberately not taken here.

State: implemented (the layout this registers is HEAD code; anchor `PENDING-A55`).

Change: appending an entry to an INLINE container whose LAST entry already carries a
comma plus gap trivia places the new separator differently from Python 0.1.1. Measured on
the clone at `294f3db` (three shapes): `{ o: { x: 1 , } }` + `add /o/y = 2`
→ Dart `{ o: { x: 1, y: 2 , } }`, reference `{ o: { x: 1 , y: 2 } }`;
likewise with a comment in the gap (`{ o: { x: 1 /*c*/, } }`) and with a
trailing comment (`{ o: { x: 1 , /*t*/ } }`). The difference is layout only: every
output is accepted by BOTH engines, decodes to the same stored value
(`{"o":{"x":1,"y":2}}`) and is lossless (`toSource()` equals the text). Array moves across
gap comments are NOT divergent (byte-identical on the measured case). This is newly
REACHABLE rather than newly WRONG: before C6 neither engine could parse those inputs at
all. Characterized (not byte-pinned) by the 16-case D5 group in
`test/json5_grammar_c6_test.dart`, which asserts store + re-parse + round-trip and
deliberately asserts no layout claim; `docs/grammars.md` §4.6 states the same boundary.

Reference: reviewer finding P03R-D5 and coder finding W6-ii of the p0-3 rounds;
`packages/aiset_core/lib/src/json5/mutations.dart`, where the doc comment of
`_appendAfterUnseparated` names the cluster ("that byte-only difference is registered as
cluster D5, deliberately unresolved here") right after stating the A9 shape the two
engines DO agree on; Python `src/aiset/jsonsrc.py` at `294f3db`.

## Remote auth: a bearer-token transport integration that never owns a credential

Affected: `SPEC.md` §22 — specifically the bullet assigning "Auth, TLS, CORS and
CSRF" to "the external host or transport integration". This entry does NOT
relax or amend that allocation, and it does not touch the §22 sentence about
credentials in `aiset_remote`'s own doc comments: it
records which side of that boundary a new component sits on.
Reference: `spec_aiset_extensions.md` **A-F3** (the token-providing remote adapter).

Approval: user decision 2026-12-18 — the P6 phase was approved ("Да, стартуйте")
together with its decision points D1–D5, and A-F3 is an expressly-approved
extension in the reference catalog, which is what satisfies the project's
Python-first rule for a capability Python does not implement (verified: no
`TokenRemoteAdapter` implementation exists in `aiset-python/src/`).

State: implemented (sub-phase **P6a**, coordinator-verified on the tree at
`2049947`; see the verification note below).

Change: `aiset_remote` MAY provide a bearer-token transport integration that supplies
the host's credential to outgoing requests and reacts to the server's
refused-credential verdict, WITHOUT ever owning a credential. `AisetStorage`/profile
behavior is unchanged and the capability is purely additive: the static
`AisetRemoteConfig.headers` route keeps working. The binding rules:

  * **Zero credential ownership.** The token is read from the host per outgoing
    request and is held nowhere — no field, no cache, no memoized current value. The
    value never appears in an error, message, detail, key, `toString()` or any other
    diagnostic (the same non-disclosure rule that governs secret values). Nothing is
    persisted; its only mutable state is one boolean (the flow flag). The one other
    value it retains is the lowercased credential header NAME, which is
    configuration and carries no credential.
  * **Omission, not an empty credential.** When the host has no token — including a
    token spelled as the empty string — the header is OMITTED. It is never sent empty and
    never as a bare scheme prefix: an unauthenticated request and a request carrying a
    non-credential are different requests to a server, and A-F3 says the header is
    omitted when no token exists.
  * **The scheme is fixed at `Bearer `.** Whatever header name is configured, the value
    sent is `Bearer <token>`. This bounds the configurable `headerName`: a service
    that authenticates through a custom header carrying the RAW token cannot be expressed by
    that knob and must supply its own transport. Whether the knob should grow a
    configurable scheme is RULED by the user 2026-12-19: a configurable
    scheme is ADDED (the coordinator's recommendation, chosen from
    add-scheme / drop-the-knob / keep-as-documented). Until that lands, the
    shipped behavior remains `Bearer ` always, which is what this
    entry and the tests currently describe.
  * **A caller-authenticated request is left alone.** If the request already carries
    the credential header under any case, it is forwarded verbatim: the host's value is
    neither overwritten nor duplicated, and the token provider is not consulted for it.
    Consequence of the existing merge order (recorded, not invented):
    `sendGuarded` folds `AisetRemoteConfig.headers` into the request before any wrapper sees
    it, so a statically configured credential outranks a wrapping adapter.
  * **Only a server verdict triggers the flow.** The comparison is against one exact
    configured status (default 401), never a status family — 403 is a decision,
    401 is a credential. A failed round trip (transport error, timeout, cancellation,
    response-budget refusal) is NOT a status and MUST NOT start the flow: the rule that an
    unreachable backend is never read as a server verdict extends to refusals.
  * **Exactly once per session.** One adapter instance IS one session; the reference names
    no session object and the instance is the smallest holder of the flag. On the verdict the
    flag is set BEFORE the host flow is awaited (so a re-entrant send from inside the
    login flow cannot start a second flow, and two CONCURRENT unauthorized answers share
    one flow because the check-and-set has no await inside it), the flow is awaited, and the
    request is resent once through the same supplying path. The retry is not re-checked.
    There is deliberately NO public reset, so the named consequence is
    load-bearing for a host: after the flow has run ONCE, this instance never runs it
    again for the rest of its lifetime, and a credential that expires a second time
    in that period surfaces as a plain unauthorized answer until the host
    builds a new adapter. Out-of-band refresh still works, because the provider is
    re-read on every request and the cap bounds the FLOW, not the token.
    Whether "session" should instead mean a login epoch (re-arming after a
    host-notified re-login, or after a completed non-401 answer) is
    a decision the user was asked about on 2026-12-18 and RULED on 2026-12-19:
    "пока оставляем" — the instance-as-session reading STANDS and no re-arm rule is
    added. Recorded honestly: A-F3 leaves "session" undefined, so this
    remains OUR interpretation of the reference rather than a requirement it states, and
    the pinned case "a 401 later in the same session, after successes in between, does not
    re-trigger the flow" encodes that interpretation. If a future reading changes this,
    it is a requirements change that edits a passing assertion, and must come back
    to the user rather than being adjusted to match code.
  * **Host failures propagate.** A throwing token provider or a throwing login flow is not
    the server's verdict and MUST NOT be converted into a transport outcome or a silent
    success; a broken login step surfaces as itself.
  * **Platform.** The integration is pure Dart over the existing transport interface, so
    it compiles into a browser build and wraps whatever transport that build injects. It cannot
    make a transport that throws by design work; wrapping preserves the inner behavior.

Verification note (what is and is not pinned, to keep a later audit from
over-reading this): the behavior above is pinned by
`packages/aiset_remote/test/token_remote_adapter_test.dart` (46 cases, 53 executions;
42 before the review round), anti-vacuity-proven by 39 mutation runs across the two
rounds (the coordinator independently reproduced 10 of them: 7 kills plus one CLAIMED
SURVIVAL in the first round, then in the review round the decisive concurrency
control — a flow started per unauthorized REQUEST reddens exactly ONE
of 53 cases, the new concurrent pin, while all six sequential cap pins stay green — and the
added-field control, which reddens exactly the copy-completeness pin).
Two honest limits:
(i) the `transportCompleted` half of the unauthorized test is DEFENSIVE and NOT killable,
because the seam cannot express "no server answered with status 401" (`RemoteResponse.failed`
always carries status 0 and the private constructor is unreachable) — so that
clause is belt-and-braces, not a pinned behavior; (ii) a REAL browser run of the wrapper over a
host `fetch` transport is unverified (the container has no Chrome), and the web path
is established by compilation only.

Reference: `proposal_aiset_p6_vault.md` (sub-phase P6a; D1–D5 rulings);
`packages/aiset_remote/lib/src/token_remote_adapter.dart`; `spec_aiset_extensions.md` A-F3.

## Composed configuration: one whole-config descriptor, validation over the COMPOSED tree, and an honest degraded view when the remote leg is unavailable

Affected: `SPEC.md` §22 (local and remote MUST use one `EditorSession`
contract; "in remote mode the backend is authoritative and client-side
validation MUST NOT substitute for server validation; an incomplete local
check is marked advisory"); the storage port's `STO-05` rule
("a failure to reach the store is a thrown `AisetFailure` with
`STORAGE_ERROR`, never an empty document — an unavailable backend is not
an absent document", `storage.dart:271-276`); reference A-F1 (composed
`AppConfig` with a remote branch).

Approval: user decision 2026-12-19 — option (b) together with the
degradation posture recommended by the coordinator ("По вопросу один
следуем Вашей рекомендации (b)"), chosen after being shown the
measurement below.

State: confirmed requirement, NOT YET IMPLEMENTED (sub-phase P6c).
Recorded before the code, per the ui-r3 precedent.

Change: the composed configuration is served by TWO sessions,
one per leg (vault and remote branch), behind a router that presents ONE
document to the editor. This shape is forced rather than chosen:
`AisetDocumentRegistration` binds exactly one document to one `storage`
and one compiled `descriptor` (`principal.dart:122-160`), so no single
registration can span two storages. Over those two legs:

  * ONE whole-config descriptor governs the composed document.
  * Validation runs against the COMPOSED tree, never against one leg in
    isolation. Measured reason: validation is performed over the
    stored value (`candidate.dart:456`,
    `_resolveAndValidate(candidate.storedValue(), ...)`), and a
    declared-but-absent required child is a `required` validation error
    (`validate.dart:252-256`). Validating the vault leg alone against the
    whole-config descriptor would therefore refuse a correct split
    configuration whenever the branch subtree is declared `required`,
    because that subtree lives in the OTHER document by design.
  * Composed validation MUST NOT be presented as server validation for the
    branch. Per §22 the backend stays authoritative for the branch subtree:
    a locally composed check that passes does not license a branch write,
    and an incomplete local check is marked advisory instead of
    substituting for the server's verdict.
  * An unavailable remote leg is NEVER treated as an absent branch
    (`STO-05`). The editor opens on the local content only, WITH an explicit
    statement that the branch is unavailable, and MUST NOT render the
    branch's declared values as simply missing.
  * While the branch is unavailable, an edit addressed under the branch path
    is REFUSED with a reason naming the unavailable branch. It MUST NOT be
    routed into the vault leg, MUST NOT be silently dropped, and MUST NOT be
    reported as saved. The host-visible shape stays "no seam, no command": a
    branch-dependent affordance is disabled with a hint naming what is
    missing, never enabled and dead.
  * A save over the composed document keeps the D4 contract: which leg
    committed, each with its own post-write revision token, the failure of
    the leg that did not commit, and `retrySafe` only where replaying the
    committed leg is provably a no-op. Partial success is never
    reported as plain success.

Observable acceptance for the eventual round: a configuration whose branch
subtree exists ONLY in the remote document validates, renders and applies as
one document; the same whole-config descriptor applied to the vault document
alone does NOT gate the composed behavior (it fails `required` — precisely
why composition precedes validation); with the remote leg made unreachable,
the editor still opens on local content with the degraded statement present,
a branch-path edit is refused naming the branch, and a local-path
edit still commits.

Reference: `proposal_aiset_p6_vault.md` (sub-phase P6c; the D4 ruling);
`spec_aiset_extensions.md` A-F1 and D3; `TODO.md` T-128.

## Vault storage declares last-known-good recovery OFF, as an explicitly deferred decision

Affected: the `loadLkg` capability of `AisetStorageCapabilities`
(`storage.dart:89-90`, "whether a last known good version can be
loaded") and the editor's five-outcome last-known-good behavior. Precedents
for declaring the truth instead of imitating the feature: the io adapter
declares it CONDITIONALLY on its chain actually existing
(`backup: keepsChain, loadLkg: keepsChain`, `native_file_storage.dart:184,211,214`),
and the remote `document_api` profile declares
`backup/history/loadLkg` all `false` because no such route exists in that
wire shape and amendment 11 forbids imitating one from a local cache
(`document_profile_storage.dart:169-173`).

Approval: user decision 2026-12-19 — DEFERRED ("Во второму - отсрочка"),
taking the coordinator's option (a): confirm the deferral rather than
order a recovery phase.

State: implemented as a DECLARATION (the vault storage reports
`loadLkg: false`); no recovery code exists, deliberately. The deferral
itself is the requirement.

Change: the encrypting vault storage declares `loadLkg: false`
**even when the storage it wraps declares `true`**, and its
capability `note` states in host-facing terms that the vault does not
offer last-known-good recovery of encrypted documents. Because the flag is
false, the editor offers no such command for a vault document at
all — the "no seam, no command" rule applied honestly, rather than a live
button over a fallback that cannot be validated.

Reason, recorded so this is not re-litigated as an oversight: last-known-good
recovery is defined by the predicate "the recovered copy is
valid". For an encrypted document that predicate can be evaluated
only by decrypting an OLDER revision with the current key and
surfacing it — that is an automatic rollback of the user's newest work — and a
wrong key makes "a copy exists but is unusable" indistinguishable
from "no copy exists at all". Both are user-visible security decisions, not
storage mechanics.

If recovery is ever wanted, it is a SEPARATE approved phase whose design must
include at minimum: an explicit confirmation step; disclosure of
size, revision and date ONLY (never envelope or plaintext content, SEC-01);
a distinct outcome for undecryptable-versus-absent; and a stated answer to
which key decrypts a historical copy after the current key has changed.

Reference: `proposal_aiset_p6_vault.md` (sub-phase P6b half 2 — the posture was
fixed by the coordinator before dispatch and is confirmed deferred by this
entry); `ROADMAP.md` §7.

## §40 amendment: a focusable text input may satisfy the help-affordance rule through its accessible name

Affected: `SPEC.md` §40 (the help bubble / hint rule for controls),
`SPEC.md` §20 (usable with mouse, keyboard and touch); the
icon-only-quick-button §40 amendment already recorded in this overlay.

Approval: user decision 2026-12-18 (question T-118, option (c)) — the user chose the
interpretation reading over adding a hover/long-press tip to the two inline text-INPUT
sites, after being shown that the alternative conflicts with text selection: a
long-press help trigger competes with the caret/selection drag on exactly those fields.

State: confirmed requirement (the rule); the SECOND of the two fields did
not yet satisfy its precondition, and that half is delivered as
code in the same round, not assumed.

Change: for a FOCUSABLE `EditableText` inside the editor, publishing its
hint as the field's ACCESSIBLE NAME satisfies §40's intent for that control, and no
hover/long-press help bubble is required or added. This narrows the literal clause
"Every interactive control MUST expose a localized platform tooltip on long press and
hover and publish its hint to accessibility" (`SPEC.md` §40) in exactly one
direction, and preserves the other half of it: the **tooltip duty** (long press +
hover) is waived for these two fields, while the **accessibility duty** ("publish its hint
to accessibility") is not merely kept but strengthened — the hint must be the field's
accessible NAME, not merely present somewhere in the subtree. Preconditions that make the
reading honest, all three required and pinned per field:
  * the field is keyboard-reachable and focusable (it is, by §20);
  * the hint string is the field's accessible NAME (an outer `Semantics(label:)` that merges onto
    the `EditableText` node, the established `editor_search.dart:168-170` pattern), so a screen
    reader reaching the input hears the hint rather than nothing;
  * the visible hint is not announced twice — where a hint is also rendered as a sibling `Text`, that
    sibling is excluded from semantics (`ExcludeSemantics`, the same file's precedent).
Measured at ratification time (coordinator, `2049947`): the structural form
field already met the precondition (`editor_rows.dart:2841`, comment at
`:2836-2840`), while the scalar editor's field did NOT — its hint is a sibling
`Text` keyed `editor-hint:` (`:2378-2382`) and its `EditableText` (`:2394`) carries no
label wrapper, and no test pinned that field's accessible name. The
precondition is therefore established by the code round, and the
rule is not treated as satisfied until it is.
Consequence for §40 conformance tests: for these two fields the assertion is on the
accessible NAME, not on a tip trigger; adding a tip to a focusable text input would
require a new user decision, because it re-opens the selection conflict this
reading exists to avoid.

Reference: `TODO.md` T-118 (options (a)/(b)/(c) as filed); `proposal_ui_update1.md`
§15 (ui-5/§40 ledger); `packages/aiset_flutter/lib/src/widgets/editor_rows.dart`,
`editor_search.dart`.

## UI chrome: the always-pinned command row count is a budget, and new chrome goes inside the band

Affected: `SPEC.md` §20 (adaptive widths) as narrowed by the re-flow entry above;
`proposal_ui_update1.md` §15 (the reserve ladder and the pinned-chrome predicate).

Approval: user decision 2026-12-18 (question T-124, option (a)), taken after being
shown the measurement.

State: confirmed requirement (a design constraint on future work; it requires no code today).

Change: the editor's reserve for the pinned command chrome is a FINITE
BUDGET, and at the current shipped row count the slack is nearly spent: worst-case
headroom X-min is 11.08 px (it was 56.08 px before `ui-3`), and 2 of 63
(width × text-scaler) cells already exceed the RUNG alone by 4.92 and
0.74 px. Adding one more always-pinned row of the same size makes X negative in 6 of 63
cells (worst ≈ −33 px at 500×1.0), and the consequence is NOT an overflow but
`_aisetUsePinnedChrome` STOPPING the pin on those desktop surfaces — i.e. losing the pinned
chrome and the height-stability property that §20's interpretation in this overlay relies on.
Therefore: future chrome MUST be placed inside the capped, self-scrolling band rather than
added to the always-pinned rows; the number of always-pinned rows is FROZEN at what `ui-3`
shipped; re-measuring `_kAisetChromeReserveRungs` is a separate decision because it
costs fallbacks in the compact cells. The 44 px hit-target floor is NOT tradeable
against any of this. Its authority is the user's report
`local_aiset_bug_report2.md` **AISET-8** (≥44×44 logical px, or a transparent hit area
of that size), which round **ui-r1a** implemented via `_MinHitTarget`/`minHitTarget`
(the row chips; `ui-4` was later CLOSED by that same verification),
and `ui-3` applied to its two quick-command buttons, and
which this overlay's icon-only §40 amendment condition 3 treats as standing; the condition is
mutation-pinned on BOTH surfaces that carry it — `MUT-DEFECT` (`minHit=zero`) turns
HT-01/HT-02/HT-03 RED for the chips (`proposal_ui_update1.md` §15, round ui-r1a), and
`U3-QB-01` fails for the quick-command pair when its `minHitTarget` is removed (round
ui-3; `TODO.md` T-124 names that mutation `MUT-i`, and the ledger records the
coordinator reproducing it by hand at §15 line ~1034 with md5 before→after). Note that `SPEC.md` §40 itself fixes
no hit-target SIZE — it governs tooltips, labels and semantics — so the
floor must be cited to AISET-8 and this overlay, never to §40 alone.

Reference: `TODO.md` T-124 (`UI3-F4`); `proposal_ui_update1.md` §15
(rounds ui-3, ui-r2b reserve measurements).

## The `+/−` toggle's own hit rect stays below the 44 px floor as an accepted, explicitly deferred decision

Affected: the ≥44 logical px touch floor, whose authority is the user's own
report `local_aiset_bug_report2.md` **AISET-8** ("every interactive chip has a
usable target (at least 44×44 logical pixels, or a transparent hit area of that size
around the painted chip)") as implemented through the `minHitTarget` /
`_MinHitTarget` mechanism; the floor is referenced as a standing requirement by this
overlay's icon-only §40 amendment, condition 3.
NOT `SPEC.md` §40 itself: §40 governs localization, tooltips, visible labels and
semantics, and specifies no hit-target size (verified against §40's text at
`2049947`). This entry therefore records a shortfall against AISET-8 and the
overlay's condition 3, not a deviation from a protected §40 clause.

Approval: user decision 2026-12-18 (question ui-r1a-T) — DEFERRED, deliberately not
closed in this cycle.

State: confirmed requirement, NOT satisfied by the code (recorded as an
accepted gap so it is never mistaken for conformance).

Change: the row `+`/`−` expand/collapse toggle's OWN hit rect is smaller than
44 px, because enlarging it means moving the theme token `spacing.toggleSlot`
(`aiset_theme.dart:241`, `_kToggleSlot = 26.0`) to 44 px. Measured blast radius
(coordinator, `2049947`), stated so the decision is priced honestly rather than
by how scary it sounds. **Only one test pins the literal value**
(`test/theme_aiset_test.dart:142` `expect(theme.spacing.toggleSlot, 26.0)`); the
other three consumers read the token and so follow it automatically
(`editor_row_alignment_test.dart`, `editor_row_layout_ui2_test.dart`,
`ui01_breakpoint_test.dart`). The cost is therefore NOT a pile of literal edits —
it is that **`toggleSlot` is load-bearing for far more than the toggle**, so moving it is a
restyle, not a hit-area patch:
  * **row geometry** — content becomes 18 px wider at every depth, moving the
    value-column x (pinned formula `contentLeft(depth) + toggleSlot + 260 + gap`, with a
    FIXED 260 px name column — `editor_row_alignment_test.dart:401`, and the same
    arithmetic re-derived in `ui01_breakpoint_test.dart:264-266, 438-440`);
  * **painted glyph size, in two places** — the row toggle's circle
    diameter is `toggleSlot − glyphGap` (`editor_rows.dart:717`) and the toolbar's
    quick-command glyph square is deliberately the *same* expression
    (`editor_toolbar.dart:1024-1041`, so that the two "read as one family");
    at 26 they are 16 px, at 44 they would become **34 px**;
  * **the export panel's switch box**, which borrows the token to stay on the
    row grid (`export_panel.dart:615`).
Avoiding the glyph resize would need a separate token for the hit slot, which
`proposal_ui_update1.md` §15 already ruled out for the toolbar's sake
("No new spacing token (§15 rules out `spacing.toggleSlot` surgery…)").
A full re-measurement across the width ladder has NOT been performed, because this
decision is deferred; when it is taken up, that measurement is the first step and must
include whether the narrowest supported editor width still fits a row. The row-action CHIPS reached ≥44×44 in round
**ui-r1a** (`proposal_ui_update1.md` §15 round table: "report2/AISET-8 **chip** hit targets
≥44×44"; pinned by `test/editor_row_hit_targets_test.dart`, whose header reads "ui-r1a
regression"; `ui-4` was subsequently CLOSED by that same verification with no
new dispatch), and the existing `_MinHitTarget`/`minHitTarget` mechanism is untouched by this
deferral. That mechanism cannot simply be reused on the toggle, and the reason is
recorded so no future round re-derives it: a chip's transparent hit box works because
it grows **in flow** inside the action line, which has room for a larger layout box
while the painted chip keeps its density-token size (`_MinHitTarget`,
`editor_rows.dart:2148-2162`, which also proves the alternative does not work:
a 44 px box that merely OVERFLOWED a 26 px slot reports 44 to `getSize` while
taps outside the 26 px fall through, because every `RenderBox.hitTest` on the way down
gates on its own `size` — verified by execution there). The toggle's flow width is
pinned by the slot itself — both the container and non-container branches
return `SizedBox(width: paint.spacing.toggleSlot)` (`:702-710`) — and that
slot is deliberately the tree's shared leading-edge alignment (`ALIGN-02`), the same
token the name-column and value-column formulas add into. So **within the existing row
structure**, a live ≥44 hit area means `spacing.toggleSlot` = 44 and therefore moves
that geometry (`editor_rows.dart:697-701`). This is a claim about the shipped
structure, not a proof of impossibility: a hit area that ignores the slot would have to
be hoisted into a row-level stacking context, which is a redesign of the
alignment the token exists to guarantee — a larger change than the token
one, and not what this deferral contemplates. Hence a theme-token decision. This is the only known, user-accepted AISET-8 shortfall of the shipped
editor and it is listed here rather than in a test, so that a future audit reads it as a
decision and not as an oversight.

Reference: `proposal_ui_update1.md` §15 (ui-r1a-T), `ROADMAP.md`.
