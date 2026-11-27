import {spawn} from 'node:child_process';
import {access} from 'node:fs/promises';
import path from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

export function makeRenderer({chromium, proxyUrl, fps = 8, ffmpegPath = 'ffmpeg', startupMs = 45000}) {
  return async (session, onFailure) => {
    let browser, context, encoder, encoderDone, encoderClosed = false, pump, stopping = false, failure, stderr = '';
    const fail = error => { if (!stopping && !failure) { failure = error; onFailure(error); } };
    const close = async () => {
      if (stopping) return;
      stopping = true;
      await context?.close().catch(() => {});
      await browser?.close().catch(() => {});
      if (encoder) {
        encoder.stdin.destroy();
        if (!encoderClosed && encoder.pid) {
          encoder.kill('SIGTERM');
          await Promise.race([encoderDone, delay(2000)]);
          if (!encoderClosed) encoder.kill('SIGKILL');
        }
        await encoderDone;
      }
      await pump?.catch(() => {});
    };
    try {
      browser = await chromium.launch({headless: true, timeout: 20000,
        proxy: {server: proxyUrl, bypass: '<-loopback>'},
        args: ['--disable-quic', '--disable-background-networking', '--disable-extensions',
          '--force-webrtc-ip-handling-policy=disable_non_proxied_udp',
          '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1']});
      browser.on('disconnected', () => fail(new Error('Chromium disconnected')));
      context = await browser.newContext({viewport: {width: session.width, height: session.height},
        deviceScaleFactor: 1, serviceWorkers: 'block', acceptDownloads: false});
      await context.route('**/*', route => {
        const protocol = new URL(route.request().url()).protocol;
        return ['http:', 'https:'].includes(protocol) ? route.continue() : route.abort();
      });
      // No arbitrary websocket tunnels; websocket-driven pages are intentionally unsupported.
      await context.routeWebSocket('**/*', socket => socket.close());
      context.on('page', page => { if (context.pages().length > 1) void page.close().catch(() => {}); });
      const page = await context.newPage();
      page.on('crash', () => fail(new Error('Page crashed')));
      await page.goto(session.url, {waitUntil: 'domcontentloaded', timeout: 20000});
      encoder = spawn(ffmpegPath, ['-hide_banner', '-loglevel', 'warning', '-y',
        '-f', 'image2pipe', '-vcodec', 'mjpeg', '-framerate', String(fps),
        '-probesize', '32768', '-analyzeduration', '0', '-use_wallclock_as_timestamps', '1', '-i', 'pipe:0',
        '-an', '-c:v', 'libx264', '-preset', 'ultrafast', '-tune', 'zerolatency',
        '-pix_fmt', 'yuv420p', '-profile:v', 'baseline', '-level:v', '4.1',
        '-r', String(fps), '-g', String(fps * 2), '-keyint_min', String(fps * 2), '-sc_threshold', '0',
        '-b:v', '1600k', '-maxrate', '2000k', '-bufsize', '4000k', '-threads', '2',
        '-f', 'hls', '-hls_time', '2', '-hls_list_size', '6', '-hls_delete_threshold', '2',
        '-hls_flags', 'delete_segments+independent_segments+temp_file',
        '-hls_segment_filename', path.join(session.directory, 'segment-%09d.ts'),
        path.join(session.directory, 'index.m3u8')], {stdio: ['pipe', 'ignore', 'pipe']});
      encoderDone = new Promise(resolve => encoder.once('close', () => { encoderClosed = true; resolve(); }));
      encoder.stderr.on('data', data => { stderr = (stderr + data.toString()).slice(-2000); });
      encoder.on('error', fail);
      encoder.stdin.on('error', error => fail(error));
      encoder.on('exit', code => fail(new Error(`ffmpeg exited (${code}): ${stderr}`)));
      pump = (async () => {
        while (!stopping && !failure) {
          const started = Date.now();
          const jpeg = await page.screenshot({type: 'jpeg', quality: 75, timeout: 10000, animations: 'allow'});
          if (stopping || failure) break;
          await new Promise((resolve, reject) => encoder.stdin.write(jpeg, error => error ? reject(error) : resolve()));
          await delay(Math.max(0, 1000 / fps - (Date.now() - started)));
        }
      })().catch(fail);
      const deadline = Date.now() + startupMs;
      for (;;) {
        if (failure) throw failure;
        if (Date.now() > deadline) throw new Error('HLS startup timed out');
        try { await access(path.join(session.directory, 'index.m3u8')); break; } catch {}
        await delay(100);
      }
      return {close};
    } catch (error) { await close(); throw error; }
  };
}
