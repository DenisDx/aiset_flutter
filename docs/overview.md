# Overview

How aiset-flutter is built and how it behaves, written for a person who is going to
**use** the library. This is the readable counterpart of `SPEC.md` (the normative
requirements) and `ARCHITECTURE.md` (the internal structure); where they are exact,
this document only points at them.

- The binding requirements: `SPEC.md` (the consolidated amendments) plus the approved
  amendments pending consolidation in `SPEC_.md`.
- The internal map: `ARCHITECTURE.md`.
- Embedding it in your app: [`integration.md`](integration.md).
- Building this repository from a clone: [`build-from-source.md`](build-from-source.md).
- The accepted regex dialect, the integer range and the array-merge
  rules: [`grammars.md`](grammars.md) (a technical record, not a how-to).

## The problem it solves

A program's settings usually live in a hand-edited text file. That works until someone has to
change those settings without being a programmer: they break a comment, delete a value that was
required, write a port number as text, or overwrite a change a second window just made.

aiset-flutter puts a **descriptor** in front of the file. The descriptor declares the
settings — names, types, ranges, enumerations, defaults, which value is secret, which is
read-only, which must never change, what happens when a value changes. From that declaration the
library generates the editor, checks every edit before it is written, and keeps the file itself
byte-for-byte intact outside the lines it actually changed.

## The two layers

**`aiset_core` is pure Dart and knows nothing about Flutter.** It parses JSON5 into a syntax tree
that keeps the original text — comments, quoting style, number spelling, trailing
commas, exact byte offsets — and edits it by splicing text rather than by decoding,
mutating and re-encoding. On top of that tree it compiles the descriptor,
resolves `${VAR}` placeholders, validates values, merges documents, and runs the whole
**service pipeline**: authorize → check revisions → build the candidate → resolve → validate →
preserve untouched bytes → probe → re-check → commit → run the application
callback → audit. Every write of a parsed document goes through that one path; there is no
second door. The single exception is deliberate: an **opaque** document (see
*Storage* below) is replaced whole through the storage byte port and never enters the
pipeline, because a body the library must not parse is a body it cannot validate either.

**`aiset_flutter` is the presentation layer.** A headless controller holds the editor semantics
(the current view, the draft, validation, conflicts, permission queries) and widgets render it. The
controller performs no rendering and opens no storage; the widgets issue commands the service
checks again. The split is what lets the same editor be embedded in your own app or
run in a ready-made shell.

Around them sit the optional storage adapters (`aiset_storage_io`, `aiset_storage_web`,
`aiset_storage_host`, `aiset_remote`). The core defines a tiny storage port — capabilities,
read, compare-and-swap, create-if-absent — and each adapter implements it. Your app chooses one
and hands it in.

## Storage: you decide where the document lives

Three persistent modes, one authoritative source per document:

- **`local`** — a built-in adapter: a file (`native_file`), or the browser's
  localStorage or IndexedDB.
- **`host_api`** — the document lives wherever *you* keep it; you hand the library an
  adapter object and it calls you.
- **`remote_api`** — a backend service owns the file, and the library talks to it
  over HTTP through one of two profiles (`aiset_service`, or `document_api` where the
  library builds and validates the candidate locally).

A fourth, `memory`, exists for tests and temporary documents and declares
itself non-persistent, so no UI can present it as a saved place.

One rule runs through all of this: **an adapter may claim only what it can actually
deliver.** Each one publishes a capability table, and anything it cannot do is surfaced rather than
emulated. localStorage, for example, honestly declares that it cannot do a conditional
write across browser tabs; the pipeline then refuses to write through it
until the host explicitly opts into the limited single-writer mode. The
native-file adapter, by contrast, really does hold a cross-process lock, does
an ordered durability sequence before the atomic rename, and does keep a
`.back` backup chain.

A document may also be declared **opaque** at registration. Its bytes are
never parsed or validated: the library enforces only the size limit and the
revision/CAS protocol, reports its validation authority as `none`, and refuses
every surface that would imply a parse. That is the shape an encrypted vault
needs — content with no schema, which only the host's own
cipher layer interprets. An adapter that supports it implements the byte
port alongside the text one and says so through the `supportsOpaque` capability;
today the memory store and the native-file adapter do, and the others
remain text-only.

## The editing loop: draft, validate, apply

An edit never writes immediately. It stages an **operation** in a draft — an
ordered batch of set/add/remove/move/rename commands. **Validate** runs the full
pipeline over the draft as a dry run and answers with per-path issues, without touching
storage. **Apply** commits the whole batch as one revision-checked write: either
everything lands or nothing does.

Two guarantees follow from that shape, and they are the reason the library is safe to point at a
user's real configuration file:

- A rejected, failed or dry-run operation leaves the file byte-for-byte
  identical.
- Every write is conditional on the revision pair it was based on. If someone else moved
  the document in the meantime, the write is **refused** with `REVISION_CONFLICT` —
  not merged, not forced, not silently overwritten — and the draft is kept so the user can
  re-read and rebase.

An **absent** value is not a write, either: a merged import or a merge that simply
does not mention a key leaves that key standing. Whole-document **replacement** is the
different action that does drop the keys the incoming file omits.

## Live updates, and unsaved work

A document can be open in two windows, or edited by another process. The controller
therefore keeps one change-event subscription on its document: when another actor's commit lands,
the controller re-reads the authoritative state and the open editor shows it —
no Reload tap needed.

If you have **unsaved work in the draft**, that live adoption does not happen. Your
draft is never silently re-based onto somebody else's change: the external commit still
reaches storage, and your next validate or apply answers `REVISION_CONFLICT` so you decide
what to do. The status line reports an externally-driven refresh; a refresh you asked for
yourself is not labeled as one.

Permissions apply to notifications as well: an actor that may not read a secret
subtree never receives that subtree's change events.

## Validation, and the limits of a portable regex

Every value is checked against its descriptor node before a commit, and the answer is a structured
issue — a path, a rule, a severity, a message — rather than one exception string.
Descriptors constrain strings with regular expressions, and this is the one place where
"Dart and Python differ" matters to a user: a pattern is evaluated by a
different engine on each side. The library therefore accepts only the dialect
both engines agree on, and refuses anything else by name rather than
guessing at a meaning. The accepted and rejected constructs, the pattern-length limit
and the matching budget are in [`grammars.md`](grammars.md).

Integers have a parallel rule. Values are held exactly — the source text is authoritative, so a
huge integer survives a round trip even where no native integer type could hold it — but an
`int`-typed node outside the interoperable range is refused rather than silently rounded.

## Secrets

A descriptor marks a node `secret`. Such a value is masked in the UI by default, with an
explicit reveal; it is absent from effective payloads sent to clients, from the search index,
from change events the principal may not see, from the default export, and from every
AI-facing surface. There is no second redaction step anywhere: one authorization gate in
the service projects every read surface, so a surface cannot forget to filter.

And a source the principal may not read is **withheld**, not redacted: the raw-source view
refuses rather than handing back a copy with the secrets blanked, so a redacted
representation cannot be saved back as an original. The literal
`REDACTED` therefore appears in this library only as an *input* it rejects — a key with
that name is refused on every write route, including an import commit.

Export is the deliberate exception: a copy **with** secrets in it needs both
"may export secrets" and "may read secrets", and turning it on takes a separate confirmation tick.
The copy that reaches the host carries a label saying what it actually is —
secrets omitted, or verbatim bytes with secrets included — so the host never has to infer the
nature of the bytes from a toggle it saw earlier.

## Document operations

The editor's overflow menu, **`Tools…`**, holds nine entries: five document commands
(Source, Export, Import, Doctor, Last known good) and four view commands (expand all,
collapse all, show or hide absent values, show values as a tree or as text). They share one
rule: **no seam, no command.** Where an operation needs something only the host can provide,
the entry is rendered disabled with a hint naming what is missing — never enabled and dead,
never simulated. The four view commands are the deliberate exception: they change only how
the document is rendered, touch no stored data, and so are always enabled — including
on a dirty draft, which the raw-source *edit* path is not (see "Raw source view" below).

- **Export** hands a copy of the saved version to a host-provided **sink** (a native save
  dialog, a share sheet, a browser download). The library never opens a file or a
  download itself.
- **Import** reads a source through a host-provided **reader**, then runs a real dry
  run and shows a review before anything is written: what the incoming file is, what will
  change, what happens to local secrets, and the merged candidate. The confirmation is bound
  to **that reviewed candidate**, not to whatever the document happens to be when
  the button is finally pressed: if the stored document moved since the preview, the
  write is refused with `REVISION_CONFLICT` and nothing is overwritten. Committing goes
  through the same revision-checked write path as an Apply. A cancelled picker is a cancel —
  nothing changes and no error is reported.
- **Doctor** reports what is wrong with the document and groups the fixable problems into
  three repair classes, each with the reasons any item was skipped. It applies only the
  classes the user selects, and only if the repaired candidate validates.
- **Last known good** queries the backup chain on demand and reports which of
  five outcomes it got: a valid recovered copy, no copies yet, this backend has no such
  capability, copies exist but none validates, or the chain could not be read at all.
  The one action it offers is to hand the recovered copy to the Import review — which then goes
  through the ordinary confirmation ladder. There is deliberately **no restore button**:
  the recovered copy is information until the user decides, and a fallback is never promoted silently.

**Merged import** is where the two knob families matter, and both are opt-in with defaults
that reproduce plain whole-value replacement:

- *Which side wins a collision* (`base` or `update`) and *which document is the base*
  (`loaded`, the stored one, or `existing`, the incoming one).
- *How two arrays under the same key combine* — `replace` (the default: the whole array
  comes from one side), `both` (a union by an identity rule), or `object` (scalar elements
  replaced, object elements unioned — the shape real configurations actually need).
- *Secret preservation* — a separate switch, off by default: on a merged import, an
  existing local secret is kept rather than overwritten or deleted, while a fresh secret that
  legitimately arrives through the import is still stored. Keeping this a distinct opt-in
  rather than a side effect of the array mode is intentional; the rules and the identity test are
  in [`grammars.md`](grammars.md).

The confirmation line states the active combination verbatim, so a user is never told a merged
import preserved secrets when the flag was off.

## Raw source view

The editor can show the document's actual source text, and its descriptor. The descriptor is
display-only; the source became a raw editor. Its `Edit` control makes the same panel
editable, `Validate` runs the real dry-run pipeline, and `Save` replays the candidate
that was actually reviewed as a whole-document replacement — through the same conditional,
revision-checked write gate as any other commit, never a separate one. Raw editing is refused
while an edit draft is staged, because a raw save replaces the whole document and silently
discarding staged work is not an option. Both buffers exist only while that panel is open and
are dropped when it closes, so no document bytes linger in widget state after the user hides the
view. A principal that may not read the source gets an honest "withheld" panel instead of a
partial copy.

## Localization and help

Chrome — labels, hints, refusals, empty states — comes from the package's ARB resources, and no
user-facing string literal lives in library code. English is the shipped
template today; the first-stage language set is English, Chinese (Simplified),
Cantonese and Russian and adding a language is a resource-only change.
Every interactive control publishes a hint and a semantics label; the hint is never the only
carrier of meaning.

The **descriptor's** text is a separate channel and is never put in the library's ARB
files: a `description` or `title` is either a plain string or a language-tagged object with an
optional stable translation key, resolved per locale with a documented fallback order
and an optional host-supplied translator. Comments stay in one language and are never translated.

## Projects vs. the running app

Three things are deliberately kept apart:

1. **The seed** — the bundled sample document an example ships with. It is
   copied into the runtime location **only** when that location is confirmed empty. Editing a
   seed asset changes what a first run starts with, never an existing document.
2. **The runtime document** — the file (or browser entry, or remote record) the
   editor actually reads and writes.
3. **The export copy** — a copy a user asks for, produced by the Export operation and
   handed to the host. It is never written back into the working document.

## What this project is not

It is **not a fork** of the Python `aiset` and shares no code with it. It is a from-scratch
Dart/Flutter implementation held to the same **observable behavior** where compatibility is
required: descriptor and document grammar, pointer and mount rules, resolution, merge,
validation and limits, the stable error codes. Everything underneath that surface — the syntax
tree representation, the algorithms, isolates and async instead of threads, the widget
architecture, the test framework — is Dart- and Flutter-native by design.

Compatibility is pinned by **executing** the reference implementation, not by reading
its prose: the generated corpus under `fixtures/python_compat/` holds the
inputs and the observed outputs of a specific recorded upstream commit. Where that
behavior is a defect, the case keeps the upstream bytes as evidence, names the item reported
upstream, and asserts the corrected behavior. A defect is never reproduced. See `SPEC_.md`
amendment 38.

Presentation, widget architecture, API naming and exception text are explicitly **not**
required to match the Python project, and do not.
