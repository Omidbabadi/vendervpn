/**
 * Function settings for sync-traffic-cron, read from Appwrite function
 * variables.
 */
export function loadConfig(env = process.env) {
  const required = (key) => {
    const v = env[key] ?? '';
    if (!v) throw new Error(`${key} is missing`);
    return v;
  };

  const panelUrl = required('XUI_PANEL_URL').replace(/\/+$/, '');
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
  });
}
