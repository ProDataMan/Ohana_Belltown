// Staff: the home page's "Latest on Instagram" posts (GET/PUT /api/instagram-posts).
const MAX_INSTAGRAM_POSTS = 6;

function escapeHtmlInstagram(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
}

async function loadInstagramPosts() {
  const response = await fetch('/api/instagram-posts');
  const data = response.ok ? await response.json() : { posts: [] };
  const rows = [];
  for (let i = 0; i < MAX_INSTAGRAM_POSTS; i += 1) {
    rows.push(`<label>Post ${i + 1}${i === 0 ? ' (newest)' : ''}
      <input type="url" class="ig-post" placeholder="https://www.instagram.com/p/..." value="${escapeHtmlInstagram(data.posts[i] || '')}" />
    </label>`);
  }
  document.getElementById('instagram-rows').innerHTML = rows.join('');
}

document.getElementById('instagram-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const status = document.getElementById('instagram-status');
  status.className = 'status';
  status.textContent = 'Saving...';
  const posts = Array.from(document.querySelectorAll('.ig-post')).map((input) => input.value.trim()).filter(Boolean);
  const response = await staffFetch('/api/instagram-posts', {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ posts }),
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    status.className = 'status status-error';
    status.textContent = body.reason || `Couldn't save (${response.status}).`;
    return;
  }
  status.className = 'status status-ok';
  status.textContent = 'Saved.';
  await loadInstagramPosts();
});

loadInstagramPosts();
