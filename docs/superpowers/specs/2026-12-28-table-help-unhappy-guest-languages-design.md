# Table help button, unhappy-guest heads-up, device languages

Approved in chat 2026-12-28 ("do the first 2 … start keeping track of the default language set on devices").

## Why
Guests at a table wait to catch someone's eye; low ratings left during a visit are only seen later in Analytics, after the guest has gone (and maybe to Google). Menu translations are planned later, so start measuring which languages guests' phones use now.

## 1. "Need something?" (table guests)
- Shown only in a QR visit from a table card (`visit.table`, source table / happy-hour-card, visit idle < 1h), and only while a staff device is listening (a staff device polled the open-request list in the last 3 minutes) and the admin switch is on. Otherwise hidden — never promise help nobody will hear.
- Fixed choices, no free text: Water, The check, A server, Napkins / utensils.
- Server: `ServiceRequestStore` (`service-requests.json`, 60-day retention, no guest data: table, kind, created, done, who marked it done). Same table+kind while open = the same request. Max 4 open per table, 60 overall. Open requests expire after 30 minutes (counted as unanswered).
- Staff (every role except outside performers): site-wide badge "Table 12: check (2 min)", spoken "Table 12, dining room, would like the check." on arrival and every 2 minutes while open; tapping the badge opens a list with **Done** buttons.
- Guest sees "Sent! Someone will be right over." and the request's status until it's done.
- Admin on/off switch on Table Orders. Daily report: requests, median minutes to Done, unanswered.

## 2. Unhappy-guest heads-up
- Feedback now carries the table when sent during a table QR visit.
- Rating 1–2 with a table, in the last 2 hours, not yet handled = urgent. Staff badge "Unhappy guest: table 12 (2★ service)"; spoken once and every 5 minutes until someone taps **Handled** (any staff), suggesting a manager visit. Tap shows category, stars and the guest's words (not their email).
- Guest's thank-you says the manager was told only when a staff device is listening.
- Daily report counts heads-ups and how many were handled.

## 3. Device languages
- The first-page visit beacon adds `navigator.language`; stored as daily counts by language tag (e.g. `es-MX`), all visits and QR visits separately. Analytics → "Device Languages" with names, counts and shares. Nothing per-visitor stored.

## Approaches considered
- Request list on a separate staff page vs. a popover from the badge: popover, because servers are on the floor with whatever page is open.
- Always showing the button vs. only when staff listen: only when listening — an unanswered button is worse than none.
