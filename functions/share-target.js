// Cloudflare Pages Function — fallback for the PWA share target endpoint.
//
// web/manifest.json registers `POST /share-target` as a Web Share Target. In a
// normal session the service worker (web/share_target_sw.js) intercepts that
// request in the browser and never hits the server. If the service worker is
// not installed/controlling the page yet (for example the very first share
// after installing the PWA), the browser posts here instead. Mirror the
// bundled Node server (server/server.mjs) by redirecting back to the app so
// the user does not see Cloudflare's static-asset 405 response.

export function onRequest(context) {
  const { request } = context;

  if (request.method !== 'POST') {
    return new Response('Method Not Allowed', {
      status: 405,
      headers: {
        Allow: 'POST',
        'Cache-Control': 'no-store',
        'Content-Type': 'text/plain; charset=utf-8',
        'X-Content-Type-Options': 'nosniff',
      },
    });
  }

  return new Response(null, {
    status: 303,
    headers: {
      Location: new URL('./', request.url).toString(),
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}
