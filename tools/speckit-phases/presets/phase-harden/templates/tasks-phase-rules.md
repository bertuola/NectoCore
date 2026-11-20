
## Phase Rules (active phase: Harden)

> Added by the `phase-harden` preset.

- Every feature includes tasks for: failure-path tests, fuzz/property tests for new
  decoders/validators, API docs, catalogue regeneration, threat-model review, and a
  CHANGELOG entry.
- Work through pull requests with the fast and hardening tiers green.
- Do NOT generate tasks for SBOMs, release signing/verification, or tests that assert the
  content of CI files, pins or docs.
