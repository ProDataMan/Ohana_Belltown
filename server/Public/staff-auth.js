async function staffFetch(url, options = {}) {
  const response = await fetch(url, options);
  if (response.status === 401) {
    window.location.href = '/login?next=' + encodeURIComponent(window.location.pathname);
  }
  return response;
}

// Which staff pages each role sees in the menus is handled by nav.js
// (OHANA_STAFF_GROUPS); the server enforces the real access rules.
