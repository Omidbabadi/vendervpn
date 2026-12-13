import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Permission, Role } from 'node-appwrite';

import { XuiError } from '../_shared/xuiClient.js';
import { loadConfig as loadProvisionConfig } from '../provision-or-fetch-node/src/config.js';
import { deriveClientUuid, hashDevice } from '../provision-or-fetch-node/src/deviceHash.js';
import { CONFIG_VERSION, createHandler } from '../provision-or-fetch-node/src/main.js';
import { createMockRes, FakeTablesDB } from './_helpers/fakeAppwrite.js';

const UUID_V5_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

const BASE_CONFIG = Object.freeze({
  endpoint: 'https://appwrite.test/v1',
  projectId: 'proj1',
  databaseId: 'configs_db',
  usersQuotaTableId: 'users_quota',
  panelUrl: 'https://node.example.com:2099/secret',
  defaultHost: 'node.example.com',
  panelApiToken: 'token',
  panelCaCertPem: '',
  panelCertSha256: '',
  insecureSkipTlsVerify: false,
  timeoutMs: 5000,
  deviceHashSalt: 'super-secret-salt-123456',
  baseQuotaBytes: 524288000,
  allowDeviceRebind: false,
  rowPermissionsMode: 'user_read',
});

const SAMPLE_INBOUNDS = [
  {
    id: 10,
    enable: true,
    protocol: 'vless',
    port: 443,
    remark: 'DE 🇩🇪',
    settings: JSON.stringify({ clients: [{ id: 'seed', flow: 'xtls-rprx-vision' }] }),
    streamSettings: JSON.stringify({
      network: 'tcp',
      security: 'reality',
      realitySettings: {
        serverNames: ['www.microsoft.com'],
        shortIds: ['12ab'],
        settings: { publicKey: 'PK1', fingerprint: 'chrome' },
      },
    }),
  },
];

function makeFakeXui(overrides = {}) {
  const calls = [];
  return {
    calls,
    closed: false,
    async listInbounds() {
      calls.push({ op: 'listInbounds' });
      return overrides.listInbounds ? overrides.listInbounds() : SAMPLE_INBOUNDS;
    },
    async updateClient(email, body) {
      calls.push({ op: 'updateClient', email, body });
      if (overrides.updateClient) return overrides.updateClient(email, body);
      throw new XuiError(404, 'client not found');
    },
    async addClient(body, inboundIds) {
      calls.push({ op: 'addClient', body, inboundIds });
      if (overrides.addClient) return overrides.addClient(body, inboundIds);
      return {};
    },
    async close() {
      this.closed = true;
    },
  };
}

test('first-launch concurrent split-brain computes identical RFC-4122 UUIDv5 and sets user read permissions', async () => {
  const db = new FakeTablesDB({ uniqueIndexes: { users_quota: ['userId', 'deviceHash'] } });
  const xuiInstances = [];

  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => db,
    createXui: () => {
      const x = makeFakeXui();
      xuiInstances.push(x);
      return x;
    },
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  });

  const makeReq = () => ({
    headers: { 'x-appwrite-user-id': 'user_concurrent_1' },
    bodyText: JSON.stringify({ platform: 'android', deviceId: 'android-device-0001' }),
  });

  const res1 = createMockRes();
  const res2 = createMockRes();
  await Promise.all([
    handler({ req: makeReq(), res: res1 }),
    handler({ req: makeReq(), res: res2 }),
  ]);

  assert.equal(res1.statusCode, 200);
  assert.equal(res2.statusCode, 200);
  assert.deepEqual(res1.body, res2.body);

  const expectedHash = hashDevice(BASE_CONFIG.deviceHashSalt, 'android', 'android-device-0001');
  const expectedUuid = deriveClientUuid(BASE_CONFIG.deviceHashSalt, expectedHash);
  assert.match(expectedUuid, UUID_V5_RE);

  // Both concurrent requests sent the exact same deterministic UUIDv5 + matching VLESS flow.
  const addCalls = xuiInstances.flatMap((x) => x.calls.filter((c) => c.op === 'addClient'));
  assert.ok(addCalls.length >= 1);
  for (const call of addCalls) {
    assert.equal(call.body.id, expectedUuid);
    assert.equal(call.body.flow, 'xtls-rprx-vision');
    assert.equal(call.body.totalGB, BASE_CONFIG.baseQuotaBytes);
  }

  // Exact Flutter JSON contract shape.
  assert.equal(res1.body.remainingBytes, BASE_CONFIG.baseQuotaBytes);
  assert.equal(res1.body.totalBytes, BASE_CONFIG.baseQuotaBytes);
  assert.equal(res1.body.bonusQuotaBytes, 0);
  assert.equal(res1.body.configVersion, CONFIG_VERSION);
  assert.equal(res1.body.lastResetAt, '2026-11-26T10:00:00.000Z');
  assert.equal(res1.body.v2rayLinks.length, 1);
  assert.ok(res1.body.v2rayLinks[0].includes(expectedUuid));

  // Explicit row permissions set to read(user(userId)).
  const stored = db.getAll('users_quota');
  assert.equal(stored.length, 1);
  assert.deepEqual(stored[0].$permissions, [Permission.read(Role.user('user_concurrent_1'))]);
  assert.ok(xuiInstances.every((x) => x.closed));
});

test('same userId with different deviceId returns 409 already_bound_to_other_device BEFORE touching 3x-ui', async () => {
  const db = new FakeTablesDB({ uniqueIndexes: { users_quota: ['userId', 'deviceHash'] } });
  const existingHash = hashDevice(BASE_CONFIG.deviceHashSalt, 'android', 'device-original-01');
  db.seed('users_quota', {
    $id: 'user_bound_1',
    userId: 'user_bound_1',
    deviceHash: existingHash,
    clientUuid: deriveClientUuid(BASE_CONFIG.deviceHashSalt, existingHash),
    baseQuotaBytes: BASE_CONFIG.baseQuotaBytes,
    bonusQuotaBytes: 0,
    totalBytes: BASE_CONFIG.baseQuotaBytes,
    usedBytes: 0,
    v2rayLinks: '[]',
    configVersion: CONFIG_VERSION,
    lastResetAt: '2026-11-26T00:00:00.000Z',
  });

  const xui = makeFakeXui();
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => db,
    createXui: () => xui,
  });

  const res = createMockRes();
  await handler({
    req: {
      headers: { 'x-appwrite-user-id': 'user_bound_1' },
      bodyText: JSON.stringify({ platform: 'android', deviceId: 'device-different-99' }),
    },
    res,
  });

  assert.equal(res.statusCode, 409);
  assert.equal(res.body.error, 'already_bound_to_other_device');
  assert.equal(xui.calls.length, 0, '3x-ui must NOT be called when userId is bound to another device');
});

test('cross-user deviceId takeover is blocked with 409 device_already_bound by default', async () => {
  const db = new FakeTablesDB({ uniqueIndexes: { users_quota: ['userId', 'deviceHash'] } });
  const victimHash = hashDevice(BASE_CONFIG.deviceHashSalt, 'ios', 'victim-device-1234');
  db.seed('users_quota', {
    $id: 'victim_user',
    userId: 'victim_user',
    deviceHash: victimHash,
    clientUuid: deriveClientUuid(BASE_CONFIG.deviceHashSalt, victimHash),
    baseQuotaBytes: BASE_CONFIG.baseQuotaBytes,
    bonusQuotaBytes: 100,
    totalBytes: BASE_CONFIG.baseQuotaBytes + 100,
    usedBytes: 10,
    v2rayLinks: JSON.stringify(['vless://secret-link']),
    configVersion: CONFIG_VERSION,
    lastResetAt: '2026-11-26T00:00:00.000Z',
  });

  const xui = makeFakeXui();
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => db,
    createXui: () => xui,
  });

  const res = createMockRes();
  await handler({
    req: {
      headers: { 'x-appwrite-user-id': 'attacker_user' },
      bodyText: JSON.stringify({ platform: 'ios', deviceId: 'victim-device-1234' }),
    },
    res,
  });

  assert.equal(res.statusCode, 409);
  assert.equal(res.body.error, 'device_already_bound');
  assert.equal(xui.calls.length, 0);
  // Victim ownership was NOT overwritten.
  assert.equal(db.getAll('users_quota')[0].userId, 'victim_user');
});

test('updateClient 500/401/504 does NOT fall back to addClient and returns 502 panel_error', async () => {
  for (const status of [500, 401, 403, 504]) {
    const db = new FakeTablesDB();
    const xui = makeFakeXui({
      updateClient: async () => {
        throw new XuiError(status, `panel failure ${status}`);
      },
    });
    const handler = createHandler({
      loadConfig: () => BASE_CONFIG,
      createDb: () => db,
      createXui: () => xui,
    });

    const res = createMockRes();
    await handler({
      req: {
        headers: { 'x-appwrite-user-id': `user_err_${status}` },
        bodyText: JSON.stringify({ platform: 'android', deviceId: `device-err-${status}` }),
      },
      res,
    });

    assert.equal(res.statusCode, 502);
    assert.equal(res.body.error, 'panel_error');
    assert.equal(
      xui.calls.filter((c) => c.op === 'addClient').length,
      0,
      `addClient must NOT be called after updateClient status ${status}`,
    );
  }
});

test('re-provision on lower configVersion preserves bonusQuotaBytes & usedBytes and sends totalGB = base + bonus', async () => {
  const db = new FakeTablesDB();
  const deviceHash = hashDevice(BASE_CONFIG.deviceHashSalt, 'android', 'device-reprov-01');
  const existingUuid = deriveClientUuid(BASE_CONFIG.deviceHashSalt, deviceHash);
  db.seed('users_quota', {
    $id: 'user_reprov_1',
    userId: 'user_reprov_1',
    deviceHash,
    clientUuid: existingUuid,
    baseQuotaBytes: BASE_CONFIG.baseQuotaBytes,
    bonusQuotaBytes: 250_000_000,
    totalBytes: BASE_CONFIG.baseQuotaBytes + 250_000_000,
    usedBytes: 123_456_789,
    v2rayLinks: '[]',
    configVersion: 0, // triggers re-provision (< CONFIG_VERSION)
    lastResetAt: '2026-11-25T20:30:00.000Z',
  });

  const xui = makeFakeXui({
    updateClient: async () => ({}), // succeeds without falling back to addClient
  });
  const handler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, rowPermissionsMode: 'server_only' }),
    createDb: () => db,
    createXui: () => xui,
  });

  const res = createMockRes();
  await handler({
    req: {
      headers: { 'x-appwrite-user-id': 'user_reprov_1' },
      bodyText: JSON.stringify({ platform: 'android', deviceId: 'device-reprov-01' }),
    },
    res,
  });

  assert.equal(res.statusCode, 200);
  const expectedTotal = BASE_CONFIG.baseQuotaBytes + 250_000_000;
  assert.equal(res.body.totalBytes, expectedTotal);
  assert.equal(res.body.bonusQuotaBytes, 250_000_000);
  assert.equal(res.body.remainingBytes, expectedTotal - 123_456_789);
  assert.equal(res.body.lastResetAt, '2026-11-25T20:30:00.000Z');

  const updateCall = xui.calls.find((c) => c.op === 'updateClient');
  assert.equal(updateCall.body.totalGB, expectedTotal);
  assert.equal(updateCall.body.id, existingUuid);
  assert.deepEqual(db.getAll('users_quota')[0].$permissions, []);
});

test('falls back to Appwrite configs table with configVersion=0 when 3x-ui does not respond, and self-heals on recovery', async () => {
  const fallbackTableId = '6b071b3e001bb7849d16';
  const db = new FakeTablesDB({ uniqueIndexes: { users_quota: ['userId', 'deviceHash'] } });
  db.seed(fallbackTableId, {
    $id: 'cfg_1',
    v2raylinks: 'vless://11111111-1111-1111-1111-111111111111@104.16.1.1:443?security=tls&type=ws#DE%20%F0%9F%87%A9%F0%9F%87%AA',
  });
  db.seed(fallbackTableId, {
    $id: 'cfg_2',
    url: JSON.stringify([
      'vless://22222222-2222-2222-2222-222222222222@104.16.2.2:443?security=tls&type=ws#NL%20%F0%9F%87%B3%F0%9F%87%B1',
      'vless://11111111-1111-1111-1111-111111111111@104.16.1.1:443?security=tls&type=ws#DE%20%F0%9F%87%A9%F0%9F%87%AA',
    ]),
  });
  db.seed(fallbackTableId, {
    $id: 'cfg_disabled',
    enable: false,
    url: 'vless://33333333-3333-3333-3333-333333333333@104.16.3.3:443?security=tls&type=ws#DISABLED',
  });

  let panelDown = true;
  const handler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, fallbackConfigsTableId: fallbackTableId }),
    createDb: () => db,
    createXui: () =>
      makeFakeXui({
        listInbounds: async () => {
          if (panelDown) throw new XuiError(504, '3x-ui panel timeout');
          return SAMPLE_INBOUNDS;
        },
      }),
    now: () => new Date('2026-12-13T08:00:00.000Z'),
  });

  const req = {
    headers: { 'x-appwrite-user-id': 'user_fallback_1' },
    bodyText: JSON.stringify({ platform: 'android', deviceId: 'device-fallback-01' }),
  };

  // 1) While 3x-ui is down: serves deduplicated enabled fallback links with configVersion=0.
  const resDown = createMockRes();
  await handler({ req, res: resDown });
  assert.equal(resDown.statusCode, 200);
  assert.equal(resDown.body.configVersion, 0);
  assert.equal(resDown.body.source, 'fallback_configs');
  assert.equal(resDown.body.remainingBytes, BASE_CONFIG.baseQuotaBytes);
  assert.equal(resDown.body.v2rayLinks.length, 2);
  assert.ok(!resDown.body.v2rayLinks.some((l) => l.includes('DISABLED')));
  // Must NOT lock the user into users_quota with fallback links.
  assert.equal(db.getAll('users_quota').length, 0);

  // 2) Once 3x-ui recovers: next request automatically provisions real per-user UUID (configVersion=1).
  panelDown = false;
  const resUp = createMockRes();
  await handler({ req, res: resUp });
  assert.equal(resUp.statusCode, 200);
  assert.equal(resUp.body.configVersion, CONFIG_VERSION);
  assert.equal(resUp.body.source, undefined);
  assert.equal(db.getAll('users_quota').length, 1);
});

test('fallback preserves existing users_quota remaining/bonus bytes when 3x-ui is down during upgrade', async () => {
  const fallbackTableId = '6b071b3e001bb7849d16';
  const db = new FakeTablesDB();
  const deviceHash = hashDevice(BASE_CONFIG.deviceHashSalt, 'android', 'device-existing-fb');
  db.seed('users_quota', {
    $id: 'user_existing_fb',
    userId: 'user_existing_fb',
    deviceHash,
    clientUuid: deriveClientUuid(BASE_CONFIG.deviceHashSalt, deviceHash),
    baseQuotaBytes: BASE_CONFIG.baseQuotaBytes,
    bonusQuotaBytes: 100_000_000,
    totalBytes: BASE_CONFIG.baseQuotaBytes + 100_000_000,
    usedBytes: 200_000_000,
    v2rayLinks: '[]',
    configVersion: 0,
    lastResetAt: '2026-12-13T00:00:00.000Z',
  });
  db.seed(fallbackTableId, {
    $id: 'cfg_1',
    url: 'vless://11111111-1111-1111-1111-111111111111@104.16.1.1:443?security=tls#FALLBACK',
  });

  const handler = createHandler({
    loadConfig: () => ({ ...BASE_CONFIG, fallbackConfigsTableId: fallbackTableId }),
    createDb: () => db,
    createXui: () =>
      makeFakeXui({
        listInbounds: async () => {
          throw new XuiError(502, 'panel unreachable');
        },
      }),
  });

  const res = createMockRes();
  await handler({
    req: {
      headers: { 'x-appwrite-user-id': 'user_existing_fb' },
      bodyText: JSON.stringify({ platform: 'android', deviceId: 'device-existing-fb' }),
    },
    res,
  });

  assert.equal(res.statusCode, 200);
  assert.equal(res.body.configVersion, 0);
  assert.equal(res.body.bonusQuotaBytes, 100_000_000);
  assert.equal(res.body.totalBytes, BASE_CONFIG.baseQuotaBytes + 100_000_000);
  assert.equal(res.body.remainingBytes, BASE_CONFIG.baseQuotaBytes + 100_000_000 - 200_000_000);
  assert.equal(res.body.v2rayLinks.length, 1);
});

test('loadConfig allows missing XUI env when fallback configs table is enabled and serves fallback cleanly', async () => {
  const cfg = loadProvisionConfig({
    APPWRITE_FUNCTION_API_ENDPOINT: 'https://appwrite.test/v1',
    APPWRITE_FUNCTION_PROJECT_ID: 'proj1',
    CONFIGS_DATABASE_ID: 'configs_db',
    DEVICE_HASH_SALT: 'super-secret-salt-123456',
  });
  assert.equal(cfg.xuiConfigured, false);
  assert.equal(cfg.fallbackConfigsTableId, '6b071b3e001bb7849d16');

  const db = new FakeTablesDB();
  db.seed(cfg.fallbackConfigsTableId, {
    $id: 'cfg_only',
    v2raylinks: 'vless://aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa@104.16.9.9:443?security=tls#FALLBACK_ONLY',
  });

  let xuiConstructed = false;
  const handler = createHandler({
    loadConfig: () => cfg,
    createDb: () => db,
    createXui: () => {
      xuiConstructed = true;
      return makeFakeXui();
    },
  });

  const res = createMockRes();
  await handler({
    req: {
      headers: { 'x-appwrite-user-id': 'user_no_xui' },
      bodyText: JSON.stringify({ platform: 'android', deviceId: 'device-no-xui-001' }),
    },
    res,
  });

  assert.equal(xuiConstructed, false);
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.configVersion, 0);
  assert.equal(res.body.source, 'fallback_configs');
  assert.equal(res.body.v2rayLinks.length, 1);
});
