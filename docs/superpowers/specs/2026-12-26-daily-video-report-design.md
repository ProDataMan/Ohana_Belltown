# Daily video report for Yosh: design

**Date:** 2026-12-26 · **Status:** approved in conversation, waiting for review of this write-up

## Why

Yosh (Kyle Yoshimura, founder) should be able to run the week from his phone without opening the staff pages. Every day at noon he, Marge and Antoine get a short narrated video about the day before. It should help with four decisions:

- **Staffing:** when it's busy.
- **Reordering:** what's selling.
- **Rotation:** which dishes to rotate out.
- **Specials:** which specials to run.

## Goals

- At 11:30am Pacific every day, the site builds a report on the previous business day.
  - The business day runs from 6am to 6am Pacific, so 1:30am bar tabs count toward the night before.
- At noon, it sends the link by email.
- The report is a **video of about 2–3 minutes**:
  - animated slides with charts and a few screenshots of the site;
  - narrated by Malia (the en_US-lessac-medium voice from the December QR podcast);
  - Yoshi appears on the "special to run" slide.
- The video plays on a **private page**. Below it, the same numbers are written out, so Yosh can skim without sound.
- The page also links an audio-only MP3 of the narration, for listening while driving.
- Every day is compared with **the same weekday last week** and with **the 7-day trend**, because a single day is thin (about 6 QR visits on an average day).
- Quiet days get a shorter report. A report still goes out every day.

## Non-goals

- No text-message sending. There's no texting service; Antoine forwards the link by text himself.
- No logging in to Heartland from the server or screen-scraping it (see Orders data).
- No public report pages and no reports stored in GitHub. The repo is public.

## Anti-goals: failure even if it works

- Any guest name, phone number, email or table-level personal detail appears in a report.
- A report link that anyone can guess, or that never expires.
- Narration that states a guess as a fact. For example, saying "reorder salmon" when no orders were imported. The report has to say where each number comes from.
- A noon email that never arrives because the build failed. It should send a short "the report couldn't be built" note instead.

## What's in it (slides, in order)

1. **Yesterday at a glance**:
   - QR visits, website visits, reservations seated, waitlist parties;
   - if orders were imported: tickets, guests, net sales, average check;
   - each with the change against the same weekday last week.
2. **When it was busy**:
   - QR visits by hour, plus tickets by hour when there are orders;
   - the peak hour;
   - today's and tomorrow's reservations by hour (covers booked), for staffing;
   - the current "staff on duty" setting is only a single number, so the slide shows the busy hours and leaves the staffing call to Yosh.
3. **What people wanted**:
   - most-opened dishes from QR;
   - most-ordered dishes from tickets;
   - "rising" dishes, meaning up the most against the 7-day average.
4. **What to stock up on**:
   - only when orders were imported: the top-selling items over the last 7 days and their daily average;
   - otherwise the slide says "No sales imported yesterday" and gives the upload link.
5. **Rotation candidates**:
   - dishes nobody opened or ordered in 14 days;
   - the menu-engineering "dogs" and "puzzles" once there are tickets, using the existing `MenuEngineering.swift`;
   - dishes without a photo that still get views (Mala Shake, for example).
6. **Missed chances**:
   - searches that found nothing;
   - Order Online taps from table guests;
   - tables and the bar area that had no scans.
7. **Guests' mood**:
   - feedback ratings and comments, as counts and themes only;
   - Google review prompt shows and taps.
8. **Suggested special**, from Yoshi:
   - one rule-based pick from the data, for example "Blue Hawaiian got the most views but isn't in a deal; try a Friday 2-for-1";
   - each pick has its reason shown on the slide.
9. **Next 24 hours**:
   - today's hours;
   - today's deals;
   - booked parties of 6 or more;
   - any open owner to-dos.

All insight text comes from fixed rules, not an AI model. The Anthropic key isn't set, and rules can't make things up. Wording can switch to an AI model later behind the same interface.

## Orders data

`PosOrderStore` already holds tickets with items, table, open and close times, guest count and net sales. It's filled from either the Heartland API (once the key exists) or a CSV upload at `/pos-orders.html`. The report reads only `PosOrderStore`, so it doesn't care how tickets got there.

**Until the Heartland key arrives:**
- Each morning, someone exports yesterday's ticket report from Genius as a CSV and uploads it by 11:30am.
- At 10:30am, if nothing has been imported for yesterday, admins get a reminder email with the upload link.
- If there's still nothing at 11:30, the report is built anyway and says that order slides are waiting on data.

**Heartland login:** a separate, reporting-only Genius user goes to whoever does the morning export. Marge's own login isn't shared. Neither the site nor Claude stores the Genius password. The login texts a code to a phone, so an unattended daily login isn't possible anyway.

## How it gets built (Claude's calls)

**Where it runs:** inside the existing Vapor server, scheduled the same way as `WeeklyDigest`. A check runs every 10 minutes for whether it's due, so after a redeploy the report runs late rather than being skipped or doubled.

**Data:** a new `DailyReport` builder collects the numbers above into one JSON file per day under `DATA_DIR/daily-reports/<date>/`. It uses only aggregates, through the same stores that `DailyBriefing` and `QRInsightsBuilder` use.

**Video:** a script in `server/Tools/daily-report/` (Python) takes that JSON and makes the video.

- **Charts:**
  - drawn with matplotlib in the site's colours;
  - animated by drawing each frame (bars grow, lines draw in), then encoded with ffmpeg.
- **Screenshots:** none at first. A headless browser in the container is too heavy for the first version. Slides use charts, dish photos from `Public/images`, and Yoshi.
- **Narration:**
  - the script for each slide is written from the same rules;
  - spoken with piper-tts and the en_US-lessac-medium voice;
  - the voice model is stored in the image.
- **Output:**
  - an MP4, portrait, for phones: 1080×1920 at first, changed to 720×1280 on launch day, because the server (0.25 vCPU, 0.5 GB) couldn't encode 1080p in its memory;
  - an MP3 of the narration only;
  - a poster image.
- **Container image:** the runtime image adds `ffmpeg`, `python3`, matplotlib, piper-tts and the voice model. It grows by about 250–350 MB. The server calls the script as a child process, with a time limit of 10 minutes.

**Private links:**

- **Page address:** `/r/<token>`. The token is 32 random bytes in base64url, mapped to the report date in `DATA_DIR/daily-reports/links.json`.
- **Expiry:** the page plays the video and lists the numbers, and stops working after 30 days.
- **Not cached or indexed:** `Cache-Control: no-store` and `X-Robots-Tag: noindex`, and the page isn't in the sitemap.
- **Staff list:** signed-in admins also see every report at `/daily-reports.html`, which uses the normal staff login.

**Email:**

- Sent through `EmailSenderFactory` to the addresses in a new setting on the staff Settings page. Starting list: Yosh, Marge and Antoine.
- Until the Resend domain is verified, Resend only delivers to Antoine's prodataman address. The email is small (the link, the poster and three headline numbers) and never attaches the video.

**Turning it on and off:** a switch on the staff Settings page, plus a "Build yesterday's report now" button for testing. Both are admin only.

**Disk:** reports older than 30 days are deleted, about 5–15 MB a day. The data directory is the mounted Azure Files volume.

## Approaches considered

1. **Inside the site's server (picked).** The data, schedulers, email and staff login are already there. Cost: a bigger container image and some CPU at 11:30am.
2. **GitHub Actions on a daily schedule.** The build runs on GitHub, pulls the numbers from the site and uploads the video back. Rejected because the repo is public: run logs and files can be seen. It would also need an admin key stored in GitHub.
3. **A separate video service or SaaS.** Rejected because it costs money each month, sends restaurant data to another company, and is one more account for the owner.

## Left to the builder

- The exact animation style and timing per slide, within about 2–3 minutes in total.
- The exact rule thresholds:
  - what counts as "rising" (for example at least 3 views and double the 7-day daily average);
  - what counts as a rotation candidate (no opens or orders in 14 days).
- Chart colours: the site's brand colours, using light-theme backgrounds.
- How the CSV export from Genius maps onto business days. The existing `PosCSVImport` already handles this.

## Testing

- **Swift tests:**
  - the due-time rule;
  - the business-day boundary at 6am;
  - the numbers in the JSON, from fixture visits and tickets;
  - that a report contains no guest identifiers;
  - that tokens expire and aren't cached or indexed;
  - that the staff list needs admin.
- **Script check:** the video script runs in CI on a fixture JSON and has to produce a playable MP4 and MP3 (checked with ffprobe).
- **Manual check:** run it on production with "Build yesterday's report now" and watch it on a phone.
