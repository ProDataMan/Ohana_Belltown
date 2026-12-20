# Current product specification
Updated 2026-12-20. See README.md for detailed routes and architecture; docs/feature-roadmap.md distinguishes implementation from activation.

## Product and architecture
Seattle Belltown restaurant website, not the closed Issaquah location. Swift 6/Vapor server in server/Sources/App; browser HTML/JS/CSS in server/Public; JSON stores and persistent sessions on Azure Files; Azure Container Apps, GHCR and GitHub Actions deploy from main. Preserve historical migration documents as history.

## Existing capabilities
Public menus, specials, events, loyalty punch cards, waitlist, reservations (opt-in), shop and gift cards; staff dashboard, menu/event editing, order queue, floor map, training, analytics and role-filtered tools. QR smart landing uses restaurant business hours and table IDs; Yoshi shows contextual messages and offers. Payment and email production configuration are separate from code completion.

## Guest-facing policies
- Large parties: one check per party (no split tickets), up to 5 credit cards or cash, 20% automatic gratuity, two-hour table limit extendable if still ordering and not too busy. Shown on /faq and /catering; keep both in sync. Triggering party size not yet specified by the owner.

## Latest requested behavior (review branch, unvalidated)
- Customer/staff appearance: System, Light, Dark; persist choice across navigation; preserve readable contrast, images and accessibility. Manual control must cover login and other pages without nav.js.
- Staff authentication: land on /staff after successful sign-in including OAuth and required password changes; retain role restrictions.
- Dashboard: customer website view without staff-only chrome; no logout required.
- QR preview: choose actual room/table, regular or Happy Hour card, live hours or forced Happy Hour/not Happy Hour/kitchen closed. Reuse customer routing and Yoshi presentation; repeatable, no real analytics, orders or other live mutations. Forced messages are not yet a full simulated clock.
- Acceptance: verify mobile/desktop, all roles, repeated previews and navigation, live and forced scenarios, accessibility and analytics isolation. Do not call these features production-ready until validated.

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
