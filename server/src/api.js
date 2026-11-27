import http from 'node:http';
import {timingSafeEqual} from 'node:crypto';
import {open} from 'node:fs/promises';
import path from 'node:path';
import {pipeline} from 'node:stream/promises';
import {HttpError} from './sessions.js';

export function secretEquals(actual, expected) {
  if (typeof actual !== 'string' || typeof expected !== 'string') return false;
  const a = Buffer.from(actual), b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}
export class RateLimiter {
  constructor({limit = 120, windowMs = 60000, maxKeys = 10000, now = Date.now} = {}) {
    Object.assign(this, {limit, windowMs, maxKeys, now}); this.entries = new Map();
  }
  allow(key) {
    const now = this.now(); let entry = this.entries.get(key);
    if (!entry || entry.until <= now) {
      if (this.entries.size >= this.maxKeys) this.entries.delete(this.entries.keys().next().value);
      entry = {until: now + this.windowMs, count: 0}; this.entries.set(key, entry);
    }
    return ++entry.count <= this.limit;
  }
}
async function jsonBody(request) {
  if (!String(request.headers['content-type'] || '').startsWith('application/json')) throw new HttpError(415, 'Use application/json');
  const chunks = []; let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 16384) throw new HttpError(413, 'Body too large');
    chunks.push(chunk);
  }
  try {
    const input = JSON.parse(Buffer.concat(chunks));
    if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error();
    return input;
  } catch { throw new HttpError(400, 'Invalid JSON object'); }
}
function json(response, status, object) {
  response.writeHead(status, {'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store'});
  response.end(JSON.stringify(object));
}
export function createApi({manager, apiToken, publicBaseUrl, rateLimit = 120, createLimit = 6}) {
  const limiter = new RateLimiter({limit: rateLimit});
  const creations = new RateLimiter({limit: createLimit});
  const server = http.createServer(async (request, response) => {
    response.setHeader('x-content-type-options', 'nosniff');
    response.setHeader('referrer-policy', 'no-referrer');
    try {
      const peer = request.socket.remoteAddress;
      if (!limiter.allow(peer)) { response.setHeader('retry-after', '60'); throw new HttpError(429, 'Rate limit exceeded'); }
      const url = new URL(request.url, 'http://localhost');
      if (request.method === 'GET' && url.pathname === '/healthz') return json(response, 200, {ok: true});
      const bearer = /^Bearer (.+)$/.exec(request.headers.authorization || '')?.[1];
      if (request.method === 'POST' && url.pathname === '/sessions') {
        if (!secretEquals(bearer, apiToken)) throw new HttpError(401, 'Invalid bearer token');
        if (!creations.allow(peer)) throw new HttpError(429, 'Creation rate limit exceeded');
        const session = await manager.create(await jsonBody(request));
        if (response.destroyed) { await manager.destroy(session.id); return; }
        return json(response, 201, {id: session.id, token: session.token,
          playlistUrl: `${publicBaseUrl}/streams/${session.id}/index.m3u8`,
          expiresAt: new Date(session.expiresAt).toISOString()});
      }
      const control = /^\/sessions\/([a-f0-9]{64})$/.exec(url.pathname);
      if (control && request.method === 'DELETE') {
        const session = manager.sessions.get(control[1]);
        if (!secretEquals(bearer, apiToken) && !secretEquals(bearer, session?.token)) throw new HttpError(401, 'Invalid bearer token');
        await manager.destroy(control[1]); response.writeHead(204); response.end(); return;
      }
      const media = /^\/streams\/([a-f0-9]{64})\/(index\.m3u8|segment-\d{9}\.ts)$/.exec(url.pathname);
      if (media && ['GET', 'HEAD'].includes(request.method)) {
        const session = manager.get(media[1]);
        if (!session) throw new HttpError(404, 'Stream not found');
        const filename = path.join(session.directory, media[2]);
        let file; try { file = await open(filename); } catch { throw new HttpError(404, 'Segment not found'); }
        try {
          const info = await file.stat();
          response.writeHead(200, {'content-type': media[2].endsWith('.m3u8') ? 'application/vnd.apple.mpegurl' : 'video/mp2t',
            'content-length': info.size, 'cache-control': 'no-store'});
          if (request.method === 'HEAD') response.end();
          else await pipeline(file.createReadStream({autoClose: false}), response);
        } finally { await file.close(); }
        return;
      }
      throw new HttpError(404, 'Not found');
    } catch (error) {
      if (response.headersSent || response.destroyed) { response.destroy(); return; }
      const status = error.status || 500;
      if (status === 500) console.error('Request failed:', error.message);
      json(response, status, {error: status === 500 ? 'Session initialization failed' : error.message});
    }
  });
  server.requestTimeout = 15000; server.headersTimeout = 10000; server.keepAliveTimeout = 5000;
  server.maxConnections = 256;
  return server;
}
