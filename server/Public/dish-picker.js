// A "start typing a dish" box that actually suggests dishes as you type,
// on every phone. (The browser's built-in <datalist> doesn't show
// suggestions on many phones, iPhone Safari included.) Used by the bonus
// punch form on /rewards and the "Redeeming" box on /loyalty-admin.html.
//
//   const picker = ohanaDishPicker(inputEl, { showPrice: true });
//   picker.selected()  // { id, name, price } once a dish is picked (or typed exactly), else null
//   picker.clear()
//
// Matches anywhere in the name, case-insensitive, best first (name starts
// with it, then a word starts with it, then anywhere), up to 8, with the
// dish's menu section underneath. Arrow keys / Enter / Escape work, and a
// screen reader hears it as a combobox.

(function () {
  let menuPromise = null;
  function loadDishes() {
    menuPromise = menuPromise || fetch('/api/menu')
      .then((r) => (r.ok ? r.json() : { categories: [] }))
      .then((menu) => {
        const seen = new Map();
        (menu.categories || []).forEach((category) => {
          (category.items || []).forEach((item) => {
            if (!item.name || seen.has(item.name.toLowerCase())) return;
            seen.set(item.name.toLowerCase(), { id: item.id, name: item.name, price: item.price, category: category.name });
          });
        });
        return [...seen.values()].sort((a, b) => a.name.localeCompare(b.name));
      })
      .catch(() => []);
    return menuPromise;
  }

  const esc = (v) => String(v ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  let counter = 0;

  window.ohanaDishPicker = function (input, options = {}) {
    const id = `dish-picker-${++counter}`;
    input.removeAttribute('list');
    input.setAttribute('role', 'combobox');
    input.setAttribute('aria-autocomplete', 'list');
    input.setAttribute('aria-expanded', 'false');
    input.setAttribute('aria-controls', `${id}-list`);
    input.autocomplete = 'off';
    const wrap = document.createElement('div');
    wrap.className = 'dish-picker';
    input.parentNode.insertBefore(wrap, input);
    wrap.appendChild(input);
    const list = document.createElement('ul');
    list.className = 'dish-picker-list';
    list.id = `${id}-list`;
    list.setAttribute('role', 'listbox');
    list.hidden = true;
    wrap.appendChild(list);

    let dishes = [];
    let matches = [];
    let active = -1;
    let picked = null;
    loadDishes().then((all) => {
      dishes = all;
      // Typed before the menu arrived: suggest now.
      if (document.activeElement === input && input.value.trim()) {
        matches = rank(input.value);
        paint();
      }
    });

    function rank(query) {
      const q = query.trim().toLowerCase();
      if (!q) return [];
      const scored = [];
      dishes.forEach((dish) => {
        const name = dish.name.toLowerCase();
        const at = name.indexOf(q);
        if (at < 0) return;
        const score = at === 0 ? 0 : /[\s(\-/'"&]/.test(name[at - 1]) ? 1 : 2;
        scored.push([score, dish]);
      });
      return scored.sort((a, b) => a[0] - b[0] || a[1].name.localeCompare(b[1].name)).slice(0, 8).map(([, d]) => d);
    }

    function close() {
      list.hidden = true;
      active = -1;
      input.setAttribute('aria-expanded', 'false');
      input.removeAttribute('aria-activedescendant');
    }

    function paint() {
      if (!matches.length) {
        list.innerHTML = input.value.trim() && dishes.length ? '<li class="dish-picker-empty" role="presentation">No dish by that name</li>' : '';
        list.hidden = !list.innerHTML;
        input.setAttribute('aria-expanded', String(!list.hidden));
        return;
      }
      list.innerHTML = matches.map((d, i) => `
        <li role="option" id="${id}-opt-${i}" class="dish-picker-option${i === active ? ' is-active' : ''}" aria-selected="${i === active}" data-index="${i}">
          <span class="dish-picker-name">${esc(d.name)}</span>
          <span class="dish-picker-meta">${esc(d.category || '')}${options.showPrice && d.price != null ? ` · $${Number(d.price).toFixed(2)}` : ''}</span>
        </li>`).join('');
      list.hidden = false;
      input.setAttribute('aria-expanded', 'true');
      if (active >= 0) input.setAttribute('aria-activedescendant', `${id}-opt-${active}`);
      else input.removeAttribute('aria-activedescendant');
    }

    function choose(dish) {
      picked = dish;
      input.value = dish.name;
      close();
      input.dispatchEvent(new CustomEvent('dish-picked', { detail: dish, bubbles: true }));
    }

    input.addEventListener('input', () => {
      picked = null;
      matches = rank(input.value);
      active = -1;
      paint();
    });
    input.addEventListener('focus', () => {
      if (input.value.trim() && !picked) {
        matches = rank(input.value);
        paint();
      }
    });
    input.addEventListener('keydown', (event) => {
      if (list.hidden || !matches.length) return;
      if (event.key === 'ArrowDown') {
        event.preventDefault();
        active = (active + 1) % matches.length;
        paint();
      } else if (event.key === 'ArrowUp') {
        event.preventDefault();
        active = (active - 1 + matches.length) % matches.length;
        paint();
      } else if (event.key === 'Enter') {
        event.preventDefault();
        choose(matches[active >= 0 ? active : 0]);
      } else if (event.key === 'Escape') {
        close();
      }
    });
    // mousedown (not click) so the box keeps focus and the tap isn't lost
    // to the box blurring first.
    list.addEventListener('mousedown', (event) => event.preventDefault());
    list.addEventListener('click', (event) => {
      event.preventDefault();
      const option = event.target.closest('[data-index]');
      if (option) choose(matches[Number(option.dataset.index)]);
    });
    input.addEventListener('blur', () => setTimeout(close, 150));

    return {
      selected() {
        if (picked && picked.name === input.value) return picked;
        const typed = input.value.trim().toLowerCase();
        return dishes.find((d) => d.name.toLowerCase() === typed) || null;
      },
      clear() {
        picked = null;
        input.value = '';
        close();
      },
    };
  };
})();
