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

## Privacy audit checkpoint — 2026-12-20
PR #2 open; Swift server tests succeeded at prior HEAD 05d3926. Static inspection: Loyalty.swift keyed by phone; TableOrders.swift retains customerId/name/photo snapshots (90 days); QRVisits.swift retains customerId (120 days); FileSessions.swift separate session storage. No blanket phone-based deletion: shared phone ownership and financial retention need review. Corrected OAuth review draft, privacy disclosure and generic deletion status page (commits c47472c, 393f6ec, 0f72954). No deletion logic changed, no production deployment. Next: design durable idempotent deletion orchestration with account-ID-based anonymization, staff photo provenance, session invalidation, confirmation-code persistence and isolated regression tests; review backup/loyalty retention before promising full erasure. New commits not yet tested. Meta dashboard remains blocked.

## Phase 1 deletion implementation
Table order identity redaction, durable JSONL rewrite, linked QR visit removal and cleanup before customer deletion committed. QR summaries snapshot before customer lookup to avoid lock inversion. Remaining concurrent in-flight writes, other analytics, staff provenance, confirmation persistence and backup/loyalty policy. No runtime validation yet.

## Phase 2 regression coverage
Added isolated temporary-directory tests for order redaction, QR visit removal, repeat calls and persistence. CI pending; callback signature and end-to-end deletion still need coverage.

## Three-phase checkpoint — 2026-12-20
Implemented order identity redaction and linked QR visit removal before account deletion, throwing JSONL rewrite, QR snapshot to avoid lock inversion. Added isolated persistence/idempotency tests. Facebook Graph version configurable via FACEBOOK_GRAPH_VERSION (default unchanged v19.0; support not verified), consistent versioned requests and audience-aware cancellation. No scope or production changes. CI pending. Remaining: in-flight write races, other analytics, staff provenance, confirmation persistence, backup/loyalty policy, signature and integration tests, verify supported Graph version before deployment. Meta questions still require dashboard.

## Phase 4 checkpoint
Opaque UUID receipt files, no customer identifiers, issued only after callback cleanup; status API and accessible status text. Retention/rate limiting, additional analytics and session races remain open. No deployment.

## Phase 5 checkpoint
Signed request algorithm and size validation; injected secret overload for tests; signature, tamper, wrong secret and receipt persistence tests committed. Graph support and full HTTP integration still unverified.

## Phases 4–6 checkpoint — 2026-12-20
Persistent opaque deletion receipts and no-store status endpoint; callback algorithm/size validation and signature/receipt unit tests; QR selection accessibility, happy-hour card context and appearance focus; Node VM regression tests and PR workflow. No production changes. Tests not yet verified. Receipt retention/rate limits, additional analytics/session races, full HTTP integration, supported Graph version, actual browser accessibility and server-side preview isolation remain open. Do not claim full deletion or Meta approval. Next verify CI, fix failures, then address remaining gaps.

## Staff command center checkpoint — 2026-12-20
Owner prioritizes compact operational dashboard over Facebook work. /staff now promotes live hours, waitlist/reservation/order/feedback metrics, actionable inbox, three primary report links and expanded weekly digest; QR simulator and all role-filtered tools collapsed. Consolidated dashboard polling, unavailable states, Pacific reservation time, responsive styling. No new sales metrics or invented data. Browser and role regression validation pending; next add dashboard tests and verify CI, then structured weekly KPIs and report drilldowns using actual report schemas. No deployment.

## Daily briefing checkpoint — 2026-12-20
Admin-only /api/reports/daily and dashboard briefing, five-minute refresh, aggregate metrics from analytics, QR, POS, waitlist, loyalty and entertainment. Seven complete Pacific days vs previous seven; imported sales today/week/month and seven-day comparison labeled partial coverage. Top dish, traffic source, campaign, loyalty balances/redemptions, next booking. Existing live inbox supplies feedback. Missing: historical feedback trends, delivery duration, Happy Hour POS sales, historical punch/redemption events, complete POS coverage verification, structured per-source failure handling. Trend unit test added; CI/browser validation pending. No deployment or new credentials.

## Large-party policy checkpoint — 2026-12-20
Owner-relayed policy (Timmy, by text): one check per party, no split tickets; up to 5 credit cards or cash; 20% automatic gratuity; two-hour limit, extendable if still ordering and not too busy. Added an FAQ panel ("What's your policy for large parties?") and a paragraph in the catering page's Private Events section. Copy only; no code or behavior changes. Party size that triggers the policy is unspecified; ask the owner before showing a number. Rendering not browser-checked; CI result recorded on the PR. Not deployed.
