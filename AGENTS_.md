# AGENTS.md correction proposals

Proposals only — this file is NOT an active instruction and grants no authority.
`AGENTS.md` is read-only for agents; consolidation is done by the user or an external
process.

## 1. Project boundary: this codebase is a host-neutral library

**Affected:** `AGENTS.md` §Core rules / §Workflow (the code has no statement about
which repository or product an assigned task may target).

**Reason (incident 2026-12-12):** the user forwarded an aiui product task ("Xiaozhi
device authorization by activation code") that was intended for the aiui
developers and had reached the coordinator by mistake. The coordinator dispatched an agent
into `/workspace/aiui` — another project's repository, another team's
uncommitted working tree. The feature had already been implemented there by the aiui team, so
the only outcome was a concurrent writer in a foreign repo, plus a
stale sentence left in their `proposal_server_tasks.md`. The user then restated the
governing principle: aiset is a universal tool, not built for one host, and host-specific
changes are not permitted.

**Recommended replacement:** add to §Core rules:

```markdown
- Work only inside the repository (and its packages) that this instructions file governs.
  Other projects sharing the environment have their own owners, instructions and working
  trees: do not edit them, do not dispatch agents there, and do not "assist" with their
  tasks. If an assignment targets another project, stop and confirm
  ownership before any action, including read-mostly edits such as updating their documents.
- Where this project's code, specifications or documentation are host-facing,
  keep them host-neutral: the library MUST NOT contain behavior, wording, resource names or
  conditionals bound to one particular host application. Host-specific requirements belong
  to the host's own specification; the library's own text may name a host only when
  quoting an existing approved provision (e.g. `SPEC.md` §35 defers the
  `aiui` integration surface), and such quotations MUST NOT be extended with new host bindings.
```

**Notes:** `SPEC.md` already carries the deferral mechanism for host-specific
provisions (§35, "aiui host integration deferred from the MVP"), so the second bullet is a
clarification of existing intent rather than a new requirement. A read-only audit on 2026-12-12
found exactly one host mention inside library code — a doc comment in
`packages/aiset_core/lib/src/merge/merge.dart:14` — recorded here rather than edited, since the
first bullet is still a proposal.
