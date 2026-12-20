# Current development checkpoint
Date: 2026-12-20. Repository: ProDataMan/Ohana_Belltown. Active branch: development/autonomous-maintenance; PR #2. Base main: 3e883488. Latest feature/documentation checkpoint before this handoff: 2df3ece71e734f6624c9de4441bed507c863801a. Inspect current HEAD for subsequent documentation commits.

## Completed
README/roadmap reconciliation, CI test gates, initial dark theme and appearance selector, staff password login redirect, customer website button, interactive QR preview using /api/table-map, forced Yoshi scenarios and preview ordering UI guard. See docs/development-handoff.md for prior checkpoints.

## Verification
GitHub writes succeeded; no Swift or browser tests executed in this session. Not deployed. No production settings changed. Check PR CI and run swift test from server when a Swift runtime is available; run browser checks against local/test data.

## Next bounded assignment
Validate the initial preview isolation changes before merge: inspect nav.js and menu-section.js session/QR state, ensure no staff chrome in customer view, no analytics or live mutations across iframe navigation, and repeatable live/forced previews. Add regression coverage. Then verify OAuth/password-change redirects, theme variables/contrast and selector on pages without nav.js. Continue responsive staff tables, JSON concurrency/backup/restore and reservation/waitlist/QR regression tests.

## Blockers
Owner approval/configuration: Square, Resend, OAuth providers, Tuya, Anthropic, reservation activation, pricing and promotions. Runtime verification and browser/Swift execution remain outstanding. Do not fabricate test results.

## Checkpoint template
Date / branch / base and last verified commit / PR; completed changes; decisions and rationale; exact test commands and outcomes; known defects and blockers; next bounded task and acceptance criteria; changed docs. Append historical entries to docs/development-handoff.md and keep this file current.

## Preview hardening checkpoint — 2026-12-20
Feature commit 0e0fe11. Customer view opens in a separate tab with staffPreview=1; shared nav suppresses staff session UI, blocks non-read fetches, beacons and form submissions, and restricts link navigation to selected public pages. QR iframe sandbox restricts forms/popups; menu preview uses ephemeral visit metadata and avoids real cart submission, delivery and staff reveal. Authorized scan explicitly skips scan analytics; order endpoint rejects preview Referer as defense in depth, not an authorization boundary. No Swift/browser tests run. Remaining: test all navigation paths and script-driven actions, verify no storage leakage, add automated regression tests and stronger server-side preview isolation if required; validate OAuth and theme next. Do not merge until verified.

## Facebook review priority — 2026-12-20
Meta restriction notice dated Dec 15 for unanswered App Review questions. See docs/facebook-review-remediation.md. Static audit found deletion claims exceed inspected customer-record removal; audit dependent stores and Graph version, prepare accurate evidence, await actual dashboard questions. No production changes or tests. Do not submit or change scopes without owner approval.
