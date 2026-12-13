import {
  intOf,
  readXuiTlsConfig,
  requiredDatabaseId,
  requiredEnv,
} from './shared/http.js';

const ROW_PERMISSIONS_MODES = new Set(['user_read', 'server_only']);

/**
 * Function settings, read from Appwrite function variables so secrets never
 * live in source. Shared shape with sync-traffic-cron and quota-manager.
 */
export function loadConfig(env = process.env) {
  const endpoint = requiredEnv(env, 'APPWRITE_FUNCTION_API_ENDPOINT');
  const projectId = requiredEnv(env, 'APPWRITE_FUNCTION_PROJECT_ID');
  const databaseId = requiredDatabaseId(env);

  const rawFallbackTableId = String(
    env.FALLBACK_CONFIGS_TABLE_ID ?? '6b071b3e001bb7849d16',
  ).trim();
  const fallbackConfigsTableId =
    rawFallbackTableId &&
    rawFallbackTableId.toLowerCase() !== 'none' &&
    rawFallbackTableId.toLowerCase() !== 'false'
      ? rawFallbackTableId
      : '';

  const hasXuiEnv =
    String(env.XUI_PANEL_URL ?? '').trim().length > 0 &&
    String(env.XUI_API_TOKEN ?? '').trim().length > 0;
  const xui =
    hasXuiEnv || !fallbackConfigsTableId
      ? readXuiTlsConfig(env)
      : {
          panelUrl: '',
          defaultHost: '',
          panelApiToken: '',
          panelCaCertPem: '',
          panelCertSha256: '',
          insecureSkipTlsVerify: false,
          timeoutMs: intOf(env, 'XUI_TIMEOUT_MS', 10_000),
        };

  const salt = String(env.DEVICE_HASH_SALT ?? '');
  if (salt.length < 16) {
    throw new Error('DEVICE_HASH_SALT is missing or too short');
  }

  const rowPermissionsMode = String(env.ROW_PERMISSIONS_MODE ?? 'user_read').trim() || 'user_read';
  if (!ROW_PERMISSIONS_MODES.has(rowPermissionsMode)) {
    throw new Error('ROW_PERMISSIONS_MODE must be "user_read" or "server_only"');
  }

  return Object.freeze({
    endpoint,
    projectId,
    databaseId,
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID || 'users_quota',
    fallbackConfigsTableId,
    xuiConfigured: hasXuiEnv,
    ...xui,
    deviceHashSalt: salt,
    baseQuotaBytes: intOf(env, 'BASE_QUOTA_BYTES', 524288000),
    allowDeviceRebind: (env.ALLOW_DEVICE_REBIND ?? '') === 'true',
    rowPermissionsMode,
  });
}
