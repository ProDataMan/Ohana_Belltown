// Staff home (/staff): every staff page this person can open, grouped by
// job (from OHANA_STAFF_GROUPS in nav.js), as big tap targets, with live
// counts on the ones that need attention (waitlist, table orders, new
// feedback), refreshed every 30 seconds.

(async function () {
  const esc = (v) => String(v ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const session = await window.ohanaSession;
  const staff = session && session.staff;
  if (!staff) {
    window.location.href = '/login?next=/staff';
    return;
  }
  const firstName = (staff.displayName || staff.username || '').split(' ')[0];
  document.getElementById('staff-home-title').textContent = firstName ? `Aloha, ${firstName}!` : 'Aloha!';
  if (window.ohanaYoshi) {
    document.getElementById('staff-home-yoshi').outerHTML = window.ohanaYoshi.svg('yoshi-mini yoshi-cheer', '');
  }

  const groups = window.ohanaStaffGroupsFor(staff.role);
  document.getElementById('staff-home-groups').innerHTML = groups.map((group) => `
    <section class="panel staff-group staff-group-${group.id}">
      <h2>${esc(group.label)} <span class="hint">${esc(group.blurb)}</span></h2>
      <div class="staff-tiles">
        ${group.pages.map((page) => `
          <a class="staff-tile" href="${page.href}">
            <span class="staff-tile-label">${esc(page.label)}</span>
            <span class="staff-tile-desc">${esc(page.desc || '')}</span>
            ${page.badge ? `<span class="staff-tile-badge" data-badge="${page.badge}" hidden></span>` : ''}
          </a>
        `).join('')}
      </div>
    </section>
  `).join('');

  const setBadge = (name, count, text) => {
    document.querySelectorAll(`[data-badge="${name}"]`).forEach((el) => {
      el.hidden = !count;
      el.textContent = text;
      el.closest('.staff-tile').classList.toggle('needs-attention', Boolean(count));
    });
  };
  const getJson = (url) => fetch(url).then((r) => (r.ok ? r.json() : null)).catch(() => null);

  async function refresh() {
    const [waitlist, orders, feedback, reservations] = await Promise.all([
      document.querySelector('[data-badge="waitlist"]') ? getJson('/api/waitlist') : null,
      document.querySelector('[data-badge="orders"]') ? getJson('/api/table-orders/dashboard') : null,
      document.querySelector('[data-badge="feedback"]') ? getJson('/api/feedback/unacknowledged-count') : null,
      document.querySelector('[data-badge="reservations"]') ? getJson('/api/reservations/staff-summary') : null,
    ]);
    if (reservations) {
      const tonight = reservations.today.length;
      const toConfirm = reservations.requests.length;
      setBadge('reservations', tonight + toConfirm, [tonight ? `${tonight} tonight` : '', toConfirm ? `${toConfirm} to confirm` : ''].filter(Boolean).join(' · '));
    }
    if (Array.isArray(waitlist)) setBadge('waitlist', waitlist.length, `${waitlist.length} waiting`);
    if (orders) {
      const count = (orders.needsEntry || []).length + (orders.readyCount || 0);
      setBadge('orders', count, `${count} to handle`);
    }
    if (feedback) setBadge('feedback', feedback.count, `${feedback.count} new feedback`);
  }
  refresh();
  setInterval(refresh, 30000);
})();
