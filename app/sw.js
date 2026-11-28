// 舊測試網址已移到首頁，這個離線快取會自動移除
self.addEventListener("install",()=>self.skipWaiting());
self.addEventListener("activate",e=>e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k.startsWith("1998-app")).map(k=>caches.delete(k)))).then(()=>self.registration.unregister())));
