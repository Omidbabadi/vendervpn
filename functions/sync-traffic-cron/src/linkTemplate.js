/**
 * Serializes a live 3x-ui inbound into a client-ready share link
 * (vless:// / vmess:// / trojan://), built directly from the inbound's own
 * `protocol`, `port`, `settings`, and `streamSettings` — no stored
 * templates. Only the uuid segment (and the `#remark` fragment) is
 * per-user; everything else mirrors the panel's current configuration, so
 * the link always matches what the panel will actually serve.
 */

const DEFAULT_REMARK = 'Vender';

/**
 * @param {object} inbound a single entry from GET /panel/api/inbounds/list
 * @param {string} clientUuid the shared-pool client's uuid
 * @param {string} defaultHost fallback host (XUI_PANEL_URL's hostname) used
 *   when the inbound has no externalProxy and listens on 0.0.0.0/::/''
 * @returns {string|null} a share link, or null if the inbound's
 *   protocol/network/security combination isn't supported yet
 */
export function buildClientLinkFromInbound(inbound, clientUuid, defaultHost) {
  const protocol = String(inbound.protocol || '').toLowerCase();
  const settings = parseMaybeJson(inbound.settings) ?? {};
  const stream = parseMaybeJson(inbound.streamSettings) ?? {};
  const { host, port } = resolveEndpoint(inbound, defaultHost);
  const remark = encodeURIComponent(inbound.remark || DEFAULT_REMARK);

  switch (protocol) {
    case 'vless':
      return buildVless({ settings, stream, host, port, clientUuid, remark });
    case 'trojan':
      return buildTrojan({ stream, host, port, clientUuid, remark });
    case 'vmess':
      return buildVmess({ settings, stream, host, port, clientUuid, remark });
    default:
      return null;
  }
}

/** Host/port the client should dial: externalProxy > listen (if bound) > defaultHost; port always from the inbound. */
function resolveEndpoint(inbound, defaultHost) {
  const port = Number(inbound.port);
  const externalProxies = Array.isArray(inbound.externalProxy)
    ? inbound.externalProxy
    : parseMaybeJson(inbound.externalProxy);
  if (Array.isArray(externalProxies) && externalProxies.length > 0) {
    const proxy = externalProxies[0];
    if (proxy && proxy.dest) {
      return { host: proxy.dest, port: Number(proxy.port) || port };
    }
  }
  const listen = String(inbound.listen || '').trim();
  if (listen && listen !== '0.0.0.0' && listen !== '::') {
    return { host: listen, port };
  }
  return { host: defaultHost, port };
}

function buildVless({ settings, stream, host, port, clientUuid, remark }) {
  const client = (settings.clients || [])[0] || {};
  const params = new URLSearchParams();
  params.set('type', stream.network || 'tcp');

  const security = stream.security || 'none';
  params.set('security', security);

  if (client.flow) {
    params.set('flow', client.flow);
  }
  if (settings.encryption) {
    params.set('encryption', settings.encryption);
  } else {
    params.set('encryption', 'none');
  }

  applyNetworkParams(params, stream);

  if (security === 'reality') {
    applyRealityParams(params, stream.realitySettings || {});
  } else if (security === 'tls') {
    applyTlsParams(params, stream.tlsSettings || {});
  }

  return `vless://${clientUuid}@${host}:${port}?${params.toString()}#${remark}`;
}

function buildTrojan({ stream, host, port, clientUuid, remark }) {
  const params = new URLSearchParams();
  params.set('type', stream.network || 'tcp');
  const security = stream.security || 'tls';
  params.set('security', security);

  applyNetworkParams(params, stream);

  if (security === 'reality') {
    applyRealityParams(params, stream.realitySettings || {});
  } else if (security === 'tls') {
    applyTlsParams(params, stream.tlsSettings || {});
  }

  return `trojan://${clientUuid}@${host}:${port}?${params.toString()}#${remark}`;
}

function buildVmess({ settings, stream, host, port, clientUuid, remark }) {
  const client = (settings.clients || [])[0] || {};
  const payload = {
    v: '2',
    ps: decodeURIComponent(remark),
    add: host,
    port: String(port),
    id: clientUuid,
    aid: String(client.alterId ?? 0),
    scy: settings.security || 'auto',
    net: stream.network || 'tcp',
    type: 'none',
    host: '',
    path: '',
    tls: stream.security === 'tls' ? 'tls' : '',
    sni: '',
    alpn: '',
  };

  if (stream.network === 'ws' && stream.wsSettings) {
    payload.path = stream.wsSettings.path || '';
    payload.host = stream.wsSettings.host || headerHost(stream.wsSettings.headers);
  } else if (stream.network === 'httpupgrade' && stream.httpupgradeSettings) {
    payload.path = stream.httpupgradeSettings.path || '';
    payload.host = stream.httpupgradeSettings.host || headerHost(stream.httpupgradeSettings.headers);
  } else if (stream.network === 'grpc' && stream.grpcSettings) {
    payload.path = stream.grpcSettings.serviceName || '';
    payload.type = stream.grpcSettings.multiMode ? 'multi' : 'gun';
  } else if (stream.network === 'tcp' && stream.tcpSettings?.header?.type === 'http') {
    payload.type = 'http';
    payload.path = (stream.tcpSettings.header.request?.path || []).join(',');
    payload.host = (stream.tcpSettings.header.request?.headers?.Host || []).join(',');
  }

  if (stream.security === 'tls' && stream.tlsSettings) {
    payload.sni = stream.tlsSettings.serverName || '';
    payload.alpn = (stream.tlsSettings.alpn || []).join(',');
  }

  const json = JSON.stringify(payload);
  const base64 = Buffer.from(json, 'utf8').toString('base64');
  return `vmess://${base64}`;
}

/** network (streamSettings.network)-specific query params shared by vless/trojan. */
function applyNetworkParams(params, stream) {
  const network = stream.network || 'tcp';
  if (network === 'ws' && stream.wsSettings) {
    if (stream.wsSettings.path) params.set('path', stream.wsSettings.path);
    const host = stream.wsSettings.host || headerHost(stream.wsSettings.headers);
    if (host) params.set('host', host);
  } else if (network === 'httpupgrade' && stream.httpupgradeSettings) {
    if (stream.httpupgradeSettings.path) params.set('path', stream.httpupgradeSettings.path);
    const host = stream.httpupgradeSettings.host || headerHost(stream.httpupgradeSettings.headers);
    if (host) params.set('host', host);
  } else if (network === 'grpc' && stream.grpcSettings) {
    if (stream.grpcSettings.serviceName) params.set('serviceName', stream.grpcSettings.serviceName);
    params.set('mode', stream.grpcSettings.multiMode ? 'multi' : 'gun');
  } else if (network === 'tcp' && stream.tcpSettings?.header?.type === 'http') {
    params.set('headerType', 'http');
    const path = (stream.tcpSettings.header.request?.path || []).join(',');
    if (path) params.set('path', path);
    const host = (stream.tcpSettings.header.request?.headers?.Host || []).join(',');
    if (host) params.set('host', host);
  }
}

function applyRealityParams(params, reality) {
  params.set('pbk', reality.settings?.publicKey || '');
  params.set('fp', reality.settings?.fingerprint || 'chrome');
  const sni = (reality.serverNames || [])[0] || '';
  if (sni) params.set('sni', sni);
  const shortIds = reality.shortIds || [];
  if (shortIds.length > 0) params.set('sid', shortIds[0]);
  const spx = reality.settings?.spiderX;
  if (spx) params.set('spx', spx);
}

function applyTlsParams(params, tls) {
  if (tls.serverName) params.set('sni', tls.serverName);
  const fp = tls.settings?.fingerprint;
  if (fp) params.set('fp', fp);
  const alpn = tls.alpn || [];
  if (alpn.length > 0) params.set('alpn', alpn.join(','));
}

function headerHost(headers) {
  if (!headers) return '';
  const value = headers.Host ?? headers.host;
  if (Array.isArray(value)) return value[0] || '';
  return value || '';
}

function parseMaybeJson(value) {
  if (value == null) return value;
  if (typeof value !== 'string') return value;
  if (!value) return value;
  try {
    return JSON.parse(value);
  } catch {
    return value;
  }
}
