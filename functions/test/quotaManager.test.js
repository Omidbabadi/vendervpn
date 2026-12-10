import assert from 'node:assert/strict';
import { generateKeyPairSync, sign as cryptoSign } from 'node:crypto';
import { test } from 'node:test';

import { AdMobSsvVerifier } from '../_shared/admobSsv.js';
import { XuiError } from '../_shared/xuiClient.js';
import { loadConfig } from '../quota-manager/src/config.js';
import { createHandler } from '../quota-manager/src/main.js';
import { createMockRes, FakeTablesDB } from './_helpers/fakeAppwrite.js';

const BASE_CONFIG = Object.freeze({
  endpoint: 'https://appwrite.test/v1',
  projectId: 'proj1',
  databaseId: 'configs_db',
  usersQuotaTableId: 'users_quota',
  ssvTransactionsTableId: 'ssv_transactions',
  panelUrl: 'https://node.example.com:2099/secret',
  defaultHost: 'node.example.com',
  panelApiToken: 'token',
  panelCaCertPem: '',
  panelCertSha256: '',
  insecureSkipTlsVerify: false,
  timeoutMs: 5000,
  quotaTimezone: 'Asia/Tehran',
  ssvVerifierKeysUrl: 'https://gstatic.com/admob/reward/verifier-keys.json',
  ssvKeysTtlMs: 43200000,
  ssvAllowLegacySecret: false,
  ssvPlaceholderSecret: '',
  rewardBytes: 524288000,
  dailyMaxSsvRewards: 3,
  pushTopicId: 'daily_quota_reset',
  testBonusEnabled: false,
  testBonusBytes: 524288000,
  dailyMaxTestBonuses: 5,
});

function makeKeyPair() {
  const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  return {
    publicPem: publicKey.export({ type: 'spki', format: 'pem' }),
    privateKey,
  };
}

function signSsv(paramsObj, privateKey, keyId = '1001') {
  const baseQuery = Object.entries(paramsObj)
    .map(([k, v]) => `${k}=${v}`)
    .join('&');
  const sig = cryptoSign('sha256', Buffer.from(baseQuery, 'utf8'), privateKey)
    .toString('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
  return `${baseQuery}&signature=${sig}&key_id=${keyId}`;
}

function seedUser(db, overrides = {}) {
  const row = {
    $id: 'user_001',
    userId: 'user_001',
    deviceHash: 'devhash_001',
    clientUuid: '11111111-2222-5333-8444-555555555555',
    baseQuotaBytes: 524288000,
    bonusQuotaBytes: 0,
    totalBytes: 524288000,
    usedBytes: 100_000,
    v2rayLinks: JSON.stringify(['vless://11111111-2222-5333-8444-555555555555@node.example.com:443?type=tcp&security=reality&flow=xtls-rprx-vision#DE']),
    configVersion: 1,
    lastResetAt: '2026-11-25T20:30:00.000Z',
    ...overrides,
  };
  db.seed('users_quota', row);
  return row;
}

function makeFakeXui(overrides = {}) {
  const calls = [];
  return {
    calls,
    closed: false,
    async updateClient(email, client) {
      calls.push({ op: 'updateClient', email, client });
      if (overrides.updateClient) return overrides.updateClient(email, client);
      return {};
    },
    async bulkResetTraffic(emails) {
      calls.push({ op: 'bulkResetTraffic', emails: [...emails] });
      if (overrides.bulkResetTraffic) return overrides.bulkResetTraffic(emails);
      return {};
    },
    async close() {
      this.closed = true;
    },
  };
}

function makeFakeMessaging() {
  const pushes = [];
  return {
    pushes,
    async createPush(args) {
      pushes.push(args);
      return { $id: args.messageId };
    },
  };
}

test('GET /ssv-webhook verifies ECDSA signature, sends full-replace xui.updateClient, and is idempotent on replay', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const db = new FakeTablesDB();
  seedUser(db);
  const xui = makeFakeXui();
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: 1001, pem: publicPem }] }),
  });

  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createClients: () => ({ db, messaging: makeFakeMessaging() }),
    createXui: () => xui,
    getVerifier: () => verifier,
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  });

  const queryString = signSsv(
    { reward_amount: '1', transaction_id: 'tx_admob_100', user_id: 'user_001' },
    privateKey,
  );

  // First grant succeeds.
  const res1 = createMockRes();
  await handler({ req: { method: 'GET', path: '/ssv-webhook', queryString, headers: {} }, res: res1 });
  assert.equal(res1.statusCode, 200);
  assert.equal(res1.body.bonusQuotaBytes, 524288000);
  assert.equal(res1.body.totalBytes, 524288000 * 2);
  assert.equal(res1.body.remainingBytes, 524288000 * 2 - 100_000);

  // Full-replace payload sent to 3x-ui!
  assert.equal(xui.calls.length, 1);
  assert.deepEqual(xui.calls[0], {
    op: 'updateClient',
    email: 'devhash_001',
    client: {
      id: '11111111-2222-5333-8444-555555555555',
      email: 'devhash_001',
      totalGB: 524288000 * 2,
      expiryTime: 0,
      enable: true,
      flow: 'xtls-rprx-vision',
    },
  });

  // Replay of identical transaction_id is idempotent (no second grant, no second 3x-ui call).
  const res2 = createMockRes();
  await handler({ req: { method: 'GET', path: '/ssv-webhook', queryString, headers: {} }, res: res2 });
  assert.equal(res2.statusCode, 200);
  assert.equal(res2.body.bonusQuotaBytes, 524288000);
  assert.equal(xui.calls.length, 1);

  // Tampered signature returns 401 invalid_ssv_signature without calling 3x-ui.
  const resBadSig = createMockRes();
  await handler({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: queryString.replace('reward_amount=1', 'reward_amount=99'),
      headers: {},
    },
    res: resBadSig,
  });
  assert.equal(resBadSig.statusCode, 401);
  assert.equal(resBadSig.body.error, 'invalid_ssv_signature');
  assert.equal(xui.calls.length, 1);
});

test('daily cap aligns to Asia/Tehran midnight (20:30Z), not rolling 24h UTC', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const db = new FakeTablesDB();
  seedUser(db);
  const xui = makeFakeXui();
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: 1001, pem: publicPem }] }),
  });

  let currentTime = new Date('2026-11-25T20:25:00.000Z'); // 23:55 Tehran (Nov 25)
  const handler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, dailyMaxSsvRewards: 2 }),
    createClients: () => ({ db, messaging: makeFakeMessaging() }),
    createXui: () => xui,
    getVerifier: () => verifier,
    now: () => currentTime,
  });

  // Grant 2 rewards at 23:55 Tehran (reaches cap of 2 for Nov 25).
  for (const tx of ['tx_day1_a', 'tx_day1_b']) {
    const res = createMockRes();
    await handler({
      req: {
        method: 'GET',
        path: '/ssv-webhook',
        queryString: signSsv({ reward_amount: '1', transaction_id: tx, user_id: 'user_001' }, privateKey),
        headers: {},
      },
      res,
    });
    assert.equal(res.statusCode, 200);
  }

  // 3rd reward at 23:59 Tehran -> rejected 429.
  currentTime = new Date('2026-11-25T20:29:00.000Z');
  const resCap = createMockRes();
  await handler({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_day1_c', user_id: 'user_001' }, privateKey),
      headers: {},
    },
    res: resCap,
  });
  assert.equal(resCap.statusCode, 429);
  assert.equal(resCap.body.error, 'daily_reward_limit_reached');

  // 2 minutes later: 20:31Z = 00:01 Tehran (Nov 26) -> new Tehran day allows grant!
  currentTime = new Date('2026-11-25T20:31:00.000Z');
  const resNextDay = createMockRes();
  await handler({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_day2_a', user_id: 'user_001' }, privateKey),
      headers: {},
    },
    res: resNextDay,
  });
  assert.equal(resNextDay.statusCode, 200);
});

test('concurrent TOCTOU daily cap enforcement rejects excess grant and rolls back its ssv_transactions row', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  // Create a barrier so both concurrent requests pass the pre-check before either inserts.
  let arrived = 0;
  let releaseBarrier;
  const barrier = new Promise((resolve) => {
    releaseBarrier = resolve;
  });

  const db = new FakeTablesDB({
    hooks: {
      listRows: async ({ tableId, queries }) => {
        // Synchronize on the pre-check count (limit(1)) when 2 rows already exist.
        const isPreCheck =
          tableId === 'ssv_transactions' &&
          queries.some((q) => q.includes('"limit"') && q.includes('[1]'));
        if (isPreCheck) {
          arrived += 1;
          if (arrived === 2) releaseBarrier();
          await barrier;
        }
      },
    },
  });
  seedUser(db, { bonusQuotaBytes: 524288000 * 2, totalBytes: 524288000 * 3 });
  // Seed 2 existing rewards today (cap is 3, so only 1 slot left).
  db.seed('ssv_transactions', {
    $id: 'tx_existing_1',
    transactionId: 'tx_existing_1',
    userId: 'user_001',
    rewardBytes: 524288000,
    source: 'admob_ssv',
    verifiedAt: '2026-11-26T01:00:00.000Z',
  });
  db.seed('ssv_transactions', {
    $id: 'tx_existing_2',
    transactionId: 'tx_existing_2',
    userId: 'user_001',
    rewardBytes: 524288000,
    source: 'admob_ssv',
    verifiedAt: '2026-11-26T02:00:00.000Z',
  });

  const xui = makeFakeXui();
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: 1001, pem: publicPem }] }),
  });
  const handler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, dailyMaxSsvRewards: 3 }),
    createClients: () => ({ db, messaging: makeFakeMessaging() }),
    createXui: () => xui,
    getVerifier: () => verifier,
    now: () => new Date('2026-11-26T03:00:00.000Z'),
  });

  const r1 = createMockRes();
  const r2 = createMockRes();
  await Promise.all([
    handler({
      req: {
        method: 'GET',
        path: '/ssv-webhook',
        queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_race_A', user_id: 'user_001' }, privateKey),
        headers: {},
      },
      res: r1,
    }),
    handler({
      req: {
        method: 'GET',
        path: '/ssv-webhook',
        queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_race_B', user_id: 'user_001' }, privateKey),
        headers: {},
      },
      res: r2,
    }),
  ]);

  const statuses = [r1.statusCode, r2.statusCode].sort();
  assert.deepEqual(statuses, [200, 429]);
  // Exactly 3 transaction rows remain (the losing 4th row was deleted).
  assert.equal(db.getAll('ssv_transactions').length, 3);
  assert.equal(db.getAll('users_quota')[0].bonusQuotaBytes, 524288000 * 3);
});

test('rolls back ssv_transactions row when DB updateRow or xui.updateClient fails', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: 1001, pem: publicPem }] }),
  });

  // Case A: db.updateRow throws
  const dbFail = new FakeTablesDB({
    hooks: {
      updateRow: async () => {
        throw new Error('simulated DB write error');
      },
    },
  });
  seedUser(dbFail);
  const handlerA = createHandler({
    loadConfig: () => BASE_CONFIG,
    createClients: () => ({ db: dbFail, messaging: makeFakeMessaging() }),
    createXui: () => makeFakeXui(),
    getVerifier: () => verifier,
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  });
  const resA = createMockRes();
  await handlerA({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_rollback_db', user_id: 'user_001' }, privateKey),
      headers: {},
    },
    res: resA,
  });
  assert.equal(resA.statusCode, 500);
  assert.equal(dbFail.getAll('ssv_transactions').length, 0);

  // Case B: xui.updateClient throws XuiError -> 502 panel_error + full rollback
  const dbXuiFail = new FakeTablesDB();
  seedUser(dbXuiFail);
  const handlerB = createHandler({
    loadConfig: () => BASE_CONFIG,
    createClients: () => ({ db: dbXuiFail, messaging: makeFakeMessaging() }),
    createXui: () =>
      makeFakeXui({
        updateClient: async () => {
          throw new XuiError(500, 'panel exploded');
        },
      }),
    getVerifier: () => verifier,
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  });
  const resB = createMockRes();
  await handlerB({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_rollback_xui', user_id: 'user_001' }, privateKey),
      headers: {},
    },
    res: resB,
  });
  assert.equal(resB.statusCode, 502);
  assert.equal(resB.body.error, 'panel_error');
  assert.equal(dbXuiFail.getAll('ssv_transactions').length, 0);
  assert.equal(dbXuiFail.getAll('users_quota')[0].bonusQuotaBytes, 0);
});

test('POST /bonus is disabled by default, validates grantId, and isolates source=test from source=admob_ssv', async () => {
  // Default loadConfig has testBonusEnabled = false.
  const cfg = loadConfig({
    APPWRITE_FUNCTION_API_ENDPOINT: 'https://appwrite.test/v1',
    APPWRITE_FUNCTION_PROJECT_ID: 'proj1',
    CONFIGS_DATABASE_ID: 'db1',
    XUI_PANEL_URL: 'https://panel.local',
    XUI_API_TOKEN: 'tok',
  });
  assert.equal(cfg.testBonusEnabled, false);
  assert.equal(cfg.ssvAllowLegacySecret, false);

  const db = new FakeTablesDB();
  seedUser(db);
  const xui = makeFakeXui();

  // Disabled by default -> 403.
  const disabledHandler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createClients: () => ({ db, messaging: makeFakeMessaging() }),
    createXui: () => xui,
  });
  const resDisabled = createMockRes();
  await disabledHandler({
    req: {
      method: 'POST',
      path: '/bonus',
      headers: { 'x-appwrite-user-id': 'user_001' },
      bodyText: JSON.stringify({ grantId: 'grant_0001' }),
    },
    res: resDisabled,
  });
  assert.equal(resDisabled.statusCode, 403);
  assert.equal(resDisabled.body.error, 'bonus_disabled');

  // Legacy POST /ssv-webhook also disabled by default -> 403.
  const resLegacy = createMockRes();
  await disabledHandler({
    req: { method: 'POST', path: '/ssv-webhook', headers: {}, bodyText: '{}' },
    res: resLegacy,
  });
  assert.equal(resLegacy.statusCode, 403);
  assert.equal(resLegacy.body.error, 'legacy_ssv_disabled');

  // Enabled -> invalid grantId rejected 400; valid test grants don't eat admob_ssv cap.
  const { publicPem, privateKey } = makeKeyPair();
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: 1001, pem: publicPem }] }),
  });
  const enabledHandler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, testBonusEnabled: true, dailyMaxSsvRewards: 1, dailyMaxTestBonuses: 2 }),
    createClients: () => ({ db, messaging: makeFakeMessaging() }),
    createXui: () => xui,
    getVerifier: () => verifier,
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  });

  const resBadId = createMockRes();
  await enabledHandler({
    req: {
      method: 'POST',
      path: '/bonus',
      headers: { 'x-appwrite-user-id': 'user_001' },
      bodyText: JSON.stringify({ grantId: 'bad id!' }),
    },
    res: resBadId,
  });
  assert.equal(resBadId.statusCode, 400);
  assert.equal(resBadId.body.error, 'invalid_grant_id');

  // Grant 2 test bonuses (fills test cap = 2).
  for (const grantId of ['test_grant_1', 'test_grant_2']) {
    const r = createMockRes();
    await enabledHandler({
      req: {
        method: 'POST',
        path: '/bonus',
        headers: { 'x-appwrite-user-id': 'user_001' },
        bodyText: JSON.stringify({ grantId }),
      },
      res: r,
    });
    assert.equal(r.statusCode, 200);
  }

  // AdMob SSV grant STILL succeeds because source='admob_ssv' is isolated from source='test'!
  const resSsv = createMockRes();
  await enabledHandler({
    req: {
      method: 'GET',
      path: '/ssv-webhook',
      queryString: signSsv({ reward_amount: '1', transaction_id: 'tx_admob_isolated', user_id: 'user_001' }, privateKey),
      headers: {},
    },
    res: resSsv,
  });
  assert.equal(resSsv.statusCode, 200);
});

test('midnightReset (D2) requires schedule trigger, chunks bulkResetTraffic by 150, zeroes bonusQuotaBytes, and lowers 3x-ui totalGB for bonus users', async () => {
  const db = new FakeTablesDB();
  // Seed 160 users (triggers 2 bulkResetTraffic batches: 150 + 10); 2 users have bonusQuotaBytes > 0.
  for (let i = 0; i < 160; i += 1) {
    const id = `u_${String(i).padStart(3, '0')}`;
    const hasBonus = i === 0 || i === 155;
    seedUser(db, {
      $id: id,
      userId: id,
      deviceHash: `hash_${id}`,
      clientUuid: `00000000-0000-5000-8000-${String(i).padStart(12, '0')}`,
      baseQuotaBytes: 524288000,
      bonusQuotaBytes: hasBonus ? 524288000 : 0,
      totalBytes: hasBonus ? 524288000 * 2 : 524288000,
      usedBytes: 12345,
      v2rayLinks: '[]',
    });
  }

  const xui = makeFakeXui();
  const messaging = makeFakeMessaging();
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createClients: () => ({ db, messaging }),
    createXui: () => xui,
    now: () => new Date('2026-11-26T20:30:05.000Z'), // 00:00:05 Tehran on 2026-11-27
  });

  // Non-schedule call cannot trigger midnightReset.
  const httpRes = createMockRes();
  await handler({ req: { method: 'POST', path: '/', headers: {} }, res: httpRes });
  assert.equal(httpRes.statusCode, 404);
  assert.equal(xui.calls.length, 0);

  // Scheduled call runs midnightReset.
  const schedRes = createMockRes();
  await handler({
    req: { method: 'POST', path: '/', headers: { 'x-appwrite-trigger': 'schedule' } },
    res: schedRes,
  });

  assert.equal(schedRes.statusCode, 200);
  assert.equal(schedRes.body.ok, true);
  assert.equal(schedRes.body.reset, 160);
  assert.equal(schedRes.body.failed, 0);
  assert.equal(schedRes.body.bonusResetCount, 2);

  // bulkResetTraffic chunked into 150 + 10.
  const bulkCalls = xui.calls.filter((c) => c.op === 'bulkResetTraffic');
  assert.equal(bulkCalls.length, 2);
  assert.equal(bulkCalls[0].emails.length, 150);
  assert.equal(bulkCalls[1].emails.length, 10);

  // updateClient called ONLY for the 2 users who had bonusQuotaBytes > 0, with complete payload & totalGB = baseQuotaBytes!
  const updateCalls = xui.calls.filter((c) => c.op === 'updateClient');
  assert.equal(updateCalls.length, 2);
  for (const call of updateCalls) {
    assert.equal(call.client.totalGB, 524288000);
    assert.equal(call.client.expiryTime, 0);
    assert.equal(call.client.enable, true);
    assert.ok(call.client.id);
    assert.ok(call.client.email);
  }

  // Every DB row now has usedBytes=0, bonusQuotaBytes=0, totalBytes=baseQuotaBytes.
  for (const row of db.getAll('users_quota')) {
    assert.equal(row.usedBytes, 0);
    assert.equal(row.bonusQuotaBytes, 0);
    assert.equal(row.totalBytes, 524288000);
    assert.equal(row.lastResetAt, '2026-11-26T20:30:05.000Z');
  }

  // Push fired with Tehran date (2026-11-27).
  assert.equal(messaging.pushes.length, 1);
  assert.equal(messaging.pushes[0].messageId, 'daily-reset-2026-11-27');
});
