// 1998 離線快取：一律先抓最新版（不使用瀏覽器快取），沒網路時才用離線版本
const CACHE = "1998-v150";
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

// 推播通知：有人聯絡你時跳通知，並更新桌面圖示數字
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (_) { d = { body: e.data && e.data.text() }; }
  const jobs = [self.registration.showNotification(d.title || "1998", {
    body: d.body || "你有新通知", icon: "icons/icon-192.png", badge: "icons/icon-192.png",
    tag: "1998-contact", renotify: true, data: { url: d.url || "./#notify" }
  })];
  if (self.navigator && self.navigator.setAppBadge && d.badge) jobs.push(self.navigator.setAppBadge(d.badge).catch(() => {}));
  e.waitUntil(Promise.all(jobs));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const url = new URL((e.notification.data && e.notification.data.url) || "./#notify", self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(cs => {
    for (const c of cs) { if ("focus" in c) { c.navigate ? c.navigate(url).catch(() => {}) : 0; return c.focus(); } }
    return self.clients.openWindow(url);
  }));
});
