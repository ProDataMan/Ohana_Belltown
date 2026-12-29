# Ohana Belltown · current state

Replaced at every checkpoint (on `development/autonomous-maintenance` until PR #2 merges, then on main). History is in [devlog/](devlog/). Workflow and claims rules: [AGENTS.md](AGENTS.md).

**Updated:** 2026-12-28 by Claude (Opus 5.5, desktop session)

## Where things stand

- **main** is live and deploys to Azure. PR #2 and `feature/handoff-standard` were merged into `migration/react-cms` and published on 2026-12-26.
- Large-party threshold set by the owner: **6 or more** (FAQ, catering, and the reservation form).
- Daily video report (2026-12-26): built at 11:30, emailed at noon, private `/r/<token>` links, staff page `/daily-reports.html`. Sales slides need Heartland tickets (CSV upload until the API key arrives).
- 2026-12-28: "Need something?" button for table guests (staff badge + spoken + Done), unhappy-guest heads-up for 1–2 star ratings from a table (Handled), device-language counts on Analytics. Heartland export/API-key steps on Help → Heartland sales and the Staff Training to-do.
- QR report follow-ups published 2026-12-26: menu search synonyms (ramen → udon/yakisoba), one popup per QR visit (deal card or Yoshi pitch), "Today's Deals" instead of Order Online for table guests, review card at 15 minutes.
- Light is the default theme; dark (footer Appearance control) now covers every fixed light background via the generated block at the end of `style.css`.

## Verified vs not

- Verified: CI on 9dd01c8; 2026-12-26 local run of all 419 Swift tests; browser checks of the staff home (light and dark, phone and desktop), the home page in dark mode, the FAQ large-party section, and the party-of-6 note on /reservations.
- Verified locally 2026-12-26: a signed-in staff preview of `/scan` → menu → drinks added no QR visit events, menu engagement, table orders or analytics.
- Not verified: dark theme on pages with inline light styles in their HTML; full HTTP deletion integration; supported Facebook Graph version; in-flight write races. Don't claim full deletion or Meta approval.

## Next action

Owner items only (see Blockers). Optional: switch Table Orders to "Ready to order" so table guests can signal their server; re-run the QR report in January to see whether the Yoshi pitch and the 15-minute review card get taps. Optional: decide whether dark mode should follow the phone by default (change the default in nav.js from `light` to `system`).

## Blockers (owner)

Square, Resend, OAuth providers, Tuya, Anthropic API, reservation activation, prices and promotions, Meta dashboard questions and holiday hours (owner will add).

## Claims

| Task | Branch | Who | Claimed (UTC) | Expires (UTC) |
|---|---|---|---|---|
| | | | | |
