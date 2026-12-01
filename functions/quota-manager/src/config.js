/**
 * Function settings for quota-manager, read from Appwrite function
 * variables.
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

  return Object.freeze({
    endpoint: env.APPWRITE_FUNCTION_API_ENDPOINT ?? '',
    projectId: env.APPWRITE_FUNCTION_PROJECT_ID ?? '',
    databaseId: env.CONFIGS_DATABASE_ID ?? '6b071b2200201ca27bcb',
    usersQuotaTableId: env.USERS_QUOTA_TABLE_ID ?? 'users_quota',
    ssvTransactionsTableId: env.SSV_TRANSACTIONS_TABLE_ID ?? 'ssv_transactions',
    panelUrl: required('XUI_PANEL_URL').replace(/\/+$/, ''),
    panelApiToken: required('XUI_API_TOKEN'),
    ssvPlaceholderSecret: required('SSV_PLACEHOLDER_SECRET'),
    rewardBytes: intOf('REWARD_BYTES', 524288000),
    dailyMaxSsvRewards: intOf('DAILY_MAX_SSV_REWARDS', 3),
    pushTopicId: env.DAILY_QUOTA_RESET_TOPIC_ID ?? 'daily_quota_reset',
    // TEMPORARY: lets the app's "watch ad" button grant a bonus without real
    // ad verification, for testing only. Mirrors the retired `quota`
    // function's TEST_BONUS_ENABLED flag. Turn off before release.
    testBonusEnabled: (env.TEST_BONUS_ENABLED ?? '') === 'true',
    testBonusBytes: intOf('TEST_BONUS_BYTES', 524288000),
    dailyMaxTestBonuses: intOf('DAILY_MAX_TEST_BONUSES', 5),
  });
}
