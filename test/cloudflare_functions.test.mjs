// Smoke tests for the Cloudflare Pages Functions (run with `node --test`).
// They exercise the same routing, header-allowlist and fallback behaviour the
// bundled Node server exposes, without making any real network requests.

import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const apiModule = await import(
  pathToFileURL(path.join(root, 'functions', 'api', '[[path]].js')).href
);
const shareModule = await import(
  pathToFileURL(path.join(root, 'functions', 'share-target.js')).href
);

const apiOnRequest = apiModule.onRequest;
const shareOnRequest = shareModule.onRequest;

function withMockFetch(handler, fn) {
  const original = globalThis.fetch;
  globalThis.fetch = handler;
  return Promise.resolve()
    .then(fn)
    .finally(() => {
      globalThis.fetch = original;
    });
}

test('OPTIONS preflight returns 204 with CORS headers', async () => {
  const request = new Request('https://preview.example/api/upload/init', {
    method: 'OPTIONS',
    headers: { Origin: 'https://preview.example' },
  });
  const response = await apiOnRequest({ request });
  assert.equal(response.status, 204);
  assert.equal(
    response.headers.get('access-control-allow-origin'),
    'https://preview.example',
  );
  assert.match(
    response.headers.get('access-control-allow-headers') || '',
    /X-Visitor-Token/,
  );
});

test('non-/api paths are rejected with 404', async () => {
  const request = new Request('https://preview.example/not-api', {
    method: 'GET',
  });
  const response = await apiOnRequest({ request });
  assert.equal(response.status, 404);
  assert.equal(response.headers.get('cache-control'), 'no-store');
});

test('API requests are forwarded to the fixed upstream with an allowlisted header set', async () => {
  let captured;
  const upstreamBody = JSON.stringify({ success: true, urls: {} });
  const request = new Request(
    'https://preview.example/api/upload/init?x=1',
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Owner owner-token',
        'X-Visitor-Token': 'visitor-token',
        Cookie: 'session=should-not-leak',
        'X-Evil': 'should-not-leak',
      },
      body: '{"filename":"a.txt"}',
    },
  );

  const response = await withMockFetch(
    async (url, init) => {
      captured = { url, init };
      return new Response(upstreamBody, {
        status: 200,
        headers: {
          'Content-Type': 'application/json',
          'Set-Cookie': 'upstream=secret',
          'X-Upstream': 'kept',
        },
      });
    },
    () => apiOnRequest({ request }),
  );

  assert.equal(captured.url, 'https://storage.to/api/upload/init?x=1');
  assert.equal(captured.init.method, 'POST');
  assert.equal(captured.init.headers.get('authorization'), 'Owner owner-token');
  assert.equal(captured.init.headers.get('x-visitor-token'), 'visitor-token');
  assert.equal(captured.init.headers.get('user-agent'), 'flashshare-web-proxy/1.0');
  assert.equal(captured.init.headers.get('accept-encoding'), 'identity');
  assert.equal(captured.init.headers.get('cookie'), null);
  assert.equal(captured.init.headers.get('x-evil'), null);

  assert.equal(response.status, 200);
  assert.equal(await response.text(), upstreamBody);
  assert.equal(response.headers.get('set-cookie'), null);
  assert.equal(response.headers.get('x-upstream'), 'kept');
  assert.equal(response.headers.get('cache-control'), 'no-store');
});

test('oversized API request bodies are rejected with 413 before fetch', async () => {
  let fetchCalled = false;
  const request = {
    method: 'POST',
    url: 'https://preview.example/api/upload/init',
    headers: new Headers({ 'Content-Type': 'application/json' }),
    async arrayBuffer() {
      return { byteLength: 16 * 1024 * 1024 + 1 };
    },
  };

  const response = await withMockFetch(
    async () => {
      fetchCalled = true;
      throw new Error('fetch should not be called');
    },
    () => apiOnRequest({ request }),
  );

  assert.equal(fetchCalled, false);
  assert.equal(response.status, 413);
});

test('share-target POST redirects back to the app', async () => {
  const request = new Request('https://preview.example/share-target', {
    method: 'POST',
    body: 'multipart-body',
  });
  const response = await shareOnRequest({ request });
  assert.equal(response.status, 303);
  assert.equal(response.headers.get('location'), 'https://preview.example/');
  assert.equal(response.headers.get('cache-control'), 'no-store');
});

test('share-target GET is rejected with 405', async () => {
  const request = new Request('https://preview.example/share-target', {
    method: 'GET',
  });
  const response = await shareOnRequest({ request });
  assert.equal(response.status, 405);
  assert.equal(response.headers.get('allow'), 'POST');
});
