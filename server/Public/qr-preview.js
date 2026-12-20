(async () => {
  const session = await window.ohanaSession;
  if (!session?.staff || session.staff.role === 'entertainmentProvider') return;
  const panel = document.getElementById('qr-preview-panel');
  const map = document.getElementById('qr-preview-map');
  const tabs = document.getElementById('qr-preview-tabs');
  const frame = document.getElementById('qr-preview-frame');
  const status = document.getElementById('qr-preview-status');
  panel.hidden = false;
  let selected;
  let entries;
  let selectedButton;
  function preview() {
    if (!selected) return;
    const scenario = document.getElementById('qr-preview-scenario').value;
    const card = document.getElementById('qr-preview-card').value;
    const query = new URLSearchParams({table:selected, staffPreview:'1', prices:'1'});
    let path = '/scan';
    if (card === 'hh') { query.set('hh','1'); query.set('card','hh'); }
    if (scenario !== 'live') {
      query.set('yoshi', scenario);
      path = scenario === 'kitchen' ? '/drinks' : scenario === 'hh' && card === 'hh' ? '/happy-hour' : '/menu';
    }
    status.textContent = 'Previewing table ' + selected + ' — ' + (scenario === 'live' ? 'current hours' : 'simulated message');
    frame.hidden = false;
    frame.src = path + '?' + query;
  }
  function room(section) {
    map.replaceChildren();
    for (const entry of entries.filter(e => e.section === section)) {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'floor-map-table shape-' + entry.shape;
      button.style.left = entry.x + '%';
      button.style.top = entry.y + '%';
      button.textContent = entry.id;
      button.setAttribute('aria-label', 'Preview table ' + entry.id);
      button.setAttribute('aria-pressed', String(selected === entry.id));
      button.addEventListener('click', () => {
        selectedButton?.setAttribute('aria-pressed','false');
        selectedButton = button;
        button.setAttribute('aria-pressed','true');
        selected = entry.id;
        preview();
      });
      if (selected === entry.id) selectedButton = button;
      map.append(button);
    }
    for (const button of tabs.children) {
      const active = button.dataset.section === section;
      button.classList.toggle('active', active);
      button.setAttribute('aria-pressed', String(active));
    }
  }
  try {
    const response = await fetch('/api/table-map');
    if (!response.ok) throw Error('Could not load table map');
    entries = await response.json();
    const sections = [...new Set(entries.map(e => e.section))];
    for (const section of sections) {
      const button = document.createElement('button');
      button.type = 'button';
      button.dataset.section = section;
      button.textContent = section;
      button.addEventListener('click', () => room(section));
      tabs.append(button);
    }
    if (sections.length) room(sections[0]);
    document.getElementById('qr-preview-card').addEventListener('change', preview);
    document.getElementById('qr-preview-scenario').addEventListener('change', preview);
  } catch (error) { status.textContent = error.message; }
})();
