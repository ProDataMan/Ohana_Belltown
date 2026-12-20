# Ohana Belltown — development contract
Applies to every model and contributor. Start by reading HANDOFF.md, SPEC.md, SKILLS.md, README.md and docs/feature-roadmap.md. Inspect the actual branch, latest commits, PR and CI before editing; repository state overrides chat recollections.

## Phase workflow
1. Identify the next bounded task and acceptance criteria; inspect relevant implementation and tests.
2. Implement on a review branch, preserving unrelated changes and role boundaries.
3. Add regression tests; run available tests and browser checks. Record exact commands, results and unavailable checks, never infer success.
4. Update SPEC.md for changed behavior, roadmap for status, HANDOFF.md for current checkpoint, docs/development-handoff.md for chronological history, and SKILLS.md for reusable lessons.
5. Commit code and documentation to GitHub after each phase; verify branch/commit and report PR, tests, blockers and next task. Before context exhaustion, stop at a reproducible checkpoint and commit the handoff even if work is incomplete.

## Guardrails
Swift 6/Vapor, existing JSON persistence and browser JS/CSS unless a justified migration is approved. Keep staff/admin/provider authorization server-side. Preserve QR routing, Yoshi, customer privacy, analytics exclusion and safe ordering behavior. Never expose secrets, personal data or production credentials in commits. Do not activate payments, reservations, external integrations or production deployment without explicit approval. Main deploys to Azure; do not merge merely to checkpoint. Distinguish implemented, tested, deployed and activated.
