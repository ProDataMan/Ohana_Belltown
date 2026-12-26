# Ohana Belltown · current state

Replaced at every checkpoint (on `development/autonomous-maintenance` until PR #2 merges, then on main). History is in [devlog/](devlog/). Workflow and claims rules: [AGENTS.md](AGENTS.md).

**Updated:** 2026-12-26 by Claude (Opus 5.5, desktop session)

## Where things stand

- **main** is live and deploys to Azure. PR #2 and `feature/handoff-standard` were merged into `migration/react-cms` and published on 2026-12-26.
- Large-party threshold set by the owner: **6 or more** (FAQ, catering, and the reservation form).
- Light is the default theme; dark is opt-in (footer Appearance control) until the remaining fixed light backgrounds in `style.css` get dark versions.

## Verified vs not

- Verified: CI on 9dd01c8; 2026-12-26 local run of all 419 Swift tests; browser checks of the staff home (light and dark, phone and desktop), the home page in dark mode, the FAQ large-party section, and the party-of-6 note on /reservations.
- Verified locally 2026-12-26: a signed-in staff preview of `/scan` → menu → drinks added no QR visit events, menu engagement, table orders or analytics.
- Not verified: dark theme on every page (many fixed light backgrounds remain, so dark is opt-in); full HTTP deletion integration; supported Facebook Graph version; in-flight write races. Don't claim full deletion or Meta approval.

## Next action

Add dashboard and preview-isolation regression tests, then check that preview navigation causes no live orders, analytics or storage leaks. **Success:** new tests pass in PR CI and a browser check shows no mutations from staff preview.

## Blockers (owner)

Square, Resend, OAuth providers, Tuya, Anthropic API, reservation activation, prices and promotions, Meta dashboard questions and holiday hours (owner will add).

## Claims

| Task | Branch | Who | Claimed (UTC) | Expires (UTC) |
|---|---|---|---|---|
| | | | | |
