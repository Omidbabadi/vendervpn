import { createHash } from 'node:crypto';

/**
 * Fixed RFC-4122 DNS namespace UUID (`6ba7b810-9dad-11d1-80b4-00c04fd430c8`)
 * used to derive deterministic UUIDv5 client IDs so concurrent first-launch
 * requests for the same device always compute the exact same 3x-ui UUID.
 */
const UUIDV5_NAMESPACE = Buffer.from('6ba7b8109dad11d180b400c04fd430c8', 'hex');

/**
 * Salted SHA-256 hash of a device ID, used as the 3x-ui client `email`
 * remark until a Play Integrity-based identity replaces it. `DEVICE_HASH_SALT`
 * is a secret distinct from the legacy quota function's `DEVICE_PEPPER`.
 */
export function hashDevice(salt, platform, deviceId) {
  return createHash('sha256').update(`${salt}:${platform}:${deviceId}`, 'utf8').digest('hex');
}

/**
 * Derives a deterministic, valid RFC-4122 UUIDv5 from `(salt, deviceHash)`.
 * Eliminates first-launch split-brain between concurrent requests and guarantees
 * a strict UUID format required by Xray/3x-ui VLESS/VMess clients.
 */
export function deriveClientUuid(salt, deviceHash) {
  const hash = createHash('sha1')
    .update(UUIDV5_NAMESPACE)
    .update(`vendervpn:client:${salt}:${deviceHash}`, 'utf8')
    .digest();

  const bytes = Buffer.from(hash.subarray(0, 16));
  // Set RFC-4122 version 5 (0101xxxx) and variant (10xxxxxx).
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  const hex = bytes.toString('hex');
  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    hex.slice(12, 16),
    hex.slice(16, 20),
    hex.slice(20, 32),
  ].join('-');
}
