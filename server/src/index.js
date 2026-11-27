import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {mkdir, readdir, rm} from 'node:fs/promises';
import {chromium} from 'playwright';
import {startProxy} from './network.js';
import {SessionManager} from './sessions.js';
import {makeRenderer} from './renderer.js';
import {createApi} from './api.js';

function integer(name, fallback, min, max) {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isInteger(value) || value < min || value > max) throw new Error(`Invalid ${name}`);
  return value;
}
const apiToken = process.env.API_TOKEN;
if (!apiToken || apiToken.length < 32 || apiToken.startsWith('REPLACE_')) throw new Error('API_TOKEN must be a fresh secret containing at least 32 characters');
const base = new URL(process.env.PUBLIC_BASE_URL || 'http://localhost:8080');
if (!['http:', 'https:'].includes(base.protocol) || base.username || base.password || base.search || base.hash || base.pathname !== '/')
  throw new Error('PUBLIC_BASE_URL must be an http(s) origin without path or credentials');
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../data');
await mkdir(root, {recursive: true, mode: 0o700});
// A single process owns this private directory. Clear only recognized stale session folders.
for (const entry of await readdir(root, {withFileTypes: true})) {
  if (entry.isDirectory() && /^[a-f0-9]{64}$/.test(entry.name)) {
    const target = path.join(root, entry.name);
    if (path.dirname(target) !== root) throw new Error('Invalid stale cleanup path');
    await rm(target, {recursive: true, force: true});
  }
}
const policy = {allowPrivate: process.env.ALLOW_PRIVATE_NETWORKS === 'true'};
const proxy = await startProxy(policy);
const manager = new SessionManager({root, policy,
  ttlMs: integer('SESSION_TTL_SECONDS', 900, 30, 86400) * 1000,
  maxSessions: integer('MAX_SESSIONS', 4, 1, 32),
  renderer: makeRenderer({chromium, proxyUrl: proxy.url, fps: integer('FPS', 8, 5, 10)})});
const server = createApi({manager, apiToken, publicBaseUrl: base.origin,
  rateLimit: integer('RATE_LIMIT_PER_MINUTE', 120, 10, 10000),
  createLimit: integer('CREATE_LIMIT_PER_MINUTE', 6, 1, 100)});
server.listen(integer('PORT', 8080, 1, 65535), '0.0.0.0', () => console.log('FloatWeb render service listening'));
let shuttingDown = false;
async function shutdown() {
  if (shuttingDown) return; shuttingDown = true;
  const stopped = new Promise(resolve => server.close(resolve));
  await manager.close(); await proxy.close(); server.closeAllConnections(); await stopped;
}
for (const signal of ['SIGTERM', 'SIGINT']) process.on(signal, () => { void shutdown().catch(error => { console.error(error.message); process.exitCode = 1; }); });
