import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readdir, rm, writeFile} from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {once} from 'node:events';
import {SessionManager, dimensions} from '../src/sessions.js';
import {createApi, RateLimiter} from '../src/api.js';

async function setup(t, options = {}) {
  const root = await mkdtemp(path.join(os.tmpdir(), 'floatweb-test-'));
  const manager = new SessionManager({root, policy: {allowPrivate: true}, renderer: async session => {
    await writeFile(path.join(session.directory, 'index.m3u8'), '#EXTM3U\n'); return {close: async () => {}};
  }, ...options});
  t.after(async () => { await manager.close(); assert.ok(path.basename(root).startsWith('floatweb-test-')); await rm(root, {recursive: true, force: true}); });
  return {manager, root};
}
test('dimensions enforce bounded encoder-compatible sizes', () => {
  assert.deepEqual(dimensions({}), {width: 1280, height: 720});
  for (const input of [{width: 1}, {width: 641}, {height: '720'}, {width: 1920, height: 1920}]) assert.throws(() => dimensions(input));
});
test('capacity, fixed TTL and idempotent deletion clean files and renderer', async t => {
  let now = 1000, closed = 0;
  const {manager, root} = await setup(t, {maxSessions: 1, ttlMs: 10000, now: () => now,
    renderer: async () => ({close: async () => { closed++; }})});
  const session = await manager.create({url: 'http://127.0.0.1'});
  assert.match(session.id, /^[a-f0-9]{64}$/); assert.notEqual(session.id, session.token);
  await assert.rejects(manager.create({url: 'http://127.0.0.1'}), {status: 503});
  now = session.expiresAt; assert.equal(manager.get(session.id), null);
  await manager.sweep(); await manager.destroy(session.id);
  assert.equal(closed, 1); assert.deepEqual(await readdir(root), []);
});
test('failed renderer releases capacity and directory', async t => {
  const {manager, root} = await setup(t, {renderer: async () => { throw new Error('fixture failure'); }});
  await assert.rejects(manager.create({url: 'http://127.0.0.1'}), /fixture failure/);
  assert.equal(manager.sessions.size, 0); assert.deepEqual(await readdir(root), []);
});
test('startup reserves capacity and shutdown waits then cleans starting sessions', async t => {
  let release, closed = 0;
  const gate = new Promise(resolve => { release = resolve; });
  const {manager} = await setup(t, {maxSessions: 1, renderer: async () => { await gate; return {close: async () => { closed++; }}; }});
  const creating = manager.create({url: 'http://127.0.0.1'});
  const rejected = assert.rejects(creating, {status: 410});
  while (manager.sessions.size === 0) await new Promise(resolve => setImmediate(resolve));
  await assert.rejects(manager.create({url: 'http://127.0.0.1'}), {status: 503});
  const closing = manager.close(); release(); await closing; await rejected;
  assert.equal(closed, 1); assert.equal(manager.sessions.size, 0);
});
test('HTTP auth, media capability, deletion and bad input', async t => {
  const {manager} = await setup(t);
  const server = createApi({manager, apiToken: 'a'.repeat(32), publicBaseUrl: 'https://stream.example'});
  server.listen(0, '127.0.0.1'); await once(server, 'listening');
  t.after(async () => { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); });
  const base = `http://127.0.0.1:${server.address().port}`;
  const headers = {'content-type': 'application/json', authorization: `Bearer ${'a'.repeat(32)}`};
  assert.equal((await fetch(base + '/sessions', {method: 'POST'})).status, 401);
  assert.equal((await fetch(base + '/sessions', {method: 'POST', headers, body: '{'})).status, 400);
  const response = await fetch(base + '/sessions', {method: 'POST', headers, body: JSON.stringify({url: 'http://127.0.0.1'})});
  assert.equal(response.status, 201); const session = await response.json();
  assert.equal(session.playlistUrl, `https://stream.example/streams/${session.id}/index.m3u8`);
  assert.equal((await fetch(base + new URL(session.playlistUrl).pathname)).status, 200);
  assert.equal((await fetch(base + `/sessions/${session.id}`, {method: 'DELETE', headers: {authorization: 'Bearer wrong'}})).status, 401);
  assert.equal((await fetch(base + `/sessions/${session.id}`, {method: 'DELETE', headers: {authorization: `Bearer ${session.token}`}})).status, 204);
  assert.equal((await fetch(base + new URL(session.playlistUrl).pathname)).status, 404);
});
test('rate limiter rolls windows and bounds memory', () => {
  let now = 0; const limiter = new RateLimiter({limit: 2, windowMs: 10, now: () => now, maxKeys: 2});
  assert.equal(limiter.allow('a'), true); assert.equal(limiter.allow('a'), true); assert.equal(limiter.allow('a'), false);
  now = 11; assert.equal(limiter.allow('a'), true); limiter.allow('b'); limiter.allow('c'); assert.equal(limiter.entries.size, 2);
});
