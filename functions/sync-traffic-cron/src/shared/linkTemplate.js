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
 * Extracts the configured VLESS `flow` (e.g. `xtls-rprx-vision`) from a
 * 3x-ui inbound so client provisioning and link generation always agree.
 */
export function extractInboundFlow(inbound) {
  if (!inbound) return '';
  const settings = parseMaybeJson(inbound.settings);
  if (!settings || typeof settings !== 'object') return '';
  if (Array.isArray(settings.clients)) {
    for (const c of settings.clients) {
      if (c && typeof c.flow === 'string' && c.flow.trim()) {
        return c.flow.trim();
      }
    }
  }
  if (typeof settings.flow === 'string' && settings.flow.trim()) {
    return settings.flow.trim();
  }
  return '';
}

/**
 * Finds the shared VLESS flow across a list of enabled inbounds, if any.
 */
export function resolveClientFlow(inbounds) {
  for (const ib of inbounds ?? []) {
    if (String(ib?.protocol || '').toLowerCase() !== 'vless') continue;
    const flow = extractInboundFlow(ib);
    if (flow) return flow;
  }
  return '';
}

/**
 * Extracts a VLESS `flow` parameter from a stored `v2rayLinks` JSON string or
 * array so full-replace updates preserve Vision/XTLS flow settings.
 */
export function extractFlowFromLinks(v2rayLinks) {
  const list = Array.isArray(v2rayLinks) ? v2rayLinks : parseMaybeJson(v2rayLinks);
  if (!Array.isArray(list)) return '';
  for (const link of list) {
    if (typeof link !== 'string' || !link.toLowerCase().startsWith('vless://')) continue;
    try {
      const parsed = new URL(link);
      const flow = parsed.searchParams.get('flow');
      if (flow && flow.trim()) return flow.trim();
    } catch {
      // skip malformed link
    }
  }
  return '';
}

/**
 * @param {object} inbound a single entry from GET /panel/api/inbounds/list
 * @param {string} clientUuid the shared-pool client's uuid
 * @param {string} defaultHost fallback host (XUI_PANEL_URL's hostname) used
 *   when the inbound has no externalProxy and listens on 0.0.0.0/::/''
 * @param {{ flow?: string }} [options] optional overrides (e.g., explicit VLESS flow)
 * @returns {string|null} a share link, or null if the inbound is invalid or
 *   uses an unsupported protocol
 */
export function buildClientLinkFromInbound(inbound, clientUuid, defaultHost, options = {}) {
  if (!inbound || typeof inbound !== 'object') return null;
  if (typeof clientUuid !== 'string' || !clientUuid.trim()) return null;

  const protocol = String(inbound.protocol || '').toLowerCase();
  const settings = parseMaybeJson(inbound.settings) ?? {};
  const stream = parseMaybeJson(inbound.streamSettings) ?? {};
  const endpoint = resolveEndpoint(inbound, defaultHost);
  if (!endpoint) return null;

  const { host, port } = endpoint;
  const remark = encodeURIComponent(inbound.remark || DEFAULT_REMARK);

  switch (protocol) {
    case 'vless':
      return buildVless({
        inbound,
        settings,
        stream,
        host,
        port,
        clientUuid,
        remark,
        flowOverride: options.flow,
      });
    case 'trojan':
      return buildTrojan({ stream, host, port, clientUuid, remark });
    case 'vmess':
      return buildVmess({ settings, stream, host, port, clientUuid, remark });
    default:
      return null;
  }
}

function isValidPort(port) {
  return Number.isInteger(port) && port >= 1 && port <= 65535;
}

function stripBrackets(host) {
  const trimmed = String(host ?? '').trim();
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed.slice(1, -1);
  }
  return trimmed;
}

function formatHostForUri(host) {
  const bare = stripBrackets(host);
  if (!bare) return '';
  if (bare.includes(':')) {
    return `[${bare}]`;
  }
  return bare;
}

/** Host/port the client should dial: externalProxy > listen (if bound) > defaultHost; port validated 1..65535. */
function resolveEndpoint(inbound, defaultHost) {
  const inboundPort = Number(inbound.port);
  let host = '';
  let port = inboundPort;

  const externalProxies = Array.isArray(inbound.externalProxy)
    ? inbound.externalProxy
    : parseMaybeJson(inbound.externalProxy);

  if (Array.isArray(externalProxies) && externalProxies.length > 0) {
    const proxy = externalProxies[0];
    if (proxy && proxy.dest && String(proxy.dest).trim()) {
      host = String(proxy.dest).trim();
      const proxyPort = Number(proxy.port);
      port = proxy.port !== undefined && proxy.port !== null && proxy.port !== '' ? proxyPort : inboundPort;
    }
  }

  if (!host) {
    const listen = String(inbound.listen || '').trim();
    if (listen && listen !== '0.0.0.0' && listen !== '::' && listen !== '[::]') {
      host = listen;
    } else {
      host = String(defaultHost || '').trim();
    }
  }

  if (!host || !isValidPort(port)) {
    return null;
  }

  return { host: stripBrackets(host), port };
}

function buildVless({ inbound, settings, stream, host, port, clientUuid, remark, flowOverride }) {
  const params = new URLSearchParams();
  params.set('type', stream.network || 'tcp');

  const security = stream.security || 'none';
  params.set('security', security);

  const flow = flowOverride !== undefined ? flowOverride : extractInboundFlow(inbound);
  if (flow) {
    params.set('flow', flow);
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

  const userInfo = encodeURIComponent(clientUuid);
  const uriHost = formatHostForUri(host);
  return `vless://${userInfo}@${uriHost}:${port}?${params.toString()}#${remark}`;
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

  const userInfo = encodeURIComponent(clientUuid);
  const uriHost = formatHostForUri(host);
  return `trojan://${userInfo}@${uriHost}:${port}?${params.toString()}#${remark}`;
}

function buildVmess({ settings, stream, host, port, clientUuid, remark }) {
  const client = (Array.isArray(settings.clients) ? settings.clients[0] : null) || {};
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
  } else if ((stream.network === 'xhttp' || stream.network === 'splithttp') && (stream.xhttpSettings || stream.splithttpSettings)) {
    const xhttp = stream.xhttpSettings || stream.splithttpSettings;
    payload.path = xhttp.path || '';
    payload.host = xhttp.host || headerHost(xhttp.headers);
    if (xhttp.mode) payload.type = xhttp.mode;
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
  } else if ((network === 'xhttp' || network === 'splithttp') && (stream.xhttpSettings || stream.splithttpSettings)) {
    const xhttp = stream.xhttpSettings || stream.splithttpSettings;
    if (xhttp.path) params.set('path', xhttp.path);
    const host = xhttp.host || headerHost(xhttp.headers);
    if (host) params.set('host', host);
    if (xhttp.mode) params.set('mode', xhttp.mode);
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

/**
 * Parses a JSON string or returns an object directly; returns `null` on empty
 * values or malformed JSON (never returns raw unparsed strings).
 */
export function parseMaybeJson(value) {
  if (value == null || value === '') return null;
  if (typeof value === 'object') return value;
  if (typeof value !== 'string') return null;
  try {
    const parsed = JSON.parse(value);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch {
    return null;
  }
}
