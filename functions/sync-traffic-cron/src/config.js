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

  return Object.freeze({
    endpoint: env.APPWRITE_FUNCTION_API_ENDPOINT ?? '',
    projectId: env.APPWRITE_FUNCTION_PROJECT_ID ?? '',
    databaseId: env.CONFIGS_DATABASE_ID ?? '6b071b2200201ca27bcb',
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID ?? 'users_quota',
    panelUrl: required('XUI_PANEL_URL').replace(/\/+$/, ''),
    panelApiToken: required('XUI_API_TOKEN'),
  });
}
