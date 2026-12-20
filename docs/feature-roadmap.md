# Ohana Belltown — Current Feature Roadmap

Reviewed 2026-12-20 against README and main at 3e883488. Implementation is not proof of production activation. Historical roadmap remains in Git history.

## Implemented
- Swift 6/Vapor website, Azure Container Apps, Azure Files JSON persistence and persistent sessions.
- Food, sushi, drinks and happy-hour menus (216 documented items), search, dietary filters, staff editing and photos.
- SEO metadata, structured data, sitemap, social previews, Google reviews/photos, ChowNow link.
- 43 table QR codes, engagement analytics, time-aware menu routing, late-night items, Yoshi messaging.
- Table order queue, floor map, spoken alerts and device-scoped order history; staff manually enter orders into POS.
- Customer accounts, loyalty punch cards, bonus claims, staff rewards.
- Waitlist, guest queue position, estimated wait, staff reminders and history.
- Staff home, role-based navigation, inbox, weekly report, training and help.
- Events, holiday deals, Instagram embeds, promotional image and print kits.
- Competitor menu photo upload and manual review.

## Implemented but activation/configuration pending
| Feature | Remaining dependency |
|---|---|
| Reservations | Admin enables booking and verifies capacity/settings |
| Shop and gift cards | Square production credentials and webhook; physical gift card activation remains manual |
| Customer verification, password reset, reservation and reward emails | Resend credentials and verified sending domain |
| Google OAuth | Verify production redirect URI |
| Facebook OAuth | Restricted Dec 15; answer Meta review and verify deletion remediation |
| Apple OAuth | Developer enrollment and credentials |
| AI competitor photo extraction | Anthropic API key |
| Station lights | Tuya credentials and physical devices |

These are documented settings, not a live Azure audit.

## Autonomous backlog
- [ ] Customer and staff dark theme: initial implementation committed on maintenance branch; test menu, cart, dialogs and contrast on mobile.
- [ ] Staff dashboard QR preview and customer website link: initial implementation committed; verify live and forced scenarios, analytics and mutation isolation.
- [ ] Staff login dashboard redirect: password path updated; verify OAuth and password-change paths.
- [ ] Mobile staff table usability: preserve semantics and controls.
- [ ] Add pull-request Swift tests and deployment test gate.
- [ ] Review JSON write atomicity, concurrency and backup/restore.
- [ ] Review accessibility and performance; run browser checks.
- [ ] Reconcile documentation after each phase.

## Business decisions / later work
- Late Night Aloha proposal and Yakisoba pricing discrepancy: owner decision.
- Echelon quote and payment provider choice.
- External uptime monitor account.
- Points-based loyalty, digital gift card issuance, dine-in payment/POS integration, account-wide order history and reorder.
- Marketing opt-in and delivery integration.
- PostgreSQL migration only after assessing concurrency, backup and operational requirements.

## Working agreement
Use a feature branch and PR for changes that would otherwise trigger automatic production deployment. No live prices, policies, credentials or customer data changes without approval. Record tests actually run and remaining blockers in the handoff.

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
