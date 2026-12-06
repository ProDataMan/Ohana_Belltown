// The homepage's "Site last updated" corner link — everyone sees the date,
// but only a logged-in staff member gets sent to the actual README on
// GitHub; every other visitor stays on-site at /faq (the public help page).
// Defaults to /faq in the markup itself, so a visitor never sees a broken
// or unstyled link while this check is in flight.
// The date is real: the later of the last publish and the last menu edit
// (GET /api/site-updated, see SiteUpdated.swift), shown in Seattle time.
// The badge stays hidden if that can't be loaded, rather than show a wrong date.
(async () => {
  const badge = document.getElementById('last-updated-badge');
  if (!badge) return;
  try {
    const response = await fetch('/api/site-updated');
    if (response.ok) {
      const { updatedAt } = await response.json();
      const day = new Date(updatedAt).toLocaleDateString('en-US', { timeZone: 'America/Los_Angeles', month: 'long', day: 'numeric', year: 'numeric' });
      badge.textContent = `Site last updated ${day}`;
      badge.hidden = false;
    }
  } catch {
    // stays hidden
  }
  try {
    const session = await (window.ohanaSession || fetch('/api/session').then((r) => (r.ok ? r.json() : {})).catch(() => ({})));
    if (session.staff) {
      badge.href = 'https://github.com/ProDataMan/Ohana_Belltown/blob/main/README.md';
      badge.target = '_blank';
      badge.rel = 'noopener';
    }
  } catch {
    // leave it pointed at /faq
  }
})();
