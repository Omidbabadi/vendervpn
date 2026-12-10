import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  buildClientLinkFromInbound,
  extractFlowFromLinks,
  extractInboundFlow,
  parseMaybeJson,
  resolveClientFlow,
} from '../_shared/linkTemplate.js';

const UUID = 'a1b2c3d4-e5f6-5789-8abc-def012345678';

test('builds VLESS + Reality + Vision share link', () => {
  const inbound = {
    protocol: 'vless',
    port: 443,
    listen: '0.0.0.0',
    remark: 'DE Frankfurt 🇩🇪',
    settings: JSON.stringify({
      clients: [{ id: 'seed-uuid', flow: 'xtls-rprx-vision' }],
      decryption: 'none',
    }),
    streamSettings: JSON.stringify({
      network: 'tcp',
      security: 'reality',
      realitySettings: {
        serverNames: ['www.microsoft.com'],
        shortIds: ['ab12cd34'],
        settings: {
          publicKey: 'PUBKEY_REALITY_123',
          fingerprint: 'chrome',
          spiderX: '/',
        },
      },
    }),
  };

  const link = buildClientLinkFromInbound(inbound, UUID, 'node.example.com');
  assert.ok(link.startsWith(`vless://${UUID}@node.example.com:443?`));
  const parsed = new URL(link);
  assert.equal(parsed.searchParams.get('type'), 'tcp');
  assert.equal(parsed.searchParams.get('security'), 'reality');
  assert.equal(parsed.searchParams.get('flow'), 'xtls-rprx-vision');
  assert.equal(parsed.searchParams.get('encryption'), 'none');
  assert.equal(parsed.searchParams.get('pbk'), 'PUBKEY_REALITY_123');
  assert.equal(parsed.searchParams.get('fp'), 'chrome');
  assert.equal(parsed.searchParams.get('sni'), 'www.microsoft.com');
  assert.equal(parsed.searchParams.get('sid'), 'ab12cd34');
  assert.equal(parsed.searchParams.get('spx'), '/');
  assert.equal(decodeURIComponent(parsed.hash.slice(1)), 'DE Frankfurt 🇩🇪');
  assert.equal(extractInboundFlow(inbound), 'xtls-rprx-vision');
  assert.equal(resolveClientFlow([inbound]), 'xtls-rprx-vision');
  assert.equal(extractFlowFromLinks(JSON.stringify([link])), 'xtls-rprx-vision');
});

test('builds VMess + WS + TLS base64 JSON link', () => {
  const inbound = {
    protocol: 'vmess',
    port: 8443,
    remark: 'NL Node',
    settings: JSON.stringify({ clients: [{ id: 'seed', alterId: 0 }], security: 'auto' }),
    streamSettings: JSON.stringify({
      network: 'ws',
      security: 'tls',
      wsSettings: { path: '/ws-vender', headers: { Host: 'cdn.example.com' } },
      tlsSettings: { serverName: 'cdn.example.com', alpn: ['h2', 'http/1.1'] },
    }),
  };

  const link = buildClientLinkFromInbound(inbound, UUID, '1.2.3.4');
  assert.ok(link.startsWith('vmess://'));
  const decoded = JSON.parse(Buffer.from(link.slice('vmess://'.length), 'base64').toString('utf8'));
  assert.equal(decoded.id, UUID);
  assert.equal(decoded.add, '1.2.3.4');
  assert.equal(decoded.port, '8443');
  assert.equal(decoded.net, 'ws');
  assert.equal(decoded.path, '/ws-vender');
  assert.equal(decoded.host, 'cdn.example.com');
  assert.equal(decoded.tls, 'tls');
  assert.equal(decoded.sni, 'cdn.example.com');
  assert.equal(decoded.alpn, 'h2,http/1.1');
});

test('builds Trojan + gRPC + TLS link', () => {
  const inbound = {
    protocol: 'trojan',
    port: 2053,
    remark: 'TR',
    streamSettings: JSON.stringify({
      network: 'grpc',
      security: 'tls',
      grpcSettings: { serviceName: 'vender-grpc', multiMode: true },
      tlsSettings: { serverName: 'tr.example.com', alpn: ['h2'] },
    }),
  };

  const link = buildClientLinkFromInbound(inbound, UUID, 'tr.example.com');
  const parsed = new URL(link);
  assert.equal(parsed.protocol, 'trojan:');
  assert.equal(parsed.username, UUID);
  assert.equal(parsed.searchParams.get('type'), 'grpc');
  assert.equal(parsed.searchParams.get('serviceName'), 'vender-grpc');
  assert.equal(parsed.searchParams.get('mode'), 'multi');
  assert.equal(parsed.searchParams.get('sni'), 'tr.example.com');
});

test('wraps raw IPv6 hosts in brackets for URI schemes and keeps bare IPv6 for VMess JSON', () => {
  const vlessInbound = {
    protocol: 'vless',
    port: 443,
    listen: '2001:db8::1',
    streamSettings: JSON.stringify({ network: 'tcp', security: 'none' }),
  };
  const vlessLink = buildClientLinkFromInbound(vlessInbound, UUID, 'fallback.example.com');
  assert.ok(vlessLink.includes('@[2001:db8::1]:443?'));
  assert.equal(new URL(vlessLink).hostname, '[2001:db8::1]');

  const vmessInbound = {
    protocol: 'vmess',
    port: 443,
    listen: '[2001:db8::2]',
    streamSettings: JSON.stringify({ network: 'tcp', security: 'none' }),
  };
  const vmessLink = buildClientLinkFromInbound(vmessInbound, UUID, 'fallback.example.com');
  const decoded = JSON.parse(Buffer.from(vmessLink.slice('vmess://'.length), 'base64').toString('utf8'));
  assert.equal(decoded.add, '2001:db8::2');
});

test('supports xhttp and splithttp transport query params', () => {
  const xhttpInbound = {
    protocol: 'vless',
    port: 443,
    streamSettings: JSON.stringify({
      network: 'xhttp',
      security: 'tls',
      xhttpSettings: { path: '/xhttp-path', host: 'xh.example.com', mode: 'packet-up' },
      tlsSettings: { serverName: 'xh.example.com' },
    }),
  };
  const link1 = buildClientLinkFromInbound(xhttpInbound, UUID, 'xh.example.com');
  const p1 = new URL(link1);
  assert.equal(p1.searchParams.get('type'), 'xhttp');
  assert.equal(p1.searchParams.get('path'), '/xhttp-path');
  assert.equal(p1.searchParams.get('host'), 'xh.example.com');
  assert.equal(p1.searchParams.get('mode'), 'packet-up');

  const splitInbound = {
    protocol: 'trojan',
    port: 443,
    streamSettings: JSON.stringify({
      network: 'splithttp',
      security: 'tls',
      splithttpSettings: { path: '/split', headers: { Host: 'sh.example.com' }, mode: 'auto' },
    }),
  };
  const link2 = buildClientLinkFromInbound(splitInbound, UUID, 'sh.example.com');
  const p2 = new URL(link2);
  assert.equal(p2.searchParams.get('type'), 'splithttp');
  assert.equal(p2.searchParams.get('path'), '/split');
  assert.equal(p2.searchParams.get('host'), 'sh.example.com');
  assert.equal(p2.searchParams.get('mode'), 'auto');
});

test('validates ports strictly and rejects invalid ports', () => {
  for (const badPort of [0, -1, 65536, 1.5, NaN, 'abc', null, undefined]) {
    const link = buildClientLinkFromInbound(
      { protocol: 'vless', port: badPort, streamSettings: '{}' },
      UUID,
      'example.com',
    );
    assert.equal(link, null, `expected null for bad port ${String(badPort)}`);
  }
});

test('parseMaybeJson returns null on malformed JSON and URL-encodes userinfo', () => {
  assert.equal(parseMaybeJson('{not-valid-json'), null);
  assert.equal(parseMaybeJson(''), null);
  assert.equal(parseMaybeJson(null), null);

  const inbound = {
    protocol: 'trojan',
    port: 443,
    settings: '{malformed',
    streamSettings: '{also-malformed',
  };
  const link = buildClientLinkFromInbound(inbound, 'user@with:special/chars', 'example.com');
  assert.ok(link.startsWith('trojan://user%40with%3Aspecial%2Fchars@example.com:443?'));
});
