// Guest booking on /reservations: party size → day → time (live from
// GET /api/reservations/availability, which works the times out from the
// Hours page and how full each half hour is) → name and phone →
// POST /api/reservations → confirmation with "Add to calendar" and the
// guest's own see-or-cancel link.

(async function () {
  const $ = (id) => document.getElementById(id);
  const esc = (v) => String(v ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const params = new URLSearchParams(window.location.search);

  let config;
  try {
    const response = await fetch('/api/reservations/config');
    config = response.ok ? await response.json() : null;
  } catch {
    config = null;
  }
  if (!config || !config.enabled) {
    $('reserve-off').hidden = false;
    return;
  }
  $('reserve-form').hidden = false;
  $('party-max').textContent = config.maxPartyOnline;

  const state = {
    party: Math.min(Number(params.get('party')) || 2, config.maxPartyOnline),
    date: params.get('date') || config.today,
    time: null,
  };

  // Party size chips.
  const partyChips = $('party-chips');
  partyChips.innerHTML = Array.from({ length: config.maxPartyOnline }, (_, i) => i + 1)
    .map((n) => `<button type="button" class="chip" role="radio" data-party="${n}">${n}</button>`)
    .join('') + '<button type="button" class="chip chip-more" data-party="more">More</button>';

  // Day chips: the next two weeks, plus a date picker for further out.
  const [ty, tm, td] = config.today.split('-').map(Number);
  const keyOf = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  const days = Array.from({ length: Math.min(14, config.maxDaysAhead + 1) }, (_, i) => new Date(ty, tm - 1, td + i));
  $('date-chips').innerHTML = days.map((d, i) => {
    const top = i === 0 ? 'Today' : i === 1 ? 'Tomorrow' : d.toLocaleDateString('en-US', { weekday: 'short' });
    const bottom = d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
    return `<button type="button" class="chip chip-date" role="radio" data-date="${keyOf(d)}"><strong>${top}</strong><span>${bottom}</span></button>`;
  }).join('');
  const dateInput = $('date-input');
  dateInput.min = config.today;
  dateInput.max = keyOf(new Date(ty, tm - 1, td + config.maxDaysAhead));

  function paintChips() {
    partyChips.querySelectorAll('[data-party]').forEach((chip) => {
      chip.setAttribute('aria-checked', String(chip.dataset.party === String(state.party)));
    });
    $('date-chips').querySelectorAll('[data-date]').forEach((chip) => {
      chip.setAttribute('aria-checked', String(chip.dataset.date === state.date));
    });
    dateInput.value = state.date;
  }

  let loadToken = 0;
  async function loadTimes() {
    state.time = null;
    $('reserve-step-who').hidden = true;
    const slotsEl = $('time-slots');
    const note = $('time-note');
    slotsEl.innerHTML = '<p class="hint">Checking times...</p>';
    note.textContent = '';
    const token = ++loadToken;
    try {
      const response = await fetch(`/api/reservations/availability?date=${encodeURIComponent(state.date)}&party=${state.party}`);
      const data = await response.json();
      if (token !== loadToken) return;
      if (!response.ok) throw new Error(data.reason || 'Could not load times.');
      if (!data.slots.length) {
        slotsEl.innerHTML = '';
        note.textContent = data.unavailableReason || 'No times that day.';
        return;
      }
      slotsEl.innerHTML = data.slots
        .map((s) => `<button type="button" class="time-slot" role="radio" data-time="${s.time}" ${s.available ? '' : 'disabled aria-disabled="true" title="Full"'}>${esc(s.label)}</button>`)
        .join('');
      note.textContent = data.unavailableReason || (data.slots.some((s) => !s.available) ? 'Greyed-out times are full.' : '');
    } catch (error) {
      if (token !== loadToken) return;
      slotsEl.innerHTML = '';
      note.textContent = error.message;
    }
  }

  partyChips.addEventListener('click', (event) => {
    const chip = event.target.closest('[data-party]');
    if (!chip) return;
    if (chip.dataset.party === 'more') {
      $('party-big-note').hidden = false;
      return;
    }
    $('party-big-note').hidden = true;
    state.party = Number(chip.dataset.party);
    paintChips();
    loadTimes();
  });
  $('date-chips').addEventListener('click', (event) => {
    const chip = event.target.closest('[data-date]');
    if (!chip) return;
    state.date = chip.dataset.date;
    paintChips();
    loadTimes();
  });
  dateInput.addEventListener('change', () => {
    if (!dateInput.value) return;
    state.date = dateInput.value;
    paintChips();
    loadTimes();
  });
  $('time-slots').addEventListener('click', (event) => {
    const slot = event.target.closest('[data-time]');
    if (!slot || slot.disabled) return;
    state.time = slot.dataset.time;
    $('time-slots').querySelectorAll('[data-time]').forEach((b) => b.setAttribute('aria-checked', String(b === slot)));
    const [y, m, d] = state.date.split('-').map(Number);
    const dayText = new Date(y, m - 1, d).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' });
    $('reserve-summary').innerHTML = `<strong>${state.party} ${state.party === 1 ? 'guest' : 'guests'}</strong> · ${esc(dayText)} at <strong>${esc(slot.textContent)}</strong>`;
    // Parties of 6+ get the large-party policy (FAQ #large-parties).
    $('reserve-large-party').hidden = state.party < 6;
    $('reserve-step-who').hidden = false;
    $('reserve-step-who').scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
    setTimeout(() => $('reserve-name').focus({ preventScroll: true }), 400);
  });

  $('reserve-form').addEventListener('submit', async (event) => {
    event.preventDefault();
    const status = $('reserve-status');
    const button = $('reserve-submit');
    if (!state.time) {
      status.textContent = 'Pick a time first.';
      return;
    }
    if (!$('reserve-name').value.trim() || $('reserve-phone').value.replace(/\D/g, '').length < 10) {
      status.className = 'status status-error';
      status.textContent = 'Please add your name and a 10-digit phone number.';
      return;
    }
    button.disabled = true;
    status.className = 'status';
    status.textContent = 'Booking...';
    try {
      const response = await fetch('/api/reservations', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: $('reserve-name').value,
          phone: $('reserve-phone').value,
          email: $('reserve-email').value || null,
          partySize: state.party,
          date: state.date,
          time: state.time,
          note: $('reserve-note').value || null,
          website: $('reserve-website').value,
        }),
      });
      const data = await response.json();
      if (!response.ok) {
        status.className = 'status status-error';
        status.textContent = data.reason || "Couldn't book that. Please try again or call us.";
        if (response.status === 409) loadTimes();
        button.disabled = false;
        return;
      }
      showDone(data);
    } catch {
      status.className = 'status status-error';
      status.textContent = "Couldn't reach us. Please try again or call (206) 956-9329.";
      button.disabled = false;
    }
  });

  function showDone(r) {
    $('reserve-form').hidden = true;
    const done = $('reserve-done');
    done.hidden = false;
    if (window.ohanaYoshi) $('reserve-done-yoshi').innerHTML = window.ohanaYoshi.svg('yoshi-mini yoshi-cheer', '');
    const requested = r.status === 'requested';
    $('reserve-done-title').textContent = requested ? 'Got it, brah! We\'ll confirm soon.' : "Shoots, you're booked!";
    $('reserve-done-when').textContent = `${r.partySize} ${r.partySize === 1 ? 'guest' : 'guests'} · ${r.whenLabel}`;
    $('reserve-done-code').innerHTML = requested
      ? `Request #<strong>${esc(r.code)}</strong>. We'll text or email you once it's confirmed.`
      : `Confirmation #<strong>${esc(r.code)}</strong> for ${esc(r.name.replace(/\.$/, ''))}.`;
    $('reserve-done-calendar').href = `/api/reservations/manage/${r.token}/calendar.ics`;
    $('reserve-done-manage').href = `/reservation/${r.token}`;
    // Counted on Analytics → Actions as "Booked a table online".
    try {
      const payload = JSON.stringify({ action: 'reservation', page: '/reservations' });
      if (navigator.sendBeacon) navigator.sendBeacon('/api/analytics/action', new Blob([payload], { type: 'application/json' }));
    } catch {}
    done.scrollIntoView({ block: 'start' });
  }

  paintChips();
  loadTimes();
})();
