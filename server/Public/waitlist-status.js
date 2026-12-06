// A guest's place in line (/waitlist/<token>, where they land after
// joining): their position, how long waits usually run (from Waitlist
// History), "Your table's ready!" once staff text them, and a way to take
// themselves off the list. Refreshes every 20 seconds.

(function () {
  const $ = (id) => document.getElementById(id);
  const token = window.location.pathname.split('/').filter(Boolean).pop();
  let lastState = null;

  function yoshi(pose) {
    $('spot-yoshi').innerHTML = window.ohanaYoshi ? window.ohanaYoshi.svg(`yoshi-mini ${pose}`, '') : '';
  }

  function show(view) {
    $('spot-loading').hidden = true;
    $('spot-body').hidden = false;
    const card = $('spot-card');
    card.dataset.state = view.state;
    const party = `party of ${view.partySize}`;
    if (view.state === 'waiting') {
      yoshi('yoshi-cheer');
      $('spot-big').textContent = view.position === 1 ? "You're next!" : `#${view.position} in line`;
      $('spot-line').textContent = `${view.name}, ${party}`;
      $('spot-hint').textContent = view.typicalWaitMinutes
        ? `Waits lately have been about ${view.typicalWaitMinutes} minutes. We'll text you when your table's ready.`
        : "We'll text you when your table's ready.";
      $('spot-leave').hidden = false;
    } else if (view.state === 'ready') {
      yoshi('yoshi-cheer');
      $('spot-big').textContent = "Your table's ready, brah!";
      $('spot-line').textContent = `${view.name}, ${party}: come on in and see the host.`;
      $('spot-hint').textContent = 'We hold tables for about 10 minutes.';
      $('spot-leave').hidden = false;
      if (lastState && lastState !== 'ready' && navigator.vibrate) navigator.vibrate([200, 100, 200]);
    } else if (view.state === 'seated') {
      yoshi('yoshi-cheer');
      $('spot-big').textContent = "You're seated. Enjoy!";
      $('spot-line').textContent = `${view.name}, ${party}`;
      $('spot-hint').textContent = '';
      $('spot-leave').hidden = true;
    } else {
      yoshi('yoshi-shrug');
      $('spot-big').textContent = "You're off the waitlist";
      $('spot-line').textContent = `${view.name}, ${party}`;
      $('spot-hint').innerHTML = 'Still want a table? <a href="/waitlist">Join again</a> or call us.';
      $('spot-leave').hidden = true;
    }
    lastState = view.state;
  }

  async function refresh() {
    try {
      const response = await fetch(`/api/waitlist/guest/${encodeURIComponent(token)}`);
      const data = await response.json();
      if (!response.ok) throw new Error(data.reason || "We couldn't find your spot.");
      show(data);
    } catch (error) {
      $('spot-loading').hidden = false;
      $('spot-loading').className = 'status status-error';
      $('spot-loading').textContent = error.message;
    }
  }

  $('spot-leave').addEventListener('click', async () => {
    if (!window.confirm('Take yourself off the waitlist?')) return;
    const response = await fetch(`/api/waitlist/guest/${encodeURIComponent(token)}/leave`, { method: 'POST' });
    if (response.ok) show(await response.json());
  });

  refresh();
  setInterval(() => {
    if (document.visibilityState === 'visible' && lastState !== 'seated' && lastState !== 'gone') refresh();
  }, 20000);
})();
