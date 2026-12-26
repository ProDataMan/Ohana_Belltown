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
  const pages = groups.flatMap(g => g.pages);
  const can = href => pages.some(p => p.href === href);
  const reportPages = groups.find(g => g.id === 'reports')?.pages || [];
  const primary = ['/daily-reports.html','/analytics.html','/qr-insights.html','/pos-orders.html'];
  const tile = p => `<a class="staff-tile" href="${p.href}"><span class="staff-tile-label">${esc(p.label)}</span><span class="staff-tile-desc">${esc(p.desc || '')}</span></a>`;
  document.getElementById('dashboard-report-links').innerHTML = primary.map(h => reportPages.find(p => p.href === h)).filter(Boolean).map(tile).join('');
  document.getElementById('dashboard-reports').hidden = !reportPages.length;
  document.getElementById('staff-home-groups').innerHTML = groups.map(g => `<details class="dashboard-tool-group"><summary>${esc(g.label)}</summary><div class="staff-tiles">${g.pages.map(tile).join('')}</div></details>`).join('');
  const getJson = url => fetch(url).then(r => r.ok ? r.json() : null).catch(() => null);
  const metric = (href, label, value, detail) => can(href) ? `<a class="dashboard-metric" href="${href}"><span>${esc(label)}</span><strong>${esc(value ?? '—')}</strong><small>${esc(detail)}</small></a>` : '';
  let refreshing = false;
  // "Needs you now": everything waiting on staff in one list, most urgent
  // first, each linking to where it gets handled.
  async function refreshInbox() {
    if (refreshing) return;
    refreshing = true;
    try {
    const [waitlist, reservations, orders, feedback, bonus, hours] = await Promise.all([
      can('/waitlist-admin.html') ? getJson('/api/waitlist') : null,
      can('/reservations-admin.html') ? getJson('/api/reservations/staff-summary') : null,
      can('/table-orders-admin.html') ? getJson('/api/table-orders/dashboard') : null,
      can('/analytics.html') ? getJson('/api/feedback/unacknowledged-count') : null,
      can('/loyalty-admin.html') ? getJson('/api/loyalty/bonus-requests') : null,
      getJson('/api/hours'),
    ]);
    const unavailable = [ [can('/waitlist-admin.html'),waitlist], [can('/reservations-admin.html'),reservations], [can('/table-orders-admin.html'),orders], [can('/analytics.html'),feedback], [can('/loyalty-admin.html'),bonus] ].some(([allowed,data]) => allowed && data == null);
    document.getElementById('dashboard-hours').textContent = hours?.now ? [hours.now.label,hours.now.kitchenLabel,hours.now.happyHourLabel].filter(Boolean).join(' · ') : 'Restaurant hours unavailable';
    document.getElementById('dashboard-metrics').innerHTML = [metric('/waitlist-admin.html','Waiting',Array.isArray(waitlist)?waitlist.length:null,'Parties'),metric('/reservations-admin.html','Reservations',reservations?.today?.length,'Today'),metric('/table-orders-admin.html','Orders to handle',orders ? (orders.needsEntry || []).length + (orders.readyCount || 0):null,'Table service'),metric('/analytics.html','Guest feedback',feedback?.count,'New')].join('');
    document.getElementById('dashboard-updated').textContent = (unavailable ? 'Some data unavailable · ' : 'Checked · ') + new Date().toLocaleTimeString([], {hour:'numeric',minute:'2-digit'});
    const items = [];
    const minutesSince = (iso) => Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
    if (Array.isArray(waitlist) && waitlist.length) {
      items.push({ urgent: true, href: '/waitlist-admin.html', text: `<strong>${waitlist.length} on the waitlist</strong>, longest waiting ${Math.max(...waitlist.map(w=>minutesSince(w.createdAt)).filter(Number.isFinite),0)} min` });
    }
    if (orders) {
      const count = (orders.needsEntry || []).length + (orders.readyCount || 0);
      if (count) items.push({ urgent: true, href: '/table-orders-admin.html', text: `<strong>${count} table order${count === 1 ? '' : 's'}</strong> to handle` });
    }
    if (reservations) {
      const now = new Date();
      const pacific = new Intl.DateTimeFormat('en-US', {timeZone:'America/Los_Angeles',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(now);
      const currentMinutes = Number(pacific.find(p=>p.type==='hour').value)*60 + Number(pacific.find(p=>p.type==='minute').value);
      const soon = reservations.today.filter((r) => {
        if (r.status !== 'confirmed') return false;
        const [h, m] = r.time.split(':').map(Number);
        const mins = h * 60 + m - currentMinutes;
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
      : unavailable ? '<li>Some sources are unavailable. Refresh to check again.</li>' : '<li class="staff-inbox-clear">All caught up, brah. 🤙</li>';
    } catch {
      document.getElementById('dashboard-updated').textContent = 'Refresh failed; displayed information may be stale.';
      document.getElementById('staff-inbox-list').textContent = 'Unable to verify outstanding tasks. Try refreshing.';
    } finally { refreshing = false; }
  }
  document.getElementById('dashboard-refresh').addEventListener('click', refreshInbox);
  refreshInbox();
  setInterval(refreshInbox, 30000);

  // Management reporting is deliberately slower than live service polling.
  if (staff.role === 'admin') {
    const panel = document.getElementById('daily-briefing');
    const period = document.getElementById('briefing-period');
    panel.hidden = false;
    let busy = false;
    async function refreshBriefing() {
      if (busy) return;
      busy = true;
      try {
        const report = await getJson('/api/reports/daily');
        if (!report) { period.textContent = 'Report unavailable; any displayed figures may be stale.'; return; }
        period.textContent = report.period + ' · Updated ' + new Date(report.generatedAt).toLocaleString([], {timeZone:'America/Los_Angeles'});
        document.getElementById('briefing-observations').innerHTML = report.observations.map(t => '<li>'+esc(t)+'</li>').join('');
        document.getElementById('briefing-metrics').innerHTML = report.metrics.map(m => metric(m.href,m.label,m.value,m.detail)).join('');
      } catch { period.textContent = 'Report refresh failed.'; }
      finally { busy = false; }
    }
    document.getElementById('briefing-refresh').addEventListener('click',refreshBriefing);
    refreshBriefing();
    setInterval(refreshBriefing,300000);
  }

  // Admins: this week's report (WeeklyDigest).
  if (staff.role === 'admin') {
    const report = await getJson('/api/reports/weekly');
    if (report && report.text) {
      document.getElementById('staff-weekly-text').textContent = report.text;
      document.getElementById('staff-weekly').hidden = false;
    }
  }
})();
