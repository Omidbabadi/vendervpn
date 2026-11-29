import { Agent } from 'undici';

/**
 * Thin REST client for the self-hosted 3x-ui panel.
 *
 * `panelUrl` is the full base URL including port and secret web base path,
 * with no trailing slash (e.g. https://host:2099/<secretBasePath>). Routes
 * are `${panelUrl}/panel/api/...`.
 *
 * The panel is reached over TLS with a self-signed certificate on a raw IP,
 * so certificate verification is disabled for this connection only — never
 * reuse `insecureDispatcher` for any other host.
 */
export class XuiClient {
  constructor({ panelUrl, panelApiToken }) {
    this.panelUrl = panelUrl;
    this.token = panelApiToken;
    this.dispatcher = new Agent({ connect: { rejectUnauthorized: false } });
  }

  async #request(method, path, body) {
    const res = await fetch(`${this.panelUrl}${path}`, {
      method,
      dispatcher: this.dispatcher,
      headers: {
        Authorization: `Bearer ${this.token}`,
        Accept: 'application/json',
        ...(body ? { 'Content-Type': 'application/json' } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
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

  /** POST /panel/api/clients/resetTraffic/{email} — zero counters, re-enable. */
  resetClientTraffic(email) {
    return this.#request('POST', `/panel/api/clients/resetTraffic/${encodeURIComponent(email)}`);
  }

  /** POST /panel/api/clients/bulkResetTraffic — zero counters for many clients. */
  bulkResetTraffic(emails) {
    return this.#request('POST', '/panel/api/clients/bulkResetTraffic', { emails });
  }

  /** GET /panel/api/clients/get/{email} */
  getClient(email) {
    return this.#request('GET', `/panel/api/clients/get/${encodeURIComponent(email)}`);
  }
}

export class XuiError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
