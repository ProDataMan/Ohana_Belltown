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

## Preview hardening checkpoint — 2026-12-20
Feature commit 0e0fe11. Customer view opens in a separate tab with staffPreview=1; shared nav suppresses staff session UI, blocks non-read fetches, beacons and form submissions, and restricts link navigation to selected public pages. QR iframe sandbox restricts forms/popups; menu preview uses ephemeral visit metadata and avoids real cart submission, delivery and staff reveal. Authorized scan explicitly skips scan analytics; order endpoint rejects preview Referer as defense in depth, not an authorization boundary. No Swift/browser tests run. Remaining: test all navigation paths and script-driven actions, verify no storage leakage, add automated regression tests and stronger server-side preview isolation if required; validate OAuth and theme next. Do not merge until verified.
