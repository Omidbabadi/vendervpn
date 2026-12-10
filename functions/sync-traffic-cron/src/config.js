import {
  intOf,
  intRangeOf,
  readXuiTlsConfig,
  requiredDatabaseId,
  requiredEnv,
} from './shared/http.js';

/**
 * Function settings for sync-traffic-cron, read from Appwrite function
 * variables.
 */
export function loadConfig(env = process.env) {
  const endpoint = requiredEnv(env, 'APPWRITE_FUNCTION_API_ENDPOINT');
  const projectId = requiredEnv(env, 'APPWRITE_FUNCTION_PROJECT_ID');
  const databaseId = requiredDatabaseId(env);
  const xui = readXuiTlsConfig(env);

  return Object.freeze({
    endpoint,
    projectId,
    databaseId,
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID || 'users_quota',
    ...xui,
    // Default 20:29..20:32 UTC (00:00 Asia/Tehran midnightReset window).
    midnightSkipStartUtcMin: intRangeOf(env, 'MIDNIGHT_SKIP_START_UTC_MIN', 20 * 60 + 29, 0, 1439),
    midnightSkipEndUtcMin: intRangeOf(env, 'MIDNIGHT_SKIP_END_UTC_MIN', 20 * 60 + 32, 0, 1439),
    recentResetGuardMs: intOf(env, 'RECENT_RESET_GUARD_MS', 120_000),
    syncConcurrency: intOf(env, 'SYNC_CONCURRENCY', 10),
  });
}
