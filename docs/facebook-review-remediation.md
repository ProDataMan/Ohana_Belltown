# Facebook Login remediation — 2026-12-20

## Status
Meta App Review submitted Nov 3; additional information requested Nov 20; deadline Dec 15; restriction notice Dec 15 under Platform Term 7.e.i.1 (no response). Latest status is based on notice, not a live dashboard inspection. Admin must open https://developers.facebook.com/apps/2018922062123446/app-review/submissions/ and answer actual outstanding questions. Do not claim reinstatement until verified.

## Code audit
- FacebookOAuth.swift requests email, public_profile, user_birthday; retrieves id/name/email/birthday and optionally picture URL. Token is used in requests, not passed to the account store. Missing email fails sign-in.
- OAuthRoutes.swift checks session-bound state and clears it before token exchange. Staff must link to an existing staff account; customer accounts can be created or matched by email. Review email trust and linking semantics before claiming verified identity.
- CustomerUsers.swift stores month/day only, backfills only missing birthday/photo. Manual birthday remains available. Recommend basic scope first, subject to owner approval and actual review questions. Remove birthday from both scope and Graph fields if selected; retain manual birthday and existing values.
- FacebookDataDeletion.swift validates HMAC-SHA256; callback removes matching customer record and unlinks staff. **Do not claim all associated loyalty/order/analytics records are deleted:** inspected deleteByFacebookId only removes the customer user record. Audit dependent stores, staff profile data provenance, sessions, backups and deletion status before asserting complete erasure.
- Graph API version v19.0 is hardcoded for authorization/token exchange; other Graph requests are unversioned. Verify supported version and migration requirements against current Meta documentation before changing.
- No runtime tests, dashboard access or production changes in this audit.

## Draft response (adapt to actual questions; not submitted)
We acknowledge the outstanding request and would like to complete the App Review. Ohana Belltown uses Facebook Login for account authentication at https://www.ohanasushigrill.com. We request public_profile and email to identify a returning account, display a name and optionally an avatar. The current implementation also requests user_birthday for an optional loyalty benefit, retaining only month/day and never overwriting a customer's existing birthday. Staff login requires an existing linked staff account. The OAuth access token is used for profile retrieval and is not stored in the customer account record. Our signed deletion callback removes the matching customer account record and unlinks staff Facebook identifiers; we are auditing associated records and retention before making broader deletion assurances. Please see the requested evidence and answers in the submission.

## Evidence checklist
- Actual questionnaire and any reviewer feedback (admin dashboard).
- Verify public privacy policy and data deletion status page; compare actual retention and disclosures.
- Review dependent stores and tests for deletion, invalid signature, repeated request and unknown ID.
- Verify registered callback https://www.ohanasushigrill.com/auth/facebook/callback and deletion callback https://www.ohanasushigrill.com/auth/facebook/data-deletion.
- Record reviewer login flow with test account; never expose real customer data or credentials.
- Existing diagram docs/images/facebook-data-flow.png and docs/oauth-setup.md need reconciliation with deletion audit before submission.
- Submit only after owner review; monitor Meta response.

## Privacy audit checkpoint — 2026-12-20
PR #2 open; Swift server tests succeeded at prior HEAD 05d3926. Static inspection: Loyalty.swift keyed by phone; TableOrders.swift retains customerId/name/photo snapshots (90 days); QRVisits.swift retains customerId (120 days); FileSessions.swift separate session storage. No blanket phone-based deletion: shared phone ownership and financial retention need review. Corrected OAuth review draft, privacy disclosure and generic deletion status page (commits c47472c, 393f6ec, 0f72954). No deletion logic changed, no production deployment. Next: design durable idempotent deletion orchestration with account-ID-based anonymization, staff photo provenance, session invalidation, confirmation-code persistence and isolated regression tests; review backup/loyalty retention before promising full erasure. New commits not yet tested. Meta dashboard remains blocked.

## Three-phase checkpoint — 2026-12-20
Implemented order identity redaction and linked QR visit removal before account deletion, throwing JSONL rewrite, QR snapshot to avoid lock inversion. Added isolated persistence/idempotency tests. Facebook Graph version configurable via FACEBOOK_GRAPH_VERSION (default unchanged v19.0; support not verified), consistent versioned requests and audience-aware cancellation. No scope or production changes. CI pending. Remaining: in-flight write races, other analytics, staff provenance, confirmation persistence, backup/loyalty policy, signature and integration tests, verify supported Graph version before deployment. Meta questions still require dashboard.

## Phases 4–6 checkpoint — 2026-12-20
Persistent opaque deletion receipts and no-store status endpoint; callback algorithm/size validation and signature/receipt unit tests; QR selection accessibility, happy-hour card context and appearance focus; Node VM regression tests and PR workflow. No production changes. Tests not yet verified. Receipt retention/rate limits, additional analytics/session races, full HTTP integration, supported Graph version, actual browser accessibility and server-side preview isolation remain open. Do not claim full deletion or Meta approval. Next verify CI, fix failures, then address remaining gaps.
