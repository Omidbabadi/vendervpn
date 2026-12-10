import { createHash, timingSafeEqual } from 'node:crypto';
import { AppwriteException } from 'node-appwrite';

/** An application-level HTTP error mapped directly to a JSON response. */
export class ApiError extends Error {
  constructor(status, code, message = '') {
    super(message || code);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.detail = message;
  }
}

/** Appwrite row ID / transaction ID / grant ID validation pattern (4..36 chars). */
export const ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._-]{3,35}$/;

export function validateId(value) {
  return typeof value === 'string' && ID_PATTERN.test(value);
}

export function isCode(err, code) {
  return (
    (err instanceof AppwriteException || err?.name === 'AppwriteException') &&
    err.code === code
  );
}

export function normalizeHeaders(rawHeaders) {
  return Object.fromEntries(
    Object.entries(rawHeaders ?? {}).map(([k, v]) => [k.toLowerCase(), String(v)]),
  );
}

export function parseBody(req) {
  const text = typeof req.bodyText === 'string' ? req.bodyText : String(req.bodyRaw ?? '');
  if (!text.trim()) return {};
  try {
    const decoded = JSON.parse(text);
    if (decoded && typeof decoded === 'object' && !Array.isArray(decoded)) {
      return decoded;
    }
  } catch {
    // fall through
  }
  throw new ApiError(400, 'invalid_json');
}

/**
 * Constant-time string comparison resistant to both content and length timing
 * side channels by comparing fixed-size SHA-256 digests + byte length.
 */
export function timingSafeEqualStr(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const ha = createHash('sha256').update(a, 'utf8').digest();
  const hb = createHash('sha256').update(b, 'utf8').digest();
  return timingSafeEqual(ha, hb) && Buffer.byteLength(a, 'utf8') === Buffer.byteLength(b, 'utf8');
}

export function requiredEnv(env, key) {
  const v = String(env[key] ?? '').trim();
  if (!v) throw new Error(`${key} is missing`);
  return v;
}

export function requiredDatabaseId(env) {
  const v = String(env.CONFIGS_DATABASE_ID ?? env.APPWRITE_DATABASE_ID ?? '').trim();
  if (!v) throw new Error('CONFIGS_DATABASE_ID (or APPWRITE_DATABASE_ID) is missing');
  return v;
}

/**
 * Reads a strictly positive integer (> 0) from env, rejecting 0, negatives,
 * floats, NaN, and non-numeric strings. Uses `fallback` only when unset/empty.
 */
export function intOf(env, key, fallback) {
  if (!Number.isSafeInteger(fallback) || fallback <= 0) {
    throw new Error(`Invalid fallback for ${key}`);
  }
  const raw = env[key];
  if (raw === undefined || raw === null || String(raw).trim() === '') {
    return fallback;
  }
  const trimmed = String(raw).trim();
  if (!/^\d+$/.test(trimmed)) {
    throw new Error(`${key} must be a positive integer`);
  }
  const n = Number.parseInt(trimmed, 10);
  if (!Number.isSafeInteger(n) || n <= 0) {
    throw new Error(`${key} must be a positive integer`);
  }
  return n;
}

/**
 * Reads an integer in [min, max] from env (allowing 0 when min <= 0).
 */
export function intRangeOf(env, key, fallback, min, max) {
  const raw = env[key];
  if (raw === undefined || raw === null || String(raw).trim() === '') {
    return fallback;
  }
  const trimmed = String(raw).trim();
  if (!/^-?\d+$/.test(trimmed)) {
    throw new Error(`${key} must be an integer between ${min} and ${max}`);
  }
  const n = Number.parseInt(trimmed, 10);
  if (!Number.isSafeInteger(n) || n < min || n > max) {
    throw new Error(`${key} must be an integer between ${min} and ${max}`);
  }
  return n;
}

export function normalizeFingerprint(fp) {
  if (!fp) return '';
  return String(fp).replace(/[:\s]/g, '').toLowerCase();
}

/**
 * Reads and validates common 3x-ui panel URL, token, TLS pinning, and timeout
 * settings across all Appwrite functions.
 */
export function readXuiTlsConfig(env) {
  const panelUrl = requiredEnv(env, 'XUI_PANEL_URL').replace(/\/+$/, '');
  let parsedUrl;
  try {
    parsedUrl = new URL(panelUrl);
    if (parsedUrl.protocol !== 'https:' && parsedUrl.protocol !== 'http:') {
      throw new Error('unsupported protocol');
    }
  } catch {
    throw new Error('XUI_PANEL_URL is not a valid URL');
  }

  const rawPem = String(env.XUI_CA_CERT_PEM ?? '').trim();
  const panelCaCertPem = rawPem ? rawPem.replace(/\\n/g, '\n') : '';

  const panelCertSha256 = normalizeFingerprint(env.XUI_CERT_SHA256 ?? '');
  if (panelCertSha256 && !/^[0-9a-f]{64}$/.test(panelCertSha256)) {
    throw new Error('XUI_CERT_SHA256 must be a 64-character hex SHA-256 fingerprint');
  }

  const insecureSkipTlsVerify = (env.XUI_INSECURE_SKIP_TLS_VERIFY ?? '') === 'true';
  const timeoutMs = intOf(env, 'XUI_TIMEOUT_MS', 10_000);

  return {
    panelUrl,
    defaultHost: parsedUrl.hostname,
    panelApiToken: requiredEnv(env, 'XUI_API_TOKEN'),
    panelCaCertPem,
    panelCertSha256,
    insecureSkipTlsVerify,
    timeoutMs,
  };
}

export function chunkArray(items, size) {
  const chunks = [];
  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }
  return chunks;
}

/**
 * Runs `worker(item, index)` over `items` with bounded concurrency using
 * `Promise.allSettled`, preserving order and isolating individual failures.
 */
export async function runWithConcurrency(items, concurrency, worker) {
  const results = new Array(items.length);
  const limit = Math.max(1, Math.min(concurrency, items.length || 1));
  let cursor = 0;

  async function next() {
    while (cursor < items.length) {
      const idx = cursor++;
      try {
        const value = await worker(items[idx], idx);
        results[idx] = { status: 'fulfilled', value };
      } catch (reason) {
        results[idx] = { status: 'rejected', reason };
      }
    }
  }

  await Promise.all(Array.from({ length: limit }, () => next()));
  return results;
}
