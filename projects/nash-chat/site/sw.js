// Оболочка приложения в кеше. Версию менять при каждом релизе.
const CACHE = 'dmr-shell-v1';
const SHELL = [
  './', 'index.html', 'offline.html', 'manifest.webmanifest',
  'css/app.css', 'js/app.js', 'js/firebase.js', 'js/firebase-config.js', 'js/pair.js', 'js/chat.js',
  'js/photos.js', 'js/presence.js', 'js/ui.js', 'js/offline.js', 'vendor/firebase.js',
  'icons/icon-192.png', 'icons/icon-512.png', 'icons/maskable-512.png', 'icons/apple-touch-icon.png',
];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  const url = new URL(req.url);
  // Firebase (googleapis, firebasestorage, эмуляторы) и не-GET не трогаем.
  if (req.method !== 'GET' || url.origin !== self.location.origin) return;

  e.respondWith((async () => {
    try {
      const res = await fetch(req);
      if (res.ok) { const c = await caches.open(CACHE); c.put(req, res.clone()); }
      return res;
    } catch (_) {
      const cached = await caches.match(req, { ignoreSearch: true });
      if (cached) return cached;
      if (req.mode === 'navigate') return (await caches.match('index.html')) || (await caches.match('offline.html'));
      return Response.error();
    }
  })());
});
