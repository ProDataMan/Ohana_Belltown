// Read-only staff preview. Keep navigation in the preview and avoid real writes.
window.ohanaPreview = new URLSearchParams(location.search).get('staffPreview') === '1';
if (window.ohanaPreview) {
  const originalFetch = window.fetch.bind(window);
  window.fetch = (input, init) => {
    const method = String(init?.method || input?.method || 'GET').toUpperCase();
    if (!['GET','HEAD'].includes(method)) return Promise.resolve(new Response(null,{status:403}));
    return originalFetch(input, init);
  };
  // Analytics beacons must not escape the preview either.
  try { navigator.sendBeacon = () => true; } catch {}
  document.addEventListener('submit', event => event.preventDefault(), true);
  document.addEventListener('click', event => {
    const link = event.target.closest?.('a[href]');
    if (!link) return;
    const url = new URL(link.href, location.href);
    if (url.origin !== location.origin || !['/','/menu','/sushi','/drinks','/happy-hour','/specials','/entertainment','/rewards','/shop','/gift-cards'].includes(url.pathname)) {
      event.preventDefault(); return;
    }
    event.preventDefault();
    url.searchParams.set('staffPreview','1');
    const current = new URLSearchParams(location.search);
    for (const key of ['table','prices','card']) if (current.has(key)) url.searchParams.set(key,current.get(key));
    location.href = url.href;
  }, true);
}
// Shared customer/staff appearance preference.
(() => {
  const key = 'ohana_appearance';
  // Light unless the person picks otherwise: dark is opt-in, since some
  // pages still have light-only boxes. "System" follows the phone's setting.
  let preference = 'light';
  try { preference = localStorage.getItem(key) || 'light'; } catch {}
  if (!['system','light','dark'].includes(preference)) preference = 'light';
  const apply = value => {
    document.documentElement.dataset.theme = value;
  };
  apply(preference);
  const mount = () => {
    if (document.querySelector('.appearance-control')) return;
    const label = document.createElement('label');
    label.className = 'appearance-control';
    label.textContent = 'Appearance ';
    const select = document.createElement('select');
    select.setAttribute('aria-label', 'Color appearance');
    for (const value of ['light','dark','system']) {
      const option = document.createElement('option');
      option.value = value;
      option.textContent = value[0].toUpperCase() + value.slice(1);
      select.append(option);
    }
    select.value = preference;
    select.addEventListener('change', () => {
      apply(select.value);
      try { localStorage.setItem(key, select.value); } catch {}
    });
    label.append(select);
    (document.querySelector('footer') || document.querySelector('main') || document.body).append(label);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount);
  else mount();
})();
// Yoshi, our cartoon mascot (yoshi.js), loaded only on pages that show him.
window.ohanaLoadYoshi = window.ohanaLoadYoshi || (() => {
  let loading = null;
  return () => {
    if (window.ohanaYoshi) return Promise.resolve(window.ohanaYoshi);
    loading = loading || new Promise((resolve) => {
      const script = document.createElement('script');
      script.src = '/yoshi.js';
      script.onload = () => resolve(window.ohanaYoshi || null);
      script.onerror = () => resolve(null);
      document.head.appendChild(script);
    });
    return loading;
  };
})();

// favicon.ico at the site root already covers most browsers with zero markup
// (the default path they request automatically) — these explicit tags add a
// crisper PNG for browsers that prefer one, plus the iOS home-screen icon.
// Injected here (loaded on every page) instead of duplicating <link> tags
// across 20+ HTML files.
[
  { rel: 'icon', type: 'image/png', href: '/images/favicon-32.png' },
  { rel: 'apple-touch-icon', href: '/images/apple-touch-icon.png' },
].forEach(({ rel, type, href }) => {
  const link = document.createElement('link');
  link.rel = rel;
  if (type) link.type = type;
  link.href = href;
  document.head.appendChild(link);
});

// On phones the open menu hangs below the pinned header; without a height
// limit, a long submenu (Staff) ran off the bottom of the screen with no way
// to scroll to it, and the Call / Order / Directions bar covered the last
// links. This fits the menu between the header and that bar, and the menu
// scrolls inside itself (see .site-nav in style.css).
function fitMobileNav() {
  const nav = document.getElementById('site-nav');
  const header = document.querySelector('.site-header');
  if (!nav || !header) return;
  const bar = document.querySelector('.mobile-cta-bar');
  const barHeight = bar && getComputedStyle(bar).display !== 'none' ? bar.offsetHeight : 0;
  const available = window.innerHeight - header.getBoundingClientRect().bottom - barHeight;
  nav.style.setProperty('--nav-max-height', `${Math.max(available, 160)}px`);
}

/// After a submenu opens, scroll the menu so the submenu is in view.
function revealDropdown(dropdown) {
  const nav = document.getElementById('site-nav');
  if (!nav || !nav.classList.contains('open') || !dropdown) return;
  requestAnimationFrame(() => {
    const menu = dropdown.querySelector('.nav-dropdown-menu') || dropdown;
    const overflow = menu.getBoundingClientRect().bottom - nav.getBoundingClientRect().bottom;
    if (overflow > 0) nav.scrollBy({ top: overflow + 12, behavior: 'smooth' });
  });
}

document.getElementById('nav-toggle')?.addEventListener('click', () => {
  fitMobileNav();
  const open = document.getElementById('site-nav')?.classList.toggle('open');
  // On a phone, the group holding this page starts open (Menu on the menu
  // pages, Visit on the waitlist…), the rest stay folded.
  if (open) document.querySelector('.site-nav .nav-dropdown.current')?.classList.add('open');
  // The floating Feedback / staff alert buttons would sit over the menu.
  document.body.classList.toggle('nav-open', Boolean(open));
});
window.addEventListener('resize', fitMobileNav);

document.querySelectorAll('.nav-dropdown-toggle').forEach((btn) => {
  btn.addEventListener('click', () => {
    const dropdown = btn.parentElement;
    const willOpen = !dropdown?.classList.contains('open');
    document.querySelectorAll('.nav-dropdown.open').forEach((d) => d.classList.remove('open'));
    if (willOpen) {
      dropdown?.classList.add('open');
      revealDropdown(dropdown);
    }
  });
});

// Belt-and-suspenders for touch devices: a tap anywhere outside an open
// dropdown closes it, so it's never stuck open waiting for a second tap
// on the same toggle (see the ":hover" note in style.css for the other
// half of this fix).
document.addEventListener('click', (event) => {
  if (event.target.closest('.nav-dropdown-toggle')) return;
  // The ☰ button opens the current page's group itself (see above).
  if (event.target.closest('#nav-toggle')) return;
  if (event.target.closest('.nav-dropdown-menu')) return;
  document.querySelectorAll('.nav-dropdown.open').forEach((d) => d.classList.remove('open'));
});

// One shared "who's signed in" check per page load. /api/session answers 200
// whether or not anyone is signed in, so a signed-out guest no longer gets a
// 401 (and a console error) from every script that asks. Other scripts read
// window.ohanaSession instead of calling /api/auth/me or /api/customer/me.
window.ohanaSession = window.ohanaPreview ? Promise.resolve({}) : window.ohanaSession || fetch('/api/session')
  .then((response) => (response.ok ? response.json() : {}))
  .catch(() => ({}));

// Page views are counted here, by the page's own script, rather than by the
// server for every request — most bots never run scripts, so they no longer
// inflate the totals. Skipped on devices marked "don't count".
(() => {
  if (document.cookie.split('; ').includes('ohana_no_track=1')) return;
  const payload = JSON.stringify({ path: window.location.pathname });
  if (navigator.sendBeacon && navigator.sendBeacon('/api/analytics/pageview', new Blob([payload], { type: 'application/json' }))) return;
  fetch('/api/analytics/pageview', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: payload, keepalive: true }).catch(() => {});
})();

(async () => {
  // #nav-login-link only exists on public pages (the header nav) — staff
  // admin pages have their own layout instead, but should still get the
  // alerts/mute toggle below, so this no longer bails out without it.
  const loginLink = document.getElementById('nav-login-link');

  function makeLogoutLink(logoutUrl) {
    if (!loginLink) return;
    loginLink.textContent = 'Log Out';
    loginLink.classList.remove('active');
    loginLink.href = '#';
    loginLink.addEventListener('click', async (event) => {
      event.preventDefault();
      await fetch(logoutUrl, { method: 'POST' });
      window.location.href = '/';
    });
  }

  try {
    const session = await window.ohanaSession;
    if (session.customer) {
      makeLogoutLink('/api/customer/logout');
      return;
    }
    if (session.staff) {
      // A phone or computer staff sign in on is theirs or the restaurant's:
      // keep it out of the reports from now on, even when signed out (see
      // /dont-count-this-device.html to undo).
      document.cookie = 'ohana_no_track=1; path=/; max-age=157680000; SameSite=Lax';
      makeLogoutLink('/api/auth/logout');
      insertStaffNavDropdown(session.staff.role);
      renderStaffToolsNav(session.staff.role);
      enableSpeechPrimingForStaff();
      startStaffAlertMuteToggle();
      startStaffTableOrderAlerts();
      startStaffWaitlistAlerts();
      if (session.staff.role !== 'entertainmentProvider') startStaffReservationAlerts();
      startStaffFeedbackAlerts();
      if (session.staff.role !== 'entertainmentProvider') {
        startStaffTableHelpAlerts();
        startStaffUnhappyGuestAlerts();
      }
      if (session.staff.role === 'admin') {
        startStaffCompetitorPhotoAlerts();
      }
    }
  } catch {
    // leave the "Log In" link as-is
  }
})();

// Every staff page, grouped by job — the one list behind the "Staff ▾"
// menu on the public site, the link bar at the top of each staff page, and
// the /staff home page (staff-home.js). Each person only sees what their
// role can open: `admin` pages are admins-only on the server too (the
// staffPages table in routes.swift), and outside performers
// (entertainmentProvider) only get the pages marked `provider`. `also`
// lists other pages that belong to the same item (the editor for one dish
// counts as the Menu Editor). Add a new staff page here and it shows up
// everywhere.
window.OHANA_STAFF_GROUPS = [
  {
    id: 'tonight',
    label: 'Tonight',
    blurb: 'During service',
    pages: [
      { href: '/reservations-admin.html', label: 'Reservations', desc: "Tonight's book, phone bookings, settings", badge: 'reservations' },
      { href: '/waitlist-admin.html', label: 'Waitlist', desc: 'Who is waiting, text them, seat them', badge: 'waitlist' },
      { href: '/table-orders-admin.html', label: 'Table Orders', desc: 'Orders guests sent from their table', badge: 'orders' },
      { href: '/loyalty-admin.html', label: 'Punch Cards', desc: 'Punch, redeem a free roll, photo bonuses' },
      { href: '/edit.html', label: 'Menu Editor', desc: "Prices, photos, 86 a dish", also: ['/edit-item.html'] },
    ],
  },
  {
    id: 'promote',
    label: 'Promote',
    blurb: 'Deals, hours and getting the word out',
    pages: [
      { href: '/daily-specials-admin.html', label: 'Daily Specials', desc: 'Weekly and holiday deals, post images', admin: true },
      { href: '/hours-admin.html', label: 'Hours & Holidays', desc: 'Opening hours, Happy Hour, closures', admin: true },
      { href: '/entertainment-admin.html', label: 'Entertainment', desc: 'DJ and karaoke bookings', provider: true },
      { href: '/events-admin.html', label: 'Events', desc: 'Special events calendar', admin: true },
      { href: '/instagram-admin.html', label: 'Instagram Posts', desc: 'Posts shown on the home page' },
      { href: '/yoshi-print.html', label: 'Yoshi Print Kit', desc: 'Stickers, table tent, window sign' },
      { href: '/table-card.html', label: 'Table Cards', desc: 'Print the QR table cards' },
    ],
  },
  {
    id: 'reports',
    label: 'Reports',
    blurb: 'How the site is doing',
    pages: [
      { href: '/analytics.html', label: 'Analytics', desc: 'Visitors, taps, sharing, feedback', admin: true, badge: 'feedback' },
      { href: '/daily-reports.html', label: 'Daily Video Report', desc: 'Yesterday as a short video, emailed at noon', admin: true },
      { href: '/qr-insights.html', label: 'QR Insights', desc: 'Table scans, popular dishes, Yoshi', admin: true },
      { href: '/qr-visits.html', label: 'QR Visits', desc: 'Each table visit, step by step', admin: true },
      { href: '/pos-orders.html', label: 'POS Orders', desc: 'Register tickets compared with the site', admin: true },
      { href: '/competitor-pricing-admin.html', label: 'Competitor Pricing', desc: "Our prices vs. nearby restaurants", admin: true, also: ['/competitor-pricing-upload.html', '/competitor-pricing-findings.html'] },
    ],
  },
  {
    id: 'store',
    label: 'Store',
    blurb: 'Online orders',
    pages: [
      { href: '/swag-admin.html', label: 'Shop Orders', desc: 'Merch orders to fill' },
      { href: '/gift-cards-admin.html', label: 'Gift Cards', desc: 'Gift card orders to send' },
    ],
  },
  {
    id: 'team',
    label: 'Team',
    blurb: 'Learning, accounts and staff points',
    pages: [
      { href: '/training.html', label: 'Staff Training', desc: 'Short lessons and the owner to-do list' },
      { href: '/help.html', label: 'Help', desc: 'How every page works', provider: true },
      { href: '/account.html', label: 'My Account', desc: 'Password, sign-in, your details', provider: true, also: ['/change-password.html'] },
      { href: '/staff-rewards-admin.html', label: 'Staff Rewards', desc: 'Points for keeping the site fresh', admin: true },
      { href: '/manage-users.html', label: 'Manage Users', desc: 'Add staff, reset passwords, roles', admin: true, also: ['/create-account.html'] },
    ],
  },
];

/// The groups and pages this role can open (empty groups dropped).
window.ohanaStaffGroupsFor = (role) => window.OHANA_STAFF_GROUPS
  .map((group) => ({
    ...group,
    pages: group.pages.filter((page) => (role === 'entertainmentProvider' ? page.provider : role === 'admin' || !page.admin)),
  }))
  .filter((group) => group.pages.length);

/// Which group and page the current address belongs to, if any.
function currentStaffPage(groups) {
  const path = window.location.pathname;
  for (const group of groups) {
    const page = group.pages.find((p) => p.href === path || (p.also || []).includes(path));
    if (page) return { group, page };
  }
  return null;
}

function staffNavEscape(value) {
  return String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}

// The "Staff ▾" menu in the public site header, for a logged-in staff
// member: Staff home first, then each group with its pages.
function insertStaffNavDropdown(role) {
  const siteNav = document.getElementById('site-nav');
  if (!siteNav || document.querySelector('.staff-tools-nav') || document.querySelector('.staff-nav-dropdown')) return;
  const groups = window.ohanaStaffGroupsFor(role);

  const dropdown = document.createElement('div');
  dropdown.className = 'nav-dropdown staff-nav-dropdown';
  dropdown.innerHTML = `
    <button class="nav-dropdown-toggle" type="button">Staff &#9662;</button>
    <div class="nav-dropdown-menu staff-nav-menu">
      <a href="/staff" class="staff-nav-home">Staff home</a>
      ${groups.map((group) => `
        <p class="nav-group-label">${staffNavEscape(group.label)}</p>
        ${group.pages.map((page) => `<a href="${page.href}">${staffNavEscape(page.label)}</a>`).join('')}
      `).join('')}
    </div>
  `;
  dropdown.querySelector('.nav-dropdown-toggle').addEventListener('click', () => {
    const willOpen = !dropdown.classList.contains('open');
    document.querySelectorAll('.nav-dropdown.open').forEach((d) => d.classList.remove('open'));
    if (willOpen) {
      dropdown.classList.add('open');
      revealDropdown(dropdown);
    }
  });

  const loginLink = document.getElementById('nav-login-link');
  if (loginLink) {
    siteNav.insertBefore(dropdown, loginLink);
  } else {
    siteNav.appendChild(dropdown);
  }
}

// The link bar at the top of each staff page: back to Staff home, which
// group you're in, and the other pages in that group (this one marked).
function renderStaffToolsNav(role) {
  const bar = document.querySelector('.staff-tools-nav');
  if (!bar) return;
  const groups = window.ohanaStaffGroupsFor(role);
  const here = currentStaffPage(groups);
  const siblings = here ? here.group.pages : [];
  bar.setAttribute('aria-label', 'Staff pages');
  bar.innerHTML = `
    <a class="staff-tools-home" href="/staff">&#9776; Staff home</a>
    ${here ? `<span class="staff-tools-group">${staffNavEscape(here.group.label)}</span>` : ''}
    ${siblings.map((page) => `<a href="${page.href}"${page === here.page ? ' class="active" aria-current="page"' : ''}>${staffNavEscape(page.label)}</a>`).join('')}
  `;
}

// Whether a staff member has muted the spoken order alerts on this device.
// Per-browser (localStorage), not per-account — deliberately simple, since
// nothing here asked for the mute preference to follow a staff member
// between devices.
const ALERTS_MUTED_KEY = 'ohana_staff_alerts_muted';
function alertsMuted() {
  return localStorage.getItem(ALERTS_MUTED_KEY) === '1';
}
function setAlertsMuted(muted) {
  localStorage.setItem(ALERTS_MUTED_KEY, muted ? '1' : '0');
}

// iOS (every browser there, including Chrome — they're all WebKit under the
// hood, since Apple requires it) only lets speechSynthesis.speak() actually
// produce audio if speak() has been called at least once directly inside a
// real tap/click handler. A call made later from our poll()'s setInterval
// — exactly how the order alerts fire — is silently swallowed on iOS until
// that's happened once. This "primes" it on the very first tap anywhere on
// the page, so normal use of the site (tapping a nav link, logging in,
// anything) unlocks it without staff needing to know to do anything special.
//
// Only wired up for a confirmed logged-in staff member (see the IIFE
// above) — a random customer tapping the nav menu should never suddenly
// hear "Voice alerts on" spoken at them.
let speechPrimed = false;
function primeSpeechSynthesisOnce() {
  if (speechPrimed || !window.speechSynthesis) return;
  speechPrimed = true;
  speakNow('Voice alerts on');
}
function enableSpeechPrimingForStaff() {
  document.addEventListener('touchend', primeSpeechSynthesisOnce, { once: true, capture: true });
  document.addEventListener('click', primeSpeechSynthesisOnce, { once: true, capture: true });
}

// Deliberately does NOT cancel() any in-progress utterance first — several
// orders can legitimately arrive in the same poll, and cancelling every time
// would only ever let the last one be heard. See visibilitychange below for
// where the actual iOS "stuck queue" recovery happens instead.
function speakNow(text) {
  if (!window.speechSynthesis) return;
  const utterance = new SpeechSynthesisUtterance(text);
  utterance.rate = 0.95;
  window.speechSynthesis.speak(utterance);
}

// Keeps the screen from auto-locking while alerts are on — iOS suspends a
// backgrounded/locked tab's timers entirely, which would silently stop the
// order-alert polling (visual and spoken both) until someone taps the
// screen again. Best-effort: only recent browsers support this, and it has
// to be re-requested every time the tab becomes visible again (the OS
// releases it automatically when hidden).
let wakeLock = null;
async function requestWakeLockIfPossible() {
  if (!('wakeLock' in navigator) || alertsMuted()) return;
  try {
    wakeLock = await navigator.wakeLock.request('screen');
  } catch {
    // e.g. Low Power Mode, or unsupported — alerts still work as long as
    // the staff member's screen happens to stay on and the tab stays open.
  }
}

// A small always-visible toggle (not just shown when there's an active
// alert) so a staff member can mute/unmute regardless of what's happening
// right now, from any page.
function startStaffAlertMuteToggle() {
  // Registered here (rather than unconditionally at the top of the file)
  // since this whole function only ever runs for a confirmed logged-in
  // staff member — a customer's tab shouldn't be grabbing a screen wake
  // lock or fiddling with speechSynthesis just because they switched apps
  // and came back.
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState !== 'visible') return;
    requestWakeLockIfPossible();
    // iOS Safari/WebKit has a well-known bug where speechSynthesis can get
    // stuck reporting "still speaking" after the tab was backgrounded, and
    // silently swallows every speak() call from then on. Cancelling right
    // as the tab becomes visible again clears that stuck state without
    // risking cutting off a legitimate in-progress announcement (which
    // only happens while the tab is actually visible and running).
    window.speechSynthesis?.cancel();
  });

  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = 'staff-alert-mute-toggle';

  function paint() {
    const muted = alertsMuted();
    btn.textContent = muted ? '\u{1F515} Alerts muted' : '\u{1F514} Alerts on';
    btn.setAttribute('aria-pressed', String(muted));
    btn.title = muted ? 'Click to turn spoken order alerts back on' : 'Click to mute spoken order alerts';
  }

  paint();
  btn.addEventListener('click', () => {
    const nowMuted = !alertsMuted();
    setAlertsMuted(nowMuted);
    paint();
    if (nowMuted) {
      window.speechSynthesis?.cancel();
    } else {
      // Tapping this button is itself a real user gesture — use it to
      // (re-)prime iOS and grab the wake lock right away, instead of
      // waiting for the next unrelated tap.
      speechPrimed = true;
      speakNow('Voice alerts on');
      requestWakeLockIfPossible();
    }
  });
  getStaffAlertsContainer().appendChild(btn);
  requestWakeLockIfPossible();
}

function getStaffAlertsContainer() {
  let container = document.getElementById('staff-alerts-container');
  if (!container) {
    container = document.createElement('div');
    container.id = 'staff-alerts-container';
    container.className = 'staff-alerts-container';
    document.body.appendChild(container);
  }
  return container;
}

// Table id -> floor section ("dining"/"bar"/"sushi"/"deck"), fetched once and
// reused by the spoken order announcements below.
let tableMapSections = null;
async function getTableSection(tableId) {
  if (!tableMapSections) {
    tableMapSections = {};
    try {
      const response = await fetch('/api/table-map');
      const entries = response.ok ? await response.json() : [];
      entries.forEach((entry) => {
        tableMapSections[entry.id] = entry.section;
      });
    } catch {
      // leave the lookup empty — announcements still work, just without a section name
    }
  }
  return tableMapSections[tableId];
}

// Speaks a table's order counts aloud (table number + floor section) via the
// browser's built-in text-to-speech, so staff away from a screen still hear
// it. Best-effort: some browsers won't play audio at all until the page has
// had a user interaction, and that's fine — the visual badge below still works.
// newCount is items not yet confirmed/entered by a server; waitingCount is
// items already entered but not yet delivered to the table.
function announceNewOrder(tableId, section, newCount, waitingCount) {
  if (alertsMuted() || !window.speechSynthesis) return;
  const sectionLabel = section ? `, ${section}` : '';
  const itemWord = newCount === 1 ? 'item' : 'items';
  const waitingClause = waitingCount > 0 ? `, waiting for ${waitingCount} to be delivered` : '';
  speakNow(`${newCount} new ${itemWord} added to order at table ${tableId}${sectionLabel}${waitingClause}`);
}

// Speaks once a table has plausibly had enough time to cook — see
// tablesEligibleForAwaitingFlash for the exact threshold. "Order up" is the
// standard kitchen call for "this is ready," so it reads as unambiguous to
// staff rather than another generic chime.
function announceOrderUp(tableId, section) {
  if (alertsMuted() || !window.speechSynthesis) return;
  const sectionLabel = section ? `, ${section}` : '';
  speakNow(`Order up, table ${tableId}${sectionLabel}`);
}

// A table shouldn't be announced/flashed as ready for delivery the instant
// an order is entered — that's before the kitchen could plausibly have it
// ready. It becomes eligible once we're at whichever is greater: the average
// prep time of the single slowest dish still cooking there, or half the
// combined average prep time of everything cooking there. Mirrors the same
// function in table-orders-admin.js — duplicated rather than shared since
// these are separate plain <script> files with no module loader between them.
function tablesEligibleForAwaitingFlash(awaitingDelivery) {
  const byTable = {};
  awaitingDelivery.forEach((o) => {
    (byTable[o.tableId] = byTable[o.tableId] || []).push(o);
  });

  const eligible = new Set();
  Object.entries(byTable).forEach(([tableId, orders]) => {
    const durationsMs = [];
    const enteredTimesMs = [];
    orders.forEach((o) => {
      if (!o.enteredAt || !o.estimatedReadyAt) return;
      const entered = new Date(o.enteredAt).getTime();
      const ready = new Date(o.estimatedReadyAt).getTime();
      durationsMs.push(ready - entered);
      enteredTimesMs.push(entered);
    });
    if (!durationsMs.length) return;

    const longestDishMs = Math.max(...durationsMs);
    const halfOfTotalPrepMs = durationsMs.reduce((sum, d) => sum + d, 0) / 2;
    const delayMs = Math.max(longestDishMs, halfOfTotalPrepMs);
    const earliestEnteredMs = Math.min(...enteredTimesMs);
    if (Date.now() - earliestEnteredMs >= delayMs) {
      eligible.add(tableId);
    }
  });
  return eligible;
}

// A small floating indicator, shown site-wide to a logged-in staff member
// whenever a dine-in guest has tapped "Order" on a menu item — so a server
// walking the floor with the public site open on their phone still sees it,
// not just someone parked on the dedicated /table-orders-admin.html page.
function startStaffTableOrderAlerts() {
  const alertEl = document.createElement('a');
  alertEl.href = '/table-orders-admin.html';
  alertEl.className = 'staff-order-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);

  // Re-announced roughly once a minute for as long as an order stays
  // unaddressed — not just once on arrival — so a spoken reminder can't get
  // missed. Keyed by order id / table id -> the timestamp it was last
  // spoken, so a poll only re-announces once ANNOUNCE_REPEAT_MS has passed.
  const ANNOUNCE_REPEAT_MS = 60000;
  let lastAnnouncedNewOrderAt = {};
  let lastAnnouncedOrderUpAt = {};

  async function poll() {
    try {
      const response = await fetch('/api/table-orders/dashboard');
      if (!response.ok) return;
      const data = await response.json();
      const now = Date.now();

      // Batched per table rather than per item: a table with 3 pending items
      // gets one "3 new items..." announcement, not three separate ones.
      const pendingByTable = {};
      data.needsEntry.forEach((order) => {
        pendingByTable[order.tableId] = (pendingByTable[order.tableId] || 0) + 1;
      });
      const awaitingByTable = {};
      data.awaitingDelivery.forEach((order) => {
        awaitingByTable[order.tableId] = (awaitingByTable[order.tableId] || 0) + 1;
      });

      for (const [tableId, newCount] of Object.entries(pendingByTable)) {
        const last = lastAnnouncedNewOrderAt[tableId];
        if (!last || now - last >= ANNOUNCE_REPEAT_MS) {
          lastAnnouncedNewOrderAt[tableId] = now;
          const waitingCount = awaitingByTable[tableId] || 0;
          getTableSection(tableId).then((section) => announceNewOrder(tableId, section, newCount, waitingCount));
        }
      }
      const stillPendingTableIds = new Set(Object.keys(pendingByTable));
      Object.keys(lastAnnouncedNewOrderAt).forEach((tableId) => {
        if (!stillPendingTableIds.has(tableId)) delete lastAnnouncedNewOrderAt[tableId];
      });

      const currentEligibleTableIds = tablesEligibleForAwaitingFlash(data.awaitingDelivery);
      for (const tableId of currentEligibleTableIds) {
        const last = lastAnnouncedOrderUpAt[tableId];
        if (!last || now - last >= ANNOUNCE_REPEAT_MS) {
          lastAnnouncedOrderUpAt[tableId] = now;
          getTableSection(tableId).then((section) => announceOrderUp(tableId, section));
        }
      }
      Object.keys(lastAnnouncedOrderUpAt).forEach((tableId) => {
        if (!currentEligibleTableIds.has(tableId)) delete lastAnnouncedOrderUpAt[tableId];
      });

      const attention = data.needsEntry.length + data.readyCount;
      if (attention) {
        const parts = [];
        if (data.needsEntry.length) parts.push(`${data.needsEntry.length} new`);
        if (data.readyCount) parts.push(`${data.readyCount} ready`);
        alertEl.textContent = `${attention} table order${attention === 1 ? '' : 's'} (${parts.join(', ')})`;
        alertEl.hidden = false;

        // Jump straight to the section of whichever table needs attention
        // first (oldest new order, or else the oldest one awaiting delivery)
        // instead of always landing on the Dining tab.
        const oldest = data.needsEntry[0] || data.awaitingDelivery[0];
        alertEl.href = oldest
          ? await getTableSection(oldest.tableId).then((section) => (section ? `/table-orders-admin.html?section=${section}` : '/table-orders-admin.html'))
          : '/table-orders-admin.html';
      } else {
        alertEl.hidden = true;
      }
    } catch {
      // leave the indicator as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// The walk-in waitlist (/waitlist): a badge while anyone's waiting, a
// spoken "New party of 4 on the waitlist" the moment someone joins, and a
// spoken reminder every 15 minutes for as long as anyone is still on the
// list, so a party can't sit there unnoticed again. Which parties this
// device has already announced, and when it last reminded, are kept in
// localStorage, so moving between pages doesn't repeat them.
const WAITLIST_ANNOUNCED_KEY = 'ohana_waitlist_announced';
const WAITLIST_REMINDED_KEY = 'ohana_waitlist_reminded_at';
const WAITLIST_REMIND_EVERY_MS = 15 * 60 * 1000;

function waitlistMinutes(createdAt) {
  return Math.max(0, Math.round((Date.now() - new Date(createdAt).getTime()) / 60000));
}

/// What to say for this poll: new parties (each once per device) and, when
/// anyone is waiting and 15 minutes have passed since the last reminder (or
/// the last new-party alert), a reminder. Returns the lines and the updated
/// announced ids / reminder time.
function waitlistAlertLines(entries, announcedIds, lastRemindedAt, now) {
  const lines = [];
  const fresh = entries.filter((e) => !announcedIds.includes(e.id));
  fresh.forEach((e) => {
    lines.push(`New party of ${e.partySize} on the waitlist: ${e.name}.`);
  });
  let remindedAt = lastRemindedAt;
  if (fresh.length) {
    remindedAt = now;
  } else if (entries.length && now - lastRemindedAt >= WAITLIST_REMIND_EVERY_MS) {
    const longest = waitlistMinutes(entries[0].createdAt);
    lines.push(`Reminder: ${entries.length} ${entries.length === 1 ? 'party is' : 'parties are'} still on the waitlist. Longest wait, ${longest} ${longest === 1 ? 'minute' : 'minutes'}.`);
    remindedAt = now;
  }
  return { lines, announcedIds: entries.map((e) => e.id), remindedAt };
}

function startStaffWaitlistAlerts() {
  const alertEl = document.createElement('a');
  alertEl.href = '/waitlist-admin.html';
  alertEl.className = 'staff-order-alert staff-waitlist-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);

  const read = (key, fallback) => {
    try {
      return JSON.parse(localStorage.getItem(key)) ?? fallback;
    } catch {
      return fallback;
    }
  };
  const write = (key, value) => {
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch {}
  };

  async function poll() {
    try {
      const response = await fetch('/api/waitlist');
      if (!response.ok) return;
      const entries = await response.json();
      if (entries.length) {
        const parties = entries.length === 1 ? '1 party' : `${entries.length} parties`;
        alertEl.textContent = `Waitlist: ${parties} waiting (longest ${waitlistMinutes(entries[0].createdAt)} min)`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
      const result = waitlistAlertLines(entries, read(WAITLIST_ANNOUNCED_KEY, []), Number(read(WAITLIST_REMINDED_KEY, 0)), Date.now());
      write(WAITLIST_ANNOUNCED_KEY, result.announcedIds);
      write(WAITLIST_REMINDED_KEY, result.remindedAt);
      if (result.lines.length) {
        alertEl.classList.remove('staff-alert-pulse');
        void alertEl.offsetWidth;
        alertEl.classList.add('staff-alert-pulse');
        if (!alertsMuted()) result.lines.forEach(speakNow);
      }
    } catch {
      // leave the indicator as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// Reservations: a badge with today's count (and how many still need
// confirming), a spoken "New reservation: party of 4, Friday at 7pm,
// Leilani" for each online booking, and "Party of 4 for 7pm, Leilani,
// arrives in 15 minutes" once per reservation. Announced ids are kept per
// device (localStorage), like the waitlist alerts.
const RESERVATION_ANNOUNCED_KEY = 'ohana_reservations_announced';
const RESERVATION_ARRIVING_KEY = 'ohana_reservations_arriving';

function reservationTimeLabel(time) {
  const [h, m] = time.split(':').map(Number);
  return `${h % 12 === 0 ? 12 : h % 12}${m ? `:${String(m).padStart(2, '0')}` : ''}${h < 12 ? 'am' : 'pm'}`;
}

function reservationDayWord(date) {
  const [y, mo, d] = date.split('-').map(Number);
  const day = new Date(y, mo - 1, d);
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const diff = Math.round((day - today) / 86400000);
  if (diff === 0) return 'tonight';
  if (diff === 1) return 'tomorrow';
  return day.toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' });
}

function startStaffReservationAlerts() {
  const alertEl = document.createElement('a');
  alertEl.href = '/reservations-admin.html';
  alertEl.className = 'staff-order-alert staff-reservation-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);
  const read = (key) => {
    try {
      return JSON.parse(localStorage.getItem(key)) || [];
    } catch {
      return [];
    }
  };
  const write = (key, value) => {
    try {
      localStorage.setItem(key, JSON.stringify(value.slice(-200)));
    } catch {}
  };

  async function poll() {
    try {
      const response = await fetch('/api/reservations/staff-summary');
      if (!response.ok) return;
      const data = await response.json();
      const toConfirm = data.requests.length;
      if (data.today.length || toConfirm) {
        const parts = [];
        if (data.today.length) parts.push(`${data.today.length} tonight`);
        if (toConfirm) parts.push(`${toConfirm} to confirm`);
        alertEl.textContent = `Reservations: ${parts.join(', ')}`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
      const lines = [];
      const announced = read(RESERVATION_ANNOUNCED_KEY);
      data.recentlyBooked.filter((r) => r.source === 'online' && !announced.includes(r.id)).forEach((r) => {
        lines.push(`New reservation${r.status === 'requested' ? ' request' : ''}: party of ${r.partySize}, ${reservationDayWord(r.date)} at ${reservationTimeLabel(r.time)}, ${r.name}.`);
        announced.push(r.id);
      });
      write(RESERVATION_ANNOUNCED_KEY, announced);
      const arriving = read(RESERVATION_ARRIVING_KEY);
      const now = new Date();
      data.today.filter((r) => r.status === 'confirmed' && !arriving.includes(r.id)).forEach((r) => {
        const [h, m] = r.time.split(':').map(Number);
        const at = new Date(now);
        at.setHours(h, m, 0, 0);
        const minutes = Math.round((at - now) / 60000);
        if (minutes <= 15 && minutes >= -5) {
          lines.push(`Party of ${r.partySize} for ${reservationTimeLabel(r.time)}, ${r.name}, ${minutes > 0 ? `arrives in ${minutes} minutes` : 'is due now'}.`);
          arriving.push(r.id);
        }
      });
      write(RESERVATION_ARRIVING_KEY, arriving);
      if (lines.length) {
        alertEl.classList.remove('staff-alert-pulse');
        void alertEl.offsetWidth;
        alertEl.classList.add('staff-alert-pulse');
        if (!alertsMuted()) lines.forEach(speakNow);
      }
    } catch {
      // leave the indicator as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// Same pattern as the table-order alert, for new customer feedback — links
// to the analytics page, where the feedback report lives.
function startStaffFeedbackAlerts() {
  const alertEl = document.createElement('a');
  alertEl.href = '/analytics.html?section=feedback';
  alertEl.className = 'staff-order-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);

  async function poll() {
    try {
      const response = await fetch('/api/feedback/unacknowledged-count');
      if (!response.ok) return;
      const data = await response.json();
      if (data.count) {
        alertEl.textContent = `${data.count} new feedback submission${data.count === 1 ? '' : 's'}`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
    } catch {
      // leave the indicator as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// Shared by the table-help and unhappy-guest alerts: a small list that opens
// from the badge, one row per thing with a button (Done / Handled), so a
// server on the floor can clear it from whatever page is open.
function escapeStaffText(value) {
  return String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function sectionName(section) {
  return { dining: 'dining room', bar: 'bar', sushi: 'sushi bar', deck: 'deck' }[section] || section || '';
}

function staffListPopover(title) {
  const overlay = document.createElement('div');
  overlay.className = 'item-modal-overlay staff-list-popover';
  overlay.hidden = true;
  overlay.innerHTML = `
    <div class="item-modal" role="dialog" aria-label="${escapeStaffText(title)}">
      <button type="button" class="item-modal-close" aria-label="Close">&times;</button>
      <h3 class="item-modal-name">${escapeStaffText(title)}</h3>
      <div class="staff-list-rows"></div>
    </div>`;
  document.body.appendChild(overlay);
  overlay.addEventListener('click', (event) => {
    if (event.target === overlay || event.target.closest('.item-modal-close')) overlay.hidden = true;
  });
  return {
    overlay,
    rows: overlay.querySelector('.staff-list-rows'),
    open() {
      overlay.hidden = false;
    },
    get isOpen() {
      return !overlay.hidden;
    },
  };
}

// Remembers, per device, when each id was last spoken, so moving between
// pages doesn't repeat an announcement early.
function spokenLog(key) {
  const read = () => {
    try {
      return JSON.parse(localStorage.getItem(key)) || {};
    } catch {
      return {};
    }
  };
  return {
    due(id, everyMs, now) {
      const last = read()[id];
      return !last || now - last >= everyMs;
    },
    mark(id, now) {
      const log = read();
      log[id] = now;
      Object.keys(log).forEach((k) => {
        if (now - log[k] > 6 * 60 * 60 * 1000) delete log[k];
      });
      try {
        localStorage.setItem(key, JSON.stringify(log));
      } catch {}
    },
  };
}

// "Need something?" from a table's QR menu (water, the check, a server,
// napkins): a badge, a spoken "Table 12, dining room, would like the
// check." when it arrives and every 2 minutes until someone taps Done.
// This poll is also what tells guests a staff device is listening; without
// one, the guest's button stays hidden.
function startStaffTableHelpAlerts() {
  const REPEAT_MS = 2 * 60 * 1000;
  const alertEl = document.createElement('a');
  alertEl.href = '#';
  alertEl.className = 'staff-order-alert staff-help-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);
  const popover = staffListPopover('Table requests');
  const spoken = spokenLog('ohana_help_spoken');
  let requests = [];

  function render() {
    if (!requests.length) {
      popover.rows.innerHTML = '<p class="hint">Nothing waiting. Mahalo!</p>';
      return;
    }
    popover.rows.innerHTML = requests
      .map(
        (r) => `
        <div class="staff-list-row">
          <div><strong>Table ${escapeStaffText(r.table)}</strong>${r.section ? ` <span class="hint">${escapeStaffText(sectionName(r.section))}</span>` : ''}<br>${escapeStaffText(r.label)} <span class="hint">· ${r.minutes} min</span></div>
          <button type="button" class="cta-button" data-done="${escapeStaffText(r.id)}">Done</button>
        </div>`
      )
      .join('');
  }

  popover.rows.addEventListener('click', async (event) => {
    const button = event.target.closest('[data-done]');
    if (!button) return;
    button.disabled = true;
    try {
      await fetch(`/api/service-requests/${encodeURIComponent(button.dataset.done)}/done`, { method: 'POST' });
    } catch {}
    poll();
  });
  alertEl.addEventListener('click', (event) => {
    event.preventDefault();
    render();
    popover.open();
  });

  async function poll() {
    try {
      const response = await fetch('/api/service-requests/open');
      if (!response.ok) return;
      requests = await response.json();
      if (requests.length) {
        const first = requests[0];
        alertEl.textContent =
          requests.length === 1
            ? `Table ${first.table}: ${first.label.toLowerCase()} (${first.minutes} min)`
            : `${requests.length} table requests (oldest ${first.minutes} min)`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
      if (popover.isOpen) render();
      const now = Date.now();
      const lines = [];
      requests.forEach((r) => {
        if (!spoken.due(r.id, REPEAT_MS, now)) return;
        spoken.mark(r.id, now);
        const where = r.section ? `, ${sectionName(r.section)}` : '';
        const what = { water: 'would like water', check: 'would like the check', server: 'would like a server', utensils: 'would like napkins or utensils' }[r.kind] || 'needs something';
        lines.push(`Table ${r.table}${where}, ${what}.`);
      });
      if (lines.length) {
        alertEl.classList.remove('staff-alert-pulse');
        void alertEl.offsetWidth;
        alertEl.classList.add('staff-alert-pulse');
        if (!alertsMuted()) lines.forEach(speakNow);
      }
    } catch {
      // leave the badge as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 10000);
}

// A 1–2 star rating sent from a table during the visit: a badge, spoken
// once and every 5 minutes until someone taps Handled, so a manager can
// stop by while the guest is still here.
function startStaffUnhappyGuestAlerts() {
  const REPEAT_MS = 5 * 60 * 1000;
  const alertEl = document.createElement('a');
  alertEl.href = '#';
  alertEl.className = 'staff-order-alert staff-unhappy-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);
  const popover = staffListPopover('Unhappy guest');
  const spoken = spokenLog('ohana_unhappy_spoken');
  const topic = (category) => ({ food: 'the food', service: 'the service', website: 'the website', other: 'their visit' }[category] || 'their visit');
  let alerts = [];

  function render() {
    if (!alerts.length) {
      popover.rows.innerHTML = '<p class="hint">All handled. Mahalo!</p>';
      return;
    }
    popover.rows.innerHTML = alerts
      .map(
        (a) => `
        <div class="staff-list-row staff-list-row-stacked">
          <div><strong>Table ${escapeStaffText(a.table)}</strong>${a.section ? ` <span class="hint">${escapeStaffText(sectionName(a.section))}</span>` : ''} · ${'★'.repeat(a.rating)}${'☆'.repeat(5 - a.rating)} ${escapeStaffText(topic(a.category))} <span class="hint">· ${a.minutes} min ago</span></div>
          <blockquote class="staff-list-quote">${escapeStaffText(a.message)}</blockquote>
          <p class="hint">A quick visit from a manager, while they're still here, can turn this around.</p>
          <button type="button" class="cta-button" data-handled="${escapeStaffText(a.id)}">Handled</button>
        </div>`
      )
      .join('');
  }

  popover.rows.addEventListener('click', async (event) => {
    const button = event.target.closest('[data-handled]');
    if (!button) return;
    button.disabled = true;
    try {
      await fetch(`/api/feedback/${encodeURIComponent(button.dataset.handled)}/alert-handled`, { method: 'POST' });
    } catch {}
    poll();
  });
  alertEl.addEventListener('click', (event) => {
    event.preventDefault();
    render();
    popover.open();
  });

  async function poll() {
    try {
      const response = await fetch('/api/feedback/unhappy-alerts');
      if (!response.ok) return;
      alerts = await response.json();
      if (alerts.length) {
        const first = alerts[0];
        alertEl.textContent =
          alerts.length === 1 ? `Unhappy guest: table ${first.table} (${first.rating}★ ${first.category})` : `${alerts.length} unhappy guests (table ${first.table} first)`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
      if (popover.isOpen) render();
      const now = Date.now();
      const lines = [];
      alerts.forEach((a) => {
        if (!spoken.due(a.id, REPEAT_MS, now)) return;
        spoken.mark(a.id, now);
        const where = a.section ? `, ${sectionName(a.section)}` : '';
        lines.push(`Heads up. A guest at table ${a.table}${where} rated ${topic(a.category)} ${a.rating} ${a.rating === 1 ? 'star' : 'stars'}. A manager visit could help.`);
      });
      if (lines.length) {
        alertEl.classList.remove('staff-alert-pulse');
        void alertEl.offsetWidth;
        alertEl.classList.add('staff-alert-pulse');
        if (!alertsMuted()) lines.forEach(speakNow);
      }
    } catch {
      // leave the badge as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// Same pattern again, for competitor menu photos still waiting to be read
// for prices/dishes — admin-only (gated by the caller, see the staff-detection
// block above) since competitor pricing is strategy data, not general staff
// info. Links to the Competitor Pricing admin page, where the photos live.
function startStaffCompetitorPhotoAlerts() {
  const alertEl = document.createElement('a');
  alertEl.href = '/competitor-pricing-admin.html';
  alertEl.className = 'staff-order-alert';
  alertEl.hidden = true;
  getStaffAlertsContainer().appendChild(alertEl);

  async function poll() {
    try {
      const response = await fetch('/api/competitor-pricing/unreviewed-photo-count');
      if (!response.ok) return;
      const data = await response.json();
      if (data.count) {
        alertEl.textContent = `${data.count} unreviewed menu photo${data.count === 1 ? '' : 's'}`;
        alertEl.hidden = false;
      } else {
        alertEl.hidden = true;
      }
    } catch {
      // leave the indicator as-is until the next successful poll
    }
  }

  poll();
  setInterval(poll, 20000);
}

// A small floating "Feedback" tab, shown to every visitor on every public
// page — opens a lightweight form to leave feedback on the website, food, or
// service. No login required.
(() => {
  const tabBtn = document.createElement('button');
  tabBtn.type = 'button';
  tabBtn.className = 'feedback-tab-btn';
  tabBtn.textContent = 'Feedback';
  document.body.appendChild(tabBtn);

  let modal = null;
  let selectedRating = 0;

  function paintStars() {
    modal.querySelectorAll('.feedback-star').forEach((b) => {
      b.classList.toggle('active', Number(b.dataset.value) <= selectedRating);
    });
  }

  function ensureFeedbackModal() {
    if (modal) return modal;
    modal = document.createElement('div');
    modal.className = 'item-modal-overlay';
    modal.hidden = true;
    modal.innerHTML = `
      <div class="item-modal">
        <button type="button" class="item-modal-close" aria-label="Close">&times;</button>
        <h3 class="item-modal-name">Share Your Feedback</h3>
        <p class="hint">Tell us about the website, the food, or the service — whatever's on your mind.</p>
        <form id="feedback-form">
          <label>What's this about?
            <select id="feedback-category">
              <option value="food">Food</option>
              <option value="service">Service</option>
              <option value="website">Website</option>
              <option value="other">Other</option>
            </select>
          </label>
          <div class="feedback-stars">
            ${[1, 2, 3, 4, 5]
              .map((n) => `<button type="button" class="feedback-star" data-value="${n}" aria-label="${n} star${n > 1 ? 's' : ''}">&#9733;</button>`)
              .join('')}
          </div>
          <label>Your feedback
            <textarea id="feedback-message" rows="4" required></textarea>
          </label>
          <label>Email (optional, if you'd like a reply)
            <input type="email" id="feedback-email" />
          </label>
          <button type="submit">Send Feedback</button>
          <p id="feedback-status" class="status"></p>
        </form>
      </div>
    `;
    document.body.appendChild(modal);

    modal.addEventListener('click', (event) => {
      if (event.target === modal) modal.hidden = true;
    });
    modal.querySelector('.item-modal-close').addEventListener('click', () => {
      modal.hidden = true;
    });
    modal.querySelectorAll('.feedback-star').forEach((b) => {
      b.addEventListener('click', () => {
        const value = Number(b.dataset.value);
        selectedRating = selectedRating === value ? 0 : value;
        paintStars();
      });
    });

    modal.querySelector('#feedback-form').addEventListener('submit', async (event) => {
      event.preventDefault();
      const statusEl = modal.querySelector('#feedback-status');
      const messageInput = modal.querySelector('#feedback-message');
      const emailInput = modal.querySelector('#feedback-email');
      const message = messageInput.value.trim();
      if (!message) return;

      statusEl.textContent = 'Sending...';
      statusEl.classList.remove('status-error', 'status-ok');
      try {
        const response = await fetch('/api/feedback', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            category: modal.querySelector('#feedback-category').value,
            rating: selectedRating || null,
            message,
            page: window.location.pathname,
            contactEmail: emailInput.value.trim() || null,
            table: window.ohanaQrTable || null,
          }),
        });
        if (!response.ok) throw new Error(`Failed (${response.status}).`);
        const receipt = await response.json().catch(() => ({}));
        // A low rating from a table reaches the staff phones right away
        // (only said when one is actually listening).
        statusEl.textContent = receipt.managerAlerted
          ? "We're sorry. We've let the manager know, and someone will stop by your table."
          : 'Thank you for your feedback!';
        statusEl.classList.add('status-ok');
        messageInput.value = '';
        emailInput.value = '';
        selectedRating = 0;
        paintStars();
        setTimeout(() => {
          modal.hidden = true;
          statusEl.textContent = '';
        }, receipt.managerAlerted ? 4500 : 1800);
      } catch (error) {
        statusEl.textContent = error.message;
        statusEl.classList.add('status-error');
      }
    });

    return modal;
  }

  tabBtn.addEventListener('click', () => {
    ensureFeedbackModal().hidden = false;
  });
})();

// Anonymous, aggregate-only "time on page" tracking — no cookies, no
// per-visitor identity, just how long this one page view lasted before the
// tab was hidden or closed. See AnalyticsStore.recordDwell server-side.
(() => {
  const startTime = performance.now();
  let sent = false;

  function sendDwell() {
    if (sent) return;
    sent = true;
    const seconds = (performance.now() - startTime) / 1000;
    const payload = JSON.stringify({ path: window.location.pathname, seconds });
    if (navigator.sendBeacon) {
      navigator.sendBeacon('/api/analytics/dwell', new Blob([payload], { type: 'application/json' }));
    } else {
      fetch('/api/analytics/dwell', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: payload,
        keepalive: true,
      }).catch(() => {});
    }
  }

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') sendDwell();
  });
  window.addEventListener('pagehide', sendDwell);
})();

// "Scan session length" — total time spent on the site after a QR scan
// lands, across however many pages get browsed in that tab session (not
// just the one landing page, unlike the dwell tracker above). The arrival
// timestamp is stashed in sessionStorage the same way getTableId() stashes
// ohana_table_id in menu-section.js, so it survives internal navigation —
// and is only sent once per session (guarded in sessionStorage too, since
// each page load runs this IIFE fresh) to avoid double-counting the same
// stretch of time from more than one page's hidden/pagehide event.
(() => {
  const params = new URLSearchParams(window.location.search);
  const freshScan = Boolean(params.get('table')) || params.get('hh') === '1' || params.get('prices') === '1';
  if (freshScan && !sessionStorage.getItem('ohana_scan_arrived_at')) {
    sessionStorage.setItem('ohana_scan_arrived_at', String(Date.now()));
  }
  const arrivedAt = sessionStorage.getItem('ohana_scan_arrived_at');
  if (!arrivedAt) return;

  let sent = false;
  function sendScanSession() {
    if (sent || sessionStorage.getItem('ohana_scan_session_sent') === '1') return;
    sent = true;
    sessionStorage.setItem('ohana_scan_session_sent', '1');
    const seconds = (Date.now() - Number(arrivedAt)) / 1000;
    const payload = JSON.stringify({ seconds });
    if (navigator.sendBeacon) {
      navigator.sendBeacon('/api/analytics/scan-session', new Blob([payload], { type: 'application/json' }));
    } else {
      fetch('/api/analytics/scan-session', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: payload,
        keepalive: true,
      }).catch(() => {});
    }
  }

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') sendScanSession();
  });
  window.addEventListener('pagehide', sendScanSession);
})();

// Scroll depth — which thresholds of a page's scrollable height someone
// actually reaches, bucketed (25/50/75/100%) rather than tracked
// continuously. Fires once per distinct threshold reached, flushed as a
// batch at tab-hide/close the same way menu-item impressions are.
(() => {
  const thresholds = [25, 50, 75, 100];
  const reached = new Set();
  const section = window.MENU_SECTION || window.location.pathname;

  function checkScroll() {
    const doc = document.documentElement;
    const scrollable = doc.scrollHeight - doc.clientHeight;
    const pct = scrollable <= 0 ? 100 : Math.min(100, Math.round((window.scrollY / scrollable) * 100));
    thresholds.forEach((t) => {
      if (pct >= t) reached.add(t);
    });
  }

  function flush() {
    if (!reached.size) return;
    const buckets = Array.from(reached);
    reached.clear();
    const payload = JSON.stringify({ section, buckets });
    if (navigator.sendBeacon) {
      navigator.sendBeacon('/api/analytics/scroll-depth', new Blob([payload], { type: 'application/json' }));
    } else {
      fetch('/api/analytics/scroll-depth', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: payload,
        keepalive: true,
      }).catch(() => {});
    }
  }

  window.addEventListener('scroll', checkScroll, { passive: true });
  checkScroll();
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') flush();
  });
  window.addEventListener('pagehide', flush);
})();

// Where visits come from, and the actions that matter: on the first page of
// a tab session, report the traffic source (QR code, Google, Google Maps,
// Instagram, a utm_ campaign link, or direct) and landing page once; on
// every page, report taps on "Order Online" (ChowNow), phone numbers,
// directions, email, and social links, tagged with that same source. Counts
// only — the per-browser id is sent just so the server can count unique
// visitors per day, and is never stored. Must run before the QR visit
// tracker below, which strips `qr=1` from the address bar.
(() => {
  const SOURCE_KEY = 'ohana_visit_source';

  function classifyReferrer(referrer) {
    let url;
    try {
      url = new URL(referrer);
    } catch {
      return 'direct';
    }
    const host = url.hostname.replace(/^www\./, '').toLowerCase();
    if (host === window.location.hostname.replace(/^www\./, '').toLowerCase()) return null;
    if (host === 'maps.app.goo.gl' || host.startsWith('maps.google.') || (host.startsWith('google.') && url.pathname.startsWith('/maps'))) return 'google-maps';
    if (host.startsWith('google.') || host.endsWith('.google.com')) return 'google';
    if (/(^|\.)(bing\.com|duckduckgo\.com|yahoo\.com|ecosia\.org|search\.brave\.com)$/.test(host)) return 'search-other';
    if (/(^|\.)instagram\.com$/.test(host)) return 'instagram';
    if (/(^|\.)(facebook\.com|fb\.com|fb\.me|messenger\.com)$/.test(host)) return 'facebook';
    if (/(^|\.)yelp\.[a-z.]+$/.test(host)) return 'yelp';
    if (/(^|\.)tiktok\.com$/.test(host)) return 'tiktok';
    if (/(^|\.)(t\.co|x\.com|twitter\.com)$/.test(host)) return 'x';
    if (/(^|\.)tripadvisor\.[a-z.]+$/.test(host)) return 'tripadvisor';
    if (/(^|\.)reddit\.com$/.test(host)) return 'reddit';
    if (/(^|\.)chownow\.com$/.test(host)) return 'chownow';
    return `other:${host.slice(0, 50)}`;
  }

  function currentSource() {
    try {
      return sessionStorage.getItem(SOURCE_KEY) || 'unknown';
    } catch {
      return 'unknown';
    }
  }

  function beacon(url, body) {
    const payload = JSON.stringify(body);
    if (navigator.sendBeacon && navigator.sendBeacon(url, new Blob([payload], { type: 'application/json' }))) return;
    fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: payload, keepalive: true }).catch(() => {});
  }

  let isNewSession = false;
  try {
    isNewSession = !sessionStorage.getItem(SOURCE_KEY);
  } catch {}
  if (isNewSession) {
    const params = new URLSearchParams(window.location.search);
    let source = null;
    if (params.get('qr') === '1' || params.get('table')) source = 'qr';
    else if (params.get('utm_source')) source = params.get('utm_source').toLowerCase().replace(/[^a-z0-9._:-]/g, '-').slice(0, 60);
    else source = document.referrer ? classifyReferrer(document.referrer) : 'direct';
    if (source) {
      try {
        sessionStorage.setItem(SOURCE_KEY, source);
      } catch {}
      let deviceId = null;
      try {
        deviceId = localStorage.getItem('ohana_device_id');
        if (!deviceId) {
          deviceId = window.crypto && window.crypto.randomUUID ? window.crypto.randomUUID() : `${Date.now().toString(16)}-${Math.random().toString(16).slice(2)}`;
          localStorage.setItem('ohana_device_id', deviceId);
        }
      } catch {}
      const campaign = params.get('utm_campaign');
      beacon('/api/analytics/visit', {
        source,
        landing: window.location.pathname,
        campaign: campaign ? campaign.toLowerCase().replace(/[^a-z0-9._:-]/g, '-').slice(0, 60) : null,
        deviceId,
        // The device's default language, counted per day (no per-visitor
        // record), for deciding which menu translations to add.
        language: (navigator.languages && navigator.languages[0]) || navigator.language || null,
      });
    }
  }

  const SOCIAL = [
    [/instagram\.com/, 'instagram'],
    [/(facebook\.com|fb\.com|fb\.me)/, 'facebook'],
    [/tiktok\.com/, 'tiktok'],
    [/yelp\.[a-z.]+/, 'yelp'],
    [/(x\.com|twitter\.com)/, 'x'],
    [/tripadvisor\./, 'tripadvisor'],
    [/(g\.page|search\.google\.com\/local\/writereview|google\.com\/maps\/place.*review)/, 'google-reviews'],
  ];

  function actionFor(link) {
    const href = (link.getAttribute('href') || '').trim();
    if (!href) return null;
    if (href.startsWith('tel:')) return 'call';
    if (href.startsWith('mailto:')) return 'email';
    if (/chownow\.com/i.test(href)) return 'order-online';
    if (/(maps\.app\.goo\.gl|maps\.google\.|google\.[a-z.]+\/maps\/(dir|search)|maps\.apple\.com|goo\.gl\/maps)/i.test(href)) return 'directions';
    for (const [pattern, site] of SOCIAL) {
      if (pattern.test(href)) return `social:${site}`;
    }
    return null;
  }

  // Capture phase, so the tap is recorded even if another handler stops
  // propagation; sendBeacon survives the page navigating away.
  document.addEventListener(
    'click',
    (event) => {
      const link = event.target.closest && event.target.closest('a[href]');
      if (!link) return;
      const action = actionFor(link);
      if (action) beacon('/api/analytics/action', { action, page: window.location.pathname, source: currentSource() });
    },
    true
  );
})();

// QR visit tracker — what someone who scanned a QR code looked at, page by
// page and item by item, attributed to the table on the card. A visit starts
// on a fresh scan (/scan adds `qr=1` to the landing URL, and a `table` there
// also counts for older printed links) and lasts for this tab until an
// hour passes with no activity, so a phone left on the menu tab overnight
// doesn't attribute tomorrow's browsing to tonight's table. Uses the same
// per-browser ohana_device_id menu-section.js uses for order history.
// Disclosed on /privacy; see QRVisitStore server-side.
(() => {
  const VISIT_KEY = 'ohana_qr_visit';
  const IDLE_LIMIT_MS = 60 * 60 * 1000;

  function randomId() {
    return window.crypto && window.crypto.randomUUID
      ? window.crypto.randomUUID()
      : `${Date.now().toString(16)}-${Math.random().toString(16).slice(2)}-${Math.random().toString(16).slice(2)}`;
  }

  function deviceId() {
    try {
      let id = localStorage.getItem('ohana_device_id');
      if (!id) {
        id = randomId();
        localStorage.setItem('ohana_device_id', id);
      }
      return id;
    } catch {
      return null;
    }
  }

  if (window.ohanaPreview) {
    window.ohanaTrackVisit = () => {};
    return;
  }
  function readVisit() {
    try {
      const visit = JSON.parse(sessionStorage.getItem(VISIT_KEY) || 'null');
      if (visit && Date.now() - visit.lastAt < IDLE_LIMIT_MS) return visit;
    } catch {}
    return null;
  }

  function saveVisit(visit) {
    try {
      sessionStorage.setItem(VISIT_KEY, JSON.stringify(visit));
    } catch {}
  }

  const params = new URLSearchParams(window.location.search);
  const freshScan = params.get('qr') === '1' || Boolean(params.get('table'));
  let visit = readVisit();
  if (freshScan) {
    const table = params.get('table') || null;
    // `card=hh` is the "flip the table card over" Happy Hour QR (see /scan).
    let source = 'front-door';
    if (params.get('card') === 'hh') source = 'happy-hour-card';
    else if (table) source = 'table';
    else if (window.location.pathname.startsWith('/happy-hour')) source = 'happy-hour';
    // A re-scan of the same table within an active visit (or an old printed
    // ?table= link reloaded) continues it rather than starting another.
    if (!visit || params.get('qr') === '1' || visit.table !== table) {
      visit = { id: randomId(), table, source, firstAt: Date.now(), lastAt: Date.now(), started: false };
    }
  }
  if (params.get('qr') === '1') {
    params.delete('qr');
    params.delete('card');
    const query = params.toString();
    try {
      history.replaceState(null, '', window.location.pathname + (query ? `?${query}` : '') + window.location.hash);
    } catch {}
  }
  const device = deviceId();
  if (!visit || !device) {
    window.ohanaTrackVisit = () => {};
    return;
  }

  function send(type, fields) {
    visit.lastAt = Date.now();
    saveVisit(visit);
    const payload = JSON.stringify({ visitId: visit.id, deviceId: device, table: visit.table, type, ...fields });
    if (navigator.sendBeacon && navigator.sendBeacon('/api/analytics/qr-visit-event', new Blob([payload], { type: 'application/json' }))) {
      return;
    }
    fetch('/api/analytics/qr-visit-event', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: payload,
      keepalive: true,
    }).catch(() => {});
  }

  if (!visit.started) {
    visit.started = true;
    send('start', { source: visit.source, page: window.location.pathname });
  }
  // Guests who scanned at a table don't need "Order Online": it's ChowNow
  // pickup and delivery (16 table guests tapped it, Dec 2026). Their header
  // and bottom-bar button points to today's deals instead.
  if (visit.table && ['table', 'happy-hour-card'].includes(visit.source)) {
    document.querySelectorAll('a.nav-order-btn, a.mobile-cta-order').forEach((link) => {
      link.href = '/specials';
      link.removeAttribute('target');
      link.removeAttribute('rel');
      link.textContent = link.classList.contains('mobile-cta-order') ? 'Deals' : "Today's Deals";
      link.dataset.atTable = '1';
    });
  }
  if (visit.table && ['table', 'happy-hour-card'].includes(visit.source)) {
    window.ohanaQrTable = visit.table;
    setupTableHelp(visit.table);
  }
  send('page', { page: window.location.pathname });
  if (!visit.firstAt) {
    visit.firstAt = Date.now();
    saveVisit(visit);
  }
  scheduleReviewPrompt();

  // A Google review nudge, once their food has likely come: 15 minutes into
  // a QR visit (it was 25, and most phones had left the menu by then: only 4
  // shown in two months, Dec 2026). A guest who comes back to the menu later
  // in the visit sees it right away, since the wait counts from the scan.
  // Once per visit, and not again on this phone for 30 days after it's
  // shown, or ever once they've tapped through to leave one.
  function scheduleReviewPrompt() {
    const REVIEW_AFTER_MS = 15 * 60 * 1000;
    const REVIEW_URL = 'https://search.google.com/local/writereview?placeid=ChIJXUznpU0VkFQRcc35QzkAM7w';
    try {
      if (localStorage.getItem('ohana_reviewed')) return;
      const lastAsked = Number(localStorage.getItem('ohana_review_asked_at') || 0);
      if (Date.now() - lastAsked < 30 * 24 * 60 * 60 * 1000) return;
    } catch {
      return;
    }
    if (visit.reviewAsked) return;
    const wait = Math.max(0, visit.firstAt + REVIEW_AFTER_MS - Date.now());
    setTimeout(async () => {
      if (document.visibilityState === 'hidden' || document.querySelector('.scan-feature-overlay, .yoshi-overlay, #item-modal-overlay:not([hidden])')) {
        // Try again shortly rather than cover a popup or a dish.
        setTimeout(scheduleReviewPrompt, 60 * 1000);
        return;
      }
      if (readVisit()?.reviewAsked) return;
      visit.reviewAsked = true;
      saveVisit(visit);
      try {
        localStorage.setItem('ohana_review_asked_at', String(Date.now()));
      } catch {}
      const yoshi = await window.ohanaLoadYoshi();
      const toast = document.createElement('div');
      toast.className = `review-prompt${yoshi ? ' review-prompt-yoshi' : ''}`;
      toast.setAttribute('role', 'status');
      toast.innerHTML = `
        ${yoshi ? yoshi.svg('yoshi-mini yoshi-cheer', '') : ''}
        <p><strong>Enjoying your meal, brah?</strong> A quick Google review helps our little ohana a lot. Mahalo!</p>
        <div class="review-prompt-actions">
          <a class="cta-button review-prompt-go" href="${REVIEW_URL}" target="_blank" rel="noopener">Leave a review</a>
          <button type="button" class="cta-button secondary review-prompt-close">Not now</button>
        </div>
      `;
      document.body.appendChild(toast);
      send('feature-shown', { page: window.location.pathname, itemName: 'Google review prompt' });
      toast.querySelector('.review-prompt-go').addEventListener('click', () => {
        try {
          localStorage.setItem('ohana_reviewed', '1');
        } catch {}
        send('feature-tap', { page: window.location.pathname, itemName: 'Google review prompt' });
        const payload = JSON.stringify({ action: 'review', page: window.location.pathname, source: 'qr-review-prompt' });
        if (navigator.sendBeacon) navigator.sendBeacon('/api/analytics/action', new Blob([payload], { type: 'application/json' }));
        toast.hidden = true;
      });
      toast.querySelector('.review-prompt-close').addEventListener('click', () => {
        toast.hidden = true;
      });
    }, wait);
  }

  // When the guest stops looking (closes the tab, switches apps, or moves to
  // another page), so the visit's length runs to then instead of stopping
  // at their last tap. Once per time the page is hidden.
  let leaveSent = false;
  const sendLeave = () => {
    if (leaveSent) return;
    leaveSent = true;
    send('leave', { page: window.location.pathname });
  };
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') sendLeave();
    else leaveSent = false;
  });
  window.addEventListener('pagehide', sendLeave);

  /// For menu-section.js: 'details', 'photo', 'search', 'add-to-order'.
  window.ohanaTrackVisit = (type, fields = {}) => send(type, { page: window.location.pathname, ...fields });
})();

// "Need something?" for guests at a table (from a table card's QR): water,
// the check, a server, napkins. Shown only while a staff phone is logged in
// and listening (GET /api/service-requests/available), so the button never
// promises help nobody hears. Requests already sent this visit are kept in
// sessionStorage and shown with their status until staff tap Done.
function setupTableHelp(table) {
  if (window.ohanaPreview || document.querySelector('.table-help-btn')) return;
  const KEY = 'ohana_table_help';
  const KINDS = [
    ['water', 'Water', '💧'],
    ['check', 'The check', '🧾'],
    ['server', 'A server', '🙋'],
    ['utensils', 'Napkins / utensils', '🥢'],
  ];
  const labelFor = (kind) => (KINDS.find((k) => k[0] === kind) || [kind, kind])[1];
  const readSent = () => {
    try {
      return JSON.parse(sessionStorage.getItem(KEY)) || [];
    } catch {
      return [];
    }
  };
  const writeSent = (list) => {
    try {
      sessionStorage.setItem(KEY, JSON.stringify(list.slice(-8)));
    } catch {}
  };

  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'table-help-btn';
  button.textContent = 'Need something?';
  button.hidden = true;
  document.body.appendChild(button);

  let modal = null;
  function ensureModal() {
    if (modal) return modal;
    modal = document.createElement('div');
    modal.className = 'item-modal-overlay';
    modal.hidden = true;
    modal.innerHTML = `
      <div class="item-modal table-help-modal" role="dialog" aria-label="Need something?">
        <button type="button" class="item-modal-close" aria-label="Close">&times;</button>
        <h3 class="item-modal-name">Need something at table ${escapeStaffText(table)}?</h3>
        <p class="hint">Tap one and we'll let the team know.</p>
        <div class="table-help-options">
          ${KINDS.map(([id, label, icon]) => `<button type="button" class="table-help-option" data-kind="${id}"><span aria-hidden="true">${icon}</span> ${label}</button>`).join('')}
        </div>
        <p class="table-help-status status" role="status"></p>
        <ul class="table-help-sent"></ul>
      </div>`;
    document.body.appendChild(modal);
    modal.addEventListener('click', (event) => {
      if (event.target === modal || event.target.closest('.item-modal-close')) modal.hidden = true;
    });
    modal.querySelectorAll('.table-help-option').forEach((option) => {
      option.addEventListener('click', () => ask(option.dataset.kind, option));
    });
    return modal;
  }

  function renderSent() {
    if (!modal) return;
    const open = readSent().filter((r) => r.status === 'open');
    modal.querySelector('.table-help-sent').innerHTML = open
      .map((r) => `<li><strong>${escapeStaffText(labelFor(r.kind))}</strong>: on the way</li>`)
      .join('');
    button.textContent = open.length ? 'Help is on the way' : 'Need something?';
  }

  async function ask(kind, option) {
    const statusEl = modal.querySelector('.table-help-status');
    statusEl.classList.remove('status-error', 'status-ok');
    statusEl.textContent = 'Sending...';
    option.disabled = true;
    try {
      const response = await fetch('/api/service-requests', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ table, kind }),
      });
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(data.reason || 'Please wave to a server.');
      const sent = readSent().filter((r) => r.id !== data.id);
      sent.push({ id: data.id, kind, status: 'open' });
      writeSent(sent);
      statusEl.textContent = "Sent! Someone will be right over.";
      statusEl.classList.add('status-ok');
      if (window.ohanaTrackVisit) window.ohanaTrackVisit('feature-tap', { itemName: `Table help: ${labelFor(kind)}` });
    } catch (error) {
      statusEl.textContent = error.message;
      statusEl.classList.add('status-error');
    } finally {
      option.disabled = false;
      renderSent();
    }
  }

  async function refreshSent() {
    const sent = readSent();
    const open = sent.filter((r) => r.status === 'open');
    if (!open.length) return;
    await Promise.all(
      open.map(async (r) => {
        try {
          const response = await fetch(`/api/service-requests/${encodeURIComponent(r.id)}`);
          if (response.ok) r.status = (await response.json()).status;
          else if (response.status === 404) r.status = 'gone';
        } catch {}
      })
    );
    writeSent(sent);
    renderSent();
  }

  async function checkAvailable() {
    try {
      const response = await fetch('/api/service-requests/available');
      const data = response.ok ? await response.json() : { available: false };
      button.hidden = !data.available;
      if (!data.available && modal) modal.hidden = true;
    } catch {
      // keep the current state
    }
  }

  button.addEventListener('click', () => {
    ensureModal().hidden = false;
    renderSent();
    refreshSent();
  });
  checkAvailable();
  refreshSent();
  setInterval(checkAvailable, 60000);
  setInterval(refreshSent, 15000);
}

// Opening hours, from the staff Hours page (GET /api/hours, which also works
// out "open now", the kitchen, and Happy Hour for this moment). Fills in the
// footer on every page, a status line on the phone's bottom bar, and any
// [data-hours] placeholder: "hero" / "today" on the home page, "week" on
// Contact and the FAQ, "happy-hour" wherever the Happy Hour times are shown.
// Also adds the hours to the home page's structured data for search engines.
// window.ohanaHours is shared, e.g. with the Happy Hour notes in menu-section.js.
window.ohanaHours = window.ohanaHours || fetch('/api/hours')
  .then((response) => (response.ok ? response.json() : null))
  .catch(() => null);

(async () => {
  const hours = await window.ohanaHours;
  if (!hours) return;
  const esc = (value) => String(value)
    .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const now = hours.now;
  const statusClass = now.open ? 'hours-open' : 'hours-closed';
  const weekLines = hours.week.map((line) => `<li><span>${esc(line.label)}</span> <span>${esc(line.hours)}</span></li>`).join('');
  const upcoming = hours.upcoming.length
    ? `<p class="hours-upcoming"><strong>Coming up:</strong> ${hours.upcoming.map((u) => `${esc(u.label)}: ${esc(u.hours)}`).join(' · ')}</p>`
    : '';

  // Footer, every page.
  const footerColumn = document.querySelector('.site-footer-inner > div');
  if (footerColumn) {
    const block = document.createElement('div');
    block.className = 'footer-hours';
    block.innerHTML = `
      <p class="footer-brand">${esc(hours.seasonLabel || 'Hours')}</p>
      <p class="hours-status ${statusClass}">${esc(now.label)}</p>
      <ul class="hours-week">${weekLines}</ul>
      ${hours.kitchenSummary ? `<p class="hours-note">${esc(hours.kitchenSummary)}</p>` : ''}
      ${hours.happyHourSummary ? `<p class="hours-note">Happy Hour ${esc(hours.happyHourSummary)}</p>` : ''}
      ${upcoming}
    `;
    footerColumn.after(block);
  }

  // Phone bottom bar: one line over Call / Order / Directions.
  const bar = document.querySelector('.mobile-cta-bar');
  if (bar && !bar.querySelector('.mobile-cta-status')) {
    const line = document.createElement('div');
    line.className = `mobile-cta-status ${statusClass}`;
    line.textContent = [now.label, now.happyHourLabel].filter(Boolean).join(' · ');
    bar.prepend(line);
    document.body.classList.add('has-mobile-cta-status');
  }

  // Home page banner and "Today at Ohana" strip.
  document.querySelectorAll('[data-hours="hero"]').forEach((el) => {
    el.innerHTML = [now.label, now.happyHourLabel].filter(Boolean).map(esc).join(' · ');
    el.classList.add(statusClass);
    el.hidden = false;
  });
  document.querySelectorAll('[data-hours="today"]').forEach((el) => {
    const facts = [
      `<li><strong>${esc(now.today)}</strong></li>`,
      ...(hours.todayDeals || []).map((deal) => `<li class="today-deal"><a href="/specials">${esc(deal.title)}</a>: <strong>${esc(deal.deal)}</strong></li>`),
      now.kitchenLabel ? `<li>${esc(now.kitchenLabel)}</li>` : '',
      `<li>${now.happyHourNow ? `<strong>${esc(now.happyHourLabel)}</strong> · ` : ''}<a href="/happy-hour">Happy Hour</a> ${esc(hours.happyHourSummary || '')}</li>`,
      hours.todaySpecials.length
        ? `<li><a href="/specials">Today's special${hours.todaySpecials.length === 1 ? '' : 's'}</a>: ${hours.todaySpecials.slice(0, 3).map(esc).join(', ')}</li>`
        : '',
    ];
    el.innerHTML = `<div class="today-strip-inner"><p class="today-strip-title ${statusClass}">${esc(now.label)}</p><ul>${facts.join('')}</ul></div>`;
    el.hidden = false;
    if (!now.open) addClosedYoshi(el.querySelector('.today-strip-inner'));
  });

  // When we're closed, Yoshi says so on the home page: "pau for tonight"
  // after closing, "not open yet" before opening, "pau today" on a day
  // we're closed, with when we open next.
  async function addClosedYoshi(container) {
    const yoshi = await window.ohanaLoadYoshi();
    if (!yoshi || !container) return;
    const hour = Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/Los_Angeles', hour: 'numeric', hourCycle: 'h23' }).format(new Date()));
    const line = /^Closed today/.test(now.today) ? "We're pau today, brah!"
      : hour >= 17 || hour < 5 ? "We're pau for tonight, brah!" : 'Not open yet, brah!';
    // "Closed · opens 4:30pm" / "Closed · opens 1pm tomorrow" → "We open at 4:30pm."
    const opens = now.label.replace(/^Closed\s*·\s*/, '').replace(/^opens\s+/, 'open at ');
    const note = document.createElement('div');
    note.className = 'closed-yoshi';
    note.innerHTML = `${yoshi.svg('yoshi-mini', '')}<p><strong>${esc(line)}</strong> ${opens ? `We ${esc(opens)}. ` : ''}<a href="/menu">Peek at the menu</a> or <a href="/specials">this week's deals</a> till then.</p>`;
    container.prepend(note);
  }

  // The full week (Contact, FAQ).
  document.querySelectorAll('[data-hours="week"]').forEach((el) => {
    el.innerHTML = `
      <p class="hours-status ${statusClass}">${esc(now.label)}</p>
      ${hours.seasonLabel ? `<p class="hours-season">${esc(hours.seasonLabel)}</p>` : ''}
      <ul class="hours-week">${weekLines}</ul>
      ${hours.kitchenSummary ? `<p class="hours-note">${esc(hours.kitchenSummary)}</p>` : ''}
      ${hours.happyHourSummary ? `<p class="hours-note">Happy Hour ${esc(hours.happyHourSummary)}</p>` : ''}
      ${upcoming}
      ${hours.holidayNote ? `<p class="hours-note">${esc(hours.holidayNote)}</p>` : ''}
    `;
  });

  // "Reserve a Table" links (site menu, home page) only while online
  // booking is switched on (Reservations → Settings).
  if (hours.reservationsEnabled) {
    document.querySelectorAll('[data-reservations]').forEach((el) => { el.hidden = false; });
  }

  // Happy Hour times, worked out against the opening hours.
  if (hours.happyHourSummary) {
    document.querySelectorAll('[data-hours="happy-hour"]').forEach((el) => {
      el.textContent = hours.happyHourSummary;
    });
  }

  // Search engines: add the hours to the home page's Restaurant data.
  if (hours.openingHoursSpecification.length) {
    document.querySelectorAll('script[type="application/ld+json"]').forEach((script) => {
      try {
        const data = JSON.parse(script.textContent);
        if (data['@type'] !== 'Restaurant') return;
        data.openingHoursSpecification = hours.openingHoursSpecification;
        // Tells Google we take reservations, and where (only while online
        // booking is on).
        data.acceptsReservations = hours.reservationsEnabled ? `${window.location.origin}/reservations` : 'False';
        script.textContent = JSON.stringify(data);
      } catch {}
    });
  }
})();
