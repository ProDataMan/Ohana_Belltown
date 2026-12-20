# Reusable development skills
Read AGENTS.md for mandatory workflow. Update this file when a phase discovers a reusable technique.

## Swift/Vapor and persistence
Inspect routes.swift, Auth.swift and relevant stores before adding routes. Use requireStaffAccess for staff-only operations, requireAdmin for administrative operations; entertainmentProvider is deliberately restricted. Test with isolated data; preserve existing JSON format and session behavior. Run cd server && swift test when available; inspect CI rather than claiming a run.

## QR and Yoshi
Use /scan and existing scanLanding/business-hours logic; /api/table-map supplies actual room, shape and coordinates. menu-section.js contains Yoshi card functions and yoshi=preview|hh|kitchen hooks. nav.js owns shared session and QR tracking. Staff previews must not create live orders, analytics or other mutations; check server-side enforcement and navigation, not just hidden buttons. Reuse actual customer presentation.

## Shared UI
style.css and nav.js are shared across customer/staff pages; some pages omit nav.js. Inspect existing CSS tokens before changing palette; test contrast, mobile, keyboard, reduced motion and persistence. staff-home.js consumes role-filtered navigation groups. Preserve provider restrictions.

## GitHub checkpoint
Inspect branch/PR/CI; make bounded commits, update current handoff and append history. Verify commit IDs and report exact test outcomes. Keep production activation separate. Never commit secrets or private customer data.
