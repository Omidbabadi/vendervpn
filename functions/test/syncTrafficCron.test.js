import assert from 'node:assert/strict';
import { test } from 'node:test';

import { XuiError } from '../_shared/xuiClient.js';
import { createHandler, isInMidnightResetWindow } from '../sync-traffic-cron/src/main.js';
import { createMockRes, FakeTablesDB } from './_helpers/fakeAppwrite.js';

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
  midnightSkipStartUtcMin: 20 * 60 + 29, // 20:29 UTC
  midnightSkipEndUtcMin: 20 * 60 + 32,   // 20:32 UTC
  recentResetGuardMs: 120_000,
  syncConcurrency: 5,
});

const INBOUNDS = [
  {
    id: 1,
    enable: true,
    protocol: 'vless',
    port: 443,
    remark: 'Node1',
    settings: JSON.stringify({ clients: [{ id: 's1' }] }),
    streamSettings: JSON.stringify({ network: 'tcp', security: 'none' }),
  },
  {
    id: 2,
    enable: true,
    protocol: 'trojan',
    port: 8443,
    remark: 'Node2',
    settings: JSON.stringify({ clients: [] }),
    streamSettings: JSON.stringify({ network: 'tcp', security: 'tls', tlsSettings: { serverName: 'n2.example.com' } }),
  },
];

function makeFakeXui(overrides = {}) {
  const calls = [];
  return {
    calls,
    closed: false,
    async listInbounds() {
      calls.push({ op: 'listInbounds' });
      return overrides.listInbounds ? overrides.listInbounds() : INBOUNDS;
    },
    async listClients() {
      calls.push({ op: 'listClients' });
      return overrides.listClients ? overrides.listClients() : [];
    },
    async attachClient(email, ids) {
      calls.push({ op: 'attachClient', email, ids });
      if (overrides.attachClient) return overrides.attachClient(email, ids);
      return {};
    },
    async close() {
      this.closed = true;
    },
  };
}

test('rejects non-schedule HTTP trigger with 403 forbidden without touching 3x-ui', async () => {
  const db = new FakeTablesDB();
  const xui = makeFakeXui();
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => db,
    createXui: () => xui,
  });

  const res = createMockRes();
  await handler({ req: { method: 'GET', path: '/', headers: {} }, res });
  assert.equal(res.statusCode, 403);
  assert.equal(res.body.error, 'forbidden');
  assert.equal(xui.calls.length, 0);
});

test('skips run during Tehran midnight reset window (20:29..20:32 UTC)', async () => {
  assert.equal(isInMidnightResetWindow(new Date('2026-11-26T20:28:59Z'), 1229, 1232), false);
  assert.equal(isInMidnightResetWindow(new Date('2026-11-26T20:29:00Z'), 1229, 1232), true);
  assert.equal(isInMidnightResetWindow(new Date('2026-11-26T20:30:30Z'), 1229, 1232), true);
  assert.equal(isInMidnightResetWindow(new Date('2026-11-26T20:32:59Z'), 1229, 1232), true);
  assert.equal(isInMidnightResetWindow(new Date('2026-11-26T20:33:00Z'), 1229, 1232), false);

  const xui = makeFakeXui();
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => new FakeTablesDB(),
    createXui: () => xui,
    now: () => new Date('2026-11-26T20:30:00Z'),
  });

  const res = createMockRes();
  await handler({ req: { headers: { 'x-appwrite-trigger': 'schedule' } }, res });
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { ok: true, skipped: 'midnight_reset_window' });
  assert.equal(xui.calls.length, 0);
});

test('excludes failed attachClient inbounds from v2rayLinks, guards recently reset rows, and isolates per-row DB errors', async () => {
  const db = new FakeTablesDB({
    hooks: {
      updateRow: async ({ rowId }) => {
        if (rowId === 'u_fail_db') {
          throw new Error('transient DB write failure');
        }
      },
    },
  });

  // User 1: attachClient fails for inbound 2 -> v2rayLinks must ONLY contain inbound 1!
  db.seed('users_quota', {
    $id: 'u_attach_fail',
    userId: 'u_attach_fail',
    deviceHash: 'hash_attach_fail',
    clientUuid: 'uuid-1',
    usedBytes: 0,
    v2rayLinks: '[]',
    lastResetAt: '2026-11-26T00:00:00Z',
  });

  // User 2: recently reset (30s ago) -> usedBytes must NOT be overwritten with stale traffic!
  db.seed('users_quota', {
    $id: 'u_recent_reset',
    userId: 'u_recent_reset',
    deviceHash: 'hash_recent_reset',
    clientUuid: 'uuid-2',
    usedBytes: 0,
    v2rayLinks: '[]',
    lastResetAt: '2026-11-26T10:00:30Z',
  });

  // User 3: DB update fails -> must NOT abort User 4!
  db.seed('users_quota', {
    $id: 'u_fail_db',
    userId: 'u_fail_db',
    deviceHash: 'hash_fail_db',
    clientUuid: 'uuid-3',
    usedBytes: 0,
    v2rayLinks: '[]',
    lastResetAt: '2026-11-26T00:00:00Z',
  });

  // User 4: attach succeeds & valid traffic -> gets both links + updated usedBytes.
  db.seed('users_quota', {
    $id: 'u_ok',
    userId: 'u_ok',
    deviceHash: 'hash_ok',
    clientUuid: 'uuid-4',
    usedBytes: 100,
    v2rayLinks: '[]',
    lastResetAt: '2026-11-26T00:00:00Z',
  });

  // User 5: invalid negative traffic ignored.
  db.seed('users_quota', {
    $id: 'u_neg',
    userId: 'u_neg',
    deviceHash: 'hash_neg',
    clientUuid: 'uuid-5',
    usedBytes: 500,
    v2rayLinks: '[]',
    lastResetAt: '2026-11-26T00:00:00Z',
  });

  const xui = makeFakeXui({
    listClients: async () => [
      { email: 'hash_attach_fail', traffic: { up: 1000, down: 2000 }, inboundIds: [1] },
      { email: 'hash_recent_reset', traffic: { up: 5000, down: 5000 }, inboundIds: [1, 2] },
      { email: 'hash_fail_db', traffic: { up: 100, down: 200 }, inboundIds: [1, 2] },
      { email: 'hash_ok', traffic: { up: 400, down: 600 }, inboundIds: [1] },
      { email: 'hash_neg', traffic: { up: -100, down: 0 }, inboundIds: [1, 2] },
    ],
    attachClient: async (email) => {
      if (email === 'hash_attach_fail') {
        throw new XuiError(500, 'attach failed');
      }
      return {};
    },
  });

  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => db,
    createXui: () => xui,
    now: () => new Date('2026-11-26T10:01:00Z'),
  });

  const res = createMockRes();
  await handler({ req: { headers: { 'x-appwrite-trigger': 'schedule' } }, res });
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.failed, 1);
  assert.equal(res.body.skippedRecentReset, 1);
  assert.equal(res.body.attached, 1);
  assert.equal(xui.closed, true);

  // u_attach_fail: only inbound 1 (vless://) published, NOT inbound 2 (trojan://)!
  const rowAttachFail = await db.getRow({ databaseId: 'configs_db', tableId: 'users_quota', rowId: 'u_attach_fail' });
  const linksFail = JSON.parse(rowAttachFail.v2rayLinks);
  assert.equal(linksFail.length, 1);
  assert.ok(linksFail[0].startsWith('vless://uuid-1@'));
  assert.equal(rowAttachFail.usedBytes, 3000);

  // u_recent_reset: usedBytes stayed 0!
  const rowRecent = await db.getRow({ databaseId: 'configs_db', tableId: 'users_quota', rowId: 'u_recent_reset' });
  assert.equal(rowRecent.usedBytes, 0);

  // u_ok: both inbounds published and usedBytes updated to 1000!
  const rowOk = await db.getRow({ databaseId: 'configs_db', tableId: 'users_quota', rowId: 'u_ok' });
  assert.equal(rowOk.usedBytes, 1000);
  assert.equal(JSON.parse(rowOk.v2rayLinks).length, 2);

  // u_neg: negative traffic ignored, usedBytes unchanged at 500!
  const rowNeg = await db.getRow({ databaseId: 'configs_db', tableId: 'users_quota', rowId: 'u_neg' });
  assert.equal(rowNeg.usedBytes, 500);
});

test('returns 502 panel_error on XuiError and still closes XuiClient', async () => {
  const xui = makeFakeXui({
    listInbounds: async () => {
      throw new XuiError(504, 'timeout');
    },
  });
  const handler = createHandler({
    loadConfig: () => BASE_CONFIG,
    createDb: () => new FakeTablesDB(),
    createXui: () => xui,
    now: () => new Date('2026-11-26T10:01:00Z'),
  });

  const res = createMockRes();
  await handler({ req: { headers: { 'x-appwrite-trigger': 'schedule' } }, res });
  assert.equal(res.statusCode, 502);
  assert.equal(res.body.error, 'panel_error');
  assert.equal(xui.closed, true);
});
