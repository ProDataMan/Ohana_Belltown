const menuContainer = document.getElementById('menu');

const TAG_LABELS = {
  vegetarian: 'Vegetarian',
  'gluten-free-available': 'GF available',
  shellfish: 'Shellfish',
  fish: 'Fish',
  peanuts: 'Peanuts',
  egg: 'Egg',
  soy: 'Soy',
  wheat: 'Wheat',
  corn: 'Corn',
  sesame: 'Sesame',
  dairy: 'Dairy',
  raw: 'Raw/undercooked',
};

let itemsByIndex = [];
let googlePhotosCache = null;
let activeTagFilter = null;
// Set once the logged-in-staff check resolves — staff previewing their own
// edits need to see prices too, same as the Edit links they already get.
let staffLoggedIn = false;

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

/// A `?table=` on the URL means the visitor scanned that table's QR code.
/// Stashed in sessionStorage so it survives clicking to another menu page
/// (e.g. Happy Hour's "Full Menu" link) without every internal link needing
/// to carry the query param — cleared automatically when the tab closes.
function getTableId() {
  const fromQuery = new URLSearchParams(window.location.search).get('table');
  if (fromQuery) {
    sessionStorage.setItem('ohana_table_id', fromQuery);
    return fromQuery;
  }
  return sessionStorage.getItem('ohana_table_id');
}

/// A `?prices=1` on the URL means the front-door "browse the menu while you
/// wait" QR code — show real prices without a table scan, but deliberately
/// does NOT unlock ordering/modifiers/choice groups (those still require an
/// actual table, so staff know where to deliver). Same sessionStorage-persist
/// pattern as getTableId(), kept as a separate key so it can never be
/// mistaken for a real table id.
function getPriceViewFlag() {
  const fromQuery = new URLSearchParams(window.location.search).get('prices');
  if (fromQuery === '1') {
    sessionStorage.setItem('ohana_price_view', '1');
    return true;
  }
  return sessionStorage.getItem('ohana_price_view') === '1';
}

/// A random id generated once per browser and kept in localStorage — unlike
/// every other key on this page (sessionStorage, cleared when the tab
/// closes), this one deliberately persists so a guest who orders without
/// signing in can still pull up their own past orders later, from the same
/// browser, on /order-history. Not a real identity: no account, no
/// PII, nothing that ties it to a person — just enough entropy that nobody
/// else can guess it and see someone else's orders.
function getDeviceId() {
  let id = localStorage.getItem('ohana_device_id');
  if (id) return id;
  id = window.crypto && window.crypto.randomUUID
    ? window.crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(16).slice(2)}-${Math.random().toString(16).slice(2)}`;
  localStorage.setItem('ohana_device_id', id);
  return id;
}

/// Fires on a tap of an item's photo ('photo') or the rest of its card
/// ('details', which opens the detail modal) — separate from the older,
/// anonymous /api/analytics/item-view call below, which keeps feeding the
/// existing aggregate "most-viewed items" report untouched.
function recordMenuItemEngagement(itemName, clickType) {
  recordScanLatencyIfFirstTap();
  fetch('/api/analytics/menu-item-engagement', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ itemName, clickType, deviceId: getDeviceId() }),
  }).catch(() => {});
}

/// A resized copy of an uploaded photo (see UploadVariants server-side) —
/// cards use 480px, the detail view 960px, the lightbox the original.
function sizedPhotoUrl(src, width) {
  return src && src.startsWith('/uploads/') && !src.includes('?') ? `${src}?w=${width}` : src;
}

/// Hands one step of a QR visit to the tracker in nav.js (a no-op outside
/// a QR visit, or if nav.js didn't load).
function trackVisit(type, fields) {
  if (typeof window.ohanaTrackVisit === 'function') window.ohanaTrackVisit(type, fields);
}

/// First tap on any item card (photo or details) after a fresh QR scan —
/// how long it takes a guest to actually start engaging with the menu once
/// they land on it. Reuses the ohana_scan_arrived_at timestamp nav.js stamps
/// for the scan-session-length tracker; fires at most once per scan session.
function recordScanLatencyIfFirstTap() {
  const arrivedAt = sessionStorage.getItem('ohana_scan_arrived_at');
  if (!arrivedAt || sessionStorage.getItem('ohana_scan_latency_sent') === '1') return;
  sessionStorage.setItem('ohana_scan_latency_sent', '1');
  const seconds = (Date.now() - Number(arrivedAt)) / 1000;
  fetch('/api/analytics/scan-latency', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ seconds }),
  }).catch(() => {});
}

/// Impression tracking — how often a card is actually scrolled into view,
/// the denominator "tap rate" (taps ÷ impressions) needs to tell a genuinely
/// under-tapped item apart from one that's merely near the bottom of a long
/// category. Queued and flushed in batches rather than one request per card,
/// since a full menu page is 200+ items.
const impressedItemNames = new Set();
let pendingImpressions = [];
let impressionFlushTimer = null;
let impressionObserver = null;

function flushPendingImpressions(useBeacon) {
  if (!pendingImpressions.length) return;
  const itemNames = pendingImpressions;
  pendingImpressions = [];
  const payload = JSON.stringify({ itemNames, deviceId: getDeviceId() });
  if (useBeacon && navigator.sendBeacon) {
    navigator.sendBeacon('/api/analytics/menu-item-impressions', new Blob([payload], { type: 'application/json' }));
    return;
  }
  fetch('/api/analytics/menu-item-impressions', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: payload,
  }).catch(() => {});
}

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'hidden') flushPendingImpressions(true);
});

/// Re-observes every rendered `.item` card — called once per renderMenu().
/// Each card is unobserved after its first qualifying impression (50%
/// visible), both so a card scrolled past twice in one visit is only
/// counted once and so the observer's own workload shrinks as you scroll.
function observeItemImpressions() {
  if (impressionObserver) impressionObserver.disconnect();
  if (typeof IntersectionObserver !== 'function') return;

  impressionObserver = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        impressionObserver.unobserve(entry.target);
        const itemEntry = itemsByIndex[Number(entry.target.dataset.index)];
        if (!itemEntry || impressedItemNames.has(itemEntry.item.name)) continue;
        impressedItemNames.add(itemEntry.item.name);
        pendingImpressions.push(itemEntry.item.name);
      }
      if (pendingImpressions.length) {
        clearTimeout(impressionFlushTimer);
        impressionFlushTimer = setTimeout(flushPendingImpressions, 1500);
      }
    },
    { threshold: 0.5 }
  );
  menuContainer.querySelectorAll('.item').forEach((el) => impressionObserver.observe(el));
}

/// Orders placed this session that haven't been marked received yet, keyed
/// by item name — lets the "Order" button turn into "Mark Received" and
/// stay that way across a re-render (e.g. navigating to another menu page).
function getActiveOrders() {
  try {
    return JSON.parse(sessionStorage.getItem('ohana_active_orders') || '{}');
  } catch {
    return {};
  }
}

function setActiveOrder(itemName, orderId) {
  const active = getActiveOrders();
  active[itemName] = orderId;
  sessionStorage.setItem('ohana_active_orders', JSON.stringify(active));
}

function clearActiveOrder(itemName) {
  const active = getActiveOrders();
  delete active[itemName];
  sessionStorage.setItem('ohana_active_orders', JSON.stringify(active));
}

/// Items a guest has picked but not yet sent to staff — keyed by item name,
/// same as active orders. Lets someone add a sushi roll, then navigate to
/// Drinks and add a cocktail, then send everything as one order from
/// wherever they end up. Cleared once the order is actually sent.
function getPendingCart() {
  try {
    return JSON.parse(sessionStorage.getItem('ohana_pending_cart') || '{}');
  } catch {
    return {};
  }
}

function setPendingCartItem(itemName, entry) {
  const cart = getPendingCart();
  cart[itemName] = entry;
  sessionStorage.setItem('ohana_pending_cart', JSON.stringify(cart));
  return cart;
}

function removePendingCartItem(itemName) {
  const cart = getPendingCart();
  delete cart[itemName];
  sessionStorage.setItem('ohana_pending_cart', JSON.stringify(cart));
  return cart;
}

function clearPendingCart() {
  sessionStorage.removeItem('ohana_pending_cart');
}

// The same item can have an order button on both the menu list (.item) and
// in the item-detail modal (.item-modal-overlay) at once — these find every
// instance of a given item's controls so an action taken in either place
// (e.g. adding to cart from the modal) is reflected in the other right away.
function findOrderButtons(itemName) {
  return Array.from(document.querySelectorAll(`.order-btn[data-item-name="${CSS.escape(itemName)}"]`));
}

function findItemContainers(itemName) {
  return findOrderButtons(itemName)
    .map((btn) => btn.closest('.item') || btn.closest('.item-modal-overlay'))
    .filter(Boolean);
}

// Adding an item no longer sends it right away — it just joins the pending
// cart (see sendPendingOrder) so a guest can pick several things across
// however many menu pages before staff are actually notified once.
function addItemToCart(button) {
  const itemName = button.dataset.itemName;
  const itemId = button.dataset.itemId || null;
  const ownContainer = button.closest('.item') || button.closest('.item-modal-overlay');
  const modifierCheckboxes = ownContainer ? Array.from(ownContainer.querySelectorAll('.item-modifiers input')) : [];
  const modifiers = modifierCheckboxes.filter((cb) => cb.checked).map((cb) => cb.dataset.modifierName);

  // Some items (e.g. Extra Sauces — all checkboxes, no meaningful base
  // price) require at least one modifier checked before they can be
  // ordered at all — refuses silently rather than sending a $0 order.
  const modifiersContainer = ownContainer ? ownContainer.querySelector('.item-modifiers') : null;
  if (modifiersContainer && modifiersContainer.dataset.requiresSelection === 'true') {
    const errorEl = modifiersContainer.querySelector('.item-modifiers-error');
    if (!modifiers.length) {
      if (errorEl) errorEl.hidden = false;
      return false;
    }
    if (errorEl) errorEl.hidden = true;
  }

  // Required choice groups (e.g. Shogun Bento's choice of protein) must
  // each have a selection before this can be added — refuses silently
  // rather than sending an order the kitchen can't act on.
  const choiceGroupEls = ownContainer ? Array.from(ownContainer.querySelectorAll('.item-choice-group')) : [];
  const choiceSelections = [];
  let missingChoice = false;
  choiceGroupEls.forEach((groupEl) => {
    const checked = groupEl.querySelector('input:checked');
    const errorEl = groupEl.querySelector('.item-choice-group-error');
    if (!checked) {
      missingChoice = true;
      if (errorEl) errorEl.hidden = false;
      return;
    }
    if (errorEl) errorEl.hidden = true;
    choiceSelections.push(`${groupEl.dataset.groupLabel}: ${checked.value}`);
  });
  if (missingChoice) return false;

  setPendingCartItem(itemName, { itemId, section: window.MENU_SECTION, modifiers: [...modifiers, ...choiceSelections] });
  trackVisit('add-to-order', { itemName });

  findOrderButtons(itemName).forEach((btn) => {
    btn.textContent = 'Added — Tap to Remove';
    btn.classList.add('order-btn-in-cart');
  });
  findItemContainers(itemName).forEach((c) => {
    c.querySelectorAll('.item-modifiers input').forEach((cb) => { cb.disabled = true; });
    c.querySelectorAll('.item-choice-group input').forEach((r) => { r.disabled = true; });
  });
  updateCartBadge();
  return true;
}

function removeItemFromCart(button) {
  const itemName = button.dataset.itemName;
  removePendingCartItem(itemName);

  findOrderButtons(itemName).forEach((btn) => {
    btn.textContent = 'Add to Order';
    btn.classList.remove('order-btn-in-cart');
  });
  findItemContainers(itemName).forEach((c) => {
    c.querySelectorAll('.item-modifiers input').forEach((cb) => { cb.disabled = false; });
    c.querySelectorAll('.item-choice-group input').forEach((r) => { r.disabled = false; });
  });
  updateCartBadge();
}

// Sends every item in the pending cart as its own table order (same
// endpoint as before, just fired together instead of one at a time), then
// flips each item's button straight to "Mark Received" — same end state
// placing them individually always resulted in.
async function sendPendingOrder() {
  const tableId = getTableId();
  const cart = getPendingCart();
  const itemNames = Object.keys(cart);
  // A signed-in customer can send an order with no table at all — the
  // server treats that as a pickup order once it confirms who's logged in
  // (POST /api/table-orders rejects an empty tableId from anyone else).
  if ((!tableId && !customerLoggedIn) || !itemNames.length) return;

  const results = await Promise.all(
    itemNames.map(async (itemName) => {
      const entry = cart[itemName];
      try {
        const response = await fetch('/api/table-orders', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            tableId: tableId || '',
            itemName,
            itemId: entry.itemId,
            section: entry.section,
            modifiers: entry.modifiers,
            deviceId: getDeviceId(),
          }),
        });
        if (!response.ok) throw new Error();
        const order = await response.json();
        return { itemName, ok: true, orderId: order.id };
      } catch {
        return { itemName, ok: false };
      }
    })
  );

  results.forEach((result) => {
    if (!result.ok) return;
    setActiveOrder(result.itemName, result.orderId);
    removePendingCartItem(result.itemName);
    findOrderButtons(result.itemName).forEach((btn) => {
      btn.dataset.orderId = result.orderId;
      btn.textContent = 'Mark Received';
      btn.classList.remove('order-btn-in-cart');
      btn.classList.add('order-btn-active');
    });
  });

  updateCartBadge();
  return results;
}

async function markOrderDelivered(button) {
  const orderId = button.dataset.orderId;
  const itemName = button.dataset.itemName;
  button.disabled = true;
  button.textContent = 'Confirming...';
  try {
    const response = await fetch(`/api/table-orders/${encodeURIComponent(orderId)}/deliver`, { method: 'POST' });
    if (!response.ok) throw new Error();
    clearActiveOrder(itemName);
    findOrderButtons(itemName).forEach((btn) => {
      delete btn.dataset.orderId;
      btn.textContent = 'Add to Order';
      btn.classList.remove('order-btn-active');
      btn.disabled = false;
    });
    findItemContainers(itemName).forEach((c) => {
      c.querySelectorAll('.item-modifiers input').forEach((cb) => {
        cb.disabled = false;
        cb.checked = false;
      });
      c.querySelectorAll('.item-choice-group input').forEach((r) => {
        r.disabled = false;
        r.checked = false;
      });
    });
  } catch {
    button.textContent = 'Failed — tap to retry';
    button.disabled = false;
  }
}

function slugify(value) {
  return String(value)
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/(^-|-$)/g, '');
}

function renderControls(categories) {
  const usedTags = new Set();
  categories.forEach((c) => (c.items || []).forEach((it) => (it.tags || []).forEach((t) => usedTags.add(t))));

  if (categories.length < 2 && !usedTags.size) return;

  const controls = document.createElement('div');
  controls.className = 'menu-controls';
  controls.innerHTML = `
    <input type="search" class="menu-search" id="menu-search" placeholder="Search this menu..." />
    ${
      categories.length > 1
        ? `<div class="menu-jump">${categories.map((c) => `<a href="#cat-${slugify(c.name)}">${escapeHtml(c.name)}</a>`).join('')}</div>`
        : ''
    }
    ${
      usedTags.size
        ? `<div class="tag-filter-chips">
            ${Array.from(usedTags)
              .map((t) => `<button type="button" class="tag-chip" data-tag="${escapeHtml(t)}">${escapeHtml(TAG_LABELS[t] || t)}</button>`)
              .join('')}
          </div>`
        : ''
    }
  `;
  menuContainer.before(controls);

  document.getElementById('menu-search').addEventListener('input', (event) => {
    const query = event.target.value.trim().toLowerCase();
    const resultCount = filterMenu(query);
    renderSearchElsewhere(query, resultCount);
    queueSearchQueryTracking(query, resultCount);
  });

  controls.querySelectorAll('.tag-chip').forEach((chip) => {
    chip.addEventListener('click', () => {
      const tag = chip.dataset.tag;
      activeTagFilter = activeTagFilter === tag ? null : tag;
      controls.querySelectorAll('.tag-chip').forEach((c) => c.classList.toggle('active', c.dataset.tag === activeTagFilter));
      filterMenu(document.getElementById('menu-search').value.trim().toLowerCase());
    });
  });
}

/// Reports what guests actually search for — debounced so a query is only
/// sent once typing pauses (not on every keystroke), and short/empty
/// queries are skipped since a single letter mid-typing isn't a real term.
let searchQueryTrackingTimer = null;
function queueSearchQueryTracking(query, resultCount) {
  clearTimeout(searchQueryTrackingTimer);
  if (query.length < 2) return;
  searchQueryTrackingTimer = setTimeout(() => {
    trackVisit('search', { query, resultCount });
    fetch('/api/analytics/search-query', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query }),
    }).catch(() => {});
  }, 800);
}

/// The whole menu as loaded (every section), so a search can point to a dish
/// that's on another page. Guests on Happy Hour searched "nabeyaki udon",
/// found nothing, and had to find the Food menu themselves.
let fullMenuData = null;
const SECTION_PAGES = {
  menu: ['/menu', 'Food menu'],
  sushi: ['/sushi', 'Sushi menu'],
  drinks: ['/drinks', 'Drinks menu'],
  happy_hour: ['/happy-hour', 'Happy Hour menu'],
};

/// When this page has fewer than 3 matches, lists matching dishes from the
/// other menus, each linking to that page with the search filled in.
function renderSearchElsewhere(query, resultCount) {
  let box = document.getElementById('search-elsewhere');
  if (!box) {
    box = document.createElement('div');
    box.id = 'search-elsewhere';
    box.className = 'search-elsewhere';
    box.setAttribute('role', 'status');
    menuContainer.before(box);
  }
  const matches = [];
  if (fullMenuData && query.length >= 2 && resultCount < 3) {
    for (const category of fullMenuData.categories || []) {
      if (category.section === window.MENU_SECTION || !SECTION_PAGES[category.section]) continue;
      for (const item of category.items || []) {
        if (item.available === false) continue;
        if (`${item.name} ${item.description || ''}`.toLowerCase().includes(query)) {
          matches.push({ item, section: category.section });
        }
      }
    }
  }
  if (!matches.length) {
    box.hidden = true;
    box.innerHTML = '';
    return;
  }
  box.hidden = false;
  box.innerHTML = `
    <p>${resultCount === 0 ? 'Not on this page, but we have it on another menu:' : 'Also on our other menus:'}</p>
    <ul>
      ${matches
        .slice(0, 6)
        .map(({ item, section }) => {
          const [path, label] = SECTION_PAGES[section];
          return `<li><a href="${path}?q=${encodeURIComponent(query)}">${escapeHtml(item.name)}</a> <span class="hint">${label}</span></li>`;
        })
        .join('')}
    </ul>
  `;
}

/// A `?q=` on the URL (from a "found on another menu" link) fills in and
/// runs the search on load.
/// A `?item=<id>` on the URL (a shared dish link, via /dish/<id>) opens that
/// dish's details on load.
function openItemFromUrl() {
  const id = new URLSearchParams(window.location.search).get('item');
  if (!id) return false;
  const index = itemsByIndex.findIndex((entry) => entry.item.id === id);
  if (index === -1) return false;
  openItemModal(index);
  return true;
}

// share.js (the share sheet / copy-link helper) isn't on every menu page's
// script list, so load it once here.
if (!window.ohanaShare && !document.querySelector('script[src="/share.js"]')) {
  const shareScript = document.createElement('script');
  shareScript.src = '/share.js';
  document.head.appendChild(shareScript);
}

function applySearchFromUrl() {
  const query = new URLSearchParams(window.location.search).get('q');
  const input = document.getElementById('menu-search');
  if (!query || !input) return;
  input.value = query;
  input.dispatchEvent(new Event('input'));
}

/// Returns how many items matched, so a search that found nothing can be
/// reported as such (see the empty-search report on /qr-insights.html).
function filterMenu(query) {
  const categories = menuContainer.querySelectorAll('.category');
  let anyVisible = false;
  let matchCount = 0;

  categories.forEach((category) => {
    const items = category.querySelectorAll('.item');
    let categoryHasMatch = false;

    items.forEach((item) => {
      const haystack = item.dataset.search || '';
      const matchesQuery = !query || haystack.includes(query);
      const itemTags = (item.dataset.tags || '').split(',').filter(Boolean);
      const matchesTag = !activeTagFilter || itemTags.includes(activeTagFilter);
      const matches = matchesQuery && matchesTag;
      item.classList.toggle('item-hidden', !matches);
      if (matches) {
        categoryHasMatch = true;
        matchCount += 1;
      }
    });

    category.classList.toggle('category-hidden', !categoryHasMatch);
    if (categoryHasMatch) anyVisible = true;
  });

  let noResults = menuContainer.querySelector('.no-results');
  if (!anyVisible) {
    if (!noResults) {
      noResults = document.createElement('p');
      noResults.className = 'error no-results';
      noResults.textContent = 'No items match your search.';
      menuContainer.appendChild(noResults);
    }
  } else if (noResults) {
    noResults.remove();
  }
  return matchCount;
}

function injectMenuSchema(categories, tableId) {
  const existing = document.getElementById('menu-schema');
  if (existing) existing.remove();

  const schema = {
    '@context': 'https://schema.org',
    '@type': 'Menu',
    hasMenuSection: categories.map((category) => ({
      '@type': 'MenuSection',
      name: category.name,
      hasMenuItem: (category.items || []).map((item) => {
        const menuItem = {
          '@type': 'MenuItem',
          name: item.name,
        };
        if (item.description) menuItem.description = item.description;
        // Same rule as the visible price: only include it in the page's
        // structured data (what search engines index) when a table's QR
        // code has actually been scanned — otherwise it'd leak into search
        // results even with prices hidden on the page itself.
        if (item.price != null && tableId) {
          menuItem.offers = {
            '@type': 'Offer',
            price: item.price,
            priceCurrency: 'USD',
          };
        }
        return menuItem;
      }),
    })),
  };

  const script = document.createElement('script');
  script.type = 'application/ld+json';
  script.id = 'menu-schema';
  script.textContent = JSON.stringify(schema);
  document.head.appendChild(script);
}

// Shared between the inline card and the detail modal, so a change to one
// doesn't quietly drift from the other. Returns just the inner content of
// the `.item-modifiers` wrapper (checkboxes + an optional "must pick one"
// error message) — the wrapper itself carries `data-requires-selection`
// so addItemToCart knows whether to enforce it.
function renderModifiersInnerMarkup(item, orderLocked) {
  const modifiers = item.modifiers || [];
  const checkboxesMarkup = modifiers
    .map(
      (m) => `
    <label class="item-modifier-checkbox">
      <input type="checkbox" data-modifier-name="${escapeHtml(m.name)}" data-modifier-price="${m.priceDelta}" ${orderLocked ? 'disabled' : ''} />
      ${escapeHtml(m.name)} (+$${Number(m.priceDelta).toFixed(2)})
    </label>
  `
    )
    .join('');
  const errorMarkup = item.requiresModifierSelection
    ? '<p class="item-modifiers-error" hidden>Please select at least one.</p>'
    : '';
  return checkboxesMarkup + errorMarkup;
}

// A required, mutually-exclusive choice bundled into one dish (e.g. Shogun
// Bento's "your choice of chicken or beef teriyaki") — radio buttons, not
// checkboxes, since exactly one option must be picked and none of them
// change the price. `namePrefix` keeps each rendered instance's radio
// `name` attributes from colliding with the same item shown elsewhere on
// the page (e.g. both the inline card and the detail modal at once).
function renderChoiceGroupsMarkup(item, tableId, soldOut, orderLocked, namePrefix) {
  const groups = item.choiceGroups || [];
  if (soldOut || !groups.length) return '';
  return `
    <div class="item-choice-groups staff-revealable-extras" ${tableId ? '' : 'hidden'}>
      ${groups
        .map(
          (g) => `
        <div class="item-choice-group" data-group-id="${escapeHtml(g.id)}" data-group-label="${escapeHtml(g.label)}">
          <p class="item-choice-group-label">${escapeHtml(g.label)}</p>
          ${g.options
            .map(
              (option) => `
            <label class="item-choice-option">
              <input type="radio" name="choice-${escapeHtml(namePrefix)}-${escapeHtml(g.id)}" value="${escapeHtml(option)}" ${orderLocked ? 'disabled' : ''} />
              ${escapeHtml(option)}
            </label>
          `
            )
            .join('')}
          <p class="item-choice-group-error" hidden>Please make a selection.</p>
        </div>
      `
        )
        .join('')}
    </div>
  `;
}

function renderMenu(data) {
  const categories = (data.categories || []).filter((c) => c.section === window.MENU_SECTION);

  if (!categories.length) {
    menuContainer.innerHTML = '<p class="error">No menu items were found.</p>';
    return;
  }

  itemsByIndex = [];
  const tableId = getTableId();
  const priceView = getPriceViewFlag();
  // A signed-in customer can order without a table at all (pickup) — see
  // sendPendingOrder(). Everywhere below that gates ordering/price/extras
  // on tableId also allows this. The order system itself is also gated on
  // orderSystemPhase — see checkOrderSystemPhase() — so during the
  // menu-only/ready-to-order rollout phases nobody can order regardless of
  // how they got here; prices still show off tableId alone (unaffected).
  const canOrder = orderSystemPhase === 'fullOrdering' && (Boolean(tableId) || customerLoggedIn);
  const activeOrders = canOrder ? getActiveOrders() : {};
  const pendingCart = canOrder ? getPendingCart() : {};

  menuContainer.innerHTML = categories
    .map((category) => {
      const noteMarkup = category.note ? `<p class="category-note">${escapeHtml(category.note)}</p>` : '';
      const itemMarkup = (category.items || [])
        .map((item) => {
          const index = itemsByIndex.length;
          itemsByIndex.push({ item, categoryName: category.name });

          // Prices only show once a table's QR code has been scanned this
          // session (Yosh's call — browsing the public site shouldn't show
          // prices at all, only ordering from an actual table) — or via the
          // front-door "browse while you wait" QR (priceView), which shows
          // real prices without unlocking ordering at all. Rendered hidden
          // rather than omitted so logged-in staff can still reveal it (see
          // revealStaffOnlyElementsIfLoggedIn) to check their edits.
          const priceMarkup =
            item.price != null
              ? `<div class="price staff-revealable-price" data-base-price="${item.price}" ${canOrder || priceView ? '' : 'hidden'}>$${Number(item.price).toFixed(2)}</div>`
              : '';
          const featuredImage = (item.images || [])[0];
          const imageMarkup = featuredImage
            ? `<img class="item-photo" src="${escapeHtml(sizedPhotoUrl(featuredImage, 480))}" data-full="${escapeHtml(featuredImage)}" alt="${escapeHtml(item.name)}" loading="lazy" />`
            : '';
          const searchText = `${item.name} ${item.description || ''}`.toLowerCase();
          const tags = item.tags || [];
          const tagsMarkup = tags.length
            ? `<div class="item-tags">${tags.map((t) => `<span class="item-tag-badge">${escapeHtml(TAG_LABELS[t] || t)}</span>`).join('')}</div>`
            : '';
          const specialBadge = item.featured ? '<span class="special-badge">&#9733; Today\'s Special</span>' : '';
          const deal = todayDealFor(item.name);
          const dealBadge = deal ? `<span class="deal-badge">${escapeHtml(deal.title)} &middot; ${escapeHtml(deal.deal)}</span>` : '';
          const soldOut = item.available === false;
          const soldOutBadge = soldOut ? '<span class="sold-out-badge">Sold Out Today</span>' : '';
          const editLink = item.id
            ? `<a class="staff-edit-link" href="/edit-item.html?id=${encodeURIComponent(item.id)}" hidden>Edit</a>`
            : '';
          const activeOrderId = activeOrders[item.name];
          const inCart = !activeOrderId && Boolean(pendingCart[item.name]);
          const orderLocked = Boolean(activeOrderId) || inCart;
          let orderBtnClass = 'order-btn';
          let orderBtnLabel = 'Add to Order';
          if (activeOrderId) {
            orderBtnClass = 'order-btn order-btn-active';
            orderBtnLabel = 'Mark Received';
          } else if (inCart) {
            orderBtnClass = 'order-btn order-btn-in-cart';
            orderBtnLabel = 'Added — Tap to Remove';
          }
          const orderButton =
            canOrder && !soldOut
              ? `<button type="button" class="${orderBtnClass}" data-item-name="${escapeHtml(item.name)}" data-item-id="${escapeHtml(item.id || '')}"${activeOrderId ? ` data-order-id="${escapeHtml(activeOrderId)}"` : ''}>${orderBtnLabel}</button>`
              : '';
          const modifiers = item.modifiers || [];
          // Rendered whenever the item has any, not just once a table's QR
          // is scanned — a logged-in staff member previewing the menu
          // should see what add-ons exist here, same as they already see
          // prices (staff-revealable-extras, revealed by
          // revealStaffOnlyElementsIfLoggedIn once login is confirmed).
          const modifiersMarkup =
            !soldOut && modifiers.length
              ? `<div class="item-modifiers staff-revealable-extras" data-requires-selection="${item.requiresModifierSelection ? 'true' : 'false'}" ${canOrder ? '' : 'hidden'}>
                  ${renderModifiersInnerMarkup(item, orderLocked)}
                </div>`
              : '';
          const choiceGroupsMarkup = renderChoiceGroupsMarkup(item, canOrder, soldOut, orderLocked, `item-${index}`);
          // Nothing on the card previously signaled it was tappable besides
          // a CSS cursor, which mobile (70%+ of traffic, arriving via a
          // table QR scan) never sees — so there was no visible invitation
          // to open the detail view at all. This hint plus the photo/name
          // both being real tap targets is the fix; role="button" +
          // tabindex make the card keyboard-operable too, which it wasn't
          // before (see the keydown handler below).
          const tapHintMarkup = soldOut ? '' : `<p class="item-tap-hint" aria-hidden="true">Tap for details <span class="item-tap-hint-arrow">&rsaquo;</span></p>`;
          return `
            <article class="item${soldOut ? ' item-sold-out' : ''}" data-search="${escapeHtml(searchText)}" data-index="${index}" data-tags="${escapeHtml(tags.join(','))}" role="button" tabindex="0" aria-label="View details for ${escapeHtml(item.name)}">
              ${imageMarkup}
              <div class="item-body">
                ${soldOutBadge}${specialBadge}${dealBadge}
                <h3>${escapeHtml(item.name)}</h3>
                ${item.description ? `<p>${escapeHtml(item.description)}</p>` : ''}
                ${tagsMarkup}
                ${tapHintMarkup}
                ${modifiersMarkup}
                ${choiceGroupsMarkup}
              </div>
              ${priceMarkup}
              ${orderButton}
              ${editLink}
            </article>
          `;
        })
        .join('');

      return `
        <section class="category" id="cat-${slugify(category.name)}">
          <h2>${escapeHtml(category.name)}</h2>
          ${noteMarkup}
          <div class="items">${itemMarkup}</div>
        </section>
      `;
    })
    .join('');

  renderControls(categories);
  renderOrderingHint(canOrder);
  injectMenuSchema(categories, tableId);
  updateCartBadge();
  observeItemImpressions();
}

// A one-time orientation for guests actively at a table (tableId set) —
// separate from renderControls, which skips itself entirely on a
// single-category/no-tags menu page and shouldn't gate this too.
function renderOrderingHint(canOrder) {
  const existing = document.getElementById('ordering-hint');
  if (existing) existing.remove();
  if (!canOrder) return;

  const hint = document.createElement('p');
  hint.id = 'ordering-hint';
  hint.className = 'hint ordering-hint';
  hint.innerHTML =
    'Tap <strong>Add to Order</strong> on anything you\'d like, from any menu page — then tap <strong>Review &amp; Send</strong> (bottom-left) once you\'re done picking.';
  if (window.MENU_SECTION === 'sushi') {
    hint.innerHTML += ' <a href="/rewards">Every sushi order earns a punch toward a free roll — join our Rewards program.</a>';
  }
  menuContainer.before(hint);
}

function ensureItemModal() {
  let modal = document.getElementById('item-modal-overlay');
  if (modal) return modal;

  modal = document.createElement('div');
  modal.id = 'item-modal-overlay';
  modal.className = 'item-modal-overlay';
  modal.hidden = true;
  modal.innerHTML = `
    <div class="item-modal">
      <button type="button" class="item-modal-close" aria-label="Close">&times;</button>
      <div class="item-modal-gallery" hidden></div>
      <p class="item-modal-category"></p>
      <span class="sold-out-badge item-modal-sold-out" hidden>Sold Out Today</span>
      <h3 class="item-modal-name"></h3>
      <div class="item-modal-price price"></div>
      <p class="item-modal-desc"></p>
      <div class="item-tags item-modal-tags"></div>
      <div class="item-modifiers item-modal-modifiers" hidden></div>
      <div class="item-modal-choice-groups"></div>
      <button type="button" class="order-btn item-modal-order-btn" hidden></button>
      <div class="item-modal-social">
        <button type="button" class="cta-button secondary item-modal-share">Share this dish</button>
        <p class="tag-us-line">Post your plate and tag <strong>@ohanabelltown</strong>, then <a href="/rewards">send it to us for a bonus punch</a>.</p>
      </div>
      <div class="item-modal-google-section" hidden>
        <p class="item-modal-google-label"></p>
        <div class="item-modal-google-strip"></div>
      </div>
    </div>
  `;
  document.body.appendChild(modal);

  modal.addEventListener('click', (event) => {
    if (event.target === modal) {
      closeItemModal();
      return;
    }
    const orderBtn = event.target.closest('.order-btn');
    if (orderBtn) {
      if (orderBtn.dataset.orderId) {
        markOrderDelivered(orderBtn);
      } else if (orderBtn.classList.contains('order-btn-in-cart')) {
        removeItemFromCart(orderBtn);
      } else if (addItemToCart(orderBtn)) {
        // Added successfully (not blocked by a missing required
        // add-on/choice selection) — close the modal so the guest lands
        // back on the menu page they were browsing, cart badge updated.
        closeItemModal();
      }
    }
  });
  modal.addEventListener('change', (event) => {
    if (event.target.matches('.item-modifiers input')) {
      updateItemPriceDisplay(modal);
      const errorEl = event.target.closest('.item-modifiers')?.querySelector('.item-modifiers-error');
      if (errorEl) errorEl.hidden = true;
      return;
    }
    if (event.target.matches('.item-choice-group input')) {
      const errorEl = event.target.closest('.item-choice-group')?.querySelector('.item-choice-group-error');
      if (errorEl) errorEl.hidden = true;
    }
  });
  modal.querySelector('.item-modal-close').addEventListener('click', closeItemModal);
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') closeItemModal();
  });

  return modal;
}

let galleryRotationInterval = null;

function closeItemModal() {
  const modal = document.getElementById('item-modal-overlay');
  if (modal) modal.hidden = true;
  if (galleryRotationInterval) {
    clearInterval(galleryRotationInterval);
    galleryRotationInterval = null;
  }
}

async function loadGooglePhotosOnce() {
  if (googlePhotosCache) return googlePhotosCache;
  try {
    const response = await fetch('/api/places-photos');
    googlePhotosCache = response.ok ? await response.json() : [];
  } catch {
    googlePhotosCache = [];
  }
  return googlePhotosCache;
}

async function openItemModal(index) {
  const entry = itemsByIndex[index];
  if (!entry) return;
  const { item, categoryName } = entry;
  const modal = ensureItemModal();

  fetch('/api/analytics/item-view', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: item.name, table: getTableId() }),
  }).catch(() => {});
  recordMenuItemEngagement(item.name, 'details');
  trackVisit('details', { itemName: item.name });

  modal.querySelector('.item-modal-category').textContent = categoryName;
  modal.querySelector('.item-modal-sold-out').hidden = item.available !== false;
  modal.querySelector('.item-modal-name').textContent = item.name;
  modal.querySelector('.item-modal-desc').textContent = item.description || '';
  const shareBtn = modal.querySelector('.item-modal-share');
  shareBtn.hidden = !item.id;
  shareBtn.onclick = () =>
    window.ohanaShare &&
    window.ohanaShare({ title: `${item.name} at Ohana Belltown`, url: `/dish/${encodeURIComponent(item.id)}`, campaign: 'dish', button: shareBtn });

  const priceEl = modal.querySelector('.item-modal-price');
  const showPrice = item.price != null && (Boolean(getTableId()) || staffLoggedIn || getPriceViewFlag() || customerLoggedIn);
  if (item.price != null) {
    priceEl.dataset.basePrice = item.price;
  } else {
    delete priceEl.dataset.basePrice;
  }
  priceEl.textContent = showPrice ? `$${Number(item.price).toFixed(2)}` : '';
  priceEl.hidden = !showPrice;

  const tagsEl = modal.querySelector('.item-modal-tags');
  const tags = item.tags || [];
  tagsEl.innerHTML = tags.map((t) => `<span class="item-tag-badge">${escapeHtml(TAG_LABELS[t] || t)}</span>`).join('');

  const tableId = getTableId();
  const soldOut = item.available === false;
  const activeOrders = getActiveOrders();
  const pendingCart = getPendingCart();
  const activeOrderId = activeOrders[item.name];
  const inCart = !activeOrderId && Boolean(pendingCart[item.name]);
  const orderLocked = Boolean(activeOrderId) || inCart;

  // A signed-in customer can order without a table (pickup) — see
  // sendPendingOrder(). Shown whenever the item has any add-ons/choice
  // groups, same as prices above — a scanned table, a logged-in customer,
  // or a logged-in staff member previewing the menu. Also gated on
  // orderSystemPhase, same reasoning as the main list render above.
  const canOrder = orderSystemPhase === 'fullOrdering' && (Boolean(tableId) || customerLoggedIn);
  const canSeeExtras = canOrder || staffLoggedIn;

  const modifiersEl = modal.querySelector('.item-modal-modifiers');
  const modifiers = item.modifiers || [];
  if (canSeeExtras && !soldOut && modifiers.length) {
    modifiersEl.hidden = false;
    modifiersEl.dataset.requiresSelection = item.requiresModifierSelection ? 'true' : 'false';
    modifiersEl.innerHTML = renderModifiersInnerMarkup(item, orderLocked);
  } else {
    modifiersEl.hidden = true;
    modifiersEl.innerHTML = '';
    delete modifiersEl.dataset.requiresSelection;
  }

  modal.querySelector('.item-modal-choice-groups').innerHTML = renderChoiceGroupsMarkup(item, canSeeExtras, soldOut, orderLocked, 'modal');

  const orderBtnEl = modal.querySelector('.item-modal-order-btn');
  if (canOrder && !soldOut) {
    orderBtnEl.hidden = false;
    orderBtnEl.className = 'order-btn item-modal-order-btn';
    if (activeOrderId) {
      orderBtnEl.classList.add('order-btn-active');
      orderBtnEl.textContent = 'Mark Received';
      orderBtnEl.dataset.orderId = activeOrderId;
    } else if (inCart) {
      orderBtnEl.classList.add('order-btn-in-cart');
      orderBtnEl.textContent = 'Added — Tap to Remove';
      delete orderBtnEl.dataset.orderId;
    } else {
      orderBtnEl.textContent = 'Add to Order';
      delete orderBtnEl.dataset.orderId;
    }
    orderBtnEl.dataset.itemName = item.name;
    orderBtnEl.dataset.itemId = item.id || '';
  } else {
    orderBtnEl.hidden = true;
  }

  if (galleryRotationInterval) {
    clearInterval(galleryRotationInterval);
    galleryRotationInterval = null;
  }

  const gallery = modal.querySelector('.item-modal-gallery');
  const images = item.images || [];
  if (images.length) {
    gallery.hidden = false;
    // The card's 480px copy is almost always already downloaded, so it goes
    // in as the backdrop: something shows the instant the modal opens while
    // the sharper 960px copy loads on top. The first photo is fetched
    // eagerly at high priority so it isn't queued behind card thumbnails
    // still lazy-loading in the list underneath.
    gallery.style.backgroundImage = `url("${sizedPhotoUrl(images[0], 480).replace(/"/g, '%22')}")`;
    gallery.innerHTML = images
      .map(
        (src, i) =>
          `<img class="item-modal-gallery-img${i === 0 ? ' active' : ''}" src="${escapeHtml(sizedPhotoUrl(src, 960))}" data-full="${escapeHtml(src)}" alt="${escapeHtml(item.name)}" ${i === 0 ? 'loading="eager" fetchpriority="high"' : 'loading="lazy"'} />`
      )
      .join('');
    const imgs = gallery.querySelectorAll('img');
    imgs.forEach((imgEl) => {
      imgEl.addEventListener('click', () => window.openLightbox(imgEl.dataset.full, item.name));
    });
    if (imgs.length > 1) {
      let current = 0;
      galleryRotationInterval = setInterval(() => {
        imgs[current].classList.remove('active');
        current = (current + 1) % imgs.length;
        imgs[current].classList.add('active');
      }, 4000);
    }
  } else {
    gallery.hidden = true;
    gallery.style.backgroundImage = '';
    gallery.innerHTML = '';
  }

  modal.hidden = false;

  // With 2+ of its own photos, this dish already has real coverage — show a
  // proper gallery of just those instead of diluting it with generic
  // restaurant photos. Below that, fall back to Google's photos as before,
  // since a bare 0-1-photo item would otherwise have nothing extra to show.
  const googleSection = modal.querySelector('.item-modal-google-section');
  const label = modal.querySelector('.item-modal-google-label');
  const strip = modal.querySelector('.item-modal-google-strip');
  if (images.length >= 2) {
    googleSection.hidden = false;
    label.textContent = 'More photos of this dish:';
    strip.innerHTML = images
      .map(
        (src) => `<img src="${escapeHtml(sizedPhotoUrl(src, 480))}" alt="${escapeHtml(item.name)}" loading="lazy" data-full="${escapeHtml(src)}" data-caption="${escapeHtml(item.name)}" />`
      )
      .join('');
    strip.querySelectorAll('img').forEach((imgEl) => {
      imgEl.addEventListener('click', () => window.openLightbox(imgEl.dataset.full, imgEl.dataset.caption));
    });
  } else {
    const photos = await loadGooglePhotosOnce();
    if (photos.length) {
      googleSection.hidden = false;
      label.textContent = 'More photos from our Google page (general restaurant photos, not necessarily this dish):';
      strip.innerHTML = photos
        .map(
          (p) =>
            `<img src="${escapeHtml(p.url)}" alt="Photo of Ohana Belltown from Google Maps" loading="lazy" data-full="${escapeHtml(p.url)}" data-caption="Photo by ${escapeHtml(p.attributionName)}, via Google" />`
        )
        .join('');
      strip.querySelectorAll('img').forEach((imgEl) => {
        imgEl.addEventListener('click', () => window.openLightbox(imgEl.dataset.full, imgEl.dataset.caption));
      });
    } else {
      googleSection.hidden = true;
    }
  }
}

// Keeps the displayed price in sync with whichever add-ons are checked, so
// a guest sees the real total (and what's driving it) before they order —
// e.g. "$55.10 ($29.00 + Yosh Size $26.10)".
function updateItemPriceDisplay(articleEl) {
  const priceEl = articleEl.querySelector('.price');
  if (!priceEl || priceEl.dataset.basePrice == null) return;
  const basePrice = Number(priceEl.dataset.basePrice);

  const checked = Array.from(articleEl.querySelectorAll('.item-modifiers input:checked'));
  if (!checked.length) {
    priceEl.textContent = `$${basePrice.toFixed(2)}`;
    return;
  }

  const additionsTotal = checked.reduce((sum, cb) => sum + Number(cb.dataset.modifierPrice), 0);
  const breakdown = checked
    .map((cb) => `${cb.dataset.modifierName.replace(/^Add /i, '')} $${Number(cb.dataset.modifierPrice).toFixed(2)}`)
    .join(', ');
  priceEl.textContent = `$${(basePrice + additionsTotal).toFixed(2)} ($${basePrice.toFixed(2)} + ${breakdown})`;
}

menuContainer.addEventListener('change', (event) => {
  if (event.target.matches('.item-modifiers input')) {
    const articleEl = event.target.closest('.item');
    if (articleEl) updateItemPriceDisplay(articleEl);
    const errorEl = event.target.closest('.item-modifiers')?.querySelector('.item-modifiers-error');
    if (errorEl) errorEl.hidden = true;
    return;
  }
  if (event.target.matches('.item-choice-group input')) {
    const errorEl = event.target.closest('.item-choice-group')?.querySelector('.item-choice-group-error');
    if (errorEl) errorEl.hidden = true;
  }
});

menuContainer.addEventListener('click', (event) => {
  const orderBtn = event.target.closest('.order-btn');
  if (orderBtn) {
    if (orderBtn.dataset.orderId) {
      markOrderDelivered(orderBtn);
    } else if (orderBtn.classList.contains('order-btn-in-cart')) {
      removeItemFromCart(orderBtn);
    } else {
      addItemToCart(orderBtn);
    }
    return;
  }
  if (event.target.closest('.staff-edit-link')) {
    return;
  }
  if (event.target.closest('.item-modifiers')) {
    return;
  }
  if (event.target.closest('.item-choice-groups')) {
    return;
  }
  const photo = event.target.closest('.item-photo');
  if (photo) {
    const photoItemEl = photo.closest('.item');
    const entry = photoItemEl && photoItemEl.dataset.index != null ? itemsByIndex[Number(photoItemEl.dataset.index)] : null;
    if (entry) {
      recordMenuItemEngagement(entry.item.name, 'photo');
      trackVisit('photo', { itemName: entry.item.name });
    }
    window.openLightbox(photo.dataset.full || photo.src, photo.alt);
    return;
  }
  const itemEl = event.target.closest('.item');
  if (itemEl && itemEl.dataset.index != null) {
    openItemModal(Number(itemEl.dataset.index));
  }
});

// Keyboard equivalent of the click handler above — only fires when the card
// itself (not a nested button/input, which handles its own Enter/Space) has
// focus, since the card is now a role="button" tabindex="0" element.
menuContainer.addEventListener('keydown', (event) => {
  if (event.key !== 'Enter' && event.key !== ' ') return;
  const itemEl = event.target.closest('.item');
  if (!itemEl || event.target !== itemEl || itemEl.dataset.index == null) return;
  event.preventDefault();
  openItemModal(Number(itemEl.dataset.index));
});

// A floating "Your Order" button (bottom-left, opposite the Feedback tab)
// shown only once the pending cart has something in it — opens a modal to
// review, remove, and finally send everything as one notification to staff.
function ensureCartFab() {
  let btn = document.getElementById('cart-fab-btn');
  if (btn) return btn;
  btn = document.createElement('button');
  btn.type = 'button';
  btn.id = 'cart-fab-btn';
  btn.className = 'cart-fab-btn';
  btn.hidden = true;
  btn.addEventListener('click', openCartModal);
  document.body.appendChild(btn);
  return btn;
}

function updateCartBadge() {
  const cart = getPendingCart();
  const count = Object.keys(cart).length;
  const btn = ensureCartFab();
  if (count) {
    btn.textContent = `🛒 Your Order (${count}) — Review & Send`;
    btn.hidden = false;
  } else {
    btn.hidden = true;
  }
}

function ensureCartModal() {
  let modal = document.getElementById('cart-modal-overlay');
  if (modal) return modal;
  modal = document.createElement('div');
  modal.id = 'cart-modal-overlay';
  modal.className = 'item-modal-overlay';
  modal.hidden = true;
  modal.innerHTML = `
    <div class="item-modal cart-modal">
      <button type="button" class="item-modal-close" aria-label="Close">&times;</button>
      <h3 class="item-modal-name">Your Order</h3>
      <div id="cart-modal-body"></div>
    </div>
  `;
  document.body.appendChild(modal);
  modal.addEventListener('click', (event) => {
    if (event.target === modal) modal.hidden = true;
  });
  modal.querySelector('.item-modal-close').addEventListener('click', () => {
    modal.hidden = true;
  });
  return modal;
}

function renderCartModalBody() {
  const modal = ensureCartModal();
  const body = modal.querySelector('#cart-modal-body');
  const cart = getPendingCart();
  const itemNames = Object.keys(cart);

  if (!itemNames.length) {
    body.innerHTML = `
      <p class="hint">Your order is empty — tap "Add to Order" on anything you'd like, from any menu page.</p>
      <p class="hint"><a href="/order-history">See your past orders →</a></p>
    `;
    return;
  }

  body.innerHTML = `
    <div class="cart-lines">
      ${itemNames
        .map((itemName) => {
          const entry = cart[itemName];
          const modifiersText = entry.modifiers && entry.modifiers.length ? entry.modifiers.join(', ') : '';
          return `
            <div class="cart-line" data-item-name="${escapeHtml(itemName)}">
              <div>
                <div class="cart-line-name">${escapeHtml(itemName)}</div>
                ${modifiersText ? `<div class="cart-line-modifiers hint">${escapeHtml(modifiersText)}</div>` : ''}
              </div>
              <button type="button" class="secondary cart-line-remove" aria-label="Remove ${escapeHtml(itemName)} from your order">&times;</button>
            </div>
          `;
        })
        .join('')}
    </div>
    <p class="hint">${
      getTableId()
        ? "A staff member will come confirm your order — it hasn't been sent to the kitchen yet."
        : "This is a pickup order at the counter, not a table — a staff member will confirm it before it's sent to the kitchen."
    }</p>
    <button type="button" id="send-order-btn">Send Order</button>
    <p id="cart-status" class="status"></p>
  `;

  body.querySelectorAll('.cart-line-remove').forEach((removeBtn) => {
    removeBtn.addEventListener('click', () => {
      const itemName = removeBtn.closest('.cart-line').dataset.itemName;
      removePendingCartItem(itemName);
      const pageBtn = findOrderButtons(itemName).find((btn) => btn.classList.contains('order-btn-in-cart'));
      if (pageBtn) {
        removeItemFromCart(pageBtn);
      } else {
        updateCartBadge();
      }
      renderCartModalBody();
    });
  });

  body.querySelector('#send-order-btn').addEventListener('click', async () => {
    const sendBtn = body.querySelector('#send-order-btn');
    const statusEl = body.querySelector('#cart-status');
    sendBtn.disabled = true;
    statusEl.textContent = 'Sending...';
    statusEl.classList.remove('status-error', 'status-ok');

    const results = await sendPendingOrder();
    const failed = (results || []).filter((r) => !r.ok);

    if (!results || !results.length) {
      statusEl.textContent = "Couldn't send your order — check your connection and try again.";
      statusEl.classList.add('status-error');
      sendBtn.disabled = false;
      return;
    }

    if (failed.length) {
      statusEl.textContent = `${failed.length} item${failed.length === 1 ? '' : 's'} didn't go through — still in your order below, tap Send Order to retry.`;
      statusEl.classList.add('status-error');
      sendBtn.disabled = false;
      renderCartModalBody();
      return;
    }

    body.innerHTML = `
      <p class="status status-ok" style="font-size: 1rem;">
        ${
          getTableId()
            ? "Staff have been notified that you're ready to order — someone will be by shortly to confirm it."
            : "Staff have been notified — head to the counter and we'll get your pickup order started."
        }
      </p>
      <p class="hint"><a href="/order-history">See your order history →</a></p>
      <button type="button" id="cart-modal-done-btn">Got it</button>
    `;
    body.querySelector('#cart-modal-done-btn').addEventListener('click', () => {
      ensureCartModal().hidden = true;
    });
  });
}

function openCartModal() {
  renderCartModalBody();
  ensureCartModal().hidden = false;
}

async function revealStaffOnlyElementsIfLoggedIn() {
  const links = document.querySelectorAll('.staff-edit-link');
  const prices = document.querySelectorAll('.staff-revealable-price');
  const extras = document.querySelectorAll('.staff-revealable-extras');
  if (!links.length && !prices.length && !extras.length) return;
  try {
    const session = await (window.ohanaSession || fetch('/api/session').then((r) => (r.ok ? r.json() : {})).catch(() => ({})));
    if (session.staff) {
      staffLoggedIn = true;
      links.forEach((link) => { link.hidden = false; });
      prices.forEach((price) => { price.hidden = false; });
      extras.forEach((el) => { el.hidden = false; });
    }
  } catch {
    // stay hidden
  }
}

// A signed-in customer can order without ever scanning a table (pickup at
// the counter — see sendPendingOrder()) — checked in parallel with the menu
// fetch itself, rather than after the fact like staffLoggedIn, since
// (unlike the price reveal) the order button/modifiers/choice groups aren't
// rendered into the DOM at all when there's no table, so there's nothing to
// later un-hide. Resolving this before the first renderMenu() call means
// the ordering UI is right the first time, at the cost of the initial
// render waiting on whichever of the two requests is slower (negligible —
// both are fast, same-origin calls).
let customerLoggedIn = false;
async function checkCustomerLoggedIn() {
  try {
    const session = await (window.ohanaSession || fetch('/api/session').then((r) => (r.ok ? r.json() : {})).catch(() => ({})));
    customerLoggedIn = Boolean(session.customer);
  } catch {
    customerLoggedIn = false;
  }
}

// Which of the 3 rollout phases table ordering is currently in — see
// OrderSystemSettings.swift. Defaults (and fails back) to 'menuOnly', the
// safe/paused state, so a failed fetch never accidentally exposes ordering
// UI that's supposed to be off. Resolved before the first renderMenu() call,
// same reasoning as customerLoggedIn above.
let orderSystemPhase = 'menuOnly';
async function checkOrderSystemPhase() {
  try {
    const response = await fetch('/api/order-system/phase');
    if (!response.ok) return;
    const { phase } = await response.json();
    orderSystemPhase = phase;
  } catch {
    // Stays at the safe default.
  }
}

/// Happy Hour runs Monday–Friday, 3–6pm restaurant time — same rule as
/// HappyHourSchedule.isActive server-side.
function isHappyHourNow() {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', { timeZone: 'America/Los_Angeles', weekday: 'short', hour: 'numeric', hourCycle: 'h23' })
      .formatToParts(new Date())
      .map((p) => [p.type, p.value])
  );
  const hour = Number(parts.hour);
  return ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'].includes(parts.weekday) && hour >= 15 && hour < 18;
}

/// Whether Happy Hour is on right now, from the hours the server works out
/// (window.ohanaHours, in nav.js), which also knows we're closed at 3pm
/// Monday–Thursday; falls back to the plain Mon–Fri 3–6pm rule.
async function happyHourStatus() {
  const hours = window.ohanaHours ? await window.ohanaHours : null;
  if (hours && hours.now) {
    return { on: hours.now.happyHourNow, label: hours.now.happyHourLabel, when: hours.happyHourSummary };
  }
  return { on: isHappyHourNow(), label: null, when: null };
}

/// The QR visit this tab is in (see the visit tracker in nav.js), if any.
function currentQrVisit() {
  try {
    const visit = JSON.parse(sessionStorage.getItem('ohana_qr_visit') || 'null');
    return visit && visit.id ? visit : null;
  } catch {
    return null;
  }
}

/// The note at the top of each menu page. Both QR cards land on whichever
/// menu is on (Happy Hour during Happy Hour, the regular menu otherwise), so
/// this always shows, big and bold, a link to the menu of the card the guest
/// actually scanned when they're on a different page: the "flip the card
/// over" Happy Hour side → the Happy Hour menu; the table side → the full
/// menu. It also says whether Happy Hour prices are on.
async function renderScanCardNotice() {
  const hh = await happyHourStatus();
  const when = hh.when ? escapeHtml(hh.when) : 'Monday&ndash;Friday, 3&ndash;6pm';
  const until = hh.label ? escapeHtml(hh.label.replace(/^Happy Hour /, '')) : 'until 6pm';
  const visit = currentQrVisit();
  const scanned = visit
    ? visit.source === 'happy-hour-card' ? 'happy_hour' : ['table', 'front-door'].includes(visit.source) ? 'menu' : null
    : null;
  const onPage = window.MENU_SECTION;

  const lines = [];
  let button = null;
  if (scanned === 'happy_hour' && onPage !== 'happy_hour') {
    lines.push(hh.on
      ? `You scanned the <strong>Happy Hour</strong> card, and <strong>Happy Hour is on now</strong>, ${until}.`
      : `You scanned the <strong>Happy Hour</strong> card. Happy Hour prices are <strong>${when}</strong>, so this is our regular menu for now.`);
    button = '<a class="cta-button scan-card-button" href="/happy-hour">View the Happy Hour menu &rarr;</a>';
  } else if (scanned === 'menu' && onPage !== 'menu') {
    lines.push(onPage === 'happy_hour' && hh.on
      ? `<strong>Happy Hour is on now</strong>, ${until}, so you're on the Happy Hour menu. You scanned the <strong>menu</strong> card:`
      : 'You scanned the <strong>menu</strong> card:');
    button = '<a class="cta-button scan-card-button" href="/menu">View the full menu &rarr;</a>';
  } else if (onPage === 'happy_hour') {
    lines.push(hh.on
      ? `<strong>Happy Hour is on now</strong>, ${until}.`
      : `Happy Hour is <strong>${when}</strong>, so these prices aren't on right now. <a href="/menu">See our full menu &rarr;</a>`);
  } else if (hh.on) {
    lines.push(`<strong>Happy Hour is on now</strong>, ${until}. <a href="/happy-hour">See the Happy Hour menu &rarr;</a>`);
  }
  if (!lines.length && !button) return;

  const note = document.createElement('div');
  note.className = `happy-hour-notice${button ? ' scan-card-notice' : ''}`;
  note.setAttribute('role', 'status');
  note.innerHTML = `<p>${lines.join(' ')}</p>${button || ''}`;
  const main = document.querySelector('main.page');
  if (main) main.prepend(note);
  else menuContainer.before(note);
}

/// Today's day-of-week deal(s) (Musubi Monday, Taco Tuesday), from the hours
/// response nav.js already fetched (window.ohanaHours → todayDeals).
let todayDeals = [];
async function loadTodayDeals() {
  const hours = window.ohanaHours ? await window.ohanaHours : null;
  todayDeals = (hours && hours.todayDeals) || [];
}

/// The deal a dish is part of today, if any (for its card badge).
function todayDealFor(itemName) {
  return todayDeals.find((deal) => deal.itemNames.includes(itemName)) || null;
}

/// A `?deal=<id>` on the URL (the popup's "See" button from another page)
/// scrolls to and highlights that deal's first dish on this page.
function revealDealFromUrl() {
  const id = new URLSearchParams(window.location.search).get('deal');
  const deal = id && todayDeals.find((d) => d.id === id);
  if (deal) highlightDealItems(deal);
}

function highlightDealItems(deal) {
  const cards = Array.from(menuContainer.querySelectorAll('article.item')).filter((card) => {
    const entry = itemsByIndex[Number(card.dataset.index)];
    return entry && deal.itemNames.includes(entry.item.name);
  });
  cards.forEach((card) => card.classList.add('deal-highlight'));
  if (cards[0]) cards[0].scrollIntoView({ behavior: 'smooth', block: 'center' });
  return cards.length > 0;
}

/// Which menu page has a deal's dishes (for the popup's "See" button when
/// they aren't on this page).
function pageForDeal(deal) {
  for (const category of (fullMenuData && fullMenuData.categories) || []) {
    if ((category.items || []).some((item) => deal.itemNames.includes(item.name)) && SECTION_PAGES[category.section]) {
      return SECTION_PAGES[category.section][0];
    }
  }
  return '/menu';
}

/// `?yoshi=preview` shows Yoshi whatever the time, for staff to see him.
function yoshiPreviewRequested() {
  return new URLSearchParams(window.location.search).get('yoshi') === 'preview';
}

/// Yoshi, our cartoon mascot: when a guest scans the Happy Hour card
/// outside Happy Hour, he pops up first to say "It's not Happy Hour, brah!"
/// and when it is, then hands over to the usual popup. Once per QR visit.
/// Resolves when the guest closes him.
async function showYoshiNotHappyHour(visit) {
  const preview = yoshiPreviewRequested();
  if (!preview) {
    if (!visit || visit.source !== 'happy-hour-card') return;
    const key = `ohana_yoshi_shown:${visit.id}`;
    try {
      if (sessionStorage.getItem(key)) return;
      sessionStorage.setItem(key, '1');
    } catch {
      return;
    }
  }
  const hh = await happyHourStatus();
  if (hh.on && !preview) return;
  const when = hh.when ? escapeHtml(hh.when) : 'Monday&ndash;Friday, 3&ndash;6pm';

  const overlay = document.createElement('div');
  overlay.className = 'yoshi-overlay';
  overlay.innerHTML = `
    <div class="yoshi-card" role="dialog" aria-modal="true" aria-labelledby="yoshi-says">
      <button type="button" class="yoshi-sound" aria-label="Hear Yosh say it">&#128266;</button>
      <div class="yoshi-stage">
        <p class="yoshi-bubble" id="yoshi-says">It's not Happy Hour, brah!</p>
        ${YOSHI_SVG}
      </div>
      <p class="yoshi-when">Happy Hour is <strong>${when}</strong>. Come back then for the Happy Hour prices. Until then, here's our regular menu.</p>
      <button type="button" class="cta-button yoshi-ok">Shoots, show me the menu</button>
    </div>
  `;
  document.body.appendChild(overlay);
  trackVisit('feature-shown', { itemName: "Yoshi: it's not Happy Hour" });
  const button = overlay.querySelector('.yoshi-ok');
  button.focus({ preventScroll: true });
  const sound = overlay.querySelector('.yoshi-sound');
  sound.addEventListener('click', () => playYoshiLine(true));
  // Phones usually block sound until the guest taps something, so this
  // only plays on its own where the browser allows it; the speaker button
  // always works.
  playYoshiLine(false);

  await new Promise((resolve) => {
    const close = () => {
      overlay.classList.add('yoshi-leaving');
      document.removeEventListener('keydown', onKey);
      setTimeout(() => {
        overlay.remove();
        resolve();
      }, window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 250);
    };
    const onKey = (event) => {
      if (event.key === 'Escape') close();
    };
    document.addEventListener('keydown', onKey);
    button.addEventListener('click', close);
    overlay.addEventListener('click', (event) => {
      if (event.target === overlay) close();
    });
  });
}

/// Yosh's own recording of the line, if it's been added to the site
/// (Public/audio/yoshi-not-happy-hour.m4a). Until then the speaker button
/// reads the line aloud with the phone's built-in voice.
const YOSHI_AUDIO_URL = '/audio/yoshi-not-happy-hour.m4a';
let yoshiAudio = null;
let yoshiAudioAvailable = null;

async function playYoshiLine(tapped) {
  if (yoshiAudioAvailable === null) {
    yoshiAudioAvailable = fetch(YOSHI_AUDIO_URL, { method: 'HEAD' }).then((r) => r.ok).catch(() => false);
  }
  if (await yoshiAudioAvailable) {
    try {
      yoshiAudio = yoshiAudio || new Audio(YOSHI_AUDIO_URL);
      yoshiAudio.currentTime = 0;
      await yoshiAudio.play();
    } catch {
      // The browser wants a tap first; the speaker button will do it.
    }
    return;
  }
  if (!tapped || !('speechSynthesis' in window)) return;
  const line = new SpeechSynthesisUtterance("It's not Happy Hour, brah!");
  line.rate = 0.95;
  line.pitch = 0.8;
  window.speechSynthesis.cancel();
  window.speechSynthesis.speak(line);
}

/// Yoshi: a cartoon of Ohana's founder Kyle "Yosh" Yoshimura (drawn from
/// photos of him): purple OHANA cap, clear-framed glasses, gray stubble
/// beard, big grin, pink hibiscus aloha shirt and a flower lei, throwing a shaka. Drawn here (no image to load) so he appears instantly; the
/// animation (bounce in, waving shaka, head shake) is in style.css.
const YOSHI_SVG = `
  <svg class="yoshi" viewBox="0 0 200 220" role="img" aria-label="Yoshi in his purple OHANA cap and glasses, grinning, shaking his head and throwing a shaka">
    <g class="yoshi-body">
      <path d="M40 220 C40 160 70 140 100 140 C130 140 160 160 160 220 Z" fill="#e8467c"/>
      <ellipse cx="58" cy="196" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(-30 58 196)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(0 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(72 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(144 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(216 66 186)"/><ellipse cx="66" cy="179.9" rx="4.6" ry="6.6" fill="#ffd166" transform="rotate(288 66 186)"/><circle cx="66" cy="186" r="2.4" fill="#ffd166"/><ellipse cx="140" cy="206" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(25 140 206)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(0 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(72 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(144 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(216 132 198)"/><ellipse cx="132" cy="191.4" rx="5.0" ry="7.2" fill="#fff3c4" transform="rotate(288 132 198)"/><circle cx="132" cy="198" r="2.6" fill="#ffd166"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(0 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(72 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(144 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(216 96 212)"/><ellipse cx="96" cy="207.6" rx="3.4" ry="4.8" fill="#ffd166" transform="rotate(288 96 212)"/><circle cx="96" cy="212" r="1.8" fill="#ffd166"/><ellipse cx="118" cy="182" rx="9" ry="3.5" fill="#2f9e74" transform="rotate(-10 118 182)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(0 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(72 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(144 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(216 52 214)"/><ellipse cx="52" cy="210.2" rx="2.9" ry="4.2" fill="#fff3c4" transform="rotate(288 52 214)"/><circle cx="52" cy="214" r="1.5" fill="#ffd166"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(0 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(72 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(144 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(216 148 176)"/><ellipse cx="148" cy="172.2" rx="2.9" ry="4.2" fill="#ffd166" transform="rotate(288 148 176)"/><circle cx="148" cy="176" r="1.5" fill="#ffd166"/>
      <path d="M100 160 V220" stroke="#c2185b" stroke-width="2"/>
      <circle cx="104" cy="186" r="2.2" fill="#fff"/><circle cx="104" cy="204" r="2.2" fill="#fff"/>
      <path d="M85 140 L100 165 L115 140 Z" fill="#f6f6f4"/>
      <path d="M84 140 L100 162 L88 170 L78 146 Z M116 140 L100 162 L112 170 L122 146 Z" fill="#c2185b"/>
      <g class="yoshi-lei"><g><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 68 148)"/><ellipse cx="68" cy="144.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 68 148)"/><circle cx="68" cy="148" r="1.5" fill="#ffd166"/></g><g><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 76 157)"/><ellipse cx="76" cy="153.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 76 157)"/><circle cx="76" cy="157" r="1.5" fill="#ffd166"/></g><g><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 86 164)"/><ellipse cx="86" cy="160.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 86 164)"/><circle cx="86" cy="164" r="1.5" fill="#ffd166"/></g><g><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 97 168)"/><ellipse cx="97" cy="164.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 97 168)"/><circle cx="97" cy="168" r="1.5" fill="#ffd166"/></g><g><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 108 167)"/><ellipse cx="108" cy="163.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 108 167)"/><circle cx="108" cy="167" r="1.5" fill="#ffd166"/></g><g><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 118 162)"/><ellipse cx="118" cy="158.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 118 162)"/><circle cx="118" cy="162" r="1.5" fill="#ffd166"/></g><g><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 127 155)"/><ellipse cx="127" cy="151.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 127 155)"/><circle cx="127" cy="155" r="1.5" fill="#ffd166"/></g><g><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(0 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(72 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(144 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(216 134 147)"/><ellipse cx="134" cy="143.2" rx="2.9" ry="4.2" fill="#fff" transform="rotate(288 134 147)"/><circle cx="134" cy="147" r="1.5" fill="#ffd166"/></g></g>
    </g>
    <g class="yoshi-arm">
      <path d="M150 168 C168 150 172 130 168 112" stroke="#e8467c" stroke-width="18" stroke-linecap="round" fill="none"/>
      <path d="M160 152 l6 -4 M166 136 l6 -2" stroke="#ffd166" stroke-width="4" stroke-linecap="round"/>
      <g class="yoshi-shaka">
        <ellipse cx="168" cy="100" rx="13" ry="12" fill="#dba67c"/>
        <rect x="174" y="72" width="9" height="26" rx="4.5" fill="#dba67c" transform="rotate(28 178 92)"/>
        <rect x="138" y="94" width="24" height="10" rx="5" fill="#dba67c" transform="rotate(-28 160 100)"/>
        <path d="M160 96 H174 M160 102 H174" stroke="#b9845b" stroke-width="2" stroke-linecap="round"/>
      </g>
    </g>
    <g class="yoshi-head">
      <ellipse cx="100" cy="92" rx="54" ry="52" fill="#dba67c"/>
      <ellipse cx="46" cy="96" rx="7" ry="10" fill="#c99168"/>
      <ellipse cx="154" cy="96" rx="7" ry="10" fill="#c99168"/>
      <path d="M48 100 C50 132 72 146 100 146 C128 146 150 132 152 100 C146 118 132 126 122 122 C110 130 90 130 78 122 C68 126 54 118 48 100 Z" fill="#a39e97" fill-opacity="0.55"/>
      <ellipse cx="68" cy="110" rx="7" ry="4" fill="#e88a7a" fill-opacity="0.45"/>
      <ellipse cx="132" cy="110" rx="7" ry="4" fill="#e88a7a" fill-opacity="0.45"/>
      <path d="M97 98 Q100 108 104 106" stroke="#b9845b" stroke-width="3" stroke-linecap="round" fill="none"/>
      <path d="M78 114 Q100 104 122 114 Q112 111 100 112 Q88 111 78 114 Z" fill="#8f8c87"/>
      <path class="yoshi-mouth" d="M76 116 Q100 146 124 116 Q100 122 76 116 Z" fill="#7a2e22"/>
      <path d="M79 117 Q100 122 121 117 L119 124 Q100 128 81 124 Z" fill="#ffffff"/>
      <ellipse cx="100" cy="133" rx="8" ry="3.5" fill="#e0707a"/>
      <path d="M70 78 Q80 73 90 77 M110 77 Q120 73 130 78" stroke="#6b6660" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <path d="M74 92 Q81 85 88 92 M112 92 Q119 85 126 92" stroke="#2b1d16" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <rect x="64" y="80" width="32" height="24" rx="7" fill="#ffffff" fill-opacity="0.28" stroke="#c4c8cc" stroke-width="3.5"/>
      <rect x="104" y="80" width="32" height="24" rx="7" fill="#ffffff" fill-opacity="0.28" stroke="#c4c8cc" stroke-width="3.5"/>
      <path d="M69 85 L75 85 M109 85 L115 85" stroke="#fff" stroke-width="2.5" stroke-linecap="round"/>
      <path d="M96 88 Q100 85 104 88 M64 86 L48 84 M136 86 L152 84" stroke="#c4c8cc" stroke-width="3.5" stroke-linecap="round" fill="none"/>
      <g class="yoshi-hat">
        <path d="M46 72 C46 18 154 18 154 72 Z" fill="#7a3fc6"/>
        <path d="M62 50 C68 38 80 32 92 30" stroke="#9a66dc" stroke-width="5" stroke-linecap="round" fill="none"/>
        <path d="M100 26 V72 M70 32 Q80 50 76 72 M130 32 Q120 50 124 72" stroke="#6431a8" stroke-width="2" fill="none"/>
        <circle cx="100" cy="24" r="4.5" fill="#6431a8"/>
        <text x="100" y="63" text-anchor="middle" font-family="'Nunito Sans', 'Arial Rounded MT Bold', Arial, sans-serif" font-size="20" font-weight="800" fill="#fff" letter-spacing="1">OHANA</text>
        <path d="M40 72 Q100 62 160 72 Q162 82 100 82 Q38 82 40 72 Z" fill="#6431a8"/>
        <path d="M46 74 Q100 66 154 74" stroke="#53288d" stroke-width="2" fill="none"/>
      </g>
    </g>
  </svg>
`;

/// "Try our ___" popup for guests who arrived by QR code: once per QR visit
/// per menu page, it features one of this page's items that has a scan
/// pitch (set per item in the item editor; chosen by the owner as the most
/// profitable dishes), picked at random, with the others offered as "Also
/// try" buttons. Shown/tapped are tracked on the QR visit, so QR Insights
/// can show whether the popup turns into orders.
async function showScanFeaturePopup() {
  const visit = currentQrVisit();
  if (!visit && !yoshiPreviewRequested()) return;
  await showYoshiNotHappyHour(visit);
  if (!visit) return;
  let storageWorks = true;
  const seen = (key) => {
    try {
      return Boolean(sessionStorage.getItem(key));
    } catch {
      storageWorks = false;
      return true;
    }
  };
  const mark = (key) => {
    try {
      sessionStorage.setItem(key, '1');
    } catch {}
  };

  // Today's deal (Musubi Monday…): once per QR visit, on whichever menu page
  // the guest sees first.
  const dealKey = `ohana_deal_shown:${visit.id}`;
  const deal = !seen(dealKey) && todayDeals.length ? todayDeals[0] : null;

  // The "Try our ___" pitch: once per QR visit per menu page. The Happy Hour
  // pitches mention Happy Hour prices, so not on that page outside it.
  const shownKey = `ohana_scan_feature_shown:${visit.id}:${window.MENU_SECTION}`;
  const pitchAllowed = !(window.MENU_SECTION === 'happy_hour' && !(await happyHourStatus()).on);
  const featured = pitchAllowed && !seen(shownKey)
    ? itemsByIndex.map((entry, index) => ({ ...entry, index })).filter(({ item }) => item.scanPitch && item.available !== false)
    : [];
  if (!storageWorks || (!deal && !featured.length)) return;
  if (deal) mark(dealKey);
  if (featured.length) mark(shownKey);

  const pick = featured.length ? featured[Math.floor(Math.random() * featured.length)] : null;
  const others = pick ? featured.filter((f) => f !== pick) : [];
  const item = pick ? pick.item : null;
  const showPrice = item && item.price != null && (Boolean(getTableId()) || getPriceViewFlag() || customerLoggedIn);
  let photo = item ? (item.images || [])[0] : null;
  let photoAlt = item ? item.name : '';
  if (deal) {
    const dealItem = ((fullMenuData && fullMenuData.categories) || [])
      .flatMap((c) => c.items || [])
      .find((i) => deal.itemNames.includes(i.name) && (i.images || []).length);
    if (dealItem) {
      photo = dealItem.images[0];
      photoAlt = dealItem.name;
    }
  }

  const dealMarkup = deal
    ? `
      <div class="scan-deal">
        <p class="scan-deal-eyebrow">Today only</p>
        <h2 id="scan-feature-title">${escapeHtml(deal.title)}</h2>
        <p class="scan-deal-price">${escapeHtml(deal.deal)}</p>
        ${deal.details ? `<p class="scan-deal-details">${escapeHtml(deal.details)}</p>` : ''}
        <button type="button" class="cta-button scan-deal-see">See the ${escapeHtml(deal.title)} dishes</button>
      </div>
    `
    : '';
  const pitchMarkup = item
    ? `
      ${deal ? '<hr class="scan-feature-divider" />' : '<p class="scan-feature-eyebrow">Aloha! Before you order&hellip;</p>'}
      <${deal ? 'h3' : 'h2'} ${deal ? '' : 'id="scan-feature-title"'} class="scan-feature-try">Try our ${escapeHtml(item.name)}</${deal ? 'h3' : 'h2'}>
      <p class="scan-feature-pitch">${escapeHtml(item.scanPitch)}</p>
      ${showPrice ? `<p class="scan-feature-price">$${Number(item.price).toFixed(2)}</p>` : ''}
      <div class="scan-feature-actions">
        <button type="button" class="cta-button ${deal ? 'secondary ' : ''}scan-feature-see">See ${escapeHtml(item.name)}</button>
      </div>
    `
    : '';

  const overlay = document.createElement('div');
  overlay.className = 'scan-feature-overlay';
  overlay.innerHTML = `
    <div class="scan-feature" role="dialog" aria-modal="true" aria-labelledby="scan-feature-title">
      <button type="button" class="scan-feature-close" aria-label="Close">&times;</button>
      ${photo ? `<img class="scan-feature-photo" src="${escapeHtml(sizedPhotoUrl(photo, 960))}" alt="${escapeHtml(photoAlt)}" fetchpriority="high" />` : ''}
      ${dealMarkup}
      ${pitchMarkup}
      <div class="scan-feature-actions">
        <button type="button" class="cta-button secondary scan-feature-dismiss">Maybe later</button>
      </div>
      <p class="tag-us-line">Post your plate and tag <strong>@ohanabelltown</strong> for a <a href="/rewards">bonus punch</a>.</p>
      ${
        others.length
          ? `<div class="scan-feature-others"><span>Also try:</span> ${others
              .map((o) => `<button type="button" class="scan-feature-other" data-index="${o.index}">${escapeHtml(o.item.name)}</button>`)
              .join(' ')}</div>`
          : ''
      }
    </div>
  `;
  document.body.appendChild(overlay);
  // A photo that fails to load is hidden rather than shown as a broken box.
  overlay.querySelector('.scan-feature-photo')?.addEventListener('error', (event) => {
    event.target.hidden = true;
  });
  if (deal) trackVisit('feature-shown', { itemName: `${deal.title} (daily special)` });
  if (item) trackVisit('feature-shown', { itemName: item.name });

  const close = () => {
    overlay.remove();
    document.removeEventListener('keydown', onKey);
  };
  const onKey = (event) => {
    if (event.key === 'Escape') close();
  };
  const open = (entry) => {
    trackVisit('feature-tap', { itemName: entry.item.name });
    close();
    openItemModal(entry.index);
  };
  document.addEventListener('keydown', onKey);
  overlay.addEventListener('click', (event) => {
    if (event.target === overlay) close();
  });
  overlay.querySelector('.scan-feature-close').addEventListener('click', close);
  overlay.querySelector('.scan-feature-dismiss').addEventListener('click', close);
  overlay.querySelector('.scan-feature-see')?.addEventListener('click', () => open(pick));
  overlay.querySelector('.scan-deal-see')?.addEventListener('click', () => {
    trackVisit('feature-tap', { itemName: `${deal.title} (daily special)` });
    close();
    if (!highlightDealItems(deal)) {
      window.location.href = `${pageForDeal(deal)}?deal=${encodeURIComponent(deal.id)}`;
    }
  });
  overlay.querySelectorAll('.scan-feature-other').forEach((btn) => {
    btn.addEventListener('click', () => open(featured.find((f) => f.index === Number(btn.dataset.index))));
  });
  (overlay.querySelector('.scan-deal-see') || overlay.querySelector('.scan-feature-see'))?.focus();
}

async function loadMenu() {
  try {
    const [response] = await Promise.all([fetch('/api/menu'), checkCustomerLoggedIn(), checkOrderSystemPhase(), loadTodayDeals()]);
    if (!response.ok) {
      throw new Error('Unable to load the menu data.');
    }

    const data = await response.json();
    fullMenuData = data;
    renderMenu(data);
    applySearchFromUrl();
    revealDealFromUrl();
    renderScanCardNotice();
    revealStaffOnlyElementsIfLoggedIn();
    // A shared dish link opens that dish; the scan popup would cover it.
    if (!openItemFromUrl()) showScanFeaturePopup();
  } catch (error) {
    menuContainer.innerHTML = `<p class="error">${escapeHtml(error.message)}</p>`;
  }
}

loadMenu();
