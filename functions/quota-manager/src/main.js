import { AppwriteException, Client, Messaging, Query, TablesDB } from 'node-appwrite';

import { loadConfig } from './config.js';
import { XuiClient } from './xuiClient.js';

class ApiError extends Error {
  constructor(status, code, message = '') {
    super(message || code);
    this.status = status;
    this.code = code;
    this.detail = message;
  }
}

const isCode = (e, code) => e instanceof AppwriteException && e.code === code;

/**
 * Appwrite function entrypoint.
 *
 * Two triggers:
 *   - Scheduled ("00:00" Asia/Tehran, cron set on the function): midnight
 *     quota reset + daily_quota_reset push broadcast.
 *   - POST /ssv-webhook (gated by SSV_PLACEHOLDER_SECRET header, stub for a
 *     future AdMob SSV callback): routes through grantQuota.
 */
export default async ({ req, res, error, log }) => {
  let config;
  try {
    config = loadConfig();
  } catch (e) {
    error(`Bad function config: ${e.message}`);
    return res.json({ error: 'server_misconfigured' }, 500);
  }

  const headers = Object.fromEntries(
    Object.entries(req.headers ?? {}).map(([k, v]) => [k.toLowerCase(), String(v)]),
  );
  const client = new Client()
    .setEndpoint(config.endpoint)
    .setProject(config.projectId)
    .setKey(headers['x-appwrite-key'] ?? process.env.APPWRITE_API_KEY ?? '');
  const db = new TablesDB(client);
  const messaging = new Messaging(client);
  const xui = new XuiClient(config);

  try {
    if (headers['x-appwrite-trigger'] === 'schedule') {
      const result = await midnightReset({ db, config, xui, messaging, log });
      return res.json(result, 200);
    }

    const route = `${String(req.method).toUpperCase()} ${req.path}`;
    if (route === 'POST /ssv-webhook') {
      if (headers['x-ssv-secret'] !== config.ssvPlaceholderSecret) {
        throw new ApiError(401, 'invalid_ssv_secret');
      }
      const result = await grantQuota({ db, config, xui, body: parseBody(req) });
      return res.json(result, 200);
    }
    if (route === 'POST /bonus') {
      const userId = headers['x-appwrite-user-id'] ?? '';
      if (!userId) throw new ApiError(401, 'unauthenticated');
      const result = await grantTestBonus({ db, config, xui, userId, body: parseBody(req) });
      return res.json(result, 200);
    }
    throw new ApiError(404, 'not_found');
  } catch (e) {
    if (e instanceof ApiError) {
      return res.json({ error: e.code, ...(e.detail ? { message: e.detail } : {}) }, e.status);
    }
    error(`Unexpected: ${e?.stack ?? e}`);
    return res.json({ error: 'internal' }, 500);
  }
};

/**
 * Resets every user's 3x-ui traffic counters and `usedBytes`, carries over
 * any still-live bonus into `totalBytes`, re-enables capped clients, and
 * fires the daily_quota_reset push broadcast (never blocking the reset).
 */
async function midnightReset({ db, config, xui, messaging, log }) {
  const rows = await listAllUsersQuota(db, config);
  const emails = rows.map((r) => r.deviceHash);

  if (emails.length > 0) {
    // Loops the single-client reset path panel-side: re-enables each client
    // across every inbound it is attached to and pushes to Xray/remote nodes.
    await xui.bulkResetTraffic(emails);
  }

  const nowIso = new Date().toISOString();
  const CONCURRENCY = 10;
  for (let i = 0; i < rows.length; i += CONCURRENCY) {
    const chunk = rows.slice(i, i + CONCURRENCY);
    await Promise.all(
      chunk.map((row) => {
        const totalBytes = Number(row.baseQuotaBytes) + Number(row.bonusQuotaBytes);
        return db.updateRow({
          databaseId: config.databaseId,
          tableId: config.usersQuotaTableId,
          rowId: row.$id,
          data: { usedBytes: 0, totalBytes, lastResetAt: nowIso },
        });
      }),
    );
  }

  try {
    await messaging.createPush({
      messageId: `daily-reset-${nowIso.slice(0, 10)}`,
      title: 'Daily quota reset',
      body: 'Your VenderVPN data allowance has been refreshed for today.',
      topics: [config.pushTopicId],
    });
  } catch (e) {
    // Push delivery must never block the reset itself.
    log(`daily_quota_reset push failed (reset still applied): ${e?.message ?? e}`);
  }

  return { ok: true, reset: rows.length };
}

/**
 * Idempotent quota grant, backed by ssv_transactions so the same
 * transactionId is never applied twice. Adds `+rewardBytes` to
 * bonusQuotaBytes & totalBytes, updates the 3x-ui client's traffic limit,
 * and ensures enable: true.
 *
 * Route stub: currently gated by SSV_PLACEHOLDER_SECRET; ready to swap in
 * Google AdMob ECDSA verifier key validation in place of the header check.
 */
async function grantQuota({ db, config, xui, body }) {
  const { userId, transactionId, source } = body;
  if (typeof userId !== 'string' || !userId) throw new ApiError(400, 'invalid_user_id');
  if (typeof transactionId !== 'string' || !transactionId) {
    throw new ApiError(400, 'invalid_transaction_id');
  }
  const deltaBytes = config.rewardBytes;

  const row = await getUsersQuotaRow(db, config, userId);
  if (!row) throw new ApiError(404, 'user_not_provisioned');

  const grantedToday = await countRewardsToday(db, config, userId);
  if (grantedToday >= config.dailyMaxSsvRewards) {
    throw new ApiError(429, 'daily_reward_limit_reached');
  }

  try {
    await db.createRow({
      databaseId: config.databaseId,
      tableId: config.ssvTransactionsTableId,
      rowId: transactionId,
      data: {
        transactionId,
        userId,
        rewardBytes: deltaBytes,
        source: source || 'admob_ssv',
        verifiedAt: new Date().toISOString(),
      },
    });
  } catch (e) {
    if (!isCode(e, 409)) throw e;
    // Already applied: idempotent no-op, return current state.
    return view(row);
  }

  const bonusQuotaBytes = Number(row.bonusQuotaBytes) + deltaBytes;
  const totalBytes = Number(row.baseQuotaBytes) + bonusQuotaBytes;
  const updated = await db.updateRow({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    rowId: row.$id,
    data: { bonusQuotaBytes, totalBytes },
  });

  await xui.updateClient(row.deviceHash, {
    totalGB: totalBytes,
    enable: true,
  });

  return view(updated);
}

/**
 * TEMPORARY test grant of the rewarded-ad bonus, no ad verification — the
 * app calls this directly (no SSV secret). Only enabled while
 * TEST_BONUS_ENABLED=true; the real path stays the SSV webhook above.
 * `grantId` makes retries safe, and daily grants are capped the same way
 * ssv rewards are, but counted separately (source: 'test').
 */
async function grantTestBonus({ db, config, xui, userId, body }) {
  if (!config.testBonusEnabled) throw new ApiError(403, 'bonus_disabled');
  const { grantId } = body;
  if (typeof grantId !== 'string' || !grantId) throw new ApiError(400, 'invalid_grant_id');

  const row = await getUsersQuotaRow(db, config, userId);
  if (!row) throw new ApiError(404, 'user_not_provisioned');

  const grantedToday = await countRewardsToday(db, config, userId, 'test');
  if (grantedToday >= config.dailyMaxTestBonuses) {
    throw new ApiError(429, 'daily_reward_limit_reached');
  }

  const deltaBytes = config.testBonusBytes;
  try {
    await db.createRow({
      databaseId: config.databaseId,
      tableId: config.ssvTransactionsTableId,
      rowId: grantId,
      data: {
        transactionId: grantId,
        userId,
        rewardBytes: deltaBytes,
        source: 'test',
        verifiedAt: new Date().toISOString(),
      },
    });
  } catch (e) {
    if (!isCode(e, 409)) throw e;
    // Already applied: idempotent no-op, return current state.
    return view(row);
  }

  const bonusQuotaBytes = Number(row.bonusQuotaBytes) + deltaBytes;
  const totalBytes = Number(row.baseQuotaBytes) + bonusQuotaBytes;
  const updated = await db.updateRow({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    rowId: row.$id,
    data: { bonusQuotaBytes, totalBytes },
  });

  await xui.updateClient(row.deviceHash, {
    totalGB: totalBytes,
    enable: true,
  });

  return view(updated);
}

async function getUsersQuotaRow(db, config, userId) {
  const { rows } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    queries: [Query.equal('userId', userId), Query.limit(1)],
  });
  if (rows.length > 0) return rows[0];
  try {
    return await db.getRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: userId,
    });
  } catch (e) {
    if (isCode(e, 404)) return null;
    throw e;
  }
}

async function countRewardsToday(db, config, userId, source) {
  const since = new Date();
  since.setUTCHours(since.getUTCHours() - 24);
  const { total } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.ssvTransactionsTableId,
    queries: [
      Query.equal('userId', userId),
      Query.greaterThanEqual('verifiedAt', since.toISOString()),
      ...(source ? [Query.equal('source', source)] : []),
      Query.limit(1),
    ],
  });
  return total;
}

async function listAllUsersQuota(db, config) {
  const all = [];
  let cursor;
  const PAGE_SIZE = 100;
  for (;;) {
    const queries = [Query.limit(PAGE_SIZE)];
    if (cursor) queries.push(Query.cursorAfter(cursor));
    const { rows } = await db.listRows({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      queries,
    });
    all.push(...rows);
    if (rows.length < PAGE_SIZE) break;
    cursor = rows[rows.length - 1].$id;
  }
  return all;
}

function parseBody(req) {
  const text = typeof req.bodyText === 'string' ? req.bodyText : String(req.bodyRaw ?? '');
  if (!text.trim()) return {};
  try {
    const decoded = JSON.parse(text);
    if (decoded && typeof decoded === 'object' && !Array.isArray(decoded)) return decoded;
  } catch {
    // fall through
  }
  throw new ApiError(400, 'invalid_json');
}

function view(row) {
  return {
    remainingBytes: Math.max(0, Number(row.totalBytes) - Number(row.usedBytes)),
    totalBytes: Number(row.totalBytes),
    bonusQuotaBytes: Number(row.bonusQuotaBytes),
  };
}
