// A guest's own reservation (/reservation/<token>, the link in their
// confirmation): the details, Add to calendar, and Cancel while it's
// still ahead of them.

(async function () {
  const $ = (id) => document.getElementById(id);
  const token = window.location.pathname.split('/').filter(Boolean).pop();
  const status = $('manage-status');

  function show(r) {
    status.textContent = '';
    status.className = 'status';
    $('manage-details').hidden = false;
    const labels = { requested: 'Requested (we\'ll confirm soon)', confirmed: 'Confirmed', seated: 'Seated, enjoy!', cancelled: 'Cancelled', noShow: 'Missed' };
    $('manage-when').textContent = r.whenLabel;
    $('manage-party').textContent = `${r.partySize} ${r.partySize === 1 ? 'guest' : 'guests'} · ${r.name} · ${labels[r.status] || r.status}`;
    $('manage-code').textContent = `Confirmation #${r.code}`;
    $('manage-note').hidden = !r.note;
    $('manage-note').textContent = r.note ? `Note: ${r.note}` : '';
    $('manage-calendar').href = `/api/reservations/manage/${token}/calendar.ics`;
    $('manage-calendar').hidden = r.status === 'cancelled';
    $('manage-cancel').hidden = !r.canCancel;
  }

  try {
    const response = await fetch(`/api/reservations/manage/${encodeURIComponent(token)}`);
    const data = await response.json();
    if (!response.ok) throw new Error(data.reason || "We couldn't find that reservation.");
    show(data);
  } catch (error) {
    status.className = 'status status-error';
    status.textContent = error.message;
    return;
  }

  $('manage-cancel').addEventListener('click', async () => {
    if (!window.confirm('Cancel this reservation?')) return;
    $('manage-cancel').disabled = true;
    try {
      const response = await fetch(`/api/reservations/manage/${encodeURIComponent(token)}/cancel`, { method: 'POST' });
      const data = await response.json();
      if (!response.ok) throw new Error(data.reason || "Couldn't cancel. Please call us.");
      show(data);
      status.className = 'status status-ok';
      status.textContent = "Cancelled. Hope to see you another time!";
    } catch (error) {
      status.className = 'status status-error';
      status.textContent = error.message;
      $('manage-cancel').disabled = false;
    }
  });
})();
