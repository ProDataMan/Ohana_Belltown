// "Latest on Instagram" on the home page: the posts staff picked on
// /instagram-admin.html, shown with Instagram's own embed (their script is
// only loaded when there's something to show). Hidden when there are none.
(async () => {
  const section = document.querySelector('[data-instagram-feed]');
  if (!section) return;
  try {
    const response = await fetch('/api/instagram-posts');
    if (!response.ok) return;
    const { posts } = await response.json();
    if (!posts || !posts.length) return;
    const grid = section.querySelector('.instagram-grid');
    grid.innerHTML = posts
      .map((url) => {
        const safe = url.replace(/"/g, '');
        return `<blockquote class="instagram-media" data-instgrm-permalink="${safe}?utm_source=ig_embed" data-instgrm-version="14"><a href="${safe}" target="_blank" rel="noopener">See this post on Instagram</a></blockquote>`;
      })
      .join('');
    section.hidden = false;
    const script = document.createElement('script');
    script.async = true;
    script.src = 'https://www.instagram.com/embed.js';
    document.body.appendChild(script);
  } catch {}
})();
