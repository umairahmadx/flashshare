// Web Share Target handler for Flash Share.
//
// Intercepts the multipart POST the OS/browser share sheet makes to
// <scope>/share-target, stores the real file bytes in the Cache API, notifies
// any open app tab over a BroadcastChannel, then redirects to the app root.
// The app drains the same cache on startup (cold launch) or when notified.
// Keep CACHE_NAME and KEY_PREFIX in sync with web/index.html.

const CACHE_NAME = 'flashshare-share-v1';
const KEY_PREFIX = '__flashshare_share__/';

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'POST') return;
  const url = new URL(request.url);
  if (!url.pathname.endsWith('/share-target')) return;
  event.respondWith(handleShareTarget(request));
});

async function handleShareTarget(request) {
  try {
    const formData = await request.formData();
    const files = formData
      .getAll('file')
      .filter((item) => typeof File !== 'undefined' && item instanceof File);
    if (files.length > 0) {
      const cache = await caches.open(CACHE_NAME);
      const receivedAt = Date.now();
      const metas = [];
      for (let i = 0; i < files.length; i++) {
        const file = files[i];
        const name = file.name || `shared-${i}`;
        const key = new URL(
          `${KEY_PREFIX}${receivedAt}-${i}-${encodeURIComponent(name)}`,
          self.registration.scope,
        ).href;
        const headers = new Headers();
        headers.set('Content-Type', file.type || 'application/octet-stream');
        headers.set('X-FlashShare-Name', encodeURIComponent(name));
        await cache.put(key, new Response(file, { headers }));
        metas.push({ name, size: file.size, type: file.type || '' });
      }
      try {
        const channel = new BroadcastChannel('flashshare-share');
        channel.postMessage({
          type: 'shared-files',
          files: metas,
          receivedAt,
        });
        channel.close();
      } catch (_) {
        // BroadcastChannel unavailable; the app will pick the files up on its
        // next startup cache drain.
      }
    }
  } catch (error) {
    console.warn('[flashshare] share target failed:', error);
  }
  return Response.redirect(new URL('./', request.url), 303);
}
