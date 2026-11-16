# Functional tests

End-to-end scenarios: a whole hostile configuration traveling through the
real `AisetService` pipeline, as opposed to the unit suites, which
pin one engine at a time against the generated corpus.

Run from `packages/aiset_core`: `dart test test/functional`.

They are hermetic and deterministic and MUST pass with no
`AISET_PYTHON_BASELINE` set — Python is needed only to regenerate the
compatibility corpus, never here (see `TEST.md`).
