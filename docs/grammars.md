# Grammars: the accepted regex dialect, the bounded-integer policy, and the array-merge rules

This file fixes three decisions that every other layer depends on: which regular-expression
syntax a descriptor may use, how integers beyond the exactly representable range behave, and
which wire names and identity rule govern an array collision on a merged import.
The first two are implementation decisions within the requirements of `SPEC.md` amendments 5, 25 and
26; neither changes them. The third records the grammar of `SPEC_.md`
amendment 49, which is the normative text for the merge behavior; §3 restates the
wire vocabulary and the identity test so a reader of a descriptor or a settings file has
them in one place.

The JSON5 and placeholder grammar itself is not repeated here. It is pinned case by case by the
compatibility corpus under `fixtures/python_compat/` and by the preservation fixtures under
`fixtures/preservation/`; the source-preserving operations on it are described in `ARCHITECTURE.md`.

---

## 1. The accepted regex dialect

Patterns appear in two descriptor fields: `pattern` constrains a string value, `key_pattern` constrains the
keys governed by `additional_children`. Both hold a regular expression in the **accepted dialect** defined
below.

The baseline evaluates patterns with Python `re`; this product evaluates them with Dart `RegExp`, whose
syntax is ECMAScript-based. The two engines are not interchangeable: each compiles constructs the
other rejects, and some constructs mean different things in each. The accepted dialect is therefore the
subset both engines agree on in **syntax and in meaning**, narrowed further by the portability and safety
restrictions `SPEC.md` amendment 26 carries over from the baseline.

A pattern outside the dialect is never reinterpreted, approximated or silently normalized: it is
reported, with the construct that caused it.

### 1.1 Accepted constructs

| Construct | Form |
|---|---|
| Literal character | any character that is not a metacharacter, plus `\\`, `\/`, `\n`, `\r`, `\t`, `\f`, `\v`, `\0`, `\xHH`, `\uHHHH` |
| Any character | `.` — never matches a line break, in either engine |
| Anchors | `^` (start), `$` (end), `\b`, `\B` |
| Character class | `[abc]`, `[^abc]`, ranges `[a-z]`, escapes inside the class |
| Shorthand class | `\d`, `\D`, `\w`, `\W`, `\s`, `\S` — see the ASCII note below |
| Quantifier | `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}`, each also in lazy form with a trailing `?` |
| Group | `(...)` capturing, `(?:...)` non-capturing |
| Alternation | `a|b` |

Capturing groups are accepted because they are ordinary syntax, but nothing may refer back to
them: a group that is never referenced behaves identically in both engines, and a reference does not.

Two semantic notes, both measured against the two engines:

- **`\d`, `\w` and `\b` are ASCII here and Unicode-aware in Python.** Dart does not match an
  Arabic-Indic digit with `\d`, a Cyrillic letter with `\w`, or treat either as a word character for
  `\b`; Python matches all three. `\s` agrees on the common cases, including the non-breaking
  space. A pattern that must classify non-ASCII text states the ranges or the explicit character sets
  it means; relying on the implicit Unicode behavior is not portable.
- **`$` is the end of the subject.** Python also matches it immediately before a single trailing
  newline; Dart does not. Anchored patterns must not depend on that Python behavior. The usual
  `^…$` form is unaffected.

### 1.2 Rejected constructs

Anything not listed in §1.1 is outside the dialect by the same rule: where the two engines do not
agree, the construct is not accepted.

The last column follows one principle. A construct the Dart engine cannot compile is caught when the
descriptor is compiled, and is reported as the descriptor issue `INVALID_PATTERN`. A construct both engines
compile - or one that only Python rejects - cannot be caught by compilation, so the dialect checker
refuses it when a value is validated, as the validation issue with rule `pattern`. The baseline
reports the same constructs at the layer its own engine reaches, which is why the two
implementations can name the same problem differently. The outcome does not differ: the pattern is
refused, named, and never guessed at.

| Rejected | Form | Why it is not portable | Reported as |
|---|---|---|---|
| Named group, Python spelling | `(?P<name>` | Dart cannot compile it | `INVALID_PATTERN` |
| Named backreference, Python spelling | `(?P=name)` | Dart cannot compile it | `INVALID_PATTERN` |
| Inline flag | `(?i)`, `(?s)`, `(?m)`, `(?u)`, `(?x)`, `(?a)`, `(?L)`, `(?U)`, scoped `(?i:…)` | Dart has no inline flags and cannot compile them | `INVALID_PATTERN` |
| Pattern comment | `(?#…)` | Dart cannot compile it | `INVALID_PATTERN` |
| Conditional pattern | `(?(1)…)`, `(?(name)…)` | Dart cannot compile it | `INVALID_PATTERN` |
| Any uncompilable pattern | — | the pattern cannot be evaluated | `INVALID_PATTERN` |
| Lookaround | `(?=`, `(?!`, `(?<=`, `(?<!` | both compile it; the baseline forbids it as outside the portable subset | validation `pattern` |
| Numeric backreference | `\1` … `\99` | both compile it; forbidden as outside the portable subset | validation `pattern` |
| Named group, ECMAScript spelling | `(?<name>` | Python cannot compile it, so no file using it is interoperable | validation `pattern` |
| Named backreference, ECMAScript spelling | `\k<name>` | Python cannot compile it | validation `pattern` |
| Group reference, replacement spelling | `\g<name>` | valid in a Python replacement template, not in a Python pattern | validation `pattern` |
| POSIX class | `[[:alpha:]]` | both compile it as a class of the literal characters `[`, `:`, `a`, `l`, `p`, `h`, with different results | validation `pattern` |
| Python anchors | `\A`, `\Z` | Python anchors them; Dart reads the letters `A` and `Z` | validation `pattern` |
| Unicode property class | `\p{…}`, `\P{…}` | Dart reads a property; Python reads the letter `p` | validation `pattern` |

### 1.3 Where each rejection is reported

The two layers follow the baseline, so a descriptor file is accepted or refused at the same point in both
implementations:

| Situation | Issue | Stable code |
|---|---|---|
| The pattern does not compile, or uses syntax only one engine has | descriptor issue `INVALID_PATTERN`, severity error, path `<node>/pattern`; the descriptor is refused | `INVALID_DESCRIPTOR` |
| The pattern is longer than the limit in §1.4 | validation issue, rule `pattern_length` | `VALIDATION_ERROR` |
| The pattern uses a construct rejected in §1.2 | validation issue, rule `pattern`, message naming the construct ("outside the accepted dialect") | `VALIDATION_ERROR` |
| The value does not match an accepted pattern | validation issue, rule `pattern` | `VALIDATION_ERROR` |
| The match budget in §1.5 is exhausted | validation issue, rule `pattern`, severity **warning**, "check not performed" | none — a check that did not run is not a failed value |

`key_pattern` is checked the same way as `pattern`. The baseline compile-checks only `pattern`, so a
malformed `key_pattern` survives compilation and then fails to match **every** key,
which reads as a data problem rather than a descriptor problem. This product compile-checks both
fields and reports `INVALID_PATTERN` for either; the difference is a correction of a
misleading error, recorded as such (`SPEC.md` amendment 24, `SPEC_.md` amendment 38).

A descriptor that uses a construct only Python can compile — an inline flag, a pattern comment, a
conditional — loads in the baseline and is refused here with `INVALID_PATTERN`. That is the intended
consequence of `SPEC.md` amendment 26, which allows the implementation to refuse an unsupported pattern rather
than guess at it. Such a descriptor is not interoperable in any case: the file that one engine reads
with one meaning, the other reads with another.

### 1.4 Pattern length

A pattern is at most **512** units long (`SPEC.md` amendment 26, the baseline's `max_pattern_length`).
The limit is measured in **Unicode code points**, matching how the baseline counts Python strings;
`String.length` in Dart counts UTF-16 code units and would count an astral character twice, so it is not the
measure. The same unit rule applies to every other length in the product — `min_length`,
`max_length`, `max_string_length` (1048576) — so that a value the baseline counts as one length is not
counted as another here.

The limit is a resource bound, not a style preference: it is checked before the pattern is
compiled or matched, and an over-long pattern is reported as `pattern_length` rather than
handed to the engine.

### 1.5 Matching budget

The compatibility profile carries the baseline's 100 ms regex budget. `SPEC.md` amendment 26
is explicit that a validation path must not promise a safe timeout through an ordinary `Future`: on Web there is
no thread to abandon, and on native an isolate that will not finish is not made safe by
awaiting it. The implementation therefore either bounds the engine it hands the pattern to, or refuses the
pattern before running it. The accepted dialect is what makes refusal rare: with no lookarounds, no
backreferences and no conditionals, the constructs that make matching explosive are the ones already excluded.

When a budget is exhausted, the outcome is a warning that the check was not performed — never a pass, and
never a validation error attributed to the value.

---

## 2. Bounded integers

### 2.1 The interoperable range

```
MAX_EXACT_INT =  9007199254740991   (2^53 − 1)
MIN_EXACT_INT = -9007199254740991   (−(2^53 − 1))
```

These are the baseline's constants, and the range is not a Python limitation: it is the set of integers every
party to a settings document can hold exactly — the baseline validator, a JSON transport, a browser-side
client, and Dart compiled for the Web. `SPEC.md` amendment 25 fixes it as the default interoperable range.

### 2.2 Inside the range

An integer literal inside the range decodes to a Dart `int` and behaves identically on every platform. Bounds,
defaults, enum members and comparisons are exact.

### 2.3 Beyond the range

A value outside the range is **never silently rounded** (`SPEC.md` amendment 25). Three rules follow:

1. **The source text is authoritative.** The concrete syntax tree keeps the number token verbatim, so parsing,
   editing and writing a document reproduce its bytes whatever the platform or the magnitude. A huge
   integer survives a round trip even where no native integer type could hold it.
2. **The decoded value stays exact.** A literal outside the range decodes to `BigInt`, which is exact on
   native and on Web alike. The choice is made by comparing the literal against the range, never by asking
   whether the platform's `int` accepted it — see §2.4.
3. **Validation refuses it for `int`.** An `int`-typed node holding a value outside the range is reported
   as a validation issue with rule `exact_range` under `VALIDATION_ERROR`, as the baseline does. The same
   bound applies to environment substitution: `env.convert: int` of an out-of-range value
   produces the `env_conversion` issue and no value, rather than a rounded one.

Supporting values beyond the range as ordinary data would be an explicit lossless extension, which
`SPEC.md` amendment 25 keeps out of the default profile. Nothing in the current profile
offers it, and nothing rounds on the way past the check.

Non-finite numbers are a related but separate case: the literals `Infinity`, `-Infinity` and `NaN` are rejected
by the parser with `PARSE_ERROR`, because the baseline rejects them and a document must load in both
implementations. A decimal literal that overflows to infinity, such as `1e400`, does decode to a non-finite
value, and `SPEC.md` amendment 3 forbids a non-finite number from reaching ordinary JSON transport without an
explicitly agreed representation: it may live in the document, and it must be refused or specially
encoded before it leaves it.

### 2.4 Native and Web are not the same machine

Measured with the Dart 3.13 SDK, comparing the same source compiled for the VM and for the Web (dart2js):

| Expression | Native VM | Web |
|---|---|---|
| `int.tryParse('9007199254740993')` | `9007199254740993` | `9007199254740992` — rounded, and reported as a success |
| `int.tryParse('9223372036854775807')` | `9223372036854775807` | `9223372036854776000` — rounded |
| `int.tryParse('123456789012345678901234567890')` | `null` | `1.2345678901234568e+29` — not an integer at all |
| `BigInt.parse(text)` | exact | exact |
| a literal such as `9007199254740993` in source | compiles | does not compile: "can't be represented exactly in JavaScript" |

The reason is that `int` on the VM is a 64-bit signed integer, while `int` on the Web is a JavaScript
number — an IEEE-754 double, exact only to `±(2^53 − 1)`.

Two consequences fix the policy:

- **A successful `int.tryParse` proves nothing about exactness.** On the Web it returns a rounded value for
  every literal above `2^53`, so "did it parse into an `int`" is not a portable test for "can this value be
  held exactly". The decision is made against `MIN_EXACT_INT`/`MAX_EXACT_INT` and the decimal
  text, which is why §2.3 rule 2 is written that way.
- **`int` is not one type.** Code that must behave the same on both platforms treats
  `int` as exact only inside the interoperable range and uses `BigInt` beyond it.

**Implementation status.** The parser keeps the raw token and decodes to `BigInt` when the platform `int` refuses
the literal, which is exact on native and matches the corpus case `huge_integers`. The
platform-independent range test described above is not yet applied, so on Web a literal between `2^53` and
`2^63` still decodes to a rounded `int` instead of a `BigInt`. Closing that gap is a parser change with a
Web-compiled regression test; it is recorded as an open finding in the stage-1 progress notes rather
than presented here as behavior that already holds.

---

## 3. Array merge modes

A merged import or a layered load collides two values under one key. `SPEC_.md`
amendment 49 splits the resulting grammar into **two strictly independent layers**, and the
separation is a normative obligation rather than a stylistic one.

### 3.1 The wire names

All four knobs are optional and defaulted, and the string spellings are the
same on the JSON/HTTP surface as in Dart:

| Knob | Type | Values | Default | Decides |
|---|---|---|---|---|
| `preference` | `MergePreference` | `base`, `update` | `base` | which side wins a same-key conflict |
| `arrayMode` | `ArrayMergeMode` | `replace`, `both`, `object` | `replace` | how two **arrays** under one key combine |
| `loadPreference` | `LoadPreference` | `loaded`, `existing` | `loaded` | which document is the `base`: `loaded` layers the incoming file as the `update` on the stored `base`; `existing` inverts it |
| `preserveLocalSecrets` | `bool` | `true`, `false` | `false` | whether the Layer-2 secret pass runs on a merged import |

`mergeLabeled` accepts the string forms and refuses an unknown value with `BAD_REQUEST`,
matching how `preference` was already handled. `loadPreference` is a
**direction** knob only: it changes which two inputs `preference` and `arrayMode`
are deciding about, never what they mean.

Every default reproduces the prior behavior exactly — the scalar/object/array conflict
resolved by `preference`, arrays replaced whole, no secret pass —
so no existing fixture, corpus row, or the amendment-38 immutability guarantee
changes. The new behavior is reachable only when a caller opts in. An
unknown value is a refusal, never a fallback to the default.

### 3.2 Layer 1 — the three array modes

Layer 1 applies at a collision where **both** values are arrays under the same key. It is purely
syntactic: it reads the two values and the mode, and **must not** inspect a descriptor or know
whether a node is a secret. (This is pinned structurally: the array-merge walker is a private
function with no descriptor parameter.)

| Mode | Behavior |
|---|---|
| `replace` | the whole array comes from the side `preference` selects; elements are never combined. The only mode that ignores element structure |
| `both` | a **union** by the §3.3 identity rule: an element is kept when at least one input array has it. An element both inputs have is **not** duplicated, and the surviving copy of such a pair is the one `preference` names. Elements unique to either side appear exactly once |
| `object` | the mode real configurations need: **non-object** elements (scalars, `null`, a placeholder, a nested array) come from the **update only**, regardless of `preference`; **object** elements union by the §3.3 rule exactly as in `both` |

At an **array/object or object/array** type mismatch the mode is inert and the collision
preference selects the whole value: `arrayMode` governs array↔array only.

**Why `object` drops the base scalars.** A homogeneous list is the common
case — either a list of objects (say, models) or a list of names — and the usual task is
to **combine the object arrays and replace the scalar array**. Stating that as a bare rule would leave a
mixed array ambiguous; `object` makes the mixed case unambiguous, which is why it is
the mode applied as a rule rather than a heuristic. The consequence —
in `object` mode the base's non-object elements are dropped, by design and not
by accident — is part of the definition.

### 3.3 The identity rule ("identical")

`both` and `object` need a notion of "the same element". It is **not** Dart `==`, and it is
not the existing tree-value comparison either; it is a dedicated rule, and both
implementations must implement it directly.

**Scalar identity is a canonical key.** Every non-`null` scalar reduces to one string key, and two
scalars are identical iff their keys are equal — which makes the relation reflexive, symmetric and
**transitive**, so a union is order-independent with no "which existing element matched first" effect.

- `bool` → `true` is `"1"`, `false` is `"0"`.
- number (`int`/`double`) → if the value is integer-valued **and** `|n| ≤ 9007199254740991` (the
  safe-integer range of §2), emit the integer decimal form with no `.0` and no exponent. Otherwise emit
  the shortest round-trip decimal **without a forced trailing `.0`**. The zero-fraction
  strip is required: neither `1.0.toString()` in Dart nor `str(1.0)` in Python yields
  `"1"` on its own, so the native conversion is not the key.
- `String` → the string as-is, unquoted.
- `null` and a resolved placeholder are **not** in the key space: each is identical only
  to itself. A placeholder is never resolved, coerced, or compared field by field.

Identity pairs pinned by the corpus: `1` ≡ `1.0` ≡ `"1"` ≡ `true` (all key `"1"`);
`false` ≡ `0` ≡ `"0"`; `2.5` ≡ `"2.5"`; `null` ≡ `null`.

**The derived consequence of transitivity.** Because a `String` is used as-is and `1 ≡ "1"`,
while `1.0` has key `"1"`, the literal string `"1.0"` (key `"1.0"`) is **not** identical to
the number `1.0` (key `"1"`) — only `"1"` is. That asymmetry is not an oversight: honoring
both `1 ≡ "1"` and `1.0 ≢ "1"` at once is impossible for a transitive relation. Heterogeneous
collisions of that kind are rare in real configurations, and the clean transitive rule was chosen
over a same-type-only rule.

**Arrays, as elements of an array being merged, are identical by membership, not position.** Two
arrays are identical when every element of each has some identical element in the other, at any
position. Order never breaks identity (`[1, 2]` and `[2, 1]` are identical), and
counts are not compared (`[1, 1]` and `[1]` are identical). Element equality inside that
membership test is recursive per this section.

**Objects are identical structurally, key by key**, recursively per this rule — same key
set, every value identical. Equivalent formulation: canonicalize both objects with keys sorted and each
scalar rendered by the rule above, then compare character for character. Key order
in the source never breaks identity.

### 3.4 The result order (the partition rule)

Order is observable, so it is pinned. A `both` or `object` result places
**all non-object elements first, then all object elements**. Within each of those
two groups the order is **base-then-unique-update**: that group's base elements come first in
base order, and then each update element of the same group that is **not** identical to anything already
in the result is appended, in update order. In `object` mode the **scalar group takes its
elements from the update only** (the base's non-objects are dropped), while its
object group follows the same base-then-unique-update rule.

Worked example, with `a`, `b`, `c` standing for the objects `{name: "a"}` etc.:

```text
base   [10, a, b]
update [20, a, c]

both   → [10, 20, a, b, c]
object → [20, a, b, c]      # the base scalar 10 is dropped only in `object`
```

For a **homogeneous** array the partition is invisible and the union reads the same either
way: `[1,2] + [1,3]` and `[1,2] + [3,1]` both give `[1,2,3]`.

Because a pair identical on both sides keeps one copy, `preference`
selects **which** copy survives; that choice is observable precisely because
identical does not mean the same value (`1` and `"1"` are identical but are
different bytes in the source).

### 3.5 Layer 2 — secret preservation

Layer 2 is a separate pass, on a **merged import or load only**, computed
**after** Layer 1, keyed only on the descriptor's `node.secret` (inherited at compile time,
as elsewhere) at the matched pointer, plus array-element provenance under Layer 1.

With `preserveLocalSecrets: true`, for every node where `secret` is `true`:

- an **existing local** secret is kept: the imported value does not overwrite it, and an
  import that **omits** the secret does not delete it. That is amendment 45's
  "absence is not a write" principle extended to array elements — the case the element-wise array
  merge had broken;
- a secret that exists **only in the imported document** (the local document has no value at that
  pointer) **is** imported and stored. Preservation protects an existing local secret; it
  does not block a fresh secret arriving through a legitimate import.

With the flag off the pass changes nothing, and nothing at all changes for a document with no
secret nodes.

The pass is **security** behavior and honors the existing permission model: it requires the
secret read/write permissions of amendments 12 and 45 and is **inert under an
unauthorized principal**. It is computed from the descriptor already loaded for the document
being merged (an import is always descriptor-validated, and the descriptor itself is never a
secret). It reads no secret the principal cannot see, and it never logs or echoes a secret value.

**Why two layers instead of one.** `both` and `object` can legitimately combine or duplicate a
secret-bearing array element when the flag is off — that is the documented consequence of an
element-wise merge, and the reason secret preservation is a **separate opt-in** rather than a side
effect of the array mode. Conflating them would also make a purely syntactic operation
descriptor-aware, which Layer 1 is forbidden to be.

**The UI obligation.** The import confirmation names the active
`(arrayMode, preserveLocalSecrets)` combination verbatim — each enum's own wire label, and
the on/off word for `preserveLocalSecrets` — so a user is never told a merged import preserved secrets
when the flag was off.

### 3.6 Compatibility status

The tuple `(preference, arrayMode, loadPreference, preserveLocalSecrets)` and its merge
outcome are **tier 1**: a merged import one implementation reads under a given tuple must yield
the same tree in the other. That means the Python side has to adopt the same
`arrayMode` and secret-preservation grammar, which is handoff item
**F4** to the upstream team.

Until upstream lands F4 these knobs are a **one-sided Flutter extension**: a document
merged with `arrayMode != replace` or `preserveLocalSecrets == true` is not guaranteed
to re-merge identically under the current upstream release. The compatibility corpus therefore keeps
its present baseline pin, and the new modes' expectations are Dart-authored
against the amendment, recorded with the divergence anchor the corpus
grammar defines. Re-anchoring those cases to executed
upstream ids happens on the normal re-baseline path after the upstream change — the F1/F3
pattern, not an automatic refresh.

---

## References

- `SPEC.md` amendment 5 (portable descriptor constructs, `pattern`, `key_pattern`), amendment 25 (exact
  integer safety across native, Web and Python), amendment 26 (stable codes, the limits profile, the
  regex-dialect restrictions), amendment 3 (source preservation, non-finite numbers), amendment 7
  (the base/update merge), amendment 12 (Save As, export and import).
- `SPEC_.md` amendment 38: a baseline defect is corrected and reported, never reproduced;
  amendment 45 (secret omission on export, "absence is not a write"); **amendment 49**
  (the array-merge layers, the identity rule, the secret pass, the wire names and the
  requested acceptance IDs MRG-02..MRG-07).
- `fixtures/BASELINE` and `fixtures/python_compat/`: the executed baseline that pins the behavior described here.
  See `fixtures/NOTICE.md` for the corpus's provenance and upstream attribution.
