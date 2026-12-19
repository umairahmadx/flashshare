// Cloudflare Pages Function — same-origin /api/* reverse proxy.
//
// storage.to does not send CORS headers, so the Flutter web client calls
// /api/* on its own origin instead of https://storage.to/api/*.
// This function forwards those requests server-side so the browser never makes
// a cross-origin API request.
//
// Route: functions/api/[[path]].js -> /api and /api/*

const UPSTREAM = 'https://storage.to/api';
const MAX_BODY_BYTES = 16 * 1024 * 1024;

// Only forward headers the API actually needs. In particular, never forward
// cookies from our origin to the storage API.
const FORWARD_REQUEST_HEADERS = new Set([
  'content-type',
  'authorization',
  'x-visitor-token',
  'accept',
]);

const STRIP_RESPONSE_HEADERS = new Set([
  'set-cookie',
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
]);

function corsHeaders(request) {
  const origin = request.headers.get('origin');
  const headers = new Headers();
  headers.set('Access-Control-Allow-Origin', origin || '*');
  if (origin) headers.set('Vary', 'Origin');
  headers.set('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  headers.set(
    'Access-Control-Allow-Headers',
    'Content-Type, Authorization, X-Visitor-Token',
  );
  headers.set('Access-Control-Max-Age', '600');
  return headers;
}

function jsonResponse(request, status, payload) {
  const headers = new Headers({
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  for (const [key, value] of corsHeaders(request)) headers.set(key, value);
  return new Response(JSON.stringify(payload), { status, headers });
}

export async function onRequest(context) {
  const { request } = context;

  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders(request) });
  }

  const url = new URL(request.url);
  if (url.pathname !== '/api' && !url.pathname.startsWith('/api/')) {
    return jsonResponse(request, 404, { success: false, error: 'Not found' });
  }

  // url.pathname keeps percent-encoding, and url.search preserves any query.
  const suffix = url.pathname.slice(4); // '/upload/init' from '/api/upload/init'
  const target = `${UPSTREAM}${suffix}${url.search}`;

  const headers = new Headers();
  for (const [key, value] of request.headers) {
    if (FORWARD_REQUEST_HEADERS.has(key.toLowerCase())) {
      headers.set(key, value);
    }
  }
  if (!headers.has('accept')) headers.set('accept', 'application/json');
  headers.set('accept-encoding', 'identity');
  // Cloudflare's bot protection rejects Node's default user-agent with a
  // challenge page; identify the proxy explicitly instead.
  headers.set('user-agent', 'flashshare-web-proxy/1.0');

  let body;
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    const bytes = await request.arrayBuffer();
    if (bytes.byteLength > MAX_BODY_BYTES) {
      return jsonResponse(request, 413, {
        success: false,
        error: 'Request body too large',
      });
    }
    body = bytes;
  }

  let upstreamResponse;
  try {
    upstreamResponse = await fetch(target, {
      method: request.method,
      headers,
      body,
      redirect: 'manual',
    });
  } catch (error) {
    console.error('[flashshare] upstream API request failed:', error);
    return jsonResponse(request, 502, {
      success: false,
      error: 'Could not reach the storage API. Please try again.',
    });
  }

  const responseHeaders = new Headers();
  upstreamResponse.headers.forEach((value, key) => {
    if (!STRIP_RESPONSE_HEADERS.has(key.toLowerCase())) {
      responseHeaders.set(key, value);
    }
  });
  // Same-origin requests don't need CORS, but these also allow a local dev
  // server or preview origin to reuse the deployed function when desired.
  for (const [key, value] of corsHeaders(request)) {
    responseHeaders.set(key, value);
  }
  responseHeaders.set('Cache-Control', 'no-store');

  return new Response(upstreamResponse.body, {
    status: upstreamResponse.status,
    headers: responseHeaders,
  });
}
