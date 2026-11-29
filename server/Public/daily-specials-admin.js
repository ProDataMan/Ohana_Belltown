// Staff Daily Specials page: edits DailySpecialsData (GET
// /api/daily-specials/edit, PUT /api/daily-specials). Dishes are picked from
// the live menu by name.

const SPECIAL_DAYS = [
  [2, 'Monday'], [3, 'Tuesday'], [4, 'Wednesday'], [5, 'Thursday'], [6, 'Friday'], [7, 'Saturday'], [1, 'Sunday'],
];
let menuItemNames = [];
/// First photo of each dish, by name, for the post image.
let menuPhotos = {};

function escapeHtmlSpecials(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
}

/// Links to paste into a post about a deal: each opens its /deal/<id> page
/// (with a photo preview) and is tagged, so Analytics shows which network
/// the visits came from.
const POST_NETWORKS = [['instagram', 'Instagram'], ['facebook', 'Facebook'], ['google-business', 'Google']];
function postLinks(id) {
  const base = `${window.location.origin}/deal/${encodeURIComponent(id)}`;
  return `
    <div class="post-links">
      <span class="hint">Link to post:</span>
      ${POST_NETWORKS.map(([source, label]) => `<button type="button" class="secondary copy-post-link" data-link="${escapeHtmlSpecials(`${base}?utm_source=${source}&utm_campaign=${encodeURIComponent(id)}`)}">Copy for ${label}</button>`).join('')}
      <a href="${escapeHtmlSpecials(base)}" target="_blank" rel="noopener">Preview</a>
      <button type="button" class="secondary make-post-image">Make post image</button>
    </div>
    <div class="post-image-result" hidden></div>
  `;
}

function specialRow(special = { id: '', weekday: 2, title: '', deal: '', details: '', itemNames: [], active: true, date: null }) {
  const picked = new Set(special.itemNames);
  return `
    <section class="panel daily-special-row" data-id="${escapeHtmlSpecials(special.id)}">
      <div class="hours-admin-row">
        <label>Day
          <select class="sp-weekday">
            ${SPECIAL_DAYS.map(([n, name]) => `<option value="${n}" ${n === special.weekday && !special.date ? 'selected' : ''}>Every ${name}</option>`).join('')}
            <option value="date" ${special.date ? 'selected' : ''}>One day only (holiday)</option>
          </select>
        </label>
        <label class="sp-date-label" ${special.date ? '' : 'hidden'}>Date <input type="date" class="sp-date" value="${escapeHtmlSpecials(special.date || '')}" /></label>
        <label class="featured-toggle"><input type="checkbox" class="sp-active" ${special.active ? 'checked' : ''} /> On</label>
        <button type="button" class="secondary sp-remove">Remove</button>
      </div>
      <label>Name <input type="text" class="sp-title" maxlength="40" placeholder="Musubi Monday" value="${escapeHtmlSpecials(special.title)}" required /></label>
      <label>Deal <input type="text" class="sp-deal" maxlength="40" placeholder="$5.50 musubis" value="${escapeHtmlSpecials(special.deal)}" required /></label>
      <label>Fine print <span class="hint">(optional)</span> <input type="text" class="sp-details" maxlength="120" value="${escapeHtmlSpecials(special.details || '')}" /></label>
      ${special.id ? postLinks(special.id) : ''}
      <details ${special.itemNames.length ? '' : 'open'}>
        <summary>Dishes it covers (${special.itemNames.length} picked)</summary>
        <input type="search" class="sp-filter" placeholder="Filter dishes..." />
        <div class="sp-items">
          ${menuItemNames
            .map((name) => `<label class="sp-item"><input type="checkbox" value="${escapeHtmlSpecials(name)}" ${picked.has(name) ? 'checked' : ''} /> ${escapeHtmlSpecials(name)}</label>`)
            .join('')}
          ${special.itemNames
            .filter((name) => !menuItemNames.includes(name))
            .map((name) => `<label class="sp-item"><input type="checkbox" value="${escapeHtmlSpecials(name)}" checked /> ${escapeHtmlSpecials(name)} <span class="hint">(not on the menu right now)</span></label>`)
            .join('')}
        </div>
      </details>
    </section>
  `;
}

async function loadSpecials() {
  const [specialsResponse, menuResponse] = await Promise.all([staffFetch('/api/daily-specials/edit'), fetch('/api/menu')]);
  const status = document.getElementById('specials-save-status');
  if (!specialsResponse.ok) {
    status.textContent = `Couldn't load the daily specials (${specialsResponse.status}).`;
    return;
  }
  const data = await specialsResponse.json();
  if (menuResponse.ok) {
    const menu = await menuResponse.json();
    menuItemNames = [...new Set((menu.categories || []).flatMap((c) => (c.items || []).map((i) => i.name)))].sort((a, b) => a.localeCompare(b));
    menuPhotos = {};
    (menu.categories || []).forEach((c) => (c.items || []).forEach((i) => {
      if (!menuPhotos[i.name] && (i.images || []).length) menuPhotos[i.name] = i.images[0];
    }));
  }
  document.getElementById('special-rows').innerHTML = data.specials.map(specialRow).join('');
}

function collectSpecials() {
  return {
    specials: Array.from(document.querySelectorAll('.daily-special-row')).map((row) => ({
      id: row.dataset.id || '',
      weekday: row.querySelector('.sp-weekday').value === 'date' ? 1 : Number(row.querySelector('.sp-weekday').value),
      date: row.querySelector('.sp-weekday').value === 'date' ? row.querySelector('.sp-date').value || '' : null,
      title: row.querySelector('.sp-title').value.trim(),
      deal: row.querySelector('.sp-deal').value.trim(),
      details: row.querySelector('.sp-details').value.trim() || null,
      itemNames: Array.from(row.querySelectorAll('.sp-items input:checked')).map((cb) => cb.value),
      active: row.querySelector('.sp-active').checked,
    })),
  };
}

document.getElementById('add-special-btn').addEventListener('click', () => {
  document.getElementById('special-rows').insertAdjacentHTML('beforeend', specialRow());
});

document.getElementById('special-rows').addEventListener('click', async (event) => {
  const copy = event.target.closest('.copy-post-link');
  if (copy) {
    const label = copy.textContent;
    try {
      await navigator.clipboard.writeText(copy.dataset.link);
      copy.textContent = 'Copied!';
    } catch {
      window.prompt('Copy this link:', copy.dataset.link);
    }
    setTimeout(() => { copy.textContent = label; }, 2000);
    return;
  }
  const make = event.target.closest('.make-post-image');
  if (make) {
    makePostImage(make.closest('.daily-special-row'));
    return;
  }
  const copyCaption = event.target.closest('.copy-caption');
  if (copyCaption) {
    try {
      await navigator.clipboard.writeText(copyCaption.dataset.caption);
      copyCaption.textContent = 'Copied!';
    } catch {
      window.prompt('Copy this caption:', copyCaption.dataset.caption);
    }
    setTimeout(() => { copyCaption.textContent = 'Copy caption'; }, 2000);
    return;
  }
  const share = event.target.closest('.share-post-image');
  if (share && share.postFile) {
    try {
      await navigator.share({ files: [share.postFile] });
    } catch {}
    return;
  }
  const remove = event.target.closest('.sp-remove');
  if (remove) remove.closest('.daily-special-row').outerHTML = '';
});

document.getElementById('special-rows').addEventListener('change', (event) => {
  if (!event.target.classList.contains('sp-weekday')) return;
  const dateLabel = event.target.closest('.daily-special-row').querySelector('.sp-date-label');
  dateLabel.hidden = event.target.value !== 'date';
});

document.getElementById('special-rows').addEventListener('input', (event) => {
  if (!event.target.classList.contains('sp-filter')) return;
  const query = event.target.value.trim().toLowerCase();
  event.target.closest('details').querySelectorAll('.sp-item').forEach((label) => {
    label.hidden = Boolean(query) && !label.textContent.toLowerCase().includes(query);
  });
});

document.getElementById('specials-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const statusEl = document.getElementById('specials-save-status');
  statusEl.className = 'status';
  statusEl.textContent = 'Saving...';
  const response = await staffFetch('/api/daily-specials', {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(collectSpecials()),
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    statusEl.className = 'status status-error';
    statusEl.textContent = body.reason || `Couldn't save (${response.status}).`;
    return;
  }
  statusEl.className = 'status status-ok';
  statusEl.textContent = 'Saved.';
  await loadSpecials();
});

loadSpecials();

/// "Make post image": a square 1080×1080 picture of the deal for Instagram
/// or Facebook, drawn in the browser from what's in the row right now: a
/// photo of one of its dishes, the name, the deal, the fine print, and
/// Yoshi throwing a shaka. Comes with a caption to paste.
function loadImage(src) {
  return new Promise((resolve) => {
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = src;
  });
}

function wrapLines(ctx, text, maxWidth) {
  const lines = [];
  let line = '';
  String(text).split(/\s+/).forEach((word) => {
    const next = line ? `${line} ${word}` : word;
    if (ctx.measureText(next).width > maxWidth && line) {
      lines.push(line);
      line = word;
    } else {
      line = next;
    }
  });
  if (line) lines.push(line);
  return lines;
}

async function makePostImage(row) {
  const result = row.querySelector('.post-image-result');
  result.hidden = false;
  result.textContent = 'Drawing…';
  const title = row.querySelector('.sp-title').value.trim();
  const deal = row.querySelector('.sp-deal').value.trim();
  const details = row.querySelector('.sp-details').value.trim();
  const weekdayValue = row.querySelector('.sp-weekday').value;
  const date = weekdayValue === 'date' ? row.querySelector('.sp-date').value : '';
  const dayName = (SPECIAL_DAYS.find(([n]) => String(n) === weekdayValue) || [])[1];
  const when = date
    ? new Date(`${date}T12:00:00`).toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' })
    : dayName ? `Every ${dayName}` : '';
  const picked = Array.from(row.querySelectorAll('.sp-items input:checked')).map((cb) => cb.value);
  const photoSrc = picked.map((name) => menuPhotos[name]).find(Boolean);

  const size = 1080;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  await Promise.all([document.fonts.load('80px Bungee'), document.fonts.load('800 40px "Nunito Sans"')]).catch(() => {});

  const background = ctx.createLinearGradient(0, 0, size, size);
  background.addColorStop(0, '#7bdff2');
  background.addColorStop(0.6, '#fff4e0');
  background.addColorStop(1, '#ffd1e6');
  ctx.fillStyle = background;
  ctx.fillRect(0, 0, size, size);

  const photoHeight = 500;
  const photo = photoSrc ? await loadImage(`${photoSrc}${photoSrc.startsWith('/uploads/') ? '?w=1280' : ''}`) : null;
  if (photo) {
    const scale = Math.max(size / photo.width, photoHeight / photo.height);
    const w = photo.width * scale;
    const h = photo.height * scale;
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, 0, size, photoHeight);
    ctx.clip();
    ctx.drawImage(photo, (size - w) / 2, (photoHeight - h) / 2, w, h);
    ctx.restore();
  }

  const svg = window.ohanaYoshi.svg('', '').replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" width="400" height="440" ');
  const yoshi = await loadImage(URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' })));
  if (yoshi) ctx.drawImage(yoshi, size - 410, size - 440, 400, 440);

  let y = photo ? photoHeight + 70 : 220;
  const left = 60;
  const textWidth = size - 470;
  if (when) {
    ctx.fillStyle = '#5b2a9e';
    ctx.font = '40px Bungee';
    ctx.fillText(when.toUpperCase(), left, y);
    y += photo ? 82 : 110;
  }
  ctx.fillStyle = '#14101c';
  ctx.font = `${photo ? 70 : 90}px Bungee`;
  wrapLines(ctx, title || 'Our deal', textWidth).slice(0, 2).forEach((line) => {
    ctx.fillText(line, left, y);
    y += photo ? 78 : 98;
  });
  ctx.fillStyle = '#dc0066';
  ctx.font = `800 ${photo ? 56 : 70}px "Nunito Sans", sans-serif`;
  wrapLines(ctx, deal, textWidth).slice(0, 2).forEach((line) => {
    ctx.fillText(line, left, y);
    y += photo ? 64 : 80;
  });
  if (details) {
    ctx.fillStyle = '#4a3f56';
    ctx.font = `700 ${photo ? 30 : 38}px "Nunito Sans", sans-serif`;
    wrapLines(ctx, details, textWidth).slice(0, 3).forEach((line) => {
      ctx.fillText(line, left, y + 10);
      y += photo ? 38 : 48;
    });
  }
  ctx.fillStyle = '#14101c';
  ctx.font = '800 30px "Nunito Sans", sans-serif';
  ctx.fillText('Ohana Belltown · 2207 1st Ave', left, size - 86);
  ctx.fillStyle = '#dc0066';
  ctx.fillText('ohanasushigrill.com', left, size - 44);

  const caption = `${title}: ${deal}!${details ? ` ${details}` : ''} ${when ? `${when} ` : ''}at Ohana Belltown, 2207 1st Ave in Belltown. Shoots, see you there 🤙 #ohanabelltown #belltown #seattlefood`;
  canvas.toBlob((blob) => {
    if (!blob) {
      result.textContent = "Couldn't make the image.";
      return;
    }
    const url = URL.createObjectURL(blob);
    const fileName = `${(title || 'ohana-deal').toLowerCase().replace(/[^a-z0-9]+/g, '-')}.png`;
    const file = new File([blob], fileName, { type: 'image/png' });
    const canShare = navigator.canShare && navigator.canShare({ files: [file] });
    result.innerHTML = `
      <img class="post-image-preview" src="${url}" alt="Post image for ${escapeHtmlSpecials(title)}" />
      <div class="post-links">
        ${canShare ? '<button type="button" class="secondary share-post-image">Share / save image</button>' : ''}
        <a class="cta-button secondary" href="${url}" download="${escapeHtmlSpecials(fileName)}">Download image</a>
        <button type="button" class="secondary copy-caption" data-caption="${escapeHtmlSpecials(caption)}">Copy caption</button>
      </div>
      <p class="hint">${photo ? '' : 'No dish photo yet: pick a dish with a photo under "Dishes it covers" to put it at the top. '}Post it, then put the "Copy for Instagram" link in your bio or story.</p>
    `;
    const shareButton = result.querySelector('.share-post-image');
    if (shareButton) shareButton.postFile = file;
  }, 'image/png');
}
