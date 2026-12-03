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
