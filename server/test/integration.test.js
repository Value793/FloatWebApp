import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {once} from 'node:events';
import {mkdtemp, readFile, rm, readdir} from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {createHash} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import {startProxy} from '../src/network.js';
import {SessionManager} from '../src/sessions.js';
import {makeRenderer} from '../src/renderer.js';

test('real Chromium -> ffmpeg HLS keeps advancing without a client', {skip: process.env.RUN_HLS_INTEGRATION !== '1', timeout: 90000}, async t => {
  const {chromium} = await import('playwright');
  const root = await mkdtemp(path.join(os.tmpdir(), 'floatweb-hls-'));
  const fixture = http.createServer((_req, res) => {
    res.setHeader('content-type', 'text/html');
    res.end('<html><body style="font:48px monospace"><h1 id="clock"></h1><script>setInterval(()=>{document.body.style.background=`hsl(${Date.now()/20%360} 80% 60%)`;clock.textContent=Date.now()},100)</script></body></html>');
  });
  fixture.listen(0, '127.0.0.1'); await once(fixture, 'listening');
  const proxy = await startProxy({allowPrivate: true});
  const manager = new SessionManager({root, policy: {allowPrivate: true}, ttlMs: 60000,
    renderer: makeRenderer({chromium, proxyUrl: proxy.url, fps: 5})});
  t.after(async () => {
    await manager.close(); await proxy.close(); fixture.closeAllConnections(); await new Promise(resolve => fixture.close(resolve));
    assert.ok(path.basename(root).startsWith('floatweb-hls-')); await rm(root, {recursive: true, force: true});
  });
  const session = await manager.create({url: `http://127.0.0.1:${fixture.address().port}`, width: 640, height: 360});
  const playlist = () => readFile(path.join(session.directory, 'index.m3u8'), 'utf8');
  const first = await playlist(); assert.match(first, /#EXTM3U/);
  const segmentNames = value => value.split('\n').filter(line => /^segment-\d+\.ts$/.test(line));
  const hash = async name => createHash('sha256').update(await readFile(path.join(session.directory, name))).digest('hex');
  const decodedHash = async name => {
    const {stdout} = await promisify(execFile)('ffmpeg', ['-v', 'error', '-i', path.join(session.directory, name),
      '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', 'pipe:1'], {encoding: 'buffer', maxBuffer: 4 * 1024 * 1024});
    assert.ok(stdout.length > 0);
    return createHash('sha256').update(stdout).digest('hex');
  };
  const initialHash = await hash(segmentNames(first).at(-1));
  const firstPixels = await decodedHash(segmentNames(first).at(-1));
  // No HLS requests, client page, or iOS app exists during this interval.
  await delay(6500);
  const second = await playlist(); assert.notEqual(second, first);
  assert.notEqual(await hash(segmentNames(second).at(-1)), initialHash);
  assert.notEqual(await decodedHash(segmentNames(second).at(-1)), firstPixels, 'decoded webpage pixels must change');
  assert.match(second, /#EXT-X-INDEPENDENT-SEGMENTS/);
  await manager.destroy(session.id); assert.deepEqual(await readdir(root), []);
});
