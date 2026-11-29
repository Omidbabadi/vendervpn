import { Agent } from 'undici';

/**
 * Thin REST client for the self-hosted 3x-ui panel. Shared shape with the
 * other two functions; kept duplicated per-function since each Appwrite
 * Function deploys its own isolated bundle.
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

  /** POST /panel/api/clients/bulkResetTraffic — zero counters for many clients, re-enables each. */
  bulkResetTraffic(emails) {
    return this.#request('POST', '/panel/api/clients/bulkResetTraffic', { emails });
  }

  /** POST /panel/api/clients/update/{email} — full-replace update (used to raise totalGB + enable). */
  updateClient(email, client) {
    return this.#request('POST', `/panel/api/clients/update/${encodeURIComponent(email)}`, client);
  }
}

export class XuiError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
