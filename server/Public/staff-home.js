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

  // "Needs you now": everything waiting on staff in one list, most urgent
  // first, each linking to where it gets handled.
  const can = (href) => groups.some((g) => g.pages.some((p) => p.href === href));
  async function refreshInbox() {
    const [waitlist, reservations, orders, feedback, bonus] = await Promise.all([
      can('/waitlist-admin.html') ? getJson('/api/waitlist') : null,
      can('/reservations-admin.html') ? getJson('/api/reservations/staff-summary') : null,
      can('/table-orders-admin.html') ? getJson('/api/table-orders/dashboard') : null,
      can('/analytics.html') ? getJson('/api/feedback/unacknowledged-count') : null,
      can('/loyalty-admin.html') ? getJson('/api/loyalty/bonus-requests') : null,
    ]);
    const items = [];
    const minutesSince = (iso) => Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
    if (Array.isArray(waitlist) && waitlist.length) {
      items.push({ urgent: true, href: '/waitlist-admin.html', text: `<strong>${waitlist.length} on the waitlist</strong>, longest waiting ${minutesSince(waitlist[0].createdAt)} min` });
    }
    if (orders) {
      const count = (orders.needsEntry || []).length + (orders.readyCount || 0);
      if (count) items.push({ urgent: true, href: '/table-orders-admin.html', text: `<strong>${count} table order${count === 1 ? '' : 's'}</strong> to handle` });
    }
    if (reservations) {
      const now = new Date();
      const soon = reservations.today.filter((r) => {
        if (r.status !== 'confirmed') return false;
        const [h, m] = r.time.split(':').map(Number);
        const at = new Date(now);
        at.setHours(h, m, 0, 0);
        const mins = (at - now) / 60000;
        return mins <= 30 && mins >= -20;
      });
      if (soon.length) items.push({ urgent: true, href: '/reservations-admin.html', text: `<strong>${soon.length} reservation${soon.length === 1 ? '' : 's'} arriving</strong> in the next 30 minutes: ${soon.map((r) => `${esc(r.name)} (${r.partySize})`).join(', ')}` });
      if (reservations.requests.length) items.push({ href: '/reservations-admin.html', text: `<strong>${reservations.requests.length} reservation request${reservations.requests.length === 1 ? '' : 's'}</strong> to confirm` });
    }
    if (Array.isArray(bonus)) {
      const pending = bonus.filter((b) => b.status === 'pending').length;
      if (pending) items.push({ href: '/loyalty-admin.html', text: `<strong>${pending} rewards photo/tag claim${pending === 1 ? '' : 's'}</strong> to approve` });
    }
    if (feedback && feedback.count) {
      items.push({ href: '/analytics.html?section=feedback', text: `<strong>${feedback.count} new feedback</strong> from guests` });
    }
    const list = document.getElementById('staff-inbox-list');
    list.innerHTML = items.length
      ? items.map((i) => `<li class="${i.urgent ? 'is-urgent' : ''}"><a href="${i.href}">${i.text} &rarr;</a></li>`).join('')
      : '<li class="staff-inbox-clear">All caught up, brah. 🤙</li>';
  }
  refreshInbox();
  setInterval(refreshInbox, 30000);

  // Admins: this week's report (WeeklyDigest).
  if (staff.role === 'admin') {
    const report = await getJson('/api/reports/weekly');
    if (report && report.text) {
      document.getElementById('staff-weekly-text').textContent = report.text;
      document.getElementById('staff-weekly').hidden = false;
    }
  }
})();
