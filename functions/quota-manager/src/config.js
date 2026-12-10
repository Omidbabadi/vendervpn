import { DEFAULT_ADMOB_VERIFIER_KEYS_URL, DEFAULT_KEYS_TTL_MS } from './shared/admobSsv.js';
import {
  intOf,
  readXuiTlsConfig,
  requiredDatabaseId,
  requiredEnv,
} from './shared/http.js';
import { QuotaClock } from './shared/quotaDay.js';

/**
 * Function settings for quota-manager, read from Appwrite function
 * variables.
 */
export function loadConfig(env = process.env) {
  const endpoint = requiredEnv(env, 'APPWRITE_FUNCTION_API_ENDPOINT');
  const projectId = requiredEnv(env, 'APPWRITE_FUNCTION_PROJECT_ID');
  const databaseId = requiredDatabaseId(env);
  const xui = readXuiTlsConfig(env);

  const quotaTimezone = String(env.QUOTA_TIMEZONE ?? 'Asia/Tehran').trim() || 'Asia/Tehran';
  // Validate IANA timezone eagerly so misconfiguration fails fast.
  new QuotaClock(quotaTimezone);

  const ssvAllowLegacySecret = (env.SSV_ALLOW_LEGACY_SECRET ?? '') === 'true';
  const ssvPlaceholderSecret = ssvAllowLegacySecret
    ? requiredEnv(env, 'SSV_PLACEHOLDER_SECRET')
    : '';

  return Object.freeze({
    endpoint,
    projectId,
    databaseId,
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID || 'users_quota',
    ssvTransactionsTableId: env.SSV_TRANSACTIONS_TABLE_ID || 'ssv_transactions',
    ...xui,
    quotaTimezone,
    ssvVerifierKeysUrl: String(
      env.SSV_VERIFIER_KEYS_URL || DEFAULT_ADMOB_VERIFIER_KEYS_URL,
    ).trim(),
    ssvKeysTtlMs: intOf(env, 'SSV_KEYS_TTL_MS', DEFAULT_KEYS_TTL_MS),
    ssvAllowLegacySecret,
    ssvPlaceholderSecret,
    rewardBytes: intOf(env, 'REWARD_BYTES', 524288000),
    dailyMaxSsvRewards: intOf(env, 'DAILY_MAX_SSV_REWARDS', 3),
    pushTopicId: env.DAILY_QUOTA_RESET_TOPIC_ID || 'daily_quota_reset',
    // Strictly disabled by default; only for non-production manual testing.
    testBonusEnabled: (env.TEST_BONUS_ENABLED ?? '') === 'true',
    testBonusBytes: intOf(env, 'TEST_BONUS_BYTES', 524288000),
    dailyMaxTestBonuses: intOf(env, 'DAILY_MAX_TEST_BONUSES', 5),
  });
}
