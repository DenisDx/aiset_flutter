# Third-party attribution: the compatibility corpus

This notice covers the directory `python_compat/` next to this file, together with the
provenance record `BASELINE`.

## What this material is

`fixtures/python_compat/` is a machine-generated compatibility corpus. Each `.json` case
holds an input (a JSON5 document, a descriptor, an operation batch, a value, a
profile) plus the **expected result** of processing it.

The expected results are not hand-written and not copied from any upstream test
file. They are the **observed output of the reference implementation**: the
generator `tool/generate_corpus.dart` runs the upstream library over each
case through the thin adapter `tool/python/corpus_driver.py` and records what the
program answered. The same program's own regression suite is executed first, and
generation refuses to run when that suite is not green (`fixtures/BASELINE` records the
oracle's pass/fail counts).

## The upstream project

- Project: **`aiset`** — a Python JSON5 settings library.
- License: **MIT** (declared in the upstream `pyproject.toml` and shipped as the upstream
  `LICENSE` file).
- Copyright: **Copyright (c) 2026 DenisDx** (the upstream `LICENSE` notice).
- Source: the public repository `https://github.com/DenisDx/aiset`.
- Version used: branch `main`, commit `294f3db766c50d603db3d23de7760b23e511c5d3` (aiset
  `0.1.1`), recorded by the P0-c re-pin of 2026-12-14; the corpus previously described
  `d4adb45cff867811e69c7439f22a9df93b0d01a9`. The commit recorded in `fixtures/BASELINE`
  is always the authoritative statement of which upstream revision this corpus describes.

The upstream checkout is consulted only through the `AISET_PYTHON_BASELINE`
environment variable at generation time. It is not vendored, not imported, and not required
to build, test or run this repository: a fresh clone replays the
committed corpus with no Python installed.

## Relationship to this project's own license

This repository's code is a separate, from-scratch implementation under the MIT license of
the root `LICENSE`; it is not a fork and contains no upstream Python source. What the corpus
reproduces is the upstream **behavior** — the observable inputs and outputs the
reference implementation produces — which this project is required to remain compatible
with (`SPEC.md` amendments 24, 30 and 32).

Where the upstream output is a defect, a case does not silently copy it:
the case keeps the upstream bytes under `baselineEvidence` as evidence, names the item
reported to the upstream team in its `divergence` block, and asserts the corrected behavior
(`SPEC_.md` amendment 38).

## Attribution in the MIT sense

The upstream license requires its copyright and permission notice to be included in copies or
substantial portions of the upstream software. This corpus contains generated data
derived from running that software rather than copies of its source, so the requirement is met
here by notice rather than by reproduction:

> Copyright (c) 2026 DenisDx
>
> The upstream `aiset` project is licensed under the MIT license. The full license text is
> the same MIT text as this repository's root `LICENSE` file.
