import { createHash } from 'node:crypto';

/**
 * Salted SHA-256 hash of a device ID, used as the 3x-ui client `email`
 * remark until a Play Integrity-based identity replaces it. `DEVICE_HASH_SALT`
 * is a secret distinct from the legacy quota function's `DEVICE_PEPPER`.
 */
export function hashDevice(salt, platform, deviceId) {
  return createHash('sha256').update(`${salt}:${platform}:${deviceId}`, 'utf8').digest('hex');
}
