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

State: confirmed requirements (not yet implemented) — the implementation lands in
the `proposal_aiset_flutter_update1.md` P0 stage together with the compatibility-corpus
re-baseline; until then the engine keeps the previous behavior.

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

Reference: `proposal_aiset_flutter_update1.md` (P0 decision set D-1, D-2, D-3, D-5); Python
`src/aiset/validator.py`, `descriptor.py`, `service.py` at `294f3db`.

## Compatibility sync with aiset 0.1.1: deliberate divergence on union drift-drop

Affected: SPEC.md §12 (the `read_only` boundary on writes); the
divergence mechanism of `SPEC_.md` amendment 38.

Approval: user decision 2026-12-06 ("по D-4 следуем вашей рекомендации") — keep the strict
Dart behavior and register the divergence rather than adopt the relaxation.

State: confirmed requirement (not yet implemented as a registered divergence).

Change: dropping an undeclared (drift) key inside a **union** whose non-active alternative is
governed `read_only` or `const` stays **refused** (`FORBIDDEN`) in aiset-flutter. Aiset 0.1.1
permits this write; the divergence is registered in the compatibility corpus
catalog with the baseline evidence preserved, on the ground that a `read_only`/`const`
fence of any alternative of the governed node protects that subtree, consistent with the
ratified both-sides boundary rule for imports.

Reference: `proposal_aiset_flutter_update1.md` (decision D-4); corpus case
`op_drop_union_drifted_key`; Python `src/aiset/service.py` drop path at `294f3db`.
