# Daily Video Report Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every day at noon Pacific, admins get a link to a private page with a 2–3 minute narrated, animated portrait video (plus MP3 and written numbers) about the previous business day.

**Architecture:**
- Swift builds all numbers, rule-based insights and narration into one `report.json` per day (`DailyReportBuilder`, pure and testable).
- A Python tool (`server/Tools/daily-report/render.py`) turns that JSON into `report.mp4`, `report.mp3` and `poster.jpg`. It uses Pillow frames, piper narration and ffmpeg encoding.
- A scheduler in the Vapor app builds at 11:30, emails at 12:00, sends a CSV reminder at 10:30, and serves token links at `/r/<token>`.

**Tech Stack:** Swift 6 / Vapor, XCTest; Python 3.10 with Pillow and piper-tts; ffmpeg; vanilla JS staff page.

**Spec:** `docs/superpowers/specs/2026-12-26-daily-video-report-design.md`

## Global Constraints

- The business day runs from 6:00am Pacific to 6:00am the next day. The report covers the business day that started yesterday.
- **Schedule (Pacific, every day):**
  - 10:30: CSV reminder, sent only when no POS tickets exist for the report day.
  - 11:30: build.
  - 12:00: email.
- **Privacy:**
  - No guest names, phones, emails, customer ids, device ids or feedback message text in `report.json`, the page or the email.
  - Reservations appear only as time + party size.
- **Links:**
  - The token is 32 random bytes, base64url-encoded.
  - Links expire 30 days after the report day.
  - Responses carry `Cache-Control: no-store` and `X-Robots-Tag: noindex`.
  - Report files older than 30 days are deleted.
- **Video:** 1080×1920, H.264, AAC, 30 fps, about 2–3 minutes. Narrated with `en_US-lessac-medium`, `length_scale` 1.05.
- **Comparisons:**
  - Every headline number is compared with the same weekday last week.
  - QR visits are also compared with the 7-day daily average.
- **Rules:**
  - Rising dish: ≥3 views yesterday and ≥2× its daily average over the 7 days before.
  - Rotation candidate: an on-menu dish with 0 detail views and 0 tickets in 14 days.
- **Emails:** never attach the video. When the build fails, the noon email says so.
- **Render time limit:** 10 minutes.
- **README.md and STATE.md** are updated with the change.

## Review Focus

1. **A day with zero data** (closed day, or a new install): the build must still succeed with a short video, no division by zero, and slides that say "no visits recorded". This is tested in Task 1 (`testEmptyDayStillBuilds`) and Task 2 (fixture `empty.json`).
2. **A redeploy around 11:30 or noon**: the report must not be built twice or emailed twice, and it is built late rather than skipped. State lives in `daily-reports/state.json`, and Task 3 tests `isDue` for every phase.
3. **The render tool is missing** (local dev without ffmpeg): the build fails cleanly, records `failed` with the reason, and the noon email says it couldn't be built. Tested in Task 3 (`testFailedRenderIsRecorded`).
4. **A dish name with characters like `&`, `'` or emoji**: the page must HTML-escape it, and narration text must not crash TTS. Tested in Task 3 (page escaping) and Task 2 (fixture name `Lava Flow & "Mai Tai" 🌺`).
5. **A token that is expired or unknown**: returns 404, and the same for its video, audio and poster files. Tested in Task 3.

---

### Task 1: Report data and rules (Swift)

**Files:**
- Create: `server/Sources/App/DailyReport.swift`
- Test: `server/Tests/AppTests/DailyReportTests.swift`

**Interfaces:**
- Produces:
  - `struct DailyReportData: Content`. Fields:
    - `day: String`, the report day in "yyyy-MM-dd"
    - `weekday: String`
    - `generatedAt: String`
    - `glance: [DailyReportStat]`
    - `qrByHour: [DailyReportHour]` and `ticketsByHour: [DailyReportHour]`, covering hours 6…29 (29 = 5am next day)
    - `peakHourLabel: String?`
    - `ahead: [DailyReportAhead]`: today and tomorrow, covers per hour
    - `largeParties: [DailyReportParty]`
    - `topViewed`, `topOrdered`, `rising`, `stockUp`: all `[DailyReportDish]`
    - `rotation: [String]` and `noPhotoViewed: [String]`
    - `emptySearches: [DailyReportCount]` and `quietTables: [String]`
    - `mood: DailyReportMood`
    - `special: DailyReportSpecial?`
    - `todayHours: String?` and `todayDeals: [String]`
    - `notes: [String]`
    - `slides: [DailyReportSlide]`
  - `struct DailyReportStat { label, value: String; previous: String?; change: String? }`
  - `struct DailyReportHour { hour: Int; label: String; count: Int }`
  - `struct DailyReportDish { name: String; count: Double; detail: String; image: String? }`
  - `struct DailyReportSlide { kind: String; title: String; narration: String }`. Kinds: `glance`, `hours`, `dishes`, `stock`, `rotation`, `missed`, `mood`, `special`, `ahead`, `outro`. Slides with nothing to show are omitted, except `glance` and `outro`.
  - `enum DailyReportBuilder`:
    - `static func businessDay(endingBefore now: Date) -> (key: String, start: Date, end: Date)`
    - `static func build(now: Date) -> DailyReportData`, which reads the shared stores
    - `static func rising(yesterday: [String: Int], previous7: [String: Int]) -> [String]`

- [ ] **Step 1: Write failing tests**
  - `testBusinessDayBoundary`:
    - `now` = 2026-12-27 11:30 Pacific gives key "2026-12-26", start 2026-12-26 06:00 and end 2026-12-27 06:00.
    - `now` = 2026-12-27 05:00 Pacific gives key "2026-12-25".
  - `testRisingRule`:
    - yesterday `["A":3,"B":2,"C":6]`, previous7 `["A":7,"C":28]` gives `["A"]`.
    - A: 3 ≥ 2×1 → rising. C: 6 < 2×4 → not rising. B is under 3.
  - `testEmptyDayStillBuilds`:
    - With empty stores, `build` returns `slides.first?.kind == "glance"` and `slides.last?.kind == "outro"`.
    - The QR visits stat value is "0".
    - `notes` contains "No sales were imported for this day."
  - `testReportHasNoGuestIdentifiers`:
    - Seed a QR visit with customerName "Test Guest", a reservation named "Pat Example" with phone "2065550100", and feedback with message "secret words".
    - Encode `build` to JSON. It must contain none of those strings.
    - The reservation's party size appears in `ahead`.

- [ ] **Step 2: Run and confirm they fail**
  - Run: `swift test --filter DailyReportTests`
  - Expected: does not compile, because `DailyReportBuilder` isn't defined yet.

- [ ] **Step 3: Implement `DailyReport.swift`**
  - Use `QRVisitStore.visits(from:to:)`, `QRInsightsBuilder.build`, `PosOrderStore.orders(from:to:)`, `ReservationStore.between`, `WaitlistStore.history`, `FeedbackStore.recent`, `AnalyticsStore.summary(days: 15)` (website visits use the calendar day), `DailySpecialsStore`, `BusinessHoursStore` and `MenuStore`.
  - Narration is written in Swift: plain sentences, one per slide.
  - Special rule:
    - Pick the most-viewed dish over the last 7 days that isn't in any active deal.
    - Suggest running it on the quietest open weekday over the last 28 days of QR visits.
    - The reason is shown as text.

- [ ] **Step 4: Run tests and confirm they pass**
  - Run: `swift test --filter DailyReportTests`
  - Expected: all 4 pass.

- [ ] **Step 5: Commit**

### Task 2: Video renderer (Python)

**Files:**
- Create: `server/Tools/daily-report/render.py`
- Create: `server/Tools/daily-report/fixtures/sample.json`
- Create: `server/Tools/daily-report/fixtures/empty.json`
- Create: `server/Tools/daily-report/assets/` (Yoshi PNGs, fonts Bungee + Nunito Sans with their OFL licence)
- Create: `server/Tools/daily-report/check.sh`

**Interfaces:**
- Consumes: the `report.json` written by Task 1.
- Produces: the CLI `python3 render.py <report.json> <outdir> --voice <onnx> [--ffmpeg <path>] [--images <Public dir>]`. It writes `report.mp4`, `report.mp3` and `poster.jpg`. Exit code is 0 on success; anything else means failure, with the reason on stderr.

- [ ] **Step 1: Write `check.sh`**
  - It renders both fixtures and asserts with ffprobe:
    - width 1080, height 1920;
    - the duration of `sample` is between 60 and 240 s;
    - the MP3 exists;
    - `poster.jpg` exists.
- [ ] **Step 2: Run `check.sh`. Expected: it fails, because there's no `render.py` yet.**
- [ ] **Step 3: Implement `render.py`**
  - Narrate each slide's text into a WAV with piper. Slide length = audio length + 0.8 s.
  - Draw frames with Pillow in the light-theme palette:
    - paper `#fbf6ee`, ink `#241b2e`, pink `#ff2f8f`, purple `#4b2e83`, gold `#d9860f`
    - Bungee for titles, Nunito Sans for body text
  - Animation:
    - the title slides in over 0.4 s;
    - bars grow and numbers count up over 1.0 s, with ease-out;
    - Yoshi bounces in on `special` and `outro`.
  - Pipe raw RGB into ffmpeg together with the joined WAV. Output: H.264 yuv420p plus AAC; the MP3 at 96k.
- [ ] **Step 4: Run `check.sh`. Expected: "OK sample", "OK empty".**
- [ ] **Step 5: Commit**

### Task 3: Store, schedule, links, routes, email

**Files:**
- Create: `server/Sources/App/DailyReportJob.swift`
- Modify: `server/Sources/App/configure.swift` (configure + schedule)
- Modify: `server/Sources/App/routes.swift` (routes)
- Test: `server/Tests/AppTests/DailyReportJobTests.swift`

**Interfaces:**
- Consumes: `DailyReportBuilder.build(now:)` and the render CLI.
- Produces:
  - `final class DailyReportStore`:
    - `configure(dataDirectory:)`
    - `settings() -> DailyReportSettings {enabled: Bool = true, recipients: [String] = []}`
    - `saveSettings(_:)`
    - `record(day:) -> DailyReportRecord?`
    - `all() -> [DailyReportRecord]`
    - `link(token:) -> DailyReportRecord?`, nil once expired
    - `prune(now:)`
  - `DailyReportRecord {day, token, status: "built"|"failed", error: String?, builtAt, emailedAt: String?, expiresAt}`
  - `enum DailyReportJob`:
    - `static func phase(now: Date, record: DailyReportRecord?, remindedDay: String?) -> [Phase]`, where the phases are `.remind`, `.build` and `.email`
    - `static func buildNow(app:) async -> DailyReportRecord`
  - Environment variables:
    - `DAILY_REPORT_PYTHON` (default `python3`)
    - `DAILY_REPORT_TOOL` (default `<workingDir>/Tools/daily-report/render.py`)
    - `DAILY_REPORT_VOICE` (default `<workingDir>/Tools/daily-report/voices/en_US-lessac-medium.onnx`)
    - `DAILY_REPORT_FFMPEG` (optional)
  - Routes:
    - `GET /r/:token` returns HTML. `GET /r/:token/report.mp4|report.mp3|poster.jpg` streams the files (range-capable).
    - `GET /api/daily-reports`, admin only: records plus settings.
    - `PUT /api/daily-reports/settings`, admin only.
    - `POST /api/daily-reports/build`, admin only: builds the most recent business day now and returns the record.

- [ ] **Step 1: Write failing tests**
  - `testPhases`:
    - At 10:29 no phase. At 10:30 with no tickets, `.remind`.
    - At 11:30 with no record, `.build`. At 11:45 with a built record, none.
    - At 12:00 built and not emailed, `.email`. At 12:00 failed and not emailed, `.email`.
    - At 12:05 already emailed, none.
    - At 15:00 with no record, `.build` (it builds late).
  - `testFailedRenderIsRecorded`:
    - Set `DAILY_REPORT_TOOL` to a missing path and run `buildNow`.
    - The record has status "failed" and a non-empty error.
    - `report.json` still exists.
  - `testTokenLinks`:
    - A built record is served at `GET /r/<token>` with 200, `no-store` and `noindex`.
    - A dish name containing `<b>&` comes back escaped.
    - An unknown token returns 404. A record with `expiresAt` in the past returns 404, and so does its `report.mp4`.
  - `testAdminOnly`:
    - `GET /api/daily-reports` and `POST /api/daily-reports/build` return 401 or 403 when signed out.
    - With an admin cookie (`bootstrapAdminCookie()` in RouteTests), they return 200.
- [ ] **Step 2: Run `swift test --filter DailyReportJobTests`. Expected: does not compile.**
- [ ] **Step 3: Implement**
  - Check every 10 minutes, the same way as `WeeklyDigest.schedule`.
  - State in `DATA_DIR/daily-reports/state.json`.
  - Render as a `Process` with a 600 s timeout.
  - Email through `EmailSenderFactory` to `settings.recipients`, falling back to active admins with an email.
    - Subject: "Ohana daily report: <Weekday, Mon d>".
    - Body: three headline numbers and the link `PublicBaseURL + /r/<token>`.
  - Reminder email subject: "Upload yesterday's Heartland tickets by 11:30".
- [ ] **Step 4: Run all tests. Expected: everything passes.**
- [ ] **Step 5: Commit**

### Task 4: Staff page

**Files:**
- Create: `server/Public/staff/daily-reports.html` (the page itself), served like the other staff pages
- Modify: the staff home tile list, plus `help.html` or `training.html` with one line

- [ ] **Step 1:** Build the page. It lists reports (day, status, Open link, Copy link) and has a settings form: an on/off switch and a recipients list with one email per line. It also has a **"Build yesterday's report now"** button.
- [ ] **Step 2:** Browser check on the local server: sign in, build, open the link, and confirm the video plays.
- [ ] **Step 3: Commit**

### Task 5: Container, CI, docs, deploy

**Files:**
- Modify: `server/Dockerfile`, `.github/workflows/*.yml` (only if the test job needs it), `README.md`, `STATE.md`

- [ ] **Step 1: Update the runtime image**
  - `apt-get install ffmpeg python3 python3-pip`, then `pip install piper-tts pillow`.
  - Download the voice model at build time from the rhasspy/piper-voices Hugging Face repo into `Tools/daily-report/voices/`.
  - `COPY Tools ./Tools`.
  - `RUN Tools/daily-report/check.sh`, so a broken renderer fails the build.
- [ ] **Step 2:** Update README.md and STATE.md, then commit, push `migration/react-cms`, and fast-forward `main`.
- [ ] **Step 3:** Watch the deploy, then on production press "Build yesterday's report now" and watch the video on a phone-sized browser.
