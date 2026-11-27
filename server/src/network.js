import dns from 'node:dns/promises';
import http from 'node:http';
import net from 'node:net';
import ipaddr from 'ipaddr.js';

export class PolicyError extends Error {}
export function parseTarget(value) {
  let url;
  try { url = new URL(value); } catch { throw new PolicyError('Invalid URL'); }
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password)
    throw new PolicyError('Only http(s) URLs without credentials are accepted');
  if (url.href.length > 8192) throw new PolicyError('URL too long');
  return url;
}
export function isPublicAddress(value) {
  try {
    let address = ipaddr.parse(value);
    if (address.kind() === 'ipv6' && address.isIPv4MappedAddress()) address = address.toIPv4Address();
    if (address.range() !== 'unicast') return false;
    if (address.kind() === 'ipv6') {
      // Restrict to globally routed IPv6, excluding transition/special/documentation space.
      if (!address.match(ipaddr.parse('2000::'), 3)) return false;
      for (const cidr of ['2001::/23', '2001:db8::/32', '2002::/16', '3fff::/20'])
        if (address.match(ipaddr.parseCIDR(cidr))) return false;
    }
    return true;
  } catch { return false; }
}
export async function resolveTarget(value, { allowPrivate = false, lookup = dns.lookup } = {}) {
  const url = parseTarget(value);
  const hostname = url.hostname.replace(/^\[|\]$/g, '').replace(/\.$/, '');
  if (!allowPrivate && (hostname === 'localhost' || hostname.endsWith('.localhost') || hostname.endsWith('.local')))
    throw new PolicyError('Local hostname blocked');
  const addresses = net.isIP(hostname) ? [{address: hostname, family: net.isIP(hostname)}]
    : await lookup(hostname, {all: true, verbatim: true});
  if (!addresses.length || (!allowPrivate && addresses.some(item => !isPublicAddress(item.address))))
    throw new PolicyError('Non-public destination blocked');
  return {url, ...addresses[0]};
}

// Every new socket resolves and validates ALL DNS answers, then connects to a literal IP.
// Chrome never resolves destination names itself. Redirects and subresources use this same gate.
export async function startProxy(policy) {
  const sockets = new Set();
  const server = http.createServer(async (request, response) => {
    try {
      const target = await resolveTarget(request.url, policy);
      if (target.url.protocol !== 'http:') throw new PolicyError('HTTPS requires CONNECT');
      const headers = {...request.headers, host: target.url.host};
      delete headers['proxy-authorization']; delete headers['proxy-connection'];
      const upstream = http.request({hostname: target.address, family: target.family,
        port: target.url.port || 80, method: request.method,
        path: target.url.pathname + target.url.search, headers, agent: false}, result => {
        response.writeHead(result.statusCode, result.headers); result.pipe(response);
      });
      upstream.on('error', () => { if (!response.headersSent) response.writeHead(502); response.end(); });
      upstream.setTimeout(30000, () => upstream.destroy());
      request.on('aborted', () => upstream.destroy());
      response.on('close', () => upstream.destroy());
      request.pipe(upstream);
    } catch { response.writeHead(403); response.end('Destination blocked'); }
  });
  server.on('connect', async (request, client, head) => {
    try {
      const target = await resolveTarget(`https://${request.url}/`, policy);
      const upstream = net.connect({host: target.address, port: Number(target.url.port || 443), family: target.family});
      sockets.add(upstream); upstream.on('close', () => sockets.delete(upstream));
      upstream.setTimeout(30000, () => upstream.destroy());
      upstream.once('connect', () => { client.write('HTTP/1.1 200 Connection Established\r\n\r\n'); if (head.length) upstream.write(head); client.pipe(upstream); upstream.pipe(client); });
      upstream.on('error', () => client.destroy());
      client.on('error', () => upstream.destroy()); client.on('close', () => upstream.destroy());
      upstream.on('close', () => client.destroy());
    } catch { client.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n'); }
  });
  server.on('upgrade', (_request, socket) => socket.destroy());
  server.on('connection', socket => { sockets.add(socket); socket.on('close', () => sockets.delete(socket)); });
  server.requestTimeout = 30000;
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  return {url: `http://127.0.0.1:${server.address().port}`, close: async () => {
    for (const socket of sockets) socket.destroy();
    await new Promise(resolve => server.close(resolve));
  }};
}
