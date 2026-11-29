// Staff Yoshi Print Kit (/yoshi-print.html): fills three letter-size sheets
// (stickers, table tent, window sign) with Yoshi plus live Happy Hour times,
// hours (GET /api/hours) and this week's deals (GET /api/daily-specials),
// then prints whichever one was picked. Print CSS (.print-kit in
// style.css) hides everything but that sheet.

(async function () {
  const esc = (v) => String(v ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const yoshi = (pose = '') => window.ohanaYoshi.svg(pose, '');
  const [hours, specials] = await Promise.all([
    fetch('/api/hours').then((r) => (r.ok ? r.json() : null)).catch(() => null),
    fetch('/api/daily-specials').then((r) => (r.ok ? r.json() : null)).catch(() => null),
  ]);
  const happyHour = hours?.happyHourSummary || 'Mon–Fri afternoons';
  const days = ['', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const deals = (specials?.week || []).filter((d) => !d.date).slice(0, 5);

  const stickerLines = ['Aloha, brah!', 'Shoots!', 'Mahalo!', 'Ohana Belltown', 'Shaka, brah!', 'Ono grindz!'];
  document.querySelector('[data-sheet="stickers"]').innerHTML = `
    <div class="sticker-grid">
      ${Array.from({ length: 12 }, (_, i) => `
        <div class="sticker">
          ${yoshi(i % 3 === 2 ? 'yoshi-cheer' : '')}
          <span class="sticker-line">${esc(stickerLines[i % stickerLines.length])}</span>
        </div>`).join('')}
    </div>`;

  const tentPanel = `
    <div class="tent-panel">
      <div class="tent-yoshi">${yoshi('yoshi-cheer')}</div>
      <div class="tent-words">
        <p class="print-bubble">It's Happy Hour, brah!</p>
        <p class="tent-when">${esc(happyHour)}</p>
        ${deals.length ? `<ul class="tent-deals">${deals.map((d) => `<li><strong>${esc(days[d.weekday])}</strong> ${esc(d.title)}: ${esc(d.deal)}</li>`).join('')}</ul>` : ''}
        <p class="print-url">ohanasushigrill.com</p>
      </div>
    </div>`;
  document.querySelector('[data-sheet="tent"]').innerHTML = `
    <div class="tent-half tent-flipped">${tentPanel}</div>
    <div class="tent-fold" aria-hidden="true"></div>
    <div class="tent-half">${tentPanel}</div>`;

  const week = (hours?.week || []).map((l) => `<li><span>${esc(l.label)}</span> <span>${esc(l.hours)}</span></li>`).join('');
  document.querySelector('[data-sheet="window"]').innerHTML = `
    <div class="window-sign">
      <p class="print-bubble window-bubble">Aloha! Come on in, brah!</p>
      <div class="window-yoshi">${yoshi()}</div>
      <p class="window-name">OHANA BELLTOWN</p>
      <p class="window-sub">Hawaiian food &amp; sushi</p>
      ${week ? `<ul class="window-hours">${week}</ul>` : ''}
      <p class="window-hh"><strong>Happy Hour</strong> ${esc(happyHour)}</p>
      <p class="print-url">ohanasushigrill.com &middot; @ohanabelltown</p>
    </div>`;

  document.querySelectorAll('[data-print]').forEach((button) => {
    button.addEventListener('click', () => {
      document.body.dataset.printing = button.dataset.print;
      window.print();
    });
  });
  window.addEventListener('afterprint', () => {
    delete document.body.dataset.printing;
  });
})();
