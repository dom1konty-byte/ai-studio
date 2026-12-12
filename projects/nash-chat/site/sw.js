// Оболочка приложения в кеше. Версию менять при каждом релизе.
const CACHE = 'dmr-shell-v2';
const NET_TIMEOUT_MS = 3500; // нет ответа сети за это время — отдаём кеш
const SHELL = [
  './', 'index.html', 'offline.html', 'manifest.webmanifest',
  'css/app.css', 'js/app.js', 'js/firebase.js', 'js/firebase-config.js', 'js/pair.js', 'js/chat.js',
  'js/photos.js', 'js/presence.js', 'js/ui.js', 'js/offline.js', 'vendor/firebase.js',
  'icons/icon-192.png', 'icons/icon-512.png', 'icons/maskable-512.png', 'icons/apple-touch-icon.png',
];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL.map((u) => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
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
    // cache:'reload' — обходим HTTP-кеш браузера, чтобы не смешивать старый и новый код
    const net = fetch(req, { cache: 'reload' }).then((res) => {
      if (res.status === 200) {
        const copy = res.clone();
        const save = caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {});
        try { e.waitUntil(save); } catch (_) { /* событие уже закончилось: запись всё равно идёт */ }
      }
      return res;
    });
    net.catch(() => {}); // ошибку обработает await ниже; не оставляем «необработанный» промис
    const timeout = new Promise((resolve) => setTimeout(() => resolve(null), NET_TIMEOUT_MS));
    try {
      const res = await Promise.race([net, timeout]);
      if (res) return res;
      const cached = await caches.match(req, { ignoreSearch: true });
      return cached || await net; // кеша нет — ждём сеть дальше
    } catch (_) {
      const cached = await caches.match(req, { ignoreSearch: true });
      if (cached) return cached;
      if (req.mode === 'navigate') return (await caches.match('index.html')) || (await caches.match('offline.html'));
      return Response.error();
    }
  })());
});
