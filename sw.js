// Numberworks service worker (PWA offline shell + installability).
// 20261229-004338 is replaced with a timestamp by publish.ps1 so every publish gets a fresh cache.
const VERSION = "nw-20261229-004338";
const CACHE = "numberworks-" + VERSION;
const CORE = [
  "./",
  "index.html",
  "index.js",
  "index.wasm",
  "index.pck",
  "manifest.webmanifest",
  "icon-192.png",
  "icon-512.png",
  "apple-touch-icon.png",
  "favicon.png",
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE).then((cache) => cache.addAll(CORE)).then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(
        keys.filter((k) => k.indexOf("numberworks-") === 0 && k !== CACHE).map((k) => caches.delete(k))
      ))
      .then(() => self.clients.claim())
  );
});

function cachePut(req, res) {
  if (res && res.ok) {
    const copy = res.clone();
    caches.open(CACHE).then((c) => c.put(req, copy));
  }
  return res;
}

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);
  const scopePath = new URL(self.registration.scope).pathname;
  if (url.origin !== self.location.origin || url.pathname.indexOf(scopePath) !== 0) return;
  if (req.headers.has("range")) return; // let the browser stream partial requests directly

  const path = url.pathname;
  const networkFirst =
    req.mode === "navigate" ||
    path.endsWith("/") ||
    path.endsWith("index.html") ||
    path.endsWith("index.pck") ||
    path.endsWith("manifest.webmanifest");

  if (networkFirst) {
    // always try the network so a new publish is picked up immediately; fall back to cache offline
    event.respondWith(
      fetch(req)
        .then((res) => cachePut(req, res))
        .catch(() =>
          caches.match(req, { ignoreSearch: true }).then((hit) =>
            hit || (req.mode === "navigate" ? caches.match("index.html") : undefined)
          )
        )
    );
  } else {
    // big static files (wasm, js, icons): cache first, then network
    event.respondWith(
      caches.match(req, { ignoreSearch: true }).then((hit) =>
        hit || fetch(req).then((res) => cachePut(req, res))
      )
    );
  }
});
