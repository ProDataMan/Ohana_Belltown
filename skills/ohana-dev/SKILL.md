---
name: ohana-dev
description: Change and test the Ohana Belltown Swift/Vapor server, QR and Yoshi flows and shared UI safely.
---

# Reusable development skills
Read AGENTS.md for the mandatory workflow and STATE.md for current state. Update this file when a session discovers a reusable technique.

## Swift/Vapor and persistence
Inspect routes.swift, Auth.swift and relevant stores before adding routes. Use requireStaffAccess for staff-only operations, requireAdmin for administrative operations; entertainmentProvider is deliberately restricted. Test with isolated data; preserve existing JSON format and session behavior. Run cd server && swift test when available; inspect CI rather than claiming a run.

## QR and Yoshi
Use /scan and existing scanLanding/business-hours logic; /api/table-map supplies actual room, shape and coordinates. menu-section.js contains Yoshi card functions and yoshi=preview|hh|kitchen hooks. nav.js owns shared session and QR tracking. Staff previews must not create live orders, analytics or other mutations; check server-side enforcement and navigation, not just hidden buttons. Reuse actual customer presentation.

## Shared UI
style.css and nav.js are shared across customer/staff pages; some pages omit nav.js. Inspect existing CSS tokens before changing palette; test contrast, mobile, keyboard, reduced motion and persistence. staff-home.js consumes role-filtered navigation groups. Preserve provider restrictions.

## GitHub checkpoint
Inspect branch/PR/CI; make bounded commits, update current handoff and append history. Verify commit IDs and report exact test outcomes. Keep production activation separate. Never commit secrets or private customer data.

## Preview hardening checkpoint — 2026-12-20
Feature commit 0e0fe11. Customer view opens in a separate tab with staffPreview=1; shared nav suppresses staff session UI, blocks non-read fetches, beacons and form submissions, and restricts link navigation to selected public pages. QR iframe sandbox restricts forms/popups; menu preview uses ephemeral visit metadata and avoids real cart submission, delivery and staff reveal. Authorized scan explicitly skips scan analytics; order endpoint rejects preview Referer as defense in depth, not an authorization boundary. No Swift/browser tests run. Remaining: test all navigation paths and script-driven actions, verify no storage leakage, add automated regression tests and stronger server-side preview isolation if required; validate OAuth and theme next. Do not merge until verified.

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
