// Fresh copy when online, saved copy otherwise. Also keeps the emoji fonts Flutter downloads.
const NAME = 'pocket-budget';
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('message', (e) => {
  const files = [...new Set(e.data)].filter((u) => new URL(u).origin === location.origin);
  e.waitUntil(caches.open(NAME).then((c) => Promise.all(files.map((u) => c.add(u).catch(() => {})))));
});
self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET') return;
  if (url.origin !== location.origin && url.host !== 'fonts.gstatic.com') return;
  e.respondWith(
    fetch(e.request)
      .then((r) => {
        if (r.ok) {
          const copy = r.clone();
          caches.open(NAME).then((c) => c.put(e.request, copy));
        }
        return r;
      })
      .catch(() => caches.match(e.request, { ignoreSearch: true }).then((r) => r || (e.request.mode === 'navigate' ? caches.match('./') : null) || Response.error())),
  );
});
