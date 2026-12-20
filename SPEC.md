# Current product specification
Updated 2026-12-20. See README.md for detailed routes and architecture; docs/feature-roadmap.md distinguishes implementation from activation.

## Product and architecture
Seattle Belltown restaurant website, not the closed Issaquah location. Swift 6/Vapor server in server/Sources/App; browser HTML/JS/CSS in server/Public; JSON stores and persistent sessions on Azure Files; Azure Container Apps, GHCR and GitHub Actions deploy from main. Preserve historical migration documents as history.

## Existing capabilities
Public menus, specials, events, loyalty punch cards, waitlist, reservations (opt-in), shop and gift cards; staff dashboard, menu/event editing, order queue, floor map, training, analytics and role-filtered tools. QR smart landing uses restaurant business hours and table IDs; Yoshi shows contextual messages and offers. Payment and email production configuration are separate from code completion.

## Latest requested behavior (review branch, unvalidated)
- Customer/staff appearance: System, Light, Dark; persist choice across navigation; preserve readable contrast, images and accessibility. Manual control must cover login and other pages without nav.js.
- Staff authentication: land on /staff after successful sign-in including OAuth and required password changes; retain role restrictions.
- Dashboard: customer website view without staff-only chrome; no logout required.
- QR preview: choose actual room/table, regular or Happy Hour card, live hours or forced Happy Hour/not Happy Hour/kitchen closed. Reuse customer routing and Yoshi presentation; repeatable, no real analytics, orders or other live mutations. Forced messages are not yet a full simulated clock.
- Acceptance: verify mobile/desktop, all roles, repeated previews and navigation, live and forced scenarios, accessibility and analytics isolation. Do not call these features production-ready until validated.
