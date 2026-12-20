# Current development checkpoint
Date: 2026-12-20. Repository: ProDataMan/Ohana_Belltown. Active branch: development/autonomous-maintenance; PR #2. Base main: 3e883488. Latest feature/documentation checkpoint before this handoff: 2df3ece71e734f6624c9de4441bed507c863801a. Inspect current HEAD for subsequent documentation commits.

## Completed
README/roadmap reconciliation, CI test gates, initial dark theme and appearance selector, staff password login redirect, customer website button, interactive QR preview using /api/table-map, forced Yoshi scenarios and preview ordering UI guard. See docs/development-handoff.md for prior checkpoints.

## Verification
GitHub writes succeeded; no Swift or browser tests executed in this session. Not deployed. No production settings changed. Check PR CI and run swift test from server when a Swift runtime is available; run browser checks against local/test data.

## Next bounded assignment
Finish preview isolation before merge: inspect nav.js and menu-section.js session/QR state, ensure no staff chrome in customer view, no analytics or live mutations across iframe navigation, and repeatable live/forced previews. Add regression coverage. Then verify OAuth/password-change redirects, theme variables/contrast and selector on pages without nav.js. Continue responsive staff tables, JSON concurrency/backup/restore and reservation/waitlist/QR regression tests.

## Blockers
Owner approval/configuration: Square, Resend, OAuth providers, Tuya, Anthropic, reservation activation, pricing and promotions. Runtime verification and browser/Swift execution remain outstanding. Do not fabricate test results.

## Checkpoint template
Date / branch / base and last verified commit / PR; completed changes; decisions and rationale; exact test commands and outcomes; known defects and blockers; next bounded task and acceptance criteria; changed docs. Append historical entries to docs/development-handoff.md and keep this file current.
