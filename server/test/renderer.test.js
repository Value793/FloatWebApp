import test from 'node:test';
import assert from 'node:assert/strict';
import {makeRenderer} from '../src/renderer.js';

test('missing ffmpeg releases browser and rejects startup without hanging', {timeout: 5000}, async () => {
  let browserClosed = 0, contextClosed = 0;
  const context = {route: async () => {}, routeWebSocket: async () => {}, on: () => {},
    newPage: async () => ({on: () => {}, goto: async () => {}, screenshot: async () => Buffer.from('fixture')}),
    close: async () => { contextClosed++; }};
  const chromium = {launch: async () => ({on: () => {}, newContext: async () => context,
    close: async () => { browserClosed++; }})};
  const render = makeRenderer({chromium, proxyUrl: 'http://127.0.0.1:1',
    ffmpegPath: '/nonexistent-floatweb-test-ffmpeg', startupMs: 2000});
  await assert.rejects(render({url: 'https://example.com', width: 640, height: 360,
    directory: '/unused'}, () => {}), /ENOENT|EPIPE|ffmpeg exited/);
  assert.equal(browserClosed, 1); assert.equal(contextClosed, 1);
});
