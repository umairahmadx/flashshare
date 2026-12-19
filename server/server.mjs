#!/usr/bin/env node
// Flash Share web server:
//   1. serves the Flutter web build (build/web)
//   2. reverse-proxies /api/* to the storage.to API so the browser has a
//      same-origin endpoint (storage.to does not send CORS headers)
//
// Zero npm dependencies — uses only Node's standard library (Node 18+).
//
// Environment:
//   PORT          listen port (default 8787)
//   WEB_ROOT      static root (default ../build/web)
//   UPSTREAM_API  upstream API base (default https://storage.to/api)
//   MAX_API_BODY  maximum proxied request body in bytes (default 16 MiB)

import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT || 8787);
const WEB_ROOT = path.resolve(
  process.env.WEB_ROOT || path.join(__dirname, '..', 'build', 'web'),
);
const UPSTREAM = new URL(process.env.UPSTREAM_API || 'https://storage.to/api');
const MAX_API_BODY = Number(process.env.MAX_API_BODY || 16 * 1024 * 1024);
const UPSTREAM_BASE_PATH = UPSTREAM.pathname.replace(/\/+$/, '');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.map': 'application/json; charset=utf-8',
  '.bin': 'application/octet-stream',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
};

const HOP_BY_HOP = new Set([
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
]);

function securityHeaders(res) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.setHeader('X-Frame-Options', 'DENY');
}

function applyCors(req, res) {
  const origin = req.headers.origin;
  res.setHeader('Access-Control-Allow-Origin', origin || '*');
  if (origin) res.setHeader('Vary', 'Origin');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Authorization, X-Visitor-Token',
  );
  res.setHeader('Access-Control-Max-Age', '600');
}

function sendJson(res, status, payload) {
  if (res.headersSent) {
    res.end();
    return;
  }
  const body = Buffer.from(JSON.stringify(payload));
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': String(body.length),
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    let done = false;
    const fail = (error, status) => {
      if (done) return;
      done = true;
      error.statusCode = status;
      reject(error);
    };
    req.on('data', (chunk) => {
      if (done) return;
      total += chunk.length;
      if (total > limit) {
        fail(new Error('Request body too large'), 413);
        req.resume();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (done) return;
      done = true;
      resolve(Buffer.concat(chunks, total));
    });
    req.on('error', (error) => fail(error, 400));
  });
}

function proxyApi(req, res) {
  applyCors(req, res);
  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }
  if (!req.url || (req.url !== '/api' && !req.url.startsWith('/api/'))) {
    sendJson(res, 404, { success: false, error: 'Not found' });
    return;
  }

  readBody(req, MAX_API_BODY)
    .then((body) => {
      const suffix = req.url.slice(4); // '/upload/init' from '/api/upload/init'
      const upstreamPath = `${UPSTREAM_BASE_PATH}${suffix}`;
      const targetUrl = new URL(UPSTREAM.origin);
      const headers = {
        'content-type': req.headers['content-type'] || 'application/json',
        accept: req.headers.accept || 'application/json',
        'accept-encoding': 'identity',
        'user-agent': 'flashshare-web-proxy/1.0',
      };
      if (req.headers.authorization) {
        headers.authorization = req.headers.authorization;
      }
      if (req.headers['x-visitor-token']) {
        headers['x-visitor-token'] = req.headers['x-visitor-token'];
      }
      if (body.length > 0 || req.method === 'POST' || req.method === 'PUT') {
        headers['content-length'] = String(body.length);
      }

      const transport = targetUrl.protocol === 'http:' ? http : https;
      const upstreamReq = transport.request(
        {
          protocol: targetUrl.protocol,
          hostname: targetUrl.hostname,
          port: targetUrl.port || undefined,
          method: req.method,
          path: upstreamPath,
          headers,
          timeout: 60_000,
        },
        (upstreamRes) => {
          const responseHeaders = {};
          for (const [key, value] of Object.entries(upstreamRes.headers)) {
            const lower = key.toLowerCase();
            if (HOP_BY_HOP.has(lower) || lower === 'set-cookie') continue;
            if (value === undefined) continue;
            responseHeaders[lower] = value;
          }
          res.writeHead(upstreamRes.statusCode || 502, responseHeaders);
          upstreamRes.pipe(res);
          upstreamRes.on('error', () =>
            sendJson(res, 502, { success: false, error: 'Upstream response error' }),
          );
        },
      );
      upstreamReq.on('timeout', () => {
        upstreamReq.destroy(new Error('Upstream timeout'));
      });
      upstreamReq.on('error', (error) => {
        console.warn('[proxy] upstream error:', error.message);
        if (!res.headersSent) {
          sendJson(res, 502, {
            success: false,
            error: 'Could not reach the storage API. Please try again.',
          });
        } else {
          res.end();
        }
      });
      upstreamReq.end(body);
    })
    .catch((error) => {
      const status = error.statusCode || 400;
      sendJson(res, status, {
        success: false,
        error: status === 413 ? 'Request body too large' : 'Bad request',
      });
    });
}

function resolveStaticPath(rawUrl) {
  let pathname;
  try {
    pathname = new URL(rawUrl, 'http://localhost').pathname;
  } catch {
    return null;
  }
  let decoded;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return null;
  }
  if (decoded.includes('\0') || decoded.includes('..')) return null;
  let rel = path.posix.normalize(decoded).replace(/^\/+/, '');
  if (rel === '.' || rel === '') {
    rel = 'index.html';
  } else if (decoded.endsWith('/')) {
    rel = path.posix.join(rel, 'index.html');
  }
  const filePath = path.resolve(WEB_ROOT, rel);
  if (filePath !== WEB_ROOT && !filePath.startsWith(WEB_ROOT + path.sep)) {
    return null;
  }
  return filePath;
}

function serveStatic(req, res) {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    res.writeHead(405, { Allow: 'GET, HEAD' });
    res.end('Method Not Allowed');
    return;
  }
  const filePath = resolveStaticPath(req.url || '/');
  if (!filePath) {
    res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Bad Request');
    return;
  }
  fs.stat(filePath, (statError, stats) => {
    if (statError || !stats.isFile()) {
      // Unknown extension-less route -> let the client-side app handle it.
      const acceptsHtml = (req.headers.accept || '').includes('text/html');
      if (!path.extname(filePath) && acceptsHtml) {
        return streamFile(req, res, path.join(WEB_ROOT, 'index.html'));
      }
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    streamFile(req, res, filePath);
  });
}

function streamFile(req, res, filePath) {
  const ext = path.extname(filePath).toLowerCase();
  const headers = {
    'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
    'Cache-Control':
      ext === '.html' || path.basename(filePath) === 'flutter_bootstrap.js' ||
      path.basename(filePath) === 'share_target_sw.js' ||
      path.basename(filePath) === 'manifest.json'
        ? 'no-cache'
        : 'public, max-age=3600',
  };
  securityHeaders(res);
  fs.stat(filePath, (statError, stats) => {
    if (statError || !stats.isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    headers['Content-Length'] = String(stats.size);
    res.writeHead(200, headers);
    if (req.method === 'HEAD') {
      res.end();
      return;
    }
    fs.createReadStream(filePath)
      .on('error', () => res.destroy())
      .pipe(res);
  });
}

const server = http.createServer((req, res) => {
  const url = req.url || '/';
  if (url === '/api' || url.startsWith('/api/')) {
    proxyApi(req, res);
    return;
  }
  // If the service worker is not controlling the page yet, the browser may
  // POST /share-target directly to us. Redirect instead of returning 404.
  if (req.method === 'POST' && url.split('?')[0].endsWith('/share-target')) {
    res.writeHead(303, { Location: './' });
    res.end();
    return;
  }
  serveStatic(req, res);
});

server.requestTimeout = 120_000;
server.headersTimeout = 30_000;
server.listen(PORT, () => {
  console.log(`Flash Share web server listening on http://localhost:${PORT}`);
  console.log(`Static root: ${WEB_ROOT}`);
  console.log(`API proxy: /api -> ${UPSTREAM.href}`);
});
