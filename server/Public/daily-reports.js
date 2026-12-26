// Staff page for the daily video report (staff/daily-reports.html).
(() => {
  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const day = (key) => new Date(`${key}T12:00:00`).toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric' });
  const when = (iso) => (iso ? new Date(iso).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }) : '');
  let pollTimer = null;

  async function load() {
    const res = await fetch('/api/daily-reports', { cache: 'no-store' });
    if (res.status === 401 || res.status === 403) {
      $('dr-list').innerHTML = '<p class="hint">Admins only. <a href="/login.html">Log in</a>.</p>';
      return null;
    }
    const data = await res.json();
    $('dr-enabled').checked = data.settings.enabled;
    if (document.activeElement !== $('dr-recipients')) $('dr-recipients').value = data.settings.recipients.join('\n');
    $('dr-build').disabled = data.building;
    $('dr-status').textContent = data.building ? 'Building the report… this takes about a minute.' : '';
    $('dr-list').innerHTML = data.reports.length
      ? data.reports.map((r) => `
          <div class="dr-report">
            <p><strong>${esc(day(r.day))}</strong> · ${r.status === 'built' ? `video ready${r.seconds ? ` (${Math.round(r.seconds)}s)` : ''}` : '<strong style="color:var(--pink-text)">no video</strong>'}<br>
            <span class="hint">Built ${esc(when(r.builtAt))}${r.emailedAt ? `, emailed ${esc(when(r.emailedAt))}` : ''}${r.status !== 'built' && r.error ? `. ${esc(r.error)}` : ''}</span></p>
            <p><a class="cta-button secondary" href="${esc(r.url.replace(/^https?:\/\/[^/]+/, ''))}" target="_blank" rel="noopener">Open</a>
            <button type="button" class="link-button dr-copy" data-url="${esc(r.url)}">Copy link</button></p>
          </div>`).join('')
      : '<p class="hint">No reports yet. The first one is built at 11:30am, or press the button above.</p>';
    return data;
  }

  function poll() {
    clearTimeout(pollTimer);
    pollTimer = setTimeout(async () => {
      const data = await load();
      if (data && data.building) poll();
      else if (data) $('dr-status').textContent = 'Done. The newest report is at the top.';
    }, 4000);
  }

  $('dr-build').addEventListener('click', async () => {
    $('dr-build').disabled = true;
    $('dr-status').textContent = 'Building the report… this takes about a minute.';
    const res = await fetch('/api/daily-reports/build', { method: 'POST' });
    if (!res.ok && res.status !== 409) {
      $('dr-status').textContent = 'Could not start the build.';
      $('dr-build').disabled = false;
      return;
    }
    poll();
  });

  $('dr-list').addEventListener('click', async (event) => {
    const button = event.target.closest('.dr-copy');
    if (!button) return;
    try {
      await navigator.clipboard.writeText(button.dataset.url);
      button.textContent = 'Copied';
    } catch {
      window.prompt('Copy this link:', button.dataset.url);
    }
  });

  $('dr-settings').addEventListener('submit', async (event) => {
    event.preventDefault();
    const recipients = $('dr-recipients').value.split(/[\n,]+/).map((s) => s.trim()).filter(Boolean);
    const res = await fetch('/api/daily-reports/settings', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ enabled: $('dr-enabled').checked, recipients }),
    });
    $('dr-saved').textContent = res.ok ? 'Saved.' : ((await res.json().catch(() => ({}))).reason || 'Could not save.');
  });

  load();
})();
