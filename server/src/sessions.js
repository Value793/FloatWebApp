import {randomBytes} from 'node:crypto';
import {mkdir, rm} from 'node:fs/promises';
import path from 'node:path';
import {resolveTarget} from './network.js';

export class HttpError extends Error { constructor(status, message) { super(message); this.status = status; } }
export function dimensions(input = {}) {
  const width = input.width ?? 1280, height = input.height ?? 720;
  if (![width, height].every(n => Number.isInteger(n) && n >= 240 && n <= 1920 && n % 2 === 0) || width * height > 2073600)
    throw new HttpError(400, 'width/height must be even integers 240..1920, at most 2073600 pixels');
  return {width, height};
}
export class SessionManager {
  constructor({root, renderer, ttlMs = 900000, maxSessions = 4, policy = {}, now = Date.now}) {
    Object.assign(this, {root: path.resolve(root), renderer, ttlMs, maxSessions, policy, now});
    this.sessions = new Map(); this.closed = false;
    this.timer = setInterval(() => { void this.sweep(); }, Math.min(ttlMs, 5000)); this.timer.unref();
  }
  async create(input) {
    const size = dimensions(input);
    if (typeof input.url !== 'string') throw new HttpError(400, 'url is required');
    try { await resolveTarget(input.url, this.policy); } catch { throw new HttpError(400, 'Invalid or blocked URL'); }
    if (this.closed) throw new HttpError(503, 'Server shutting down');
    // Reserve capacity synchronously before any renderer/directory await.
    if (this.sessions.size >= this.maxSessions) throw new HttpError(503, 'Session capacity reached');
    const id = randomBytes(32).toString('hex'), token = randomBytes(32).toString('hex');
    const session = {id, token, url: input.url, ...size, expiresAt: this.now() + this.ttlMs,
      directory: path.join(this.root, id), state: 'starting', resource: null};
    this.sessions.set(id, session);
    session.initialization = (async () => {
      await mkdir(session.directory, {recursive: true, mode: 0o700});
      session.resource = await this.renderer(session, error => {
        session.error = error;
        void this.destroy(id).catch(cleanupError => console.error('Session cleanup failed:', cleanupError.message));
      });
    })();
    try {
      await session.initialization;
      if (session.state === 'closing' || this.now() >= session.expiresAt) throw new HttpError(410, 'Session expired during startup');
      session.state = 'ready'; return session;
    } catch (error) { await this.destroy(id); throw error; }
  }
  get(id) {
    const session = this.sessions.get(id);
    if (!session || session.state !== 'ready' || session.expiresAt <= this.now()) return null;
    return session;
  }
  async destroy(id) {
    const session = this.sessions.get(id);
    if (!session) return;
    if (session.cleanup) return session.cleanup;
    session.state = 'closing';
    session.cleanup = (async () => {
      try { await session.initialization; } catch {}
      try { await session.resource?.close(); } finally {
        // directory is derived only from a freshly generated 64-hex id beneath root.
        if (path.dirname(session.directory) !== this.root || !/^[a-f0-9]{64}$/.test(id)) throw new Error('Invalid cleanup path');
        await rm(session.directory, {recursive: true, force: true}); this.sessions.delete(id);
      }
    })();
    return session.cleanup;
  }
  async sweep() { await Promise.allSettled([...this.sessions.values()].filter(s => s.expiresAt <= this.now()).map(s => this.destroy(s.id))); }
  async close() { this.closed = true; clearInterval(this.timer); await Promise.allSettled([...this.sessions.keys()].map(id => this.destroy(id))); }
}
