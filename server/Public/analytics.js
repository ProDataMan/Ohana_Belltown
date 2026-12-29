// Every section below Overview starts collapsed to a headline-only card in a
// grid (see .analytics-sections-grid) — clicking one, or a notification link
// like /analytics.html?section=feedback, expands just that section into a
// single full-width detail view instead. This is what makes deep links land
// exactly on the right section: only the active section's heavy content
// (charts/tables) ever renders, so there's nothing above it that can grow
// after the page loads and push it out of view.
function initAnalyticsLayout() {
  const container = document.getElementById('analytics-sections');
  const backLink = document.getElementById('analytics-back-link');
  const sections = Array.from(document.querySelectorAll('.analytics-section'));
  const activeKey = new URLSearchParams(window.location.search).get('section');
  const matched = activeKey && sections.some((s) => s.dataset.section === activeKey);

  sections.forEach((s) => {
    const isActive = matched && s.dataset.section === activeKey;
    s.hidden = matched && !isActive;
    s.classList.toggle('expanded', isActive);
  });
  container.classList.toggle('analytics-sections-grid', !matched);
  container.classList.toggle('analytics-sections-detail', matched);
  backLink.hidden = !matched;
}

function escapeHtmlAnalytics(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function renderHbarTable(el, rows, { labelHeader, valueHeader, formatValue = (v) => v }) {
  if (!rows.length) {
    el.innerHTML = '<p class="hint">No data yet.</p>';
    return;
  }
  const maxValue = Math.max(...rows.map((r) => r.value));
  el.innerHTML = `
    <div class="data-table">
      <table>
        <thead><tr><th>${labelHeader}</th><th>${valueHeader}</th><th></th></tr></thead>
        <tbody>
          ${rows
            .map(
              (r) => `
            <tr>
              <td>${escapeHtmlAnalytics(r.label)}</td>
              <td>${formatValue(r.value)}</td>
              <td style="width: 40%;">
                <div class="analytics-hbar" style="width: ${Math.max(4, Math.round((r.value / maxValue) * 100))}%"></div>
              </td>
            </tr>
          `
            )
            .join('')}
        </tbody>
      </table>
    </div>
  `;
}

function renderTableEngagementTable(el, rows) {
  if (!rows.length) {
    el.innerHTML = '<p class="hint">No data yet.</p>';
    return;
  }
  el.innerHTML = `
    <div class="data-table">
      <table>
        <thead><tr><th>Table</th><th>Scans</th><th>Item views</th><th>Engagement rate</th></tr></thead>
        <tbody>
          ${rows
            .map(
              (r) => `
            <tr>
              <td>${escapeHtmlAnalytics(r.table)}</td>
              <td>${r.scans}</td>
              <td>${r.itemViews}</td>
              <td>${r.scans ? `${Math.round(r.engagementRate * 100)}%` : '—'}</td>
            </tr>
          `
            )
            .join('')}
        </tbody>
      </table>
    </div>
  `;
}

/// One hbar table per section (menu/sushi/drinks/happy_hour), each row a
/// scroll threshold with the count of page views that reached it.
function renderScrollDepthTable(el, rows) {
  if (!rows.length) {
    el.innerHTML = '<p class="hint">No data yet.</p>';
    return;
  }
  const bySection = new Map();
  rows.forEach((r) => {
    if (!bySection.has(r.section)) bySection.set(r.section, []);
    bySection.get(r.section).push(r);
  });
  el.innerHTML = Array.from(bySection.entries())
    .map(([section, buckets]) => {
      const maxCount = Math.max(...buckets.map((b) => b.count));
      return `
        <h3 style="margin: 1rem 0 0.4rem;">${escapeHtmlAnalytics(section)}</h3>
        <div class="data-table">
          <table>
            <thead><tr><th>Reached</th><th>Page views</th><th></th></tr></thead>
            <tbody>
              ${buckets
                .map(
                  (b) => `
                <tr>
                  <td>${b.bucket}%</td>
                  <td>${b.count}</td>
                  <td style="width: 40%;">
                    <div class="analytics-hbar" style="width: ${Math.max(4, Math.round((b.count / maxCount) * 100))}%"></div>
                  </td>
                </tr>
              `
                )
                .join('')}
            </tbody>
          </table>
        </div>
      `;
    })
    .join('');
}

const ACTION_LABELS = {
  'order-online': 'Order Online',
  call: 'Call',
  directions: 'Directions',
  email: 'Email',
  share: 'Shared a link',
  'add-to-calendar': 'Added to calendar',
  reservation: 'Booked a table online',
  review: 'Opened Google review',
};

function actionLabel(action) {
  if (ACTION_LABELS[action]) return ACTION_LABELS[action];
  return action.startsWith('social:') ? `Social: ${action.slice(7)}` : action;
}

/// Rows = keys (sources or pages), columns = the main actions, plus "per
/// 100 visits" for Order Online when the rows are sources.
function renderActionMatrix(el, counts, { keyHeader, visitsByKey }) {
  const keys = [...new Set(counts.map((c) => c.key))];
  if (!keys.length) {
    el.innerHTML = '<p class="hint">No data yet.</p>';
    return;
  }
  const columns = ['order-online', 'call', 'directions'];
  const value = (key, action) => counts.filter((c) => c.key === key && c.action === action).reduce((s, c) => s + c.count, 0);
  const other = (key) => counts.filter((c) => c.key === key && !columns.includes(c.action)).reduce((s, c) => s + c.count, 0);
  keys.sort((a, b) => value(b, 'order-online') - value(a, 'order-online') || counts.filter((c) => c.key === b).length - counts.filter((c) => c.key === a).length);
  const perVisit = visitsByKey
    ? (key) => {
        const visits = visitsByKey[key] || 0;
        return visits ? `${((value(key, 'order-online') / visits) * 100).toFixed(1)}` : '—';
      }
    : null;
  el.innerHTML = `
    <div class="data-table">
      <table>
        <thead><tr><th>${keyHeader}</th>${columns.map((c) => `<th>${actionLabel(c)}</th>`).join('')}<th>Other</th>${perVisit ? '<th>Orders per 100 visits</th>' : ''}</tr></thead>
        <tbody>
          ${keys
            .map(
              (key) => `<tr><td>${escapeHtmlAnalytics(key)}</td>${columns.map((c) => `<td>${value(key, c) || ''}</td>`).join('')}<td>${other(key) || ''}</td>${perVisit ? `<td>${perVisit(key)}</td>` : ''}</tr>`
            )
            .join('')}
        </tbody>
      </table>
    </div>
  `;
}

/// "Social & Sharing": shares, calendar adds, review taps and visits from
/// social networks and shared links, per week (Monday start), from the
/// per-day counts in the summary.
const SOCIAL_SOURCES = {
  share: (src) => src === 'share',
  social: (src) => /^(instagram|facebook|tiktok|x|threads)/.test(src),
  google: (src) => src === 'google-business' || src === 'google-maps',
};

function weekStart(dateStr) {
  const [y, m, d] = dateStr.split('-').map(Number);
  const date = new Date(y, m - 1, d);
  date.setDate(date.getDate() - ((date.getDay() + 6) % 7));
  return date;
}

function socialRowsByWeek(days) {
  const weeks = new Map();
  for (const day of days || []) {
    const start = weekStart(day.date);
    const key = start.toISOString().slice(0, 10);
    if (!weeks.has(key)) weeks.set(key, { start, share: 0, calendar: 0, review: 0, fromShare: 0, fromSocial: 0, fromGoogle: 0 });
    const row = weeks.get(key);
    for (const [key2, count] of Object.entries(day.actionPageCounts || {})) {
      const action = key2.split('|')[0];
      if (action === 'share') row.share += count;
      else if (action === 'add-to-calendar') row.calendar += count;
      else if (action === 'review' || action === 'social:google-reviews') row.review += count;
    }
    for (const [src, count] of Object.entries(day.sourceCounts || {})) {
      if (SOCIAL_SOURCES.share(src)) row.fromShare += count;
      else if (SOCIAL_SOURCES.social(src)) row.fromSocial += count;
      else if (SOCIAL_SOURCES.google(src)) row.fromGoogle += count;
    }
  }
  return [...weeks.values()].sort((a, b) => b.start - a.start);
}

function renderSocial(summary) {
  const rows = socialRowsByWeek(summary.days);
  const total = (k) => rows.reduce((s, r) => s + r[k], 0);
  renderSummaryPills(document.getElementById('social-summary'), rows.length
    ? [
        { label: `Shares: ${total('share')}`, cls: total('share') ? 'pill-approved' : '' },
        { label: `Review taps: ${total('review')}` },
        { label: `Calendar adds: ${total('calendar')}` },
        { label: `Visits from social: ${total('fromSocial')}` },
        { label: `Visits from shared links: ${total('fromShare')}` },
      ]
    : [{ label: 'No data yet.' }]);
  const el = document.getElementById('social-weekly');
  if (!rows.length) {
    el.innerHTML = '<p class="hint">No data yet.</p>';
    return;
  }
  const fmt = (d) => d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
  el.innerHTML = `
    <div class="data-table">
      <table>
        <thead><tr><th>Week of</th><th>Shares</th><th>Calendar adds</th><th>Review taps</th><th>Visits from shared links</th><th>Visits from Instagram/Facebook/TikTok</th><th>Visits from Google Business</th></tr></thead>
        <tbody>
          ${rows.map((r) => `<tr><td>${fmt(r.start)}</td><td>${r.share || ''}</td><td>${r.calendar || ''}</td><td>${r.review || ''}</td><td>${r.fromShare || ''}</td><td>${r.fromSocial || ''}</td><td>${r.fromGoogle || ''}</td></tr>`).join('')}
        </tbody>
      </table>
    </div>
  `;
}

function renderTrafficAndActions(summary) {
  const totalActions = summary.actions.reduce((s, a) => s + a.count, 0);
  renderSummaryPills(
    document.getElementById('actions-summary'),
    totalActions
      ? summary.actions.slice(0, 5).map((a, i) => ({ label: `${actionLabel(a.label)}: ${a.count}`, cls: i === 0 ? 'pill-approved' : '' }))
      : [{ label: 'No data yet.' }]
  );
  const visitsBySource = Object.fromEntries(summary.sources.map((s) => [s.label, s.count]));
  renderActionMatrix(document.getElementById('actions-by-source'), summary.actionsBySource, { keyHeader: 'Source', visitsByKey: visitsBySource });
  renderActionMatrix(document.getElementById('actions-by-page'), summary.actionsByPage, { keyHeader: 'Page' });

  renderSummaryPills(
    document.getElementById('traffic-sources-summary'),
    summary.visits
      ? summary.sources.slice(0, 4).map((s, i) => ({ label: `${Math.round((s.count / summary.visits) * 100)}% ${s.label}`, cls: i === 0 ? 'pill-approved' : '' }))
      : [{ label: 'No data yet.' }]
  );
  renderHbarTable(
    document.getElementById('traffic-sources'),
    summary.sources.map((s) => ({ label: s.label, value: s.count })),
    { labelHeader: 'Source', valueHeader: 'Visits' }
  );
  renderHbarTable(
    document.getElementById('landing-pages'),
    summary.landingPages.map((s) => ({ label: s.label, value: s.count })),
    { labelHeader: 'Landing page', valueHeader: 'Visits' }
  );
  renderLanguages(summary);
  renderHbarTable(
    document.getElementById('campaigns'),
    summary.campaigns.map((s) => ({ label: s.label, value: s.count })),
    { labelHeader: 'Campaign', valueHeader: 'Visits' }
  );
}

function languageName(tag) {
  if (!tag || tag === 'unknown') return 'Not shared';
  try {
    const name = new Intl.DisplayNames(['en'], { type: 'language' }).of(tag);
    return name && name !== tag ? `${name} (${tag})` : tag;
  } catch {
    return tag;
  }
}

/// Visits by device language: all visits and visits from a QR card, with
/// each one's share, plus a combined total by base language ("es" for es-MX
/// and es-US) in the summary pills.
function renderLanguages(summary) {
  const all = summary.languages || [];
  const qr = summary.qrLanguages || [];
  const totalAll = all.reduce((sum, r) => sum + r.count, 0);
  const totalQr = qr.reduce((sum, r) => sum + r.count, 0);
  const base = {};
  all.forEach((r) => {
    const key = r.label === 'unknown' ? 'unknown' : r.label.split('-')[0];
    base[key] = (base[key] || 0) + r.count;
  });
  const nonEnglish = Object.entries(base).filter(([k]) => k !== 'en' && k !== 'unknown').sort((a, b) => b[1] - a[1]);
  renderSummaryPills(
    document.getElementById('languages-summary'),
    totalAll
      ? [
          { label: `${Math.round(((base.en || 0) / totalAll) * 100)}% English`, cls: 'pill-approved' },
          ...nonEnglish.slice(0, 4).map(([k, n]) => ({ label: `${Math.round((n / totalAll) * 100)}% ${languageName(k).replace(/ \(.*\)$/, '')}` })),
        ]
      : [{ label: 'No data yet.' }]
  );
  const el = document.getElementById('languages');
  if (!el) return;
  const qrBy = Object.fromEntries(qr.map((r) => [r.label, r.count]));
  const pct = (n, total) => (total ? `${Math.round((n / total) * 100)}%` : '');
  el.innerHTML = all.length
    ? `<div class="data-table"><table>
        <thead><tr><th>Language</th><th>All visits</th><th>Share</th><th>At the tables</th><th>Share</th></tr></thead>
        <tbody>${all
          .map((r) => `<tr><td>${escapeHtmlAnalytics(languageName(r.label))}</td><td>${r.count}</td><td>${pct(r.count, totalAll)}</td><td>${qrBy[r.label] || ''}</td><td>${qrBy[r.label] ? pct(qrBy[r.label], totalQr) : ''}</td></tr>`)
          .join('')}</tbody>
      </table></div>`
    : '<p class="hint">No visits counted yet.</p>';
}

function renderSummaryPills(el, pills) {
  if (!el) return;
  el.innerHTML = pills.map((p) => `<span class="pill ${p.cls || ''}">${escapeHtmlAnalytics(p.label)}</span>`).join('');
}

async function loadAnalytics() {
  const overviewEl = document.getElementById('overview');
  const chartEl = document.getElementById('daily-chart');
  const topPagesEl = document.getElementById('top-pages');
  const deviceEl = document.getElementById('device-breakdown');
  const osEl = document.getElementById('os-breakdown');
  const browserEl = document.getElementById('browser-breakdown');
  const deviceModelEl = document.getElementById('device-model-breakdown');
  const topItemsEl = document.getElementById('top-items');
  const qrScansEl = document.getElementById('qr-scans');
  const dwellEl = document.getElementById('page-dwell');
  const neverScannedEl = document.getElementById('never-scanned-tables');
  const scanTimingEl = document.getElementById('scan-timing');
  const searchQueriesEl = document.getElementById('search-queries');
  const scrollDepthEl = document.getElementById('scroll-depth');
  const days = document.getElementById('range-select').value;

  overviewEl.textContent = 'Loading...';
  try {
    const response = await staffFetch(`/api/analytics/summary?days=${days}`);
    if (!response.ok) throw new Error(`Unable to load analytics (${response.status}).`);
    const summary = await response.json();

    const dayCount = summary.days.length || 1;
    const avgPerDay = Math.round(summary.totalViews / dayCount);
    const totalDeviceViews = summary.deviceBreakdown.reduce((sum, d) => sum + d.count, 0);
    const mobilePct = totalDeviceViews
      ? Math.round(((summary.deviceBreakdown.find((d) => d.device === 'mobile')?.count || 0) / totalDeviceViews) * 100)
      : null;
    overviewEl.innerHTML = `
      <div class="loyalty-card-summary">
        <span class="pill pill-approved">${summary.totalViews} total views</span>
        <span class="pill">${avgPerDay}/day average</span>
        ${summary.visits ? `<span class="pill">${summary.visits} visits</span>` : ''}
        ${summary.uniqueVisitors ? `<span class="pill">${summary.uniqueVisitors} daily unique visitors (summed)</span>` : ''}
        ${mobilePct !== null ? `<span class="pill">${mobilePct}% mobile</span>` : ''}
        ${summary.botViews ? `<span class="pill">${summary.botViews} bot/crawler views excluded</span>` : ''}
      </div>
    `;
    renderTrafficAndActions(summary);
    renderSocial(summary);

    const maxCount = Math.max(1, ...summary.days.map((d) => Object.values(d.counts).reduce((a, b) => a + b, 0)));
    const peakDay = summary.days.reduce((best, d) => {
      const total = Object.values(d.counts).reduce((a, b) => a + b, 0);
      return !best || total > best.total ? { date: d.date, total } : best;
    }, null);
    renderSummaryPills(document.getElementById('daily-chart-summary'), [
      { label: `${summary.days.length} days shown` },
      ...(peakDay ? [{ label: `Peak: ${peakDay.date.slice(5)} (${peakDay.total} views)`, cls: 'pill-approved' }] : []),
    ]);

    renderSummaryPills(document.getElementById('top-pages-summary'), [
      { label: `${summary.topPages.length} pages tracked` },
      ...(summary.topPages[0] ? [{ label: `Most viewed: ${summary.topPages[0].path} (${summary.topPages[0].count})`, cls: 'pill-approved' }] : []),
    ]);

    renderSummaryPills(
      document.getElementById('device-breakdown-summary'),
      totalDeviceViews
        ? summary.deviceBreakdown
            .slice(0, 4)
            .map((d) => ({ label: `${Math.round((d.count / totalDeviceViews) * 100)}% ${d.device}` }))
        : [{ label: 'No data yet.' }]
    );

    const totalOSViews = summary.osBreakdown.reduce((sum, o) => sum + o.count, 0);
    renderSummaryPills(
      document.getElementById('os-breakdown-summary'),
      totalOSViews
        ? summary.osBreakdown.slice(0, 4).map((o) => ({ label: `${Math.round((o.count / totalOSViews) * 100)}% ${o.os}` }))
        : [{ label: 'No data yet.' }]
    );

    const totalBrowserViews = summary.browserBreakdown.reduce((sum, b) => sum + b.count, 0);
    renderSummaryPills(
      document.getElementById('browser-breakdown-summary'),
      totalBrowserViews
        ? summary.browserBreakdown.slice(0, 4).map((b) => ({ label: `${Math.round((b.count / totalBrowserViews) * 100)}% ${b.browser}` }))
        : [{ label: 'No data yet.' }]
    );

    renderSummaryPills(document.getElementById('device-model-breakdown-summary'), [
      { label: `${summary.deviceModelBreakdown.length} distinct Android models identified` },
      ...(summary.deviceModelBreakdown[0]
        ? [{ label: `Most common: ${summary.deviceModelBreakdown[0].model} (${summary.deviceModelBreakdown[0].count})`, cls: 'pill-approved' }]
        : []),
    ]);

    renderSummaryPills(document.getElementById('top-items-summary'), [
      { label: `${summary.topItems.reduce((sum, i) => sum + i.count, 0)} total detail views` },
      ...(summary.topItems[0] ? [{ label: `Most viewed: ${summary.topItems[0].name} (${summary.topItems[0].count})`, cls: 'pill-approved' }] : []),
    ]);

    const topTableScan = summary.qrScans.find((s) => s.table !== 'Front Door / No Table');
    const happyHourScans = summary.scanDestinations.find((d) => d.destination === 'happy-hour')?.count || 0;
    renderSummaryPills(document.getElementById('qr-scans-summary'), [
      { label: `${summary.qrScans.reduce((sum, s) => sum + s.count, 0)} total scans` },
      ...(topTableScan ? [{ label: `Busiest table: ${topTableScan.table} (${topTableScan.count})`, cls: 'pill-approved' }] : []),
      ...(happyHourScans ? [{ label: `${happyHourScans} landed on Happy Hour` }] : []),
      ...(summary.neverScannedTables.length ? [{ label: `${summary.neverScannedTables.length} tables never scanned` }] : []),
    ]);

    const scanTimingPills = [];
    if (summary.scanToFirstTapSeconds != null) {
      scanTimingPills.push({ label: `Avg. first tap: ${Math.round(summary.scanToFirstTapSeconds)}s (${summary.scanToFirstTapSamples} scans)` });
    }
    if (summary.scanSessionSeconds != null) {
      scanTimingPills.push({ label: `Avg. session: ${Math.round(summary.scanSessionSeconds)}s (${summary.scanSessionSamples} scans)` });
    }
    renderSummaryPills(document.getElementById('scan-timing-summary'), scanTimingPills.length ? scanTimingPills : [{ label: 'No data yet.' }]);

    renderSummaryPills(document.getElementById('search-queries-summary'), [
      { label: `${summary.searchQueries.length} distinct queries` },
      ...(summary.searchQueries[0] ? [{ label: `Top: "${summary.searchQueries[0].query}" (${summary.searchQueries[0].count})`, cls: 'pill-approved' }] : []),
    ]);

    renderSummaryPills(document.getElementById('scroll-depth-summary'), [
      { label: `${new Set(summary.scrollDepth.map((d) => d.section)).size} sections tracked` },
    ]);

    const totalDwellSamples = summary.pageDwell.reduce((sum, d) => sum + d.samples, 0);
    const weightedAvg = totalDwellSamples
      ? Math.round(summary.pageDwell.reduce((sum, d) => sum + d.avgSeconds * d.samples, 0) / totalDwellSamples)
      : null;
    renderSummaryPills(document.getElementById('page-dwell-summary'), [
      ...(weightedAvg !== null ? [{ label: `${weightedAvg}s average across all tracked pages` }] : [{ label: 'No data yet.' }]),
      ...(summary.pageDwell[0] ? [{ label: `Longest: ${summary.pageDwell[0].path} (${Math.round(summary.pageDwell[0].avgSeconds)}s)`, cls: 'pill-approved' }] : []),
    ]);
    chartEl.innerHTML = `
      <div class="analytics-bars">
        ${summary.days
          .map((d) => {
            const total = Object.values(d.counts).reduce((a, b) => a + b, 0);
            const heightPct = Math.max(2, Math.round((total / maxCount) * 100));
            const label = d.date.slice(5);
            return `
              <div class="analytics-bar-col" title="${escapeHtmlAnalytics(d.date)}: ${total} views">
                <div class="analytics-bar" style="height: ${heightPct}%"></div>
                <span class="analytics-bar-label">${escapeHtmlAnalytics(label)}</span>
              </div>
            `;
          })
          .join('')}
      </div>
    `;

    renderHbarTable(
      topPagesEl,
      summary.topPages.map((p) => ({ label: p.path, value: p.count })),
      { labelHeader: 'Page', valueHeader: 'Views' }
    );

    renderHbarTable(
      deviceEl,
      summary.deviceBreakdown.map((d) => ({ label: d.device, value: d.count })),
      { labelHeader: 'Device', valueHeader: 'Views' }
    );

    renderHbarTable(
      osEl,
      summary.osBreakdown.map((o) => ({ label: o.os, value: o.count })),
      { labelHeader: 'Operating System', valueHeader: 'Views' }
    );

    renderHbarTable(
      browserEl,
      summary.browserBreakdown.map((b) => ({ label: b.browser, value: b.count })),
      { labelHeader: 'Browser', valueHeader: 'Views' }
    );

    renderHbarTable(
      deviceModelEl,
      summary.deviceModelBreakdown.map((m) => ({ label: m.model, value: m.count })),
      { labelHeader: 'Model', valueHeader: 'Views' }
    );

    renderHbarTable(
      topItemsEl,
      summary.topItems.map((i) => ({ label: i.name, value: i.count })),
      { labelHeader: 'Item', valueHeader: 'Detail views' }
    );

    renderTableEngagementTable(qrScansEl, summary.tableEngagement.length ? summary.tableEngagement : summary.qrScans.map((s) => ({ table: s.table, scans: s.count, itemViews: 0, engagementRate: 0 })));

    if (summary.neverScannedTables.length) {
      neverScannedEl.innerHTML = `<strong>Never scanned:</strong> ${summary.neverScannedTables.map(escapeHtmlAnalytics).join(', ')}`;
    } else {
      neverScannedEl.innerHTML = '';
    }

    renderHbarTable(
      scanTimingEl,
      [
        ...(summary.scanToFirstTapSeconds != null ? [{ label: 'Avg. seconds to first tap', value: summary.scanToFirstTapSeconds }] : []),
        ...(summary.scanSessionSeconds != null ? [{ label: 'Avg. session length (s)', value: summary.scanSessionSeconds }] : []),
      ],
      { labelHeader: 'Metric', valueHeader: 'Seconds', formatValue: (v) => `${Math.round(v)}s` }
    );

    renderHbarTable(
      searchQueriesEl,
      summary.searchQueries.map((q) => ({ label: q.query, value: q.count })),
      { labelHeader: 'Query', valueHeader: 'Times searched' }
    );

    renderScrollDepthTable(scrollDepthEl, summary.scrollDepth);

    renderHbarTable(
      dwellEl,
      summary.pageDwell.map((d) => ({ label: d.path, value: d.avgSeconds, samples: d.samples })),
      {
        labelHeader: 'Page',
        valueHeader: 'Avg. time on page',
        formatValue: (v) => `${Math.round(v)}s`,
      }
    );
  } catch (error) {
    overviewEl.innerHTML = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
  }
}

function renderMenuHealthTable(el, rows) {
  if (!rows.length) {
    el.innerHTML = '<p class="hint">None &mdash; nice work.</p>';
    return;
  }

  const byCategory = new Map();
  rows.forEach((r) => {
    const key = `${r.section} — ${r.categoryName}`;
    if (!byCategory.has(key)) byCategory.set(key, { section: r.section, categoryName: r.categoryName, items: [] });
    byCategory.get(key).items.push(r);
  });
  const groups = Array.from(byCategory.values()).sort((a, b) => b.items.length - a.items.length);

  el.innerHTML = groups
    .map(
      (group) => `
    <div class="menu-health-group">
      <div class="editor-toolbar" style="margin-bottom: 0.4rem;">
        <h3 style="margin: 0; font-size: 1rem;">${escapeHtmlAnalytics(group.categoryName)} <span class="hint">(${escapeHtmlAnalytics(group.section)})</span></h3>
        <span class="pill pill-warning">${group.items.length} item${group.items.length === 1 ? '' : 's'}</span>
      </div>
      <div class="data-table">
        <table>
          <thead><tr><th>Item</th><th></th></tr></thead>
          <tbody>
            ${group.items
              .map(
                (r) => `
              <tr>
                <td>${escapeHtmlAnalytics(r.name)}</td>
                <td><a class="cta-button secondary" style="padding: 0.35rem 0.7rem; font-size: 0.82rem;" href="/edit-item.html?id=${encodeURIComponent(r.id)}">Edit</a></td>
              </tr>
            `
              )
              .join('')}
          </tbody>
        </table>
      </div>
    </div>
  `
    )
    .join('');
}

async function loadMenuHealthReports() {
  const missingPriceEl = document.getElementById('missing-price-list');
  const missingPhotoEl = document.getElementById('missing-photo-list');
  missingPriceEl.innerHTML = '<p class="hint">Loading...</p>';
  missingPhotoEl.innerHTML = '<p class="hint">Loading...</p>';

  try {
    const response = await staffFetch('/api/menu');
    if (!response.ok) throw new Error(`Unable to load the menu (${response.status}).`);
    const data = await response.json();

    const missingPrice = [];
    const missingPhoto = [];
    (data.categories || []).forEach((category) => {
      (category.items || []).forEach((item) => {
        const row = { id: item.id, name: item.name, categoryName: category.name, section: category.section };
        if (item.price == null) missingPrice.push(row);
        if (!item.images || !item.images.length) missingPhoto.push(row);
      });
    });

    const totalItems = (data.categories || []).reduce((sum, c) => sum + (c.items || []).length, 0);
    renderSummaryPills(document.getElementById('missing-price-summary'), [
      { label: `${missingPrice.length} of ${totalItems} items missing a price`, cls: missingPrice.length ? 'pill-warning' : 'pill-approved' },
    ]);
    renderSummaryPills(document.getElementById('missing-photo-summary'), [
      { label: `${missingPhoto.length} of ${totalItems} items missing a photo`, cls: missingPhoto.length ? 'pill-warning' : 'pill-approved' },
    ]);

    renderMenuHealthTable(missingPriceEl, missingPrice);
    renderMenuHealthTable(missingPhotoEl, missingPhoto);
  } catch (error) {
    const message = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
    missingPriceEl.innerHTML = message;
    missingPhotoEl.innerHTML = message;
  }
}

async function loadCompetitorPricingReport() {
  const summaryEl = document.getElementById('competitor-pricing-summary');
  const listEl = document.getElementById('competitor-pricing-list');
  listEl.innerHTML = '<p class="hint">Loading...</p>';

  try {
    const response = await staffFetch('/api/competitor-pricing/report');
    if (!response.ok) throw new Error(`Unable to load the pricing report (${response.status}).`);
    const rows = await response.json();

    const priced = rows.filter((r) => r.ourPrice != null && r.competitorAverage != null);
    const above = priced.filter((r) => r.deltaVsAverage > 0).length;
    const below = priced.filter((r) => r.deltaVsAverage < 0).length;
    renderSummaryPills(summaryEl, [
      { label: `${rows.length} comparison${rows.length === 1 ? '' : 's'} tracked` },
      ...(priced.length ? [{ label: `${above} above average, ${below} below`, cls: above > below ? 'pill-warning' : 'pill-approved' }] : []),
    ]);

    if (!rows.length) {
      listEl.innerHTML = '<p class="hint">No comparison groups yet — set them up on <a href="/competitor-pricing-admin.html">Competitor Pricing</a>.</p>';
      return;
    }

    listEl.innerHTML = `
      <div class="data-table">
        <table>
          <thead><tr><th>Comparison</th><th>Our Price</th><th>Competitor Avg</th><th>Range</th><th>Vs. Average</th></tr></thead>
          <tbody>
            ${rows
              .map((row) => {
                const ourPriceText = row.ourPrice != null ? `$${row.ourPrice.toFixed(2)}` : '<span class="hint">not linked</span>';
                const avgText = row.competitorAverage != null ? `$${row.competitorAverage.toFixed(2)} (${row.competitorCount})` : '<span class="hint">no data yet</span>';
                const rangeText = row.competitorMin != null ? `$${row.competitorMin.toFixed(2)}&ndash;$${row.competitorMax.toFixed(2)}` : '';
                let deltaText = '<span class="hint">&mdash;</span>';
                if (row.deltaVsAverage != null) {
                  const sign = row.deltaVsAverage > 0 ? '+' : '';
                  const pillClass = row.deltaVsAverage > 0 ? 'pill-denied' : 'pill-approved';
                  deltaText = `<span class="pill ${pillClass}">${sign}$${row.deltaVsAverage.toFixed(2)} (${sign}${row.deltaPercentVsAverage.toFixed(0)}%)</span>`;
                }
                return `
                <tr>
                  <td>${escapeHtmlAnalytics(row.label)}${row.ourMenuItemName ? `<div class="hint">${escapeHtmlAnalytics(row.ourMenuItemName)}</div>` : ''}</td>
                  <td>${ourPriceText}</td>
                  <td>${avgText}</td>
                  <td>${rangeText}</td>
                  <td>${deltaText}</td>
                </tr>
              `;
              })
              .join('')}
          </tbody>
        </table>
      </div>
    `;
  } catch (error) {
    summaryEl.innerHTML = '';
    listEl.innerHTML = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
  }
}

async function loadDeliveryStats() {
  const summaryEl = document.getElementById('delivery-stats-summary');
  const listEl = document.getElementById('delivery-stats');
  const days = document.getElementById('range-select').value;

  try {
    const response = await staffFetch(`/api/table-orders/delivery-stats?days=${days}`);
    if (!response.ok) throw new Error(`Unable to load delivery stats (${response.status}).`);
    const stats = await response.json();

    const fmt = (v) => (v == null ? '—' : `${Math.round(v)}m`);
    renderSummaryPills(summaryEl, [
      { label: `${stats.completedOrders} completed orders` },
      { label: `Avg wait: ${fmt(stats.overallAvgWaitMinutes)}` },
      { label: `Avg prep: ${fmt(stats.overallAvgPrepMinutes)}` },
      { label: `Avg total: ${fmt(stats.overallAvgTotalMinutes)}`, cls: 'pill-approved' },
    ]);

    if (!stats.items.length) {
      listEl.innerHTML = '<p class="hint">No completed table orders yet.</p>';
      return;
    }
    listEl.innerHTML = `
      <div class="data-table">
        <table>
          <thead><tr><th>Item</th><th>Orders</th><th>Avg Wait</th><th>Avg Prep</th><th>Avg Total</th></tr></thead>
          <tbody>
            ${stats.items
              .map(
                (i) => `
              <tr>
                <td>${escapeHtmlAnalytics(i.itemName)}</td>
                <td>${i.samples}</td>
                <td>${fmt(i.avgWaitMinutes)}</td>
                <td>${fmt(i.avgPrepMinutes)}</td>
                <td>${fmt(i.avgTotalMinutes)}</td>
              </tr>
            `
              )
              .join('')}
          </tbody>
        </table>
      </div>
    `;
  } catch (error) {
    summaryEl.innerHTML = '';
    listEl.innerHTML = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
  }
}

async function loadOccupancyStats() {
  const summaryEl = document.getElementById('table-occupancy-summary');
  const detailEl = document.getElementById('table-occupancy');
  const days = document.getElementById('range-select').value;

  try {
    const response = await staffFetch(`/api/table-orders/occupancy-stats?days=${days}`);
    if (!response.ok) throw new Error(`Unable to load table occupancy estimates (${response.status}).`);
    const stats = await response.json();

    const fmt = (v) => `${Math.round(v)}m`;
    renderSummaryPills(summaryEl, [
      { label: stats.isBaselineOnly ? 'No completed sessions yet' : `${stats.sessions} dining session${stats.sessions === 1 ? '' : 's'}` },
      { label: `Est. table occupancy: ${fmt(stats.averageEstimatedOccupancyMinutes)}`, cls: 'pill-approved' },
    ]);

    const waitPlusPrepLabel = stats.isBaselineOnly
      ? `~${fmt(stats.averageWaitPlusPrepMinutes)} (no completed orders yet — generic baseline)`
      : `${fmt(stats.averageWaitPlusPrepMinutes)} (real average from completed orders)`;

    detailEl.innerHTML = `
      ${stats.isBaselineOnly ? '<p class="hint">Showing a generic single-entree example — this will switch to your own restaurant\'s real data once dining sessions complete.</p>' : ''}
      <div class="data-table">
        <table>
          <thead><tr><th>What's driving the estimate</th><th>Minutes</th></tr></thead>
          <tbody>
            <tr><td>Deciding what to order before the first order is placed</td><td>${fmt(stats.arrivalToOrderMinutes)}</td></tr>
            <tr><td>Wait + kitchen prep time</td><td>${waitPlusPrepLabel}</td></tr>
            <tr><td>Eating/drinking what was ordered</td><td>${fmt(stats.averageEstimatedEatingMinutes)}</td></tr>
            <tr><td>Conversation, paying, and getting up to leave</td><td>${fmt(stats.socialOverheadMinutes)}</td></tr>
            <tr><td><strong>Total estimated table occupancy</strong></td><td><strong>${fmt(stats.averageEstimatedOccupancyMinutes)}</strong></td></tr>
          </tbody>
        </table>
      </div>
    `;
  } catch (error) {
    summaryEl.innerHTML = '';
    detailEl.innerHTML = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
  }
}

function categoryLabel(category) {
  return { website: 'Website', food: 'Food', service: 'Service', other: 'Other' }[category] || category;
}

async function loadFeedback() {
  const summaryEl = document.getElementById('feedback-summary');
  const listEl = document.getElementById('feedback-list');
  try {
    const response = await staffFetch('/api/feedback?days=30');
    if (!response.ok) throw new Error(`Unable to load feedback (${response.status}).`);
    const entries = await response.json();

    const ratings = entries.map((e) => e.rating).filter((r) => r != null);
    const avg = ratings.length ? (ratings.reduce((a, b) => a + b, 0) / ratings.length).toFixed(1) : null;
    const unacknowledged = entries.filter((e) => !e.acknowledged).length;
    renderSummaryPills(summaryEl, [
      { label: `${entries.length} submissions (last 30 days)` },
      ...(avg !== null ? [{ label: `Avg rating: ${avg} / 5` }] : []),
      ...(unacknowledged ? [{ label: `${unacknowledged} unread`, cls: 'pill-warning' }] : [{ label: 'All read', cls: 'pill-approved' }]),
    ]);

    feedbackEntries = entries;
    const recentEl = document.getElementById('feedback-recent');
    if (!entries.length) {
      recentEl.innerHTML = '';
      listEl.innerHTML = '<p class="hint">No feedback yet.</p>';
      return;
    }
    // On the card: unread first, then newest, so new feedback is what shows.
    const recent = [...entries].sort((a, b) => Number(a.acknowledged) - Number(b.acknowledged) || b.createdAt.localeCompare(a.createdAt)).slice(0, 3);
    recentEl.innerHTML =
      recent.map(feedbackLine).join('') +
      (entries.length > recent.length ? `<a class="feedback-see-all" href="?section=feedback">See all ${entries.length} &rarr;</a>` : '');
    listEl.innerHTML = [...entries].sort((a, b) => b.createdAt.localeCompare(a.createdAt)).map(feedbackLine).join('');
  } catch (error) {
    summaryEl.innerHTML = '';
    listEl.innerHTML = `<p class="status status-error">${escapeHtmlAnalytics(error.message)}</p>`;
  }
}

let feedbackEntries = [];

function feedbackWhen(entry) {
  return new Date(entry.createdAt).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
}

/// One tappable feedback line: unread dot, category, rating, when, and the
/// start of the message. Opens the full submission (openFeedbackDetail).
function feedbackLine(entry) {
  const preview = entry.message.length > 90 ? `${entry.message.slice(0, 90)}…` : entry.message;
  return `
    <button type="button" class="feedback-line${entry.acknowledged ? '' : ' unread'}" data-feedback-id="${escapeHtmlAnalytics(entry.id)}">
      <span class="feedback-line-meta">
        ${entry.acknowledged ? '' : '<span class="feedback-unread-dot" aria-label="Unread"></span>'}
        <strong>${escapeHtmlAnalytics(categoryLabel(entry.category))}</strong>
        ${entry.rating != null ? `<span>${'★'.repeat(entry.rating)}${'☆'.repeat(5 - entry.rating)}</span>` : ''}
        <span class="hint">${escapeHtmlAnalytics(feedbackWhen(entry))}</span>
      </span>
      <span class="feedback-line-text">${escapeHtmlAnalytics(preview)}</span>
    </button>
  `;
}

function openFeedbackDetail(entry) {
  const overlay = document.createElement('div');
  overlay.className = 'feedback-detail-overlay';
  overlay.innerHTML = `
    <div class="feedback-detail" role="dialog" aria-modal="true" aria-labelledby="feedback-detail-title">
      <button type="button" class="feedback-detail-close" aria-label="Close">&times;</button>
      <p class="eyebrow">${escapeHtmlAnalytics(categoryLabel(entry.category))} feedback${entry.acknowledged ? '' : ' · <span class="pill pill-warning">Unread</span>'}</p>
      <h2 id="feedback-detail-title">${entry.rating != null ? `${'★'.repeat(entry.rating)}${'☆'.repeat(5 - entry.rating)} <span class="hint">${entry.rating}/5</span>` : 'No rating'}</h2>
      <p class="feedback-detail-message">${escapeHtmlAnalytics(entry.message)}</p>
      <dl class="feedback-detail-facts">
        <dt>When</dt><dd>${escapeHtmlAnalytics(feedbackWhen(entry))}</dd>
        <dt>Page</dt><dd>${entry.page ? `<a href="${escapeHtmlAnalytics(entry.page)}">${escapeHtmlAnalytics(entry.page)}</a>` : '<span class="hint">not recorded</span>'}</dd>
        <dt>Contact</dt><dd>${entry.contactEmail ? `<a href="mailto:${escapeHtmlAnalytics(entry.contactEmail)}">${escapeHtmlAnalytics(entry.contactEmail)}</a>` : '<span class="hint">none left</span>'}</dd>
      </dl>
      <div class="cta-row">
        ${entry.contactEmail ? `<a class="cta-button" href="mailto:${escapeHtmlAnalytics(entry.contactEmail)}?subject=${encodeURIComponent('Your feedback for Ohana Belltown')}">Reply by email</a>` : ''}
        ${entry.acknowledged ? '' : '<button type="button" class="cta-button secondary feedback-mark-read">Mark read</button>'}
        <button type="button" class="cta-button secondary feedback-detail-done">Close</button>
      </div>
      <p class="status feedback-detail-status"></p>
    </div>
  `;
  document.body.appendChild(overlay);
  const close = () => {
    overlay.remove();
    document.removeEventListener('keydown', onKey);
  };
  const onKey = (event) => {
    if (event.key === 'Escape') close();
  };
  document.addEventListener('keydown', onKey);
  overlay.addEventListener('click', (event) => {
    if (event.target === overlay) close();
  });
  overlay.querySelector('.feedback-detail-close').addEventListener('click', close);
  overlay.querySelector('.feedback-detail-done').addEventListener('click', close);
  overlay.querySelector('.feedback-mark-read')?.addEventListener('click', async () => {
    const response = await staffFetch(`/api/feedback/${encodeURIComponent(entry.id)}/acknowledge`, { method: 'POST' });
    if (!response.ok) {
      overlay.querySelector('.feedback-detail-status').textContent = `Couldn't mark it read (${response.status}).`;
      return;
    }
    close();
    loadFeedback();
  });
  overlay.querySelector('.feedback-detail-close').focus();
}

// One listener for every feedback line, on the card and in the full list.
document.getElementById('analytics-sections').addEventListener('click', (event) => {
  const line = event.target.closest('[data-feedback-id]');
  if (!line) return;
  const entry = feedbackEntries.find((e) => e.id === line.dataset.feedbackId);
  if (entry) openFeedbackDetail(entry);
});

document.getElementById('acknowledge-feedback-btn').addEventListener('click', async () => {
  await staffFetch('/api/feedback/acknowledge-all', { method: 'POST' });
  await loadFeedback();
});
document.getElementById('reload-feedback-btn').addEventListener('click', loadFeedback);

document.getElementById('range-select').addEventListener('change', loadAnalytics);
document.getElementById('range-select').addEventListener('change', loadDeliveryStats);
document.getElementById('range-select').addEventListener('change', loadOccupancyStats);
document.getElementById('reload-menu-health-btn').addEventListener('click', loadMenuHealthReports);
document.getElementById('reload-competitor-pricing-btn').addEventListener('click', loadCompetitorPricingReport);

initAnalyticsLayout();
loadAnalytics();
loadMenuHealthReports();
loadCompetitorPricingReport();
loadDeliveryStats();
loadOccupancyStats();
loadFeedback();
