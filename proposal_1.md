# Settings editor audit: reliable writes and a clearer interface

Status: completed
Approval: user instruction 2026-11-30 — "обеспечить полную реализацию всех пунктов
proposal_1.md", followed by the standard loop (reviewer + two testers). This assignment
authorizes implementation of every item below within its stated scope; the audit
"Already changed" code is committed at `8892eee`.

Progress 2026-12-01 (coordinator): items 1 (import review bind + §12 whole-document replacement in core; UI selector DEFERRED — see item 1 note below), 2 (controller retires only the submitted batch on Apply), 3 (audit-sink exceptions contained at the one boundary), 4 (bounded native HTTP response buffering with the caller's byte budget) — RELIABILITY ITEMS ALL IMPLEMENTED AND INDEPENDENTLY VERIFIED ANTI-VACUITY. Visual-review rows 1a (bool/enum switch/selector), 1b (Apply primary/Discard secondary/Document tools overflow), 2a (centered width-capped form + section headings), 2b (cross-sibling value alignment + technical-details disclosure + keyboard path for closed-set chips), 3a (showcase Demo tools restructure), 3b (import review reorder + Show details toggle + explicit merge indicator) — ALL IMPLEMENTED AND INDEPENDENTLY VERIFIED. Remaining: a UI affordance to SELECT ImportMode.replaceDocument is deliberately NOT added: it would surface a §12-level product decision ("replacement default vs merge default") that agents cannot make silently; the core already supports the mode and the shipped UI indicator ("Merge into the saved document") already satisfies row 3's "distinguish ... from a replacement" clause. Escalated for user decision post-freeze.

The standard loop closed on top of that implementation: reviewer pass `p1-review`, two
tester passes, then the coder fix rounds.
(a) All four reliability items and all six visual rows landed, each with independent
anti-vacuity verification of its own (a mutation of the shipped behavior flips the
corresponding tests RED).
(b) The reviewer opened R-P1-01 (the `read_only` §12 boundary was not enforced on import),
R-P1-02 (a `replaceDocument` commit skipped the host pre-commit probe) and R-P1-03 (item 3's
"value-free diagnostic" was a `TODO`, not a hook); all three were closed by
`p1-review-fixes`, together with S-P1-06 (`preserveLocalSecrets` + `replaceDocument` is now
refused `BAD_REQUEST` instead of silently ignored) and S-P1-07 (the `Limits.maxBodySize`
doc note).
(c) Tester A2 (backend) landed 15 adversarial regression tests and surfaced F-A2-04, the
sibling §12 hole: a `replaceDocument` that OMITS a `const`-declared key deleted it. Closed by
`p1-const-gate` with a dedicated pre-commit gate.
(d) Tester B (frontend) landed 52 new tests and surfaced TB-F1 (the toolbar commands had
no keyboard path, unlike the row controls) and TB-F2 (a concurrent Apply could clear an
unrelated `REVISION_CONFLICT` banner); both were closed by `p1-tb-fixes` and
`p1-tb-f2-only`.
(e) Documented residuals, accepted rather than fixed: Q-P1-10 (a concurrent `applyPending`
re-submit is bounded by the service CAS — the worst case is a spurious `REVISION_CONFLICT`);
F-A2-03 (JSON5 whitespace trivia such as `[1, 2 ,]` is rejected) is a post-freeze grammar
question, outside this proposal; F-A2-05 / `p1-replace-selector` (a row-3b UI selector
for `ImportMode.replaceDocument`) is deferred pending the user's §12 default decision.

## Scope and requirements

Audit of revision `868277a`. The first three items below were observed with normal public
API calls against disposable memory stores. The fourth is a transport resource bound
identified by reading the implementation; it is not a claim of a live-server incident.
The aim is to prevent data loss or misleading results, without another write pipeline,
a new state-management framework, or a general rewrite. The visual review below covers
both runnable web examples and distinguishes changes already made from proposed work.

## Implementation plan and acceptance checks

### 1. Bind Import confirmation to the candidate actually reviewed — high

The [panel](packages/aiset_flutter/lib/src/widgets/import_panel.dart#L477) previews and
commits in separate calls. The [core](packages/aiset_core/lib/src/pipeline/service.dart#L1290)
constructs the expected revision pair from the state available **during the second call**.
Its CAS protects that write, not the earlier review. In the audit, a preview was followed
by an ordinary edit through the same service; Import then reported `stored: true` for a
candidate different from the one previewed. The panel's refresh guard is useful but
cannot enforce a contract for headless clients or replace the service check.

- [x] Return the reviewed source/descriptor pair with the preview. Require it for confirmed
  imports, binding the input and options to the review; recheck it in the existing commit
  path. A stale confirmation must write nothing and require a new review, not retry.
  *Shipped:* a dry run answers `AisetImportResult.review` (`AisetImportReview`); the
  confirmed call passes it back through the new `review:` named parameter and the CAS
  `expected` binds to the reviewed pair. A no-token commit keeps its pre-token
  one-shot behavior, so existing callers are unchanged.
- [x] Keep *replace document* distinct from *merge into document*. The shipped
  [stage-4 scope](proposal_stage4_service_operations.md#L488) deliberately exposes only
  merge; `arrayMode: replace` is **not** document replacement. The audit confirmed that
  default import kept an old key and [re-rendered](packages/aiset_core/lib/src/pipeline/import_document.dart#L249)
  the tree without either source's comments. When completing §12, offer explicit
  replacement using the validated incoming JSON5 bytes and the same permission, probe
  and CAS checks. Keep merge available and identified; do not silently reinterpret
  existing merge callers.
  *Shipped:* `importDocument` takes a named `mode:` (`ImportMode.merge` |
  `ImportMode.replaceDocument`); a replacement stores the incoming source verbatim and
  removes omitted keys, under the same permission, §12 boundary (`secret`, `read_only`,
  `const`) and CAS checks, and now also the host pre-commit probe (R-P1-02).
  **Open, for the user:** `SPEC.md` §12 words replacement as the import *default*,
  while the shipped default remains `ImportMode.merge` to preserve the pre-existing
  headless merge callers; replacement is therefore opt-in via `mode:`. Resolving which
  default ships — and whether the UI exposes the choice — is a §12-level product decision
  (F-A2-05), not an agent's to make.
- **Accept:** review at R1, commit another edit at R2 through the same service, then
  confirm the old review: `REVISION_CONFLICT`, R2 unchanged. With no intervening edit,
  commit the reviewed candidate. Explicit replacement must keep incoming comments/CRLF
  and remove an omitted old key; merge must retain unrelated object keys. Exercise both
  through the public service, not just a button.

### 2. Do not clear edits made while Apply is in flight — high

The [controller](packages/aiset_flutter/lib/src/controller/controller.dart#L639) copies
the operations it submits, then [clears the live draft](packages/aiset_flutter/lib/src/controller/controller.dart#L692)
after storage and refresh finish. Holding a pre-commit probe open, staging a second edit
and releasing the probe stored only the first edit and left **no** pending edit. The
default editor's busy button is not a lock for a host using the public controller.

- [x] Track the submitted batch separately from subsequent edits. Retire only that
  batch on success. If subsequent edits no longer apply cleanly to the new base,
  preserve them for explicit review rather than silently rebasing. Define the same
  boundary for Revert/remove during Apply; do not discard later edits by counting a
  prefix of a mutable list.
- **Accept:** a suspended Apply followed by staging B stores only A; B remains visible
  and dirty. Refusal preserves the uncommitted draft; `stored: true` with `apply_failed`
  retires A once. No test should need a timer or a real device.

### 3. Isolate audit-sink failures from durable write results — high

The [service](packages/aiset_core/lib/src/pipeline/service.dart#L2285) emits `operations`
after a successful CAS and before returning the write result. Its
[audit adapter](packages/aiset_core/lib/src/pipeline/service.dart#L2491) calls host code
directly. A sink throwing on that event made Apply throw while the store already contained
the new value. The controller still held the submitted draft. Retrying would be the wrong
recovery action.

- [x] Contain observer exceptions at the audit boundary. Preserve the actual commit and
  application result, continue subscription delivery, and report the audit failure via
  a separate value-free diagnostic. Do not send that diagnostic to the failing sink
  again. Do not weaken the pre-commit veto or conditional-write rules.
  *Shipped:* the containment landed with item 3; the diagnostic half — which R-P1-03
  found was still a `TODO` — is the optional `AuditSinkFailureListener`
  (`onAuditSinkFailure`) on `AisetService` and `AisetBootstrap`, which receives the event
  name and the exception and never the payload.
- **Accept:** a throwing audit sink after CAS still yields `stored: true`, one write,
  the correct revision/application state and one subscriber notification. A genuine
  pre-commit refusal remains a refusal. Diagnostics contain no configuration values.

### 4. Bound native HTTP response buffering — medium

The [native transport](packages/aiset_remote/lib/src/transport_io.dart#L84) appends
every chunk to a growable `List<int>`, then makes a second full byte copy and decodes
text, even for a raw-document response. The [core limits](packages/aiset_core/lib/src/validator/limits.dart#L20)
define an 8 MiB default document/body profile; later validation cannot cap memory
already consumed by the transport. This matters for mobile clients as well as for a
misconfigured backend.

- [x] Enforce the applicable byte budget while reading the stream, including responses
  with no declared length. Accumulate bytes once; decode text only where the profile
  needs it. Keep raw source bytes (including a BOM) exact and keep credentials and
  response contents out of diagnostics.
- **Accept:** at-limit responses work; an over-budget response stops reading and reports
  a bounded failure. If a write was sent but its acknowledgement cannot be verified,
  preserve the uncertain-outcome/reread behavior; do not automatically repeat it.

## Visual review: make the editor read like a settings form

The basic editor opened with an expanded tree, a blank-looking search field and a row
reading `bool  Muted  muted  false`. On the token row, `string` came before the name
but `protected` came **after** the help text. Type, flags and commands such as `remove`
used the same outline. In the showcase the same editor sat above a demo footer; **More →
Import JSON5** opened a panel with four rows of merge options, a diff and a large JSON preview.

**Already changed:** Both examples now lead each row with the setting name and value.
Type and flags stay together in one quiet, wrapping group after the value; they are
readable text rather than apparent buttons. Help and actual commands remain separate.
The search field has a visible label even after typing. The basic editor now bundles
the Material font its theme switch uses. These changes do not alter permissions, secret
masking, staging or persistence.

The revised showcase was inspected in a desktop browser and the basic editor in a
390 × 844 CSS-pixel viewport: the theme glyph rendered, and a type/flag pair that did
not fit beside the value moved together to the next line.

| Priority | What still gets in the way | Proposed change and acceptance check |
|---|---|---|
| 1. Make the ordinary edit obvious | Opening **Muted** shows a text field, `true`, `false`, **Stage** and **Cancel** for one binary choice. **Validate**, **Apply**, **Revert**, **Reload**, **Source** and **More** have similar visual weight. | Use a labeled switch for an ordinary bool and a selector for an enum; expose raw/template input only where applicable. A toggle stages a change, never saves it. Make **Apply changes (1)** the primary action and **Discard** secondary; put source/reload with document tools. A first-time user should be able to change Muted, identify the unsaved state, then apply or discard without opening a technical panel. |
| 2. Give the form a readable structure | On desktop the controls cluster at the left while dividers stretch across the viewport. All groups start expanded; repeated keys such as `Volume volume` compete with the human label. | Use a centered, width-limited form with clear headings such as **Player**, **Profile** and **Appearance**. Align names and values across siblings; keep technical keys/types available in details without hiding security, read-only or error states. On compact screens stack within a section instead of shrinking the controls. At 360 and 1280 logical pixels, the same setting must remain findable by label **and** key, keyboard-editable, and visible after search/reveal. |
| 3. Separate routine use from demonstrations and technical choices | The showcase footer gives its failure simulation stronger visual emphasis than most editor actions; it also displays a storage key and implementation notes. The import review puts `base`, `update`, `loaded` and `existing` far from their labels and displays the full candidate before the confirmation. | Put simulation controls and implementation notes inside a clearly labeled **Demo tools** section. Start import review with the source, what will change and what happens to local secrets; keep merge options near their labels, with raw JSON under **Show details**. Before committing, a reviewer must still see the active array/secret policy and distinguish the sample import from a replacement. A stored-but-not-applied result must remain explicit, not disguised as a save failure. |

**Shipped (2026-12-01): (1a)(1b)(2a)(2b)(3a)(3b)** — every row of this table is implemented
and independently verified (1a bool/enum chips, 1b toolbar emphasis + `Document tools`
overflow, 2a centered capped form + section headings, 2b name/value alignment + technical-details
disclosure + keyboard path, 3a showcase Demo tools, 3b import review reorder + Show details).
Row 3's "distinguish the sample import from a replacement" half is met by the
`Merge into the saved document` indicator; a UI *selector* for `ImportMode.replaceDocument`
stays deferred with the §12 default decision recorded under item 1.

Use the host's existing theme, typography and accessibility semantics rather than a new
palette or icon-only controls. Verify the proposed layouts in light/dark and at increased
text scale; changing density or opening details must not reset the draft or focus.

## Verification basis

The existing import/merge/export and Python corpus checks passed, as did the HTTP profile
tests with fake transports. Those suites do not prove the interleavings above. Separate
in-memory audit probes exercised them without changing project fixtures. No live backend
or platform-wide load test was used. Shipping deferred features and changing release
priorities are outside this proposal.
