import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import net from 'node:net';
import {once} from 'node:events';
import {parseTarget, isPublicAddress, resolveTarget, startProxy} from '../src/network.js';

test('URL schemes, credentials and public address classification', async () => {
  for (const value of ['file:///etc/passwd', 'ftp://example.com', 'http://user:pass@example.com', 'bad'])
    assert.throws(() => parseTarget(value));
  for (const address of ['127.0.0.1', '0.0.0.0', '10.0.0.1', '172.16.0.1', '192.168.1.2',
    '169.254.169.254', '100.64.0.1', '224.0.0.1', '::1', 'fc00::1', 'fe80::1',
    '::ffff:127.0.0.1', '2001:db8::1', '2002:7f00:1::', '3fff::1']) assert.equal(isPublicAddress(address), false, address);
  for (const address of ['1.1.1.1', '8.8.8.8', '2606:4700:4700::1111']) assert.equal(isPublicAddress(address), true, address);
  for (const value of ['http://127.1', 'http://2130706433', 'http://0x7f000001', 'http://[::1]', 'http://LOCALHOST.', 'http://x.local'])
    await assert.rejects(resolveTarget(value));
});
test('mixed answers and rebinding are checked on every connection', async () => {
  await assert.rejects(resolveTarget('https://fixture.example', {lookup: async () => [
    {address: '1.1.1.1', family: 4}, {address: '127.0.0.1', family: 4}]}));
  let count = 0;
  const policy = {lookup: async () => [{address: ++count === 1 ? '1.1.1.1' : '10.0.0.1', family: 4}]};
  assert.equal((await resolveTarget('https://fixture.example', policy)).address, '1.1.1.1');
  await assert.rejects(resolveTarget('https://fixture.example', policy));
  assert.equal((await resolveTarget('http://127.0.0.1', {allowPrivate: true})).address, '127.0.0.1');
});
test('proxy blocks direct private HTTP and CONNECT requests', async t => {
  const proxy = await startProxy({}); t.after(() => proxy.close());
  const port = new URL(proxy.url).port;
  const result = await new Promise((resolve, reject) => {
    const request = http.get({hostname: '127.0.0.1', port, path: 'http://169.254.169.254/latest/meta-data/'}, response => {
      response.resume(); resolve(response.statusCode);
    }); request.on('error', reject);
  });
  assert.equal(result, 403);
  const socket = net.connect(Number(port), '127.0.0.1'); await once(socket, 'connect');
  socket.write('CONNECT 127.0.0.1:22 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n');
  const [data] = await once(socket, 'data'); assert.match(data.toString(), /403 Forbidden/); socket.destroy();
});
