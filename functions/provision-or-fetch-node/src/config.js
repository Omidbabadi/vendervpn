/**
 * Function settings, read from Appwrite function variables so secrets never
 * live in source. Shared shape with sync-traffic-cron and quota-manager.
 */
export function loadConfig(env = process.env) {
  const intOf = (key, fallback) => {
    const n = Number.parseInt(env[key] ?? '', 10);
    return Number.isSafeInteger(n) ? n : fallback;
  };
  const required = (key) => {
    const v = env[key] ?? '';
    if (!v) throw new Error(`${key} is missing`);
    return v;
  };

  const panelUrl = required('XUI_PANEL_URL').replace(/\/+$/, '');
  const salt = env.DEVICE_HASH_SALT ?? '';
  if (salt.length < 16) {
    throw new Error('DEVICE_HASH_SALT is missing or too short');
  }

  let defaultHost;
  try {
    defaultHost = new URL(panelUrl).hostname;
  } catch {
    throw new Error('XUI_PANEL_URL is not a valid URL');
  }

  return Object.freeze({
    endpoint: env.APPWRITE_FUNCTION_API_ENDPOINT ?? '',
    projectId: env.APPWRITE_FUNCTION_PROJECT_ID ?? '',
    databaseId: env.CONFIGS_DATABASE_ID ?? '6b071b2200201ca27bcb',
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID ?? 'users_quota',
    panelUrl,
    defaultHost,
    panelApiToken: required('XUI_API_TOKEN'),
    deviceHashSalt: salt,
    baseQuotaBytes: intOf('BASE_QUOTA_BYTES', 524288000),
  });
}
