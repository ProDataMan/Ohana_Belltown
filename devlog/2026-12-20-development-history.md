# Development handoff — 2026-12-20

Base: main at 3e883488; default migration/react-cms was identical before work. Branch: development/autonomous-maintenance.

## Completed and committed
- README reconciliation: 6d96de5.
- Current roadmap: 3e18556.
- Deployment Swift test gate: 709c389.
- Pull-request Swift test workflow: 976f934.

## Validation
GitHub contents writes succeeded. No Swift tests or browser checks executed in this session. Verify PR workflow and deployment workflow before merge. The Swift container matches the Dockerfile's build image. No production settings or data changed.

## Next autonomous tasks
1. Inspect menu templates and shared CSS; implement scoped dark theme with explicit contrast and mobile browser checks. Do not globally invert the staff UI.
2. Audit staff tables and responsive layouts, preserving table semantics and actions.
3. Review JSON stores for atomic writes and concurrency; document backup/restore and test failure cases.
4. Add regression tests for reservation capacity, waitlist transitions and late-night menu routing where coverage is missing.
5. Reconcile README and roadmap after each phase.

## Blocked on owner / credentials
Square production, Resend verified sender, OAuth provider settings, Tuya hardware, Anthropic API, reservation activation, menu prices and promotional decisions.

Keep changes on a review branch until tests pass. Do not claim a feature deployed based solely on a commit.

## Customer and staff experience checkpoint
- Staff password login now always targets /staff (mandatory password change preserved).
- Dashboard customer website link and QR preview panel use /api/table-map, with current hours and forced Yoshi scenarios.
- Shared CSS dark palette and nav.js appearance selector (localStorage). System preference works on pages using shared CSS; manual selector currently requires nav.js.
- Preview menu ordering controls disabled and scan redirect preserves authenticated preview flag. Existing staff analytics exclusion reused.
- Remaining before merge: browser test all theme surfaces, login/OAuth/password-change paths, actual QR visit initialization and repeated scans, verify preview cannot create orders or other live mutations through navigation, verify staff chrome suppression for customer view. Forced scenarios replay messages rather than simulate all business-hour rules. No tests run in this session.

## Model-independent handoff standard
Root AGENTS.md, CLAUDE.md, GROK.md, SPEC.md, HANDOFF.md and SKILLS.md created; latest creation commit 80f78b8. Root HANDOFF.md is the current checkpoint; this file retains history. Documentation-only phase; no runtime tests executed. Next assignment remains preview isolation and acceptance checks.

## Preview hardening checkpoint — 2026-12-20
Feature commit 0e0fe11. Customer view opens in a separate tab with staffPreview=1; shared nav suppresses staff session UI, blocks non-read fetches, beacons and form submissions, and restricts link navigation to selected public pages. QR iframe sandbox restricts forms/popups; menu preview uses ephemeral visit metadata and avoids real cart submission, delivery and staff reveal. Authorized scan explicitly skips scan analytics; order endpoint rejects preview Referer as defense in depth, not an authorization boundary. No Swift/browser tests run. Remaining: test all navigation paths and script-driven actions, verify no storage leakage, add automated regression tests and stronger server-side preview isolation if required; validate OAuth and theme next. Do not merge until verified.

## Facebook review priority — 2026-12-20
Meta restriction notice dated Dec 15 for unanswered App Review questions. See docs/facebook-review-remediation.md. Static audit found deletion claims exceed inspected customer-record removal; audit dependent stores and Graph version, prepare accurate evidence, await actual dashboard questions. No production changes or tests. Do not submit or change scopes without owner approval.

## Privacy audit checkpoint — 2026-12-20
PR #2 open; Swift server tests succeeded at prior HEAD 05d3926. Static inspection: Loyalty.swift keyed by phone; TableOrders.swift retains customerId/name/photo snapshots (90 days); QRVisits.swift retains customerId (120 days); FileSessions.swift separate session storage. No blanket phone-based deletion: shared phone ownership and financial retention need review. Corrected OAuth review draft, privacy disclosure and generic deletion status page (commits c47472c, 393f6ec, 0f72954). No deletion logic changed, no production deployment. Next: design durable idempotent deletion orchestration with account-ID-based anonymization, staff photo provenance, session invalidation, confirmation-code persistence and isolated regression tests; review backup/loyalty retention before promising full erasure. New commits not yet tested. Meta dashboard remains blocked.

## Three-phase checkpoint — 2026-12-20
Implemented order identity redaction and linked QR visit removal before account deletion, throwing JSONL rewrite, QR snapshot to avoid lock inversion. Added isolated persistence/idempotency tests. Facebook Graph version configurable via FACEBOOK_GRAPH_VERSION (default unchanged v19.0; support not verified), consistent versioned requests and audience-aware cancellation. No scope or production changes. CI pending. Remaining: in-flight write races, other analytics, staff provenance, confirmation persistence, backup/loyalty policy, signature and integration tests, verify supported Graph version before deployment. Meta questions still require dashboard.

## Phases 4–6 checkpoint — 2026-12-20
Persistent opaque deletion receipts and no-store status endpoint; callback algorithm/size validation and signature/receipt unit tests; QR selection accessibility, happy-hour card context and appearance focus; Node VM regression tests and PR workflow. No production changes. Tests not yet verified. Receipt retention/rate limits, additional analytics/session races, full HTTP integration, supported Graph version, actual browser accessibility and server-side preview isolation remain open. Do not claim full deletion or Meta approval. Next verify CI, fix failures, then address remaining gaps.

## Staff command center checkpoint — 2026-12-20
Owner prioritizes compact operational dashboard over Facebook work. /staff now promotes live hours, waitlist/reservation/order/feedback metrics, actionable inbox, three primary report links and expanded weekly digest; QR simulator and all role-filtered tools collapsed. Consolidated dashboard polling, unavailable states, Pacific reservation time, responsive styling. No new sales metrics or invented data. Browser and role regression validation pending; next add dashboard tests and verify CI, then structured weekly KPIs and report drilldowns using actual report schemas. No deployment.

## Daily briefing checkpoint — 2026-12-20
Admin-only /api/reports/daily and dashboard briefing, five-minute refresh, aggregate metrics from analytics, QR, POS, waitlist, loyalty and entertainment. Seven complete Pacific days vs previous seven; imported sales today/week/month and seven-day comparison labeled partial coverage. Top dish, traffic source, campaign, loyalty balances/redemptions, next booking. Existing live inbox supplies feedback. Missing: historical feedback trends, delivery duration, Happy Hour POS sales, historical punch/redemption events, complete POS coverage verification, structured per-source failure handling. Trend unit test added; CI/browser validation pending. No deployment or new credentials.

## Large-party policy checkpoint — 2026-12-20
FAQ and catering copy for the large-party policy relayed from staff (one check, up to 5 cards or cash, 20% auto gratuity, two-hour limit extendable when not busy). Added CHATGPT.md and GEMINI.md entry points so those models follow the shared contract too. Static HTML only; not browser-checked; not deployed.
