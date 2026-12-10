import { verify as cryptoVerify } from 'node:crypto';

export const DEFAULT_ADMOB_VERIFIER_KEYS_URL =
  'https://gstatic.com/admob/reward/verifier-keys.json';
export const DEFAULT_KEYS_TTL_MS = 12 * 60 * 60 * 1000; // 12 hours

export class SsvVerificationError extends Error {
  constructor(status, code, message = '') {
    super(message || code);
    this.name = 'SsvVerificationError';
    this.status = status;
    this.code = code;
  }
}

/**
 * Extracts the raw query string (without leading '?') from an Appwrite request
 * object or a raw URL / query string. Preserves exact parameter ordering and
 * encoding as required by Google AdMob SSV signature verification.
 */
export function extractRawQueryString(reqOrUrl) {
  if (typeof reqOrUrl === 'string') {
    const qIdx = reqOrUrl.indexOf('?');
    return qIdx >= 0 ? reqOrUrl.slice(qIdx + 1) : reqOrUrl;
  }
  if (!reqOrUrl || typeof reqOrUrl !== 'object') return '';
  if (typeof reqOrUrl.queryString === 'string' && reqOrUrl.queryString.length > 0) {
    return reqOrUrl.queryString.startsWith('?')
      ? reqOrUrl.queryString.slice(1)
      : reqOrUrl.queryString;
  }
  if (typeof reqOrUrl.url === 'string') {
    const qIdx = reqOrUrl.url.indexOf('?');
    return qIdx >= 0 ? reqOrUrl.url.slice(qIdx + 1) : '';
  }
  return '';
}

/**
 * Decodes an AdMob base64url-encoded DER ECDSA signature into a Buffer.
 */
export function decodeBase64UrlSignature(signature) {
  if (typeof signature !== 'string' || signature.length === 0) {
    throw new SsvVerificationError(401, 'missing_ssv_signature');
  }
  const normalized = signature.replace(/-/g, '+').replace(/_/g, '/');
  if (!/^[A-Za-z0-9+/]+=*$/.test(normalized)) {
    throw new SsvVerificationError(401, 'invalid_ssv_signature');
  }
  const padLen = (4 - (normalized.length % 4)) % 4;
  const padded = normalized + '='.repeat(padLen);
  const buf = Buffer.from(padded, 'base64');
  if (buf.length === 0) {
    throw new SsvVerificationError(401, 'invalid_ssv_signature');
  }
  return buf;
}

/**
 * Fetches Google AdMob verifier keys JSON and returns a Map<string, string>
 * mapping stringified keyId -> PEM public key.
 */
export async function fetchAdMobVerifierKeys(
  keysUrl = DEFAULT_ADMOB_VERIFIER_KEYS_URL,
  { fetchImpl = globalThis.fetch, timeoutMs = 10_000 } = {},
) {
  let res;
  try {
    res = await fetchImpl(keysUrl, {
      method: 'GET',
      signal: AbortSignal.timeout(timeoutMs),
      headers: { Accept: 'application/json' },
    });
  } catch (err) {
    throw new SsvVerificationError(
      502,
      'ssv_keys_fetch_failed',
      err?.message || 'failed to fetch AdMob verifier keys',
    );
  }
  if (!res.ok) {
    throw new SsvVerificationError(
      502,
      'ssv_keys_fetch_failed',
      `AdMob verifier keys HTTP ${res.status}`,
    );
  }
  let body;
  try {
    body = await res.json();
  } catch {
    throw new SsvVerificationError(502, 'ssv_keys_invalid_json');
  }
  return parseVerifierKeysPayload(body);
}

export function parseVerifierKeysPayload(payload) {
  const list = Array.isArray(payload?.keys) ? payload.keys : null;
  if (!list) {
    throw new SsvVerificationError(502, 'ssv_keys_invalid_format');
  }
  const map = new Map();
  for (const entry of list) {
    const id = entry?.keyId ?? entry?.key_id;
    const pem = entry?.pem;
    if (id !== undefined && id !== null && typeof pem === 'string' && pem.includes('BEGIN PUBLIC KEY')) {
      map.set(String(id), pem);
    }
  }
  return map;
}

/**
 * Stateful verifier with an in-memory TTL cache for Google's public keys
 * (refetches once on an unknown `key_id` to support seamless key rotation).
 */
export class AdMobSsvVerifier {
  #cachedKeys = null;
  #cachedAt = 0;

  constructor({
    keysUrl = DEFAULT_ADMOB_VERIFIER_KEYS_URL,
    ttlMs = DEFAULT_KEYS_TTL_MS,
    fetchKeys,
    fetchImpl = globalThis.fetch,
    now = () => Date.now(),
  } = {}) {
    this.keysUrl = keysUrl;
    this.ttlMs = ttlMs;
    this.now = now;
    this.fetchKeys =
      fetchKeys ??
      (() => fetchAdMobVerifierKeys(this.keysUrl, { fetchImpl }));
  }

  async #getKeyPem(keyId) {
    const nowMs = this.now();
    const expired = !this.#cachedKeys || nowMs - this.#cachedAt >= this.ttlMs;
    let fetchedFresh = false;

    if (expired) {
      this.#cachedKeys = await this.#loadKeyMap();
      this.#cachedAt = nowMs;
      fetchedFresh = true;
    }

    let pem = this.#cachedKeys.get(keyId);
    if (!pem && !fetchedFresh) {
      // Unknown key_id may indicate Google rotated keys; refresh cache once.
      this.#cachedKeys = await this.#loadKeyMap();
      this.#cachedAt = this.now();
      pem = this.#cachedKeys.get(keyId);
    }
    return pem ?? null;
  }

  async #loadKeyMap() {
    const result = await this.fetchKeys();
    if (result instanceof Map) return result;
    return parseVerifierKeysPayload(result);
  }

  clearCache() {
    this.#cachedKeys = null;
    this.#cachedAt = 0;
  }

  /**
   * Verifies a Google AdMob SSV GET callback query string.
   *
   * Per Google AdMob SSV spec:
   * - Message to verify is the exact raw query string substring BEFORE `&signature=`.
   * - `signature` is a base64url-encoded ASN.1 DER ECDSA-SHA256 signature.
   * - `key_id` selects the corresponding ECDSA public key PEM from Google's
   *   `verifier-keys.json`.
   */
  async verify(reqOrQuery) {
    const rawQuery = extractRawQueryString(reqOrQuery);
    if (!rawQuery) {
      throw new SsvVerificationError(400, 'missing_ssv_query');
    }

    const sigMarker = '&signature=';
    const sigIdx = rawQuery.lastIndexOf(sigMarker);
    if (sigIdx <= 0) {
      throw new SsvVerificationError(401, 'missing_ssv_signature');
    }

    const message = rawQuery.slice(0, sigIdx);
    const params = new URLSearchParams(rawQuery);
    const signatureRaw = params.get('signature');
    const keyId = params.get('key_id');

    if (!signatureRaw) {
      throw new SsvVerificationError(401, 'missing_ssv_signature');
    }
    if (!keyId || !/^\d+$/.test(keyId)) {
      throw new SsvVerificationError(401, 'invalid_ssv_key_id');
    }

    const signatureBuf = decodeBase64UrlSignature(signatureRaw);
    const pem = await this.#getKeyPem(keyId);
    if (!pem) {
      throw new SsvVerificationError(401, 'unknown_ssv_key_id');
    }

    let ok = false;
    try {
      ok = cryptoVerify('sha256', Buffer.from(message, 'utf8'), pem, signatureBuf);
    } catch {
      ok = false;
    }

    if (!ok) {
      throw new SsvVerificationError(401, 'invalid_ssv_signature');
    }

    const userId = params.get('user_id') ?? '';
    const transactionId = params.get('transaction_id') ?? '';
    const rewardAmountRaw = params.get('reward_amount');
    const rewardAmount =
      rewardAmountRaw !== null && rewardAmountRaw !== '' ? Number(rewardAmountRaw) : null;

    return {
      verified: true,
      keyId,
      userId,
      transactionId,
      rewardAmount,
      rewardItem: params.get('reward_item') ?? '',
      adUnit: params.get('ad_unit') ?? '',
      adNetwork: params.get('ad_network') ?? '',
      customData: params.get('custom_data') ?? '',
      timestamp: params.get('timestamp') ?? '',
    };
  }
}
