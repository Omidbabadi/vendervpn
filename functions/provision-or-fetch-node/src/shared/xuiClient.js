import { createHash } from 'node:crypto';
import { Agent, buildConnector } from 'undici';

import { normalizeFingerprint, timingSafeEqualStr } from './http.js';

let warnedInsecureTls = false;

/**
 * Classifies the active TLS mode for observability and tests.
 */
export function resolveTlsMode({ panelCaCertPem, panelCertSha256, insecureSkipTlsVerify } = {}) {
  const hasCa = Boolean(panelCaCertPem && String(panelCaCertPem).trim());
  const hasPin = Boolean(normalizeFingerprint(panelCertSha256));
  if (hasCa && hasPin) return 'ca_and_pin';
  if (hasPin) return 'pin';
  if (hasCa) return 'ca';
  if (insecureSkipTlsVerify === true) return 'insecure_skip';
  return 'strict';
}

/**
 * Builds a scoped `undici.Agent` for communicating with the 3x-ui panel:
 * - Default: strict TLS verification (`rejectUnauthorized: true`).
 * - `panelCaCertPem`: trusts the supplied CA/self-signed cert with strict verification.
 * - `panelCertSha256`: pins the peer leaf certificate's SHA-256 fingerprint before any
 *   HTTP request bytes (including Authorization headers) are transmitted.
 * - `insecureSkipTlsVerify`: only disables TLS verification when explicitly opted in,
 *   logging a one-time security warning.
 */
export function buildXuiDispatcher(
  { panelCaCertPem = '', panelCertSha256 = '', insecureSkipTlsVerify = false } = {},
  { warn = (msg) => console.warn(msg) } = {},
) {
  const ca = String(panelCaCertPem || '').trim();
  const pin = normalizeFingerprint(panelCertSha256);
  if (pin && !/^[0-9a-f]{64}$/.test(pin)) {
    throw new Error('XUI_CERT_SHA256 must be a 64-character hex SHA-256 fingerprint');
  }

  if (pin) {
    const baseConnect = buildConnector(
      ca
        ? { ca, rejectUnauthorized: true }
        : { rejectUnauthorized: false },
    );
    return new Agent({
      connect(options, callback) {
        baseConnect(options, (err, socket) => {
          if (err) return callback(err, null);
          if (options.protocol !== 'https:') return callback(null, socket);
          try {
            const cert =
              typeof socket.getPeerCertificate === 'function'
                ? socket.getPeerCertificate(false)
                : null;
            if (!cert || !cert.raw) {
              const pinErr = new Error('XUI TLS peer certificate unavailable for SHA-256 pin check');
              socket.destroy(pinErr);
              return callback(pinErr, null);
            }
            const actual = createHash('sha256').update(cert.raw).digest('hex');
            if (!timingSafeEqualStr(actual, pin)) {
              const pinErr = new Error(
                `XUI TLS certificate SHA-256 pin mismatch (received ${actual.slice(0, 16)}...)`,
              );
              socket.destroy(pinErr);
              return callback(pinErr, null);
            }
            return callback(null, socket);
          } catch (verifyErr) {
            socket.destroy(verifyErr);
            return callback(verifyErr, null);
          }
        });
      },
    });
  }

  if (ca) {
    return new Agent({ connect: { ca, rejectUnauthorized: true } });
  }

  if (insecureSkipTlsVerify === true) {
    if (!warnedInsecureTls) {
      warnedInsecureTls = true;
      warn(
        'WARNING: XUI_INSECURE_SKIP_TLS_VERIFY=true disables TLS verification for 3x-ui panel. Configure XUI_CA_CERT_PEM or XUI_CERT_SHA256 for production.',
      );
    }
    return new Agent({ connect: { rejectUnauthorized: false } });
  }

  return new Agent({ connect: { rejectUnauthorized: true } });
}

/**
 * Thin REST client for the self-hosted 3x-ui panel.
 *
 * `panelUrl` is the full base URL including port and secret web base path,
 * with no trailing slash (e.g. https://host:2099/<secretBasePath>). Routes
 * are `${panelUrl}/panel/api/...`.
 */
export class XuiClient {
  #closed = false;

  constructor(
    {
      panelUrl,
      panelApiToken,
      panelCaCertPem = '',
      panelCertSha256 = '',
      insecureSkipTlsVerify = false,
      timeoutMs = 10_000,
    },
    { fetchImpl = globalThis.fetch, dispatcher, warn } = {},
  ) {
    this.panelUrl = panelUrl;
    this.token = panelApiToken;
    this.timeoutMs = timeoutMs;
    this.fetchImpl = fetchImpl;
    this.tlsMode = resolveTlsMode({
      panelCaCertPem,
      panelCertSha256,
      insecureSkipTlsVerify,
    });
    this.dispatcher =
      dispatcher ??
      buildXuiDispatcher(
        { panelCaCertPem, panelCertSha256, insecureSkipTlsVerify },
        { warn },
      );
  }

  async #request(method, path, body) {
    let res;
    try {
      res = await this.fetchImpl(`${this.panelUrl}${path}`, {
        method,
        dispatcher: this.dispatcher,
        signal: AbortSignal.timeout(this.timeoutMs),
        headers: {
          Authorization: `Bearer ${this.token}`,
          Accept: 'application/json',
          ...(body ? { 'Content-Type': 'application/json' } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      });
    } catch (err) {
      if (err?.name === 'TimeoutError' || err?.name === 'AbortError') {
        throw new XuiError(504, `panel request timed out after ${this.timeoutMs}ms`, { cause: err });
      }
      const msg = err?.cause?.message || err?.message || 'panel network error';
      throw new XuiError(0, msg, { cause: err });
    }

    const text = await res.text();
    let json;
    try {
      json = text ? JSON.parse(text) : {};
    } catch {
      throw new XuiError(res.status, `non-JSON response from panel: ${text.slice(0, 200)}`);
    }
    if (!res.ok || json.success === false) {
      throw new XuiError(res.status, json.msg || `panel request failed (${res.status})`);
    }
    return json.obj;
  }

  /** GET /panel/api/inbounds/list — every inbound, including clientStats. */
  listInbounds() {
    return this.#request('GET', '/panel/api/inbounds/list');
  }

  /** GET /panel/api/clients/list — every client with inboundIds and traffic. */
  listClients() {
    return this.#request('GET', '/panel/api/clients/list');
  }

  /** GET /panel/api/clients/get/{email} */
  getClient(email) {
    return this.#request('GET', `/panel/api/clients/get/${encodeURIComponent(email)}`);
  }

  /**
   * POST /panel/api/clients/add — create one client and attach it to many
   * inbounds in a single call (the shared-pool client).
   */
  addClient(client, inboundIds) {
    return this.#request('POST', '/panel/api/clients/add', { client, inboundIds });
  }

  /** POST /panel/api/clients/update/{email} — full-replace update. */
  updateClient(email, client) {
    return this.#request('POST', `/panel/api/clients/update/${encodeURIComponent(email)}`, client);
  }

  /** POST /panel/api/clients/{email}/attach — attach an existing client to more inbounds. */
  attachClient(email, inboundIds) {
    return this.#request('POST', `/panel/api/clients/${encodeURIComponent(email)}/attach`, {
      inboundIds,
    });
  }

  /** POST /panel/api/clients/resetTraffic/{email} — zero counters, re-enable. */
  resetClientTraffic(email) {
    return this.#request('POST', `/panel/api/clients/resetTraffic/${encodeURIComponent(email)}`);
  }

  /** POST /panel/api/clients/bulkResetTraffic — zero counters for many clients. */
  bulkResetTraffic(emails) {
    return this.#request('POST', '/panel/api/clients/bulkResetTraffic', { emails });
  }

  /** Closes the underlying undici Agent so no idle sockets leak. */
  async close() {
    if (this.#closed) return;
    this.#closed = true;
    if (this.dispatcher && typeof this.dispatcher.close === 'function') {
      await this.dispatcher.close();
    }
  }
}

export class XuiError extends Error {
  constructor(status, message, options) {
    super(message, options);
    this.name = 'XuiError';
    this.status = status;
  }

  /**
   * True only when 3x-ui explicitly reports that the client does not exist
   * (HTTP 404, or a 2xx/4xx non-auth JSON error with a "not found" message).
   * Auth failures (401/403), 5xx errors, timeouts, and network errors always
   * return false so callers fail fast instead of masking outages.
   */
  static isNotFound(err) {
    if (!(err instanceof XuiError || err?.name === 'XuiError')) return false;
    if (err.status === 404) return true;
    if (err.status === 401 || err.status === 403 || err.status === 0 || err.status >= 500) {
      return false;
    }
    return /\bnot\s*found\b|\bdoes\s+not\s+exist\b|\bno\s+such\s+client\b/i.test(err.message);
  }
}

export function _resetInsecureTlsWarningForTests() {
  warnedInsecureTls = false;
}
