// 1998 離線快取：一律先抓最新版（不使用瀏覽器快取），沒網路時才用離線版本
const CACHE = "1998-app-v2";
const ASSETS = ["./", "./index.html", "./manifest.webmanifest", "./config.js", "./vendor/supabase.js", "./icons/icon-192.png", "./icons/icon-512.png"];
self.addEventListener("install", e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS.map(u => new Request(u, { cache: "reload" }))))); self.skipWaiting(); });
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const req = e.request;
  if (req.method !== "GET") return;
  const same = new URL(req.url).origin === location.origin;
  if (!same) return; // 雲端資料庫與照片直接連線，不經過離線快取
  e.respondWith(fetch(same ? new Request(req, { cache: "no-store" }) : req).then(r => {
    if (same && r.ok) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(req, copy)); }
    return r;
  }).catch(() => caches.match(req).then(m => m || caches.match("./index.html"))));
});
