# Ohana Belltown · current state

Replaced at every checkpoint (on `development/autonomous-maintenance` until PR #2 merges, then on main). History is in [devlog/](devlog/). Workflow and claims rules: [AGENTS.md](AGENTS.md).

**Updated:** 2026-12-20 by Claude (Opus 5.5, phone/cloud session)

## Where things stand

- **main** (3e88348) is live and deploys to Azure. Nothing new is deployed.
- **Active branch:** `development/autonomous-maintenance`, PR #2 (not merged; owner wants it held). CI passed on 9dd01c8: Swift tests, preview tests, GitGuardian.
- **On that branch, implemented but not deployed:** README and roadmap reconciliation, CI test gates, dark theme and appearance selector, staff preview hardening, customer data deletion (order redaction, QR visit removal, opaque receipts, signed callback checks), staff command center and admin daily briefing, large-party policy copy on the FAQ and catering pages.

## Verified vs not

- Verified: CI on 9dd01c8.
- Not verified: browser checks of the preview isolation, dashboard and themes; full HTTP deletion integration; supported Facebook Graph version; in-flight write races. Don't claim full deletion or Meta approval.

## Next action

Add dashboard and preview-isolation regression tests, then check that preview navigation causes no live orders, analytics or storage leaks. **Success:** new tests pass in PR CI and a browser check shows no mutations from staff preview.

## Blockers (owner)

Square, Resend, OAuth providers, Tuya, Anthropic API, reservation activation, prices and promotions, Meta dashboard questions, and the party size that triggers the large-party policy.

## Claims

| Task | Branch | Who | Claimed (UTC) | Expires (UTC) |
|---|---|---|---|---|
| | | | | |
