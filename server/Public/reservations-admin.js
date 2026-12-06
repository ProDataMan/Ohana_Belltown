// Staff Reservations page (/reservations-admin.html): the day's book,
// bookings taken by phone, the next two weeks, and the settings (admins
// save them). APIs: /api/reservations/day, /upcoming, /staff,
// /:id/status, /settings, /availability?staff=1.

(async function () {
  const $ = (id) => document.getElementById(id);
  const esc = (v) => String(v ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const session = await window.ohanaSession;
  const isAdmin = session?.staff?.role === 'admin';

  const keyOf = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  const parseKey = (k) => {
    const [y, m, d] = k.split('-').map(Number);
    return new Date(y, m - 1, d);
  };
  const todayKey = () => keyOf(new Date());
  const timeLabel = (t) => {
    const [h, m] = t.split(':').map(Number);
    const hour = h % 12 === 0 ? 12 : h % 12;
    return `${hour}${m ? `:${String(m).padStart(2, '0')}` : ''}${h < 12 ? 'am' : 'pm'}`;
  };
  const dayLabel = (k) => parseKey(k).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' });
  const phoneLabel = (p) => (p.length === 10 ? `(${p.slice(0, 3)}) ${p.slice(3, 6)}-${p.slice(6)}` : p);
  const smsHref = (r) => {
    const when = `${dayLabel(r.date)} at ${timeLabel(r.time)}`;
    const body = `Hi ${r.name}, you're booked at Ohana Belltown for ${r.partySize} on ${when}. See or cancel: ${window.location.origin}/reservation/${r.token}`;
    return `sms:+1${r.phone}?body=${encodeURIComponent(body)}`;
  };
  const STATUS = {
    requested: ['To confirm', 'pill-warning'],
    confirmed: ['Confirmed', ''],
    seated: ['Seated', 'pill-approved'],
    cancelled: ['Cancelled', ''],
    noShow: ['No-show', 'pill-warning'],
  };

  let tables = [];
  fetch('/api/table-map').then((r) => (r.ok ? r.json() : [])).then((entries) => {
    tables = entries.map((e) => e.id).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  }).catch(() => {});

  let day = new URLSearchParams(window.location.search).get('date') || todayKey();

  async function loadDay() {
    $('res-date').value = day;
    $('res-day-title').textContent = day === todayKey() ? `Today · ${dayLabel(day)}` : dayLabel(day);
    const list = $('res-list');
    try {
      const response = await staffFetch(`/api/reservations/day?date=${day}`);
      if (!response.ok) throw new Error(`Couldn't load reservations (${response.status}).`);
      const rows = await response.json();
      const active = rows.filter((r) => ['requested', 'confirmed', 'seated'].includes(r.status));
      const count = (s) => rows.filter((r) => r.status === s).length;
      $('res-summary').innerHTML = [
        `<span class="pill">Parties: <strong>${active.length}</strong></span>`,
        `<span class="pill">Guests: <strong>${active.reduce((n, r) => n + r.partySize, 0)}</strong></span>`,
        count('requested') ? `<span class="pill pill-warning">To confirm: <strong>${count('requested')}</strong></span>` : '',
        `<span class="pill pill-approved">Seated: <strong>${count('seated')}</strong></span>`,
        count('noShow') ? `<span class="pill">No-shows: <strong>${count('noShow')}</strong></span>` : '',
        count('cancelled') ? `<span class="pill">Cancelled: <strong>${count('cancelled')}</strong></span>` : '',
      ].join(' ');
      if (!rows.length) {
        list.innerHTML = '<p class="hint">No reservations this day yet.</p>';
        return;
      }
      list.innerHTML = rows.map((r) => {
        const [label, pill] = STATUS[r.status] || [r.status, ''];
        const done = r.status === 'cancelled' || r.status === 'noShow';
        const actions = [];
        if (r.status === 'requested') actions.push('<button type="button" class="cta-button" data-act="confirmed">Confirm</button>');
        if (r.status === 'confirmed' || r.status === 'requested') {
          actions.push(`<span class="res-seat"><select class="res-table" aria-label="Table for ${esc(r.name)}"><option value="">Table…</option>${tables.map((t) => `<option>${esc(t)}</option>`).join('')}</select><button type="button" class="secondary" data-act="seated">Seated</button></span>`);
          actions.push(`<a class="cta-button secondary" href="${smsHref(r)}">Text them</a>`);
          actions.push('<button type="button" class="secondary" data-act="noShow">No-show</button>');
          actions.push('<button type="button" class="secondary" data-act="cancelled">Cancel</button>');
        }
        if (r.status === 'seated') actions.push('<button type="button" class="secondary" data-act="confirmed">Undo seated</button>');
        if (done) actions.push('<button type="button" class="secondary" data-act="confirmed">Put back on the book</button>');
        return `
          <article class="res-card${done ? ' is-done' : ''}${r.status === 'requested' ? ' is-request' : ''}" data-id="${r.id}">
            <div class="res-time">${timeLabel(r.time)}</div>
            <div class="res-main">
              <p class="res-name"><strong>${esc(r.name)}</strong> · party of ${r.partySize} <span class="pill ${pill}">${label}</span>${r.priorNoShows ? ` <span class="pill pill-warning" title="Earlier reservations from this phone number they didn't show up for">⚠ ${r.priorNoShows} past no-show${r.priorNoShows === 1 ? '' : 's'}</span>` : ''}</p>
              <p class="res-meta"><a href="tel:+1${r.phone}">${phoneLabel(r.phone)}</a>${r.email ? ` · ${esc(r.email)}` : ''} · ${r.source === 'online' ? 'booked online' : 'booked by staff'}${r.table ? ` · table ${esc(r.table)}` : ''} · #${esc(r.code)}</p>
              ${r.note ? `<p class="res-note">“${esc(r.note)}”</p>` : ''}
              <div class="res-actions">${actions.join('')}</div>
            </div>
          </article>`;
      }).join('');
    } catch (error) {
      list.innerHTML = `<p class="status status-error">${esc(error.message)}</p>`;
    }
  }

  $('res-list').addEventListener('click', async (event) => {
    const button = event.target.closest('[data-act]');
    if (!button) return;
    const card = button.closest('.res-card');
    const status = button.dataset.act;
    const table = card.querySelector('.res-table')?.value || null;
    if (status === 'cancelled' && !window.confirm('Cancel this reservation? If they gave an email, they get a cancellation email.')) return;
    button.disabled = true;
    const response = await staffFetch(`/api/reservations/${card.dataset.id}/status`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status, table: status === 'seated' ? table : null }),
    });
    if (!response.ok) {
      const body = await response.json().catch(() => ({}));
      window.alert(body.reason || `Couldn't update (${response.status}).`);
    }
    await Promise.all([loadDay(), loadUpcoming()]);
  });

  const go = (offset) => {
    const d = parseKey(day);
    d.setDate(d.getDate() + offset);
    day = keyOf(d);
    $('add-date').value = day;
    loadDay();
    loadAddTimes();
  };
  $('res-prev').addEventListener('click', () => go(-1));
  $('res-next').addEventListener('click', () => go(1));
  $('res-today').addEventListener('click', () => {
    day = todayKey();
    $('add-date').value = day;
    loadDay();
    loadAddTimes();
  });
  $('res-date').addEventListener('change', () => {
    if (!$('res-date').value) return;
    day = $('res-date').value;
    $('add-date').value = day;
    loadDay();
    loadAddTimes();
  });

  // Next two weeks.
  async function loadUpcoming() {
    const response = await staffFetch('/api/reservations/upcoming?days=14');
    if (!response.ok) return;
    const rows = await response.json();
    $('res-upcoming').innerHTML = `
      <div class="data-table"><table>
        <thead><tr><th>Day</th><th>Parties</th><th>Guests</th><th>To confirm</th></tr></thead>
        <tbody>${rows.map((d) => `<tr><td><a href="?date=${d.date}" data-day="${d.date}">${esc(d.dayLabel)}</a></td><td>${d.parties}</td><td>${d.covers}</td><td>${d.requests ? `<strong>${d.requests}</strong>` : 0}</td></tr>`).join('')}</tbody>
      </table></div>`;
  }
  $('res-upcoming').addEventListener('click', (event) => {
    const link = event.target.closest('[data-day]');
    if (!link) return;
    event.preventDefault();
    day = link.dataset.day;
    $('add-date').value = day;
    loadDay();
    loadAddTimes();
    window.scrollTo({ top: 0, behavior: 'smooth' });
  });

  // Take a booking: times from the Hours page, with how many are already
  // booked in each slot.
  async function loadAddTimes() {
    const select = $('add-time');
    const date = $('add-date').value || day;
    const party = Number($('add-party').value) || 2;
    const response = await staffFetch(`/api/reservations/availability?staff=1&date=${date}&party=${party}`);
    const data = response.ok ? await response.json() : { slots: [], unavailableReason: "Couldn't load times." };
    const settings = currentSettings;
    select.innerHTML = data.slots.length
      ? data.slots.map((s) => `<option value="${s.time}">${esc(s.label)} · ${s.booked}${settings ? `/${settings.coversPerSlot}` : ''} booked${s.available ? '' : ' (full)'}</option>`).join('')
      : `<option value="">${esc(data.unavailableReason || 'No times')}</option>`;
  }
  $('add-date').addEventListener('change', loadAddTimes);
  $('add-party').addEventListener('change', loadAddTimes);
  $('res-add').addEventListener('submit', async (event) => {
    event.preventDefault();
    const status = $('add-status');
    status.className = 'status';
    status.textContent = 'Booking...';
    const response = await staffFetch('/api/reservations/staff', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: $('add-name').value,
        phone: $('add-phone').value,
        email: $('add-email').value || null,
        partySize: Number($('add-party').value),
        date: $('add-date').value,
        time: $('add-time').value,
        note: $('add-note').value || null,
      }),
    });
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
      status.className = 'status status-error';
      status.textContent = body.reason || `Couldn't book (${response.status}).`;
      return;
    }
    status.className = 'status status-ok';
    status.textContent = `Booked: ${body.name}, ${body.partySize} at ${timeLabel(body.time)}, #${body.code}.`;
    ['add-name', 'add-phone', 'add-email', 'add-note'].forEach((id) => { $(id).value = ''; });
    day = body.date;
    await Promise.all([loadDay(), loadUpcoming(), loadAddTimes()]);
  });

  // Settings.
  let currentSettings = null;
  const NUMBER_FIELDS = ['maxPartyOnline', 'coversPerSlot', 'lastSeatingMinutes', 'maxDaysAhead', 'minNoticeMinutes'];
  function blockedRow(b = { date: '', note: '' }) {
    return `<div class="res-blocked-row"><input type="date" class="blocked-date" value="${esc(b.date)}" aria-label="Date" /><input type="text" class="blocked-note" maxlength="80" placeholder="Why (optional), e.g. private party" value="${esc(b.note || '')}" aria-label="Why" /><button type="button" class="secondary blocked-remove">Remove</button></div>`;
  }
  function paintSettings(s) {
    currentSettings = s;
    $('set-enabled').checked = s.enabled;
    $('set-autoConfirm').checked = s.autoConfirm;
    NUMBER_FIELDS.forEach((k) => { $(`set-${k}`).value = s[k]; });
    $('set-slotMinutes').value = String(s.slotMinutes);
    $('set-blocked').innerHTML = s.blockedDates.map(blockedRow).join('');
    const banner = $('res-off-banner');
    banner.hidden = s.enabled;
    banner.className = 'status status-error';
    banner.textContent = 'Online booking is OFF: guests see "call us" on /reservations. Staff can still take bookings below. Turn it on under Settings.';
  }
  async function loadSettings() {
    const response = await staffFetch('/api/reservations/settings');
    if (response.ok) paintSettings(await response.json());
    $('res-settings-who').textContent = isAdmin ? '' : 'Only an admin can change these.';
    $('res-settings').querySelectorAll('input, select, button').forEach((el) => { el.disabled = !isAdmin; });
  }
  $('set-add-blocked').addEventListener('click', () => $('set-blocked').insertAdjacentHTML('beforeend', blockedRow()));
  $('set-blocked').addEventListener('click', (event) => {
    if (event.target.closest('.blocked-remove')) event.target.closest('.res-blocked-row').remove();
  });
  $('res-settings').addEventListener('submit', async (event) => {
    event.preventDefault();
    const status = $('set-status');
    const body = {
      enabled: $('set-enabled').checked,
      autoConfirm: $('set-autoConfirm').checked,
      slotMinutes: Number($('set-slotMinutes').value),
      blockedDates: Array.from(document.querySelectorAll('.res-blocked-row'))
        .map((row) => ({ date: row.querySelector('.blocked-date').value, note: row.querySelector('.blocked-note').value || null }))
        .filter((b) => b.date),
    };
    NUMBER_FIELDS.forEach((k) => { body[k] = Number($(`set-${k}`).value); });
    status.className = 'status';
    status.textContent = 'Saving...';
    const response = await staffFetch('/api/reservations/settings', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
    const saved = await response.json().catch(() => ({}));
    if (!response.ok) {
      status.className = 'status status-error';
      status.textContent = saved.reason || `Couldn't save (${response.status}).`;
      return;
    }
    paintSettings(saved);
    status.className = 'status status-ok';
    status.textContent = saved.enabled ? 'Saved. Online booking is ON.' : 'Saved. Online booking is off.';
    loadAddTimes();
  });

  $('add-date').value = day;
  await loadSettings();
  await Promise.all([loadDay(), loadUpcoming(), loadAddTimes()]);
  setInterval(() => {
    if (document.visibilityState === 'visible' && !document.activeElement?.closest('form')) loadDay();
  }, 30000);
})();
