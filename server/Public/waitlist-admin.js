function escapeHtmlWaitlist(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function smsHref(phone, body) {
  const digits = phone.replace(/\D/g, '');
  const withCountryCode = digits.length === 10 ? `+1${digits}` : `+${digits}`;
  return `sms:${withCountryCode}?body=${encodeURIComponent(body)}`;
}

function minutesWaiting(createdAt) {
  const minutes = Math.round((Date.now() - new Date(createdAt).getTime()) / 60000);
  if (minutes < 1) return 'just now';
  if (minutes === 1) return '1 min';
  return `${minutes} min`;
}

const waitlistListEl = document.getElementById('waitlist-list');

// Floor-map table ids for the "Seated at" picker — recording the table lets
// QR Insights report wait times and how soon a seated party scans the menu.
let seatingTableIds = [];
const seatingTablesLoaded = fetch('/api/table-map')
  .then((r) => (r.ok ? r.json() : []))
  .then((entries) => {
    seatingTableIds = entries.map((e) => e.id).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  })
  .catch(() => {});

async function loadWaitlist() {
  try {
    const response = await staffFetch('/api/waitlist');
    if (!response.ok) throw new Error(`Unable to load the waitlist (${response.status}).`);
    const entries = await response.json();
    await seatingTablesLoaded;
    if (!entries.length) {
      waitlistListEl.innerHTML = '<p class="hint">Nobody\'s on the waitlist right now.</p>';
      return;
    }
    waitlistListEl.innerHTML = `
      <div class="data-table">
        <table>
          <thead>
            <tr><th>Name</th><th>Phone</th><th>Party</th><th>Note</th><th>Waiting</th><th>Status</th><th></th></tr>
          </thead>
          <tbody>
            ${entries
              .map(
                (e) => `
              <tr data-id="${e.id}">
                <td>${escapeHtmlWaitlist(e.name)}</td>
                <td>${escapeHtmlWaitlist(e.phone)}</td>
                <td>${e.partySize}</td>
                <td>${escapeHtmlWaitlist(e.note || '')}</td>
                <td>${minutesWaiting(e.createdAt)}</td>
                <td><span class="pill ${e.status === 'notified' ? 'pill-approved' : ''}">${e.status}</span></td>
                <td>
                  <a class="cta-button secondary" style="padding: 0.35rem 0.7rem; font-size: 0.82rem;"
                     href="${smsHref(e.phone, `Hi ${e.name}, your table at Ohana Belltown is ready!`)}"
                     data-notify-id="${e.id}">Text they're ready</a>
                  <span class="waitlist-seat">
                    <select class="seat-table" aria-label="Table for ${escapeHtmlWaitlist(e.name)}">
                      <option value="">Table…</option>
                      ${seatingTableIds.map((id) => `<option value="${escapeHtmlWaitlist(id)}">${escapeHtmlWaitlist(id)}</option>`).join('')}
                    </select>
                    <button type="button" class="secondary seat-btn">Seated</button>
                  </span>
                  <button type="button" class="secondary remove-btn">Remove</button>
                </td>
              </tr>
            `
              )
              .join('')}
          </tbody>
        </table>
      </div>
    `;

    waitlistListEl.querySelectorAll('[data-notify-id]').forEach((link) => {
      link.addEventListener('click', () => {
        staffFetch(`/api/waitlist/${link.dataset.notifyId}/notify`, { method: 'POST' }).catch(() => {});
      });
    });
    waitlistListEl.querySelectorAll('.seat-btn').forEach((btn) => {
      btn.addEventListener('click', async (event) => {
        const row = event.target.closest('tr');
        const table = row.querySelector('.seat-table').value;
        if (!table) {
          row.querySelector('.seat-table').focus();
          return;
        }
        await staffFetch(`/api/waitlist/${row.dataset.id}/seat`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ table }),
        });
        await loadWaitlist();
        loadWaitlistHistory();
      });
    });
    waitlistListEl.querySelectorAll('.remove-btn').forEach((btn) => {
      btn.addEventListener('click', async (event) => {
        const id = event.target.closest('tr').dataset.id;
        await staffFetch(`/api/waitlist/${id}/remove`, { method: 'POST' });
        await loadWaitlist();
        loadWaitlistHistory();
      });
    });
  } catch (error) {
    waitlistListEl.innerHTML = `<p class="status status-error">${escapeHtmlWaitlist(error.message)}</p>`;
  }
}

/// What happened to a party: seated, texted (then not marked seated),
/// removed, still waiting, or nobody got to them before they aged off the
/// list (4 hours, WaitlistStore.staleAfterSeconds).
const WAITLIST_STALE_MS = 4 * 60 * 60 * 1000;
function waitlistOutcome(entry) {
  if (entry.status === 'seated') return 'seated';
  if (entry.status === 'removed') return 'removed';
  if (entry.status === 'left') return 'left';
  const aged = Date.now() - new Date(entry.createdAt).getTime() > WAITLIST_STALE_MS;
  if (entry.status === 'notified') return aged ? 'texted' : 'waiting';
  return aged ? 'missed' : 'waiting';
}
const OUTCOME_LABELS = {
  seated: 'Seated',
  texted: 'Texted',
  removed: 'Removed',
  left: 'Left the list',
  waiting: 'Still waiting',
  missed: 'Nobody got to them',
};

function dayKey(iso) {
  const d = new Date(iso);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

async function loadWaitlistHistory() {
  const days = document.getElementById('waitlist-history-days').value;
  const summaryEl = document.getElementById('waitlist-history-summary');
  const daysEl = document.getElementById('waitlist-history-days-table');
  const listEl = document.getElementById('waitlist-history-list');
  try {
    const response = await staffFetch(`/api/waitlist/history?days=${days}`);
    if (!response.ok) throw new Error(`Unable to load the history (${response.status}).`);
    const entries = await response.json();
    if (!entries.length) {
      summaryEl.innerHTML = '';
      daysEl.innerHTML = '<p class="hint">Nobody joined the waitlist in this range.</p>';
      listEl.innerHTML = '';
      return;
    }
    const counts = { seated: 0, texted: 0, removed: 0, left: 0, waiting: 0, missed: 0 };
    let guests = 0;
    const seatedWaits = [];
    const byDay = {};
    entries.forEach((e) => {
      const outcome = waitlistOutcome(e);
      counts[outcome] += 1;
      guests += e.partySize;
      if (e.seatedAt) seatedWaits.push((new Date(e.seatedAt) - new Date(e.createdAt)) / 60000);
      const key = dayKey(e.createdAt);
      const day = (byDay[key] = byDay[key] || { parties: 0, guests: 0, seated: 0, missed: 0 });
      day.parties += 1;
      day.guests += e.partySize;
      if (outcome === 'seated') day.seated += 1;
      if (outcome === 'missed') day.missed += 1;
    });
    const averageWait = seatedWaits.length ? Math.round(seatedWaits.reduce((a, b) => a + b, 0) / seatedWaits.length) : null;
    const pill = (label, value, extra = '') => `<span class="pill ${extra}">${escapeHtmlWaitlist(label)}: <strong>${value}</strong></span>`;
    summaryEl.innerHTML = [
      pill('Parties', entries.length),
      pill('Guests', guests),
      pill('Seated', counts.seated, 'pill-approved'),
      pill('Texted', counts.texted),
      pill('Removed', counts.removed),
      counts.left ? pill('Left on their own', counts.left) : '',
      counts.waiting ? pill('Still waiting', counts.waiting) : '',
      pill('Nobody got to them', counts.missed, counts.missed ? 'pill-warning' : ''),
      averageWait != null ? pill('Average wait to be seated', `${averageWait} min`) : '',
    ].join(' ');

    daysEl.innerHTML = `
      <div class="data-table"><table>
        <thead><tr><th>Day</th><th>Parties</th><th>Guests</th><th>Seated</th><th>Nobody got to them</th></tr></thead>
        <tbody>${Object.entries(byDay)
          .sort((a, b) => b[0].localeCompare(a[0]))
          .map(([key, d]) => {
            const [y, m, dd] = key.split('-').map(Number);
            const label = new Date(y, m - 1, dd).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
            return `<tr><td>${label}</td><td>${d.parties}</td><td>${d.guests}</td><td>${d.seated}</td><td>${d.missed ? `<strong>${d.missed}</strong>` : 0}</td></tr>`;
          })
          .join('')}</tbody>
      </table></div>
    `;

    listEl.innerHTML = `
      <div class="data-table"><table>
        <thead><tr><th>Joined</th><th>Name</th><th>Phone</th><th>Party</th><th>Note</th><th>What happened</th></tr></thead>
        <tbody>${entries
          .map((e) => {
            const outcome = waitlistOutcome(e);
            const joined = new Date(e.createdAt).toLocaleString(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
            const seatedNote = e.seatedAt ? ` at table ${escapeHtmlWaitlist(e.seatedTable || '')} after ${Math.round((new Date(e.seatedAt) - new Date(e.createdAt)) / 60000)} min` : '';
            const pillClass = outcome === 'seated' ? 'pill-approved' : outcome === 'missed' ? 'pill-warning' : '';
            return `<tr><td>${joined}</td><td>${escapeHtmlWaitlist(e.name)}</td><td>${escapeHtmlWaitlist(e.phone)}</td><td>${e.partySize}</td><td>${escapeHtmlWaitlist(e.note || '')}</td><td><span class="pill ${pillClass}">${OUTCOME_LABELS[outcome]}</span>${seatedNote}</td></tr>`;
          })
          .join('')}</tbody>
      </table></div>
    `;
  } catch (error) {
    daysEl.innerHTML = `<p class="status status-error">${escapeHtmlWaitlist(error.message)}</p>`;
  }
}

document.getElementById('waitlist-history-days').addEventListener('change', loadWaitlistHistory);
loadWaitlistHistory();

document.getElementById('reload-waitlist-btn').addEventListener('click', () => {
  loadWaitlist();
  loadWaitlistHistory();
});

loadWaitlist();
setInterval(() => {
  loadWaitlist();
  loadWaitlistHistory();
}, 30000);
