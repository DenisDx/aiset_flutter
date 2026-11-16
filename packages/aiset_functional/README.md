# aiset_functional

Cross-adapter FUNCTIONAL verification suite: service-level scenarios
(CAS integrity across adapters, capability honesty, durability ordering)
that must drive more than one adapter package from a single test file.

Test-only and dev-only: no `lib/`, `publish_to: none`, it ships
nothing to consumers and every dependency is a dev-dependency
(the coordinator's resolution of FINDING-B1, `TODO.md` T-53).

Run: `cd packages/aiset_functional && dart test test/functional`
