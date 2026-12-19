# ROADMAP.md — aiset-flutter

Directions, the staged plan, deferred work and the **V1.0.0 boundary**. Entries here are **not** implementation
authorization. Normative requirements live in `SPEC.md`; near-term tasks in `TODO.md`; component layout in
`ARCHITECTURE.md`.

---

## 1. Where the project stands

**Stages 0–3 complete; stage 4 in final stretch.** Stages 0–1 closed the requirements and
compatibility corpus; stage 2 landed the pure-Dart core plus all storage adapters + bootstrap + revisions + descriptor +
resolver + merge + doctor + getTree + LKG core + import/export core contracts; stage 3 delivered
the `basic_editor` vertical slice with real persistence, generated tree, search, status and structural commands.
Stage 4 is now adding the operational surface: import/export panels, doctor repair, LKG panel,
subscription affordances, and the `showcase` example. All code is **uncommitted** (working tree
clean at `a82d90a`; agents never git-write).

### The V1.0.0 boundary

**V1.0.0 is the first releasable integration-ready version.** It marks the point where the project is
**feature-complete for library use**, with a stable public API and full documentation. Everything not on the
critical path to this moves to **post-V1.0.0**.

The three MVP requirements, per the user's 2026-11-27 decision:
1. **API fully defined:** every integration path (bootstrap, controller, editor, shells, seams) is public and stable.
2. **Critical functionality working:** the acceptance IDs OPS-01, SRC-01/02, DOC-01, LKG-01, IO-01..06, REV-01, APP-01,
   MRG-02..07 are met and verified.
3. **Documentation complete:** `README.md`, `docs/` trio (overview/build-from-source/integration), `TEST.md`
   updated, `LICENSE` files in place, attribution added.

Non-blocking enhancements (localization beyond `en`, tooltip/hint **coverage parity** on
the remaining inline text-input sites (T-118; the presentation surface itself SHIPPED in ui-r2c,
see "Tooltip / hint surface" below), accessibility polish,
remote compatibility certification, full platform matrix) move to **post-V1.0.0** unless they fall out
of critical work "за одно".

### Standing rules (user, 2026-11-10)

Normative text: `SPEC.md` amendments 30, 32, 33.

1. The **newest commit** of Python `aiset` is the most correct description of required behavior; the
   practical implementation prevails over documentation, and code and tests outrank Python prose.
2. `aiset-flutter` is **not a fork**. It is written from scratch.
3. Required: **mutually compatible descriptor templates and config files**, and a **close**
   functional profile — automatic editor construction, embedding and so on — realized the Flutter way.
4. Parity is **not** a goal. Interface specifics and anything Flutter does differently go the Flutter path,
   not an imitation of the Python sample. Functionality is similar, not identical.
5. A capability Python `aiset` does **not** implement is **not** implemented here for now. This library does
   not run ahead of the Python project; when Python gains such a feature it becomes in scope later.
6. As of 2026-11-10 no newer Python branch exists, so the newest public commit is the whole authority.
7. **Git belongs to the user.** The user creates commits and pushes. Agents stage, commit, push and
   configure nothing, and until the user says otherwise **nothing is committed by an agent**.
8. The project is **open, MIT-licensed** (`SPEC.md` amendment 34). Publication to pub.dev is not planned now
   but is not excluded later.
9. **English only** for everything this project produces — code, comments, documentation, memory,
   generated artifacts — with the single exception of localization and translation files, which are written in
   their target language. Dialogue with the user is in the language the user chose.
10. **`aiui` is not part of the MVP.** Generic mechanisms are built; the aiui host
    integration surface is deferred (`SPEC.md` amendment 35).
11. **No local-space data in git** — no private addresses or host names, no keys or tokens, no
    computer or user names, no local absolute paths. Values live in git-ignored configuration and are
    referenced by variable name only (`SPEC.md` amendment 36, SEC-02).
12. **`local_*` files are the exception.** Prefer `.env` and configuration by variable; create a
    `local_` file only when no ordinary mechanism hides the value (`SPEC.md` amendment 36).
13. **Stalled work is restarted, failures are not.** A step that stops because it waited —
    a timeout, a killed process, a transport error — is retried until it completes, and
    slowness is never treated as a defect. A step that fails for a stated reason is reported on the
    first occurrence: retrying a real failure until it goes green would hide the bug. Per-environment
    numbers, helper scripts and tool-specific budgets are working notes and live in
    `memory/context.md`, not in this plan.
14. **The repository is author-neutral.** Files that describe the agent system or one developer's
    tooling — `AGENTS.md`, `memory/`, `.opencode/`, `local_tools/`, anything `local_*` — are not versioned.
    The reason is not tidiness: **another author may use entirely different tools**, and the project must
    build, test and run without a single one of these files. That property is a requirement, recorded
    as `SPEC_.md` amendment 37 with acceptance ID LIB-04. Where a tracked document
    names one of these paths, it describes the policy behind it and treats the path as an example, not a
    dependency.
15. **"Verified" currently means Web and Android only** — what this environment can actually run. The
    platform list grows when the toolchains become available; until then other platforms are reported as
    unverified, never as passing (`SPEC.md` amendment 25).

The upstream Python behavioral authority is reachable read-only at
`https://github.com/DenisDx/aiset` (`main` @ `294f3db`, aiset `0.1.1` — the pin `fixtures/BASELINE` records after the P0-c re-pin of 2026-12-14; the earlier `d4adb45` (2026-11-11) re-baselined the frozen defect batch and `cbb74c7` was the initial snapshot). The container has no push
credentials, so upstream is a fixed input, not a collaboration target.

## 2. The V1.0.0 completion plan

The plan below is the ordered set of **critical** actions to reach V1.0.0. Everything marked
**post-V1.0.0** is explicitly deferred and does not block the release. Non-critical polish that
"falls out naturally" from a critical slice stays with that slice.

### 2.1 Before V1.0.0 (critical path)

**A. Finish stage 4** (currently in flight):
- [x] **4f — Subscriptions / change-event affordances** (amendment 8; REV-01 acceptance ID).
      **DONE 2026-11-27** — controller `_activate()` registers ONE `service.subscribe(documentId, [''],
      _onExternalChange, principal:)`; the listener defers the reload via `Timer(Duration.zero)`
      to escape the write-gate's `_deliver` synchronous context (prevents
      dispose/reentrancy); a dirty editor DEFERS the refresh (amendment 8 draft-isolation).
      SEC-01 posture is enforced by the SERVICE at delivery time (the mixed-batch
      case suppresses the WHOLE event — pinned by test 4f-03). When
      `externalRefreshCount` moves the editor paints a status line reusing the
      EXISTING `actionReload` chrome (no new ARB key). The tree is now
      **253 green** (250 baseline + 3 new UI4f tests), analyze clean. Anti-vacuity M1/M2
      NOT run yet (deferred to the reviewer pass §2.1.B).
- [ ] **4g — `showcase` example** (amendment 27; APP-01 acceptance ID). Per the user's 2026-11-27 answer:
      **narrow scope** — a second example app that wires the **real** host seams (import/export,
      doctor, LKG, subscriptions), README + tests. The proposal §4g wording is what is built; the
      broader SPEC 24a "declarative scenario harness + registry + all catalog scenarios" is a
      **post-V1.0.0** track (it requires building a new core-adjacent harness component, far outside
      one slice).
- [ ] **4h — Stage-4 gate.** Full re-run by the coordinator: all six packages + both examples + analyze + hygiene scans +
      clone pristine, Playwright + Android smoke of the new surfaces (D-06 honesty: only Web + Android are verified),
      stage-4 exit report. After 4h passes, stage 4 closes (the user authorized the coordinator to close it on a
      verified gate).

**B. Code review pass** (critical fixes only):
- [ ] **reviewer** audits the stage-4 code (the 4e-ui panels + 4f subscription affordances + 4g showcase).
      The reviewer flags weaknesses, risks, tautological tests and refactoring opportunities.
- [ ] **coder** addresses any **critical** findings (bugs, API leaks, contract violations). Non-critical
      refactoring suggestions can be deferred to post-V1.0.0.

**C. Deep functional and UI test pass**:
- [ ] **tester** runs the typical full functional test suite (describe the stage-4 additions, link the specs)
      and records results in `TEST.md` if protocols changed; finds spec/behavior discrepancies.
- [ ] **uitester** exercises the new UI surfaces (Doctor repair, Import panel, LKG panel, subscriptions live-update,
      showcase seams) for correctness, design, behavior at different resolutions and a11y.
- [ ] **coder** fixes any critical bugs or discrepancies found in steps B or C. If the volume is large,
      the loop may repeat (reviewer → tester/uitester → coder → re-gate). The user's protocol allows this.

**D. Documentation pass** (the V1.0.0 acceptance requirement #3):
- [ ] **documenter** (or coder, whichever is authorized by project rules — the user's 2026-11-27 decision says
      "documenter prepares and updates ALL documentation") completes:
  - `README.md` (root) — short connection path, no backend; honest platform claims (Web+Android verified, others compile-only).
  - `docs/overview.md`, `docs/build-from-source.md`, `docs/integration.md` — the amendment-39 trio.
  - `TEST.md` — current counts, all test-file areas (was stale after UI slices).
  - `ARCHITECTURE.md` §2/§3/§4 — merge arrayMode row, import/export/lkg/getTree/doctor data flows, new public
    API surfaces (the five seam types just published + loadLkg + getTree + doctor + validateOperations + importDocument/exportDocument), and
    the still-stale planned-API caveats removed.
  - `docs/grammars.md` — add the "Array merge modes" section per proposal_array_merge D3/D5, or link `spec_array_merge.md`
    (which may need to be created if it does not exist — coder confirms).
  - Proposal progress ticks: stage-4 proposal §D0/§D3 stale lines ("entries disabled in UI-1" → now Doctor+Export+Import+LKG enabled);
    slice-map progress (UI-1/2a/2b/3/4a/5/1b all DONE); 4g/4h ticked when landed.
  - `DOCUMENTS.md` — new file rows if inventory changed.
  - **C2 LICENSE files:** create `packages/aiset_core/LICENSE` and `packages/aiset_functional/LICENSE` (same MIT text as root, per amendment 34).
  - **C3 attribution:** add the upstream attribution notice with the MIT text beside any verbatim upstream material
    in `fixtures/python_compat/` (T-07). **Coder does this** (the user's 2026-11-27 instruction).
  - Any other stale or missing doc the coordinator finds during the gate review.

**E. V1.0.0 freeze and commit**:
- [ ] **coordinator** runs the **final gate check**: all acceptance IDs met, all six packages green + examples,
      analyze clean, hygiene scans pass, Python clone pristine, public API reviewed for stability (the user may
      ask a last review), documentation complete and cross-linked. The gate produces a **stage-4 exit report**
      + a **V1.0.0 readiness report** (the two can be merged).
- [ ] The report lists:
  - every acceptance ID and how it is met (test file or manual evidence);
  - verified platforms (Web + Android only per D-06);
  - documented limitations (no Chrome toolchain, no Linux/iOS/Windows verification; subscription
    affordance may be minimal; the showcase narrow scope per the user's decision);
  - open post-V1.0.0 items (they do not block).
- [ ] The **user** reviews the report, does a final spot-check if desired, makes the commit(s) that will
      be tagged `v1.0.0` on the host, and pushes (agents commit nothing; git belongs to the user per standing rule 7).
- [ ] The coordinator **stops and reports the V1.0.0 freeze** to the user. The user may then
      begin integrating the library into other projects.

### 2.2 Post-V1.0.0 (deferred; does not block the release)

The items below are **not** on the critical path. They can be worked in **any** order or parallel tracks after V1.0.0
is tagged, unless a later user instruction re-prioritizes.

1. **Full localization** (B1 answer: translations after V1.0.0). Ship `zh-Hans`, `yue` (+ `zh-Hant` fallback), `ru` resources.
   Per D-10 the tag is `yue` with `zh-Hant` script fallback. The **user or native speakers supply the translations**;
   coder wires the resources + ARB + goldens + gen-l10n + fallback reporting policy (amendments 40/41/43/46 are already normative).
   Until V1.0.0 only English (`app_en.arb`, 228 keys) is shipped; a locale-unaware reader still resolves the descriptor default
   language or the literal text (amendment 46).

2. **Tooltip / hint surface on every interactive control.** The SURFACE ITSELF IS SHIPPED
   (`proposal_ui_update1.md` §15 ui-r2c + ui-6/ui-6b): `chrome_tooltip.dart` presents the §40 help bubble on
   hover (pointer) and long press (touch) through the library's own `OverlayEntry` presentation — deliberately
   NOT the SDK `RawTooltip`/Material `Tooltip`, which is a §17 breach and cannot prove an unchanged
   semantics tree — with adaptive text-glyph help per the §40 amendment 13. So the
   amendment-40 HLP-02 carrier is in place. What REMAINS is full-COVERAGE parity, and it is small: the two
   inline text-INPUT sites publish their hints to semantics but are not tip-wired (finding UIR2C-F1, open
   decision **T-118**). Post-V1.0.0/optional scope is now only that residual coverage, not the surface.

3. **Stage 5: Simple/advanced modes, theme and localization polish, fragments and extensions** (B3 answer:
   "all that can be moved, move post-V1.0.0"). The stage-5 acceptance IDs SIM-01, LOC-01, EXT-01, HUI-01..HUI-12 are **not**
   MVP-blocking per the user's decision. They form a separate **post-V1.0.0 proposal** when the user chooses to start that stage.

4. **Remote Python compatibility certification** (stage 7): tier-1 mutual-compatibility matrix against a
   real Python backend, browser concurrency (cross-tab), full platform matrix. Deferred until V1.0.0 ships.

5. **Technical-debt residuals** (D1/D2/D3/D4 answers):
   - **T-104** arrayMode/preserveLocalSecrets **extended CORPUS matrix**: deferred to **post-V1.0.0** (D1 answer).
   - **T-50** fsync `.back` rotation + conflicted copy: stage 5 (D2 answer: "if you think better stage-5 then stage-5").
   - **T-110** a11y leaf-label nit (add/remove/reveal chips repeat visible token as accessible name): **included** in the post-V1.0.0
     tooltip/accessibility pass (D3 answer).
   - **T-111** stale comments (two test-file comments): **fix in-place** when a documenter or coder
     touches the file (D4 answer: "do as you propose"). The coordinator will queue this as a tiny hygiene patch either
     in the final V1.0.0 doc pass (if documenter touches those test files) or immediately post-V1.0.0.
   - **T-113** three pre-existing **horizontal** `RenderFlex` overflows in `aiset_flutter`, all
     reproducible at `85a4ead`/`7b66ee0` so none is a regression of the pinned-chrome work, and none is a
     `local_aiset_bug_report1.md`/`local_aiset_bug_report2.md` item: the Doctor repair-action Row
     (`aiset_editor.dart:3423`, keys `doctor-safe-repair`/`doctor-apply`, 332–2306 px — at width 360 for every text
     scalar and at 840/1280 from 2× up, whenever a Doctor report is open), the Doctor class Row
     (`aiset_editor.dart:3564`, 16–412 px at ≤240 width, ≥2×), and `_DraftRow` (`editor_toolbar.dart:933`,
     80–140 px at ≤240 width, 4×). The ui-1 exception-free acceptance grid does not cover them because it never
     opens Doctor. **User decision 2026-12-08: record only, do not fix** — the same one-line
     `Row`→`Wrap` treatment used for the `_SearchResults` header, the `_DraftPanel` header and the masked-secret
     value row would apply, but it needs its own round (and a masking-semantics check on the secret row).
   - **Pinned-chrome reserve: scope limit above 4.0× text scale** (reviewer/coder measurement conflict
     resolved by the coordinator's own re-run 2026-12-08). `_kAisetChromeReserveRungs` is measured through 4.0×,
     and the extrapolation continues the last segment's slope, which is the steepest one only for rungs
     180/320/360/840 (at 240/500/700 the maximum slope is the 2.75→3.0 segment). Above 4.0× the reserve therefore
     under-states the uncapped chrome rows and the pinned root `Column` overflows **vertically** — measured
     8.5 px at 700/4.5×, 98 px at 700/5.0×, 120 px at 360/5.0×, 80 px at 1280/5.5×. No shipped surface runs a text
     scalar above 4.0× (device accessibility caps near 2×; browser zoom can exceed it), and the acceptance
     grid ends where the measurements do, so this is the table's declared scope, not a failing
     check. **User decision 2026-12-08: leave it as a scope limit** — raising the grid requires adding
     measured rungs (or a steepest-segment extrapolation), and both change when pinning engages, which
     is a UI1-02-shaped behavior change that must not be folded into an unrelated round.

6. **Filing upstream divergence A51** (D5 answer: "do as you see fit"): the proposal §D4 ESCALATE-2 resolution
   says "FILE A51 upstream" (read-only source nulling asymmetry — our conservative `rawSourceVisible==false` posture vs the baseline's
   per-node nulling). Per the standing rule (reproduce Python functionality, never its bugs; every baseline defect goes into the
   live notes file), the coordinator **will** file A51 with its two-sided reproducible snippet after V1.0.0 (post-freeze, before any
   post-V1.0.0 development starts). It does not block V1.0.0; no code path depends on it; and the notes file is
   correspondence to another team, so per the prior gate A47–A50 received, the coordinator takes the decision to file it once the
   project is stable enough to hand over cleanly (i.e. at or after V1.0.0). The V1.0.0 gate report will note "A51 to be filed post-freeze" as
   an open action item.

### 2.3 The loop protocol (user's 2026-11-27 instruction, binding)

```
Coder builds the critical path (A → E above).
  ↓
Reviewer audits the code (findings → triage).
  ↓
Coder fixes critical findings (non-critical can defer).
  ↓
Tester runs functional suites; uitester exercises UI (both may find discrepancies or suggest improvements).
  ↓
Coder addresses critical bugs / discrepancies. If many fixes landed,
  loop back to reviewer + testers (up to 2 rounds per §AGENTS).
  ↓
Documenter prepares ALL documentation (D above).
  ↓
Coordinator runs the final V1.0.0 gate (E above), produces the readiness report.
  ↓
User reviews, commits, tags `v1.0.0`, and **work on V1.0.0 stops**. The user integrates the library.
  ↓
Post-V1.0.0 roadmap continues (items 1–6 above or new user directives).
```

**Escalation rule:** if a coder↔reviewer or coder↔tester cycle repeats more than twice on the same finding, the coordinator
escalates to the user with the open issues (per §AGENTS.md "Limit coder↔reviewer/tester fix cycles (default: two rounds), then
escalate"). The user may then override a rule, accept a residual, or change the requirement.

## 3. Stage completion status

| Stage | Outcome | Exit condition | Status |
|---|---|---|---|
| 0 | Doc package, toolchain, decisions closed | User accepts `SPEC.md`; answers §4 | **Done 2026-11-10** |
| 1 | Compat corpus, JSON5 CST, package skeletons | Round-trip byte identity; `dart test` green in core | **Done 2026-11-11** |
| 2 | Pure-Dart core, all storage modes, bootstrap, revisions, descriptor, resolver, merge | Core compiles standalone; adapter caps match tests | **Done 2026-11-16** |
| 3 | `basic_editor` vertical slice, real persistence, generated tree | LIB-01/02, UI-01, STO-04, DEM-01 | **Done 2026-11-22** |
| 4 | Ops surface: Import/Export/Doctor/LKG/Subscriptions, array merge, `showcase`, **V1.0.0 gate** | OPS-01, SRC-01/02, DOC-01, LKG-01, IO-01..06, REV-01, APP-01, MRG-02..07, README, docs trio, LICENSEs | **In progress** (4f landed 2026-11-27; **4g / 4h / B / C / D / E remain**) |
| **V1.0.0** | **MVP release freeze** | **API stable, critical IDs pass, docs complete; user tags `v1.0.0`** | **Target: after step E above** |
| 5 | Simple/advanced modes, theme, loc, fragments, extensions, `extension_host` | SIM-01, LOC-01, EXT-01, HUI-01..12 | **Post-V1.0.0** |
| 6 | AI module, OpenAI provider, `ai_assistant` | AI-01..06, SEC-01 | **Post-V1.0.0** |
| 7 | Remote Python compat, browser concurrency, platform matrix; MCP deferred | REM-01, STO-01/02, TPL-01, compat report | **Post-V1.0.0** |

Sequencing: stage 4 must close (all exit IDs) before the V1.0.0 freeze. Stages 5–7 are post-V1.0.0 and can be worked
in any order unless a later user instruction constrains them.

## 4. Deliverables still to be created before V1.0.0

- `README.md` (root) — short connection path; honest platform claims; tests + commands actually run.
- `docs/overview.md`, `docs/build-from-source.md`, `docs/integration.md` — the amendment-39 trio.
- `examples/showcase/` — the second example (4g: seams wired, README, tests).
- `packages/aiset_core/LICENSE` and `packages/aiset_functional/LICENSE` — copy the MIT text from root (T-06, C2).
- Attribution notice in `fixtures/python_compat/` (T-07, C3).
- `docs/grammars.md` — add the array-merge section or link `spec_array_merge.md` (proposal D3/D5).
- `TEST.md` — update stale counts; cover new panels (import/export/lkg/doctor repair/subscriptions)
  and the showcase example; name the files actually holding the tests.
- `ARCHITECTURE.md` — update §2/§3/§4 for the merge arrayMode capability, import/export/lkg/getTree/doctor data
  flows, and the new published seam types + controller/UI-1b getTree map cache. Remove stale planned-API caveats.
- Proposal progress ticks + status flips: `proposal_stage4_service_operations.md` → `completed` after 4h;
  `proposal_array_merge.md` → `completed` if all its plan steps landed (coordinator to verify at the gate);
  `proposal_stage2_core_pipeline.md` → `completed` (user authorized closing when residuals verified; coordinator to check if any remain).

## 5. Post-V1.0.0 deliverables (do not block the freeze)

- Localized ARB resources: `app_zh_Hans.arb`, `app_yue.arb` (+ `app_zh_Hant.arb` fallback or combined), `app_ru.arb`.
- Tooltip / hint **coverage parity** on every interactive control (HLP-02) — the presentation
  surface itself SHIPPED (ui-r2c/ui-6/ui-6b); what remains is the two inline text-input tip-wiring
  sites (T-118). See item 2 above.
- `extension_host` example (stage 5).
- `ai_assistant` example + the optional `aiset_ai` package + OpenAI provider + library-level assistant connection (stage 6).
- Remote-compatibility report + certification matrix (stage 7).
- Scenario registry + full harness (SPEC 24a showcase full scope) — **post-V1.0.0 track**, not required for MVP.
- T-50 fsync `.back` + conflicted copy (stage 5 storage hardening).
- T-104 arrayMode/preserveLocalSecrets **extended** corpus (stage 7 compat certification).
- A51 filed upstream (post-V1.0.0, coordinator action item, noted in V1.0.0 report).

## 6. Open decisions requiring the user (V1.0.0 context)

**All former stage-0 decisions D-01..D-12 are RESOLVED** (see the previous version of this file or git history
for their full text; the decisions log is closed). The user's 2026-11-27 instruction closed the
remaining open threads:

| Thread | User decision (2026-11-27) |
|---|---|
| 4e-core-rollback (third `_commit` site) | **Deferred; do not build for V1.0.0.** |
| 4g showcase scope | **Narrow** (§D seams + doctor + LKG + subscriptions wired; real reader/sink in the example; APP-01; README + tests). The full 24a harness + scenario registry is post-V1.0.0. |
| Stage-3 proposal closure | **Already marked `completed`** in the file (user directive 2026-11-22; the coordinator verified residuals closed). |
| Proposal closure authority (stage-4, stage-2, array-merge) | **Coordinator authorized** to close stage-4 after a verified 4h gate; and to close stage-2 + array-merge proposals **now** (2026-11-27 answer "переносите") during this ROADMAP revision, **if** their residuals are verified closed. The coordinator **will check** and close what is verified; any remaining open residual will be reported and left open for the user. |
| Residual coverage gaps (UI-5 §D4: `lkg-on-recovered-copy` positive render; withheld-source posture; plus any others discovered in the loop) | **Coordinator discretion** ("do as you see fit"); the coordinator **will** fold the two low-severity UI-5 gaps into the UI-7 tester pass if cheap, or note them as documented post-V1.0.0 coverage. |
| Localization policy pre-V1.0.0 | **English only.** Translations after V1.0.0 (B1 answer). |
| Tooltip / hint completion | **After V1.0.0**, except new controls built during the V1.0.0 critical path: they **must** get hints immediately (B2 answer). |
| Stage 5 priority order (modes vs themes vs extensions) | **User flexible; "move all that can be moved post-V1.0.0"** (B3). Coordinator will propose the order when stage 5 opens. |
| Documentation sequencing | **Last, before V1.0.0** (C1 answer). The full doc pass lands right before the freeze gate. |
| Per-package LICENSE files (T-06) | **Create now** (C2 answer). |
| Attribution in fixtures (T-07) | **Add now, coder** (C3 answer). |
| Technical debt (T-50, T-104, T-110, T-111) | T-50 → stage 5; T-104 → post-V1.0.0 / stage 7; T-110 → accessibility pass (post-V1.0.0 or late-V1.0.0 if cheap); T-111 → fix in-place on first doc/code touch (D1..D4 answers). |
| Filing A51 upstream | **Coordinator will file it after the V1.0.0 freeze**, before any post-V1.0.0 feature work begins (D5 answer). |

No further decisions block the V1.0.0 path. The plan in §2 is the execution order.

### 6.1 Naming scheme (D-03, resolved by measurement — retained for reference)

The scheme verified with the installed toolchain in 2026-11-10 remains valid (see git history or the previous ROADMAP
version for the full evidence table). Summary: package names = `aiset_*` (underscore form), pub.dev publisher =
`emertech.hk` (domain), Android/iOS bundle IDs = `hk.emertech.*`, repo dir = `aiset-flutter` (hyphen allowed outside `name:`).

## 7. Deferred directions and ideas (not approved work)

**The entire stage-5/6/7 plan is now post-V1.0.0** (see §2.2 above). The following remain open-ended
research or idea tracks (unchanged from the previous version):

- **`aiui` host integration surface**: deferred by `SPEC.md` amendment 35.
- **MCP facade** (`aiset_mcp`): deferred by standing rule 5 and `SPEC.md` amendment 33.
- **Remote gateway** for shared AI accounts in Web.
- **Cross-tab coordination** beyond restricted localStorage: BroadcastChannel + Web Locks or IndexedDB transactions.
- **Lossless big-integer extension** beyond ±9007199254740991.
- **Bounded regex engine or isolate-backed evaluation** to replace the upstream forbidding practice.
- **Virtualized huge-tree rendering**.
- **Element-wise / by-id array merge** — **landed via `SPEC_.md` amendment 49** (array modes + opt-in `preserveLocalSecrets`).
  The tier-1 Python handoff **F4** is pending; until Python lands it, non-default modes are a
  one-sided Flutter-extension surface.
- **Schema migration pipeline** as a first-class trusted API.
- **Descriptor and extension grammar reference** in `docs/`, generated from the compiler.
- **Performance baseline harness**.
- **Native HTTP server adapter** as an optional Dart package.
- **The `+/−` toggle's own ≥44 hit rect** (`ui-r1a-T`): deferred by the user
  2026-12-18 and registered as an accepted shortfall in `SPEC_.md`. It needs
  `spacing.toggleSlot` 26→44, which is a theme-token restyle, not a widget patch — see
  that entry for the measured blast radius (row geometry plus two
  glyph sizes that derive from the token). First step when taken up: re-measure the width
  ladder, including whether the narrowest supported editor width still fits a row.

## 8. Risks tracked at roadmap level

**Unchanged from the previous version** (see git history; all rows remain valid). The primary new V1.0.0
context is that the plan now has a **hard boundary**: the loop must converge, or the user must
be consulted before scope is trimmed.

| Risk | Impact | Mitigation on record |
|---|---|---|
| Byte-exact preservation is far harder than a normal JSON editor | Stage 1 slips; SRC-01/SRC-02 unmet | Prototype first, corpus before any UI work, UTF-8 versus UTF-16 offset model designed up front |
| Dart Web integer and string semantics differ from native and Python | Silent data corruption on Web | Dedicated native-vs-Web-vs-Python comparison tests |
| localStorage cannot honor the concurrency promise | STO-01, STO-05 | Capability flags + an explicitly restricted mode; IndexedDB suggested |
| Uncertain commit outcome on remote and native writes | Lost or duplicated writes | `CommitReport.uncertain`, reread instead of blind retry, revision checks |
| Secret leakage through search, events, diagnostics or AI | SEC-01 fail | Redaction enforced at binding and tool layer + security suite |
| UI scope creep before core parity | Both late | Stage gating; no presentation API called stable before integration paths work |
| Environment verifies Web and Android only | Overstated readiness on remaining platforms | Accepted scope per D-06; unverified platforms listed in README + compat report |
| Parity mistaken for structural port, reproducing Python internals | Wasted effort, unidiomatic Dart | `SPEC.md` amendments 30 and 32 fix the boundary; ARCHITECTURE §6 is labeled a behavior index |
| "Newest commit wins" makes the oracle a moving target | Fixtures silently regenerate and break bisectability | Record the SHA per generation; tier-1 change upstream = explicit re-baseline event |
| Compatibility scope read too wide again | Over-claiming and wasted parity work on UI and naming | Tier 3 in amendment 32: no acceptance ID requires identity there |
| **V1.0.0 loop does not converge** | The freeze date slips indefinitely; project never stabilizes for user integration | **Hard escalation rule (user 2026-11-27):** after two reviewer↔coder or tester↔coder cycles on the same finding, the coordinator MUST escalate to the user with the open issues; the user then trims scope, accepts a residual as a known limitation (documented in the V1.0.0 report), or overrides a rule. No infinite polish loop is allowed. |
| **Scope creep pulls post-V1.0.0 items into the V1.0.0 freeze** | MVP never ships | **The boundary is fixed now (2026-11-27).** Localization, tooltip/hint COVERAGE PARITY beyond what the V1.0.0 critical-path exception already delivered (the presentation surface shipped in ui-r2c; the residual is the two inline text-input sites, T-118 — see §"Tooltip / hint surface"), a11y polish, full platform matrix, remote compat certification, the harness+registry, stages 5–7 — all explicitly **post-V1.0.0** per the user's decision. If a coder or reviewer suggests pulling something forward, the coordinator checks this table first. |

## 9. Out of scope

**Unchanged from the previous version.** The items below remain out of scope permanently or until a later
user instruction changes the constraint:

- Rewriting or re-reviewing the protected `AGENTS.md` and `SPEC.md`.
- Modifying the upstream Python `aiset` repository (no access, and it is not the goal).
- Building the `aiui` application itself, and its host integration surface for the MVP (`SPEC.md` amendment 35); only the library and its examples are in scope.
- Domain-specific runtime effects of applying settings — the host owns application, the library reports state.
- A file-for-file or module-for-module port of Python `aiset`, and any reuse of its implementation
  artifacts: source, generated JS and CSS editor assets, test-runner machinery. Parity is behavioral and
  interop-level only (`SPEC.md` amendment 30).
- Implementing features that Python `aiset` does not implement (standing rule 5, `SPEC.md` amendment 33) —
  including the MCP facade and the lifecycle-hook dispatcher for now.
- Visual or interaction imitation of the Python web editor, and an identical feature set. Interface
  specifics go the Flutter way; functionality must be similar, not the same (`SPEC.md` amendment 32 tier 3).

---

**Document revision:** 2026-11-27 (V1.0.0 boundary defined; user decisions incorporated; completion plan and loop protocol
fixed). All prior stage-0 decision text is preserved in git history.
