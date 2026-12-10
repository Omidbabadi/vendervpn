import { createHash } from 'node:crypto';
import { AppwriteException, Client, Messaging, Query, TablesDB } from 'node-appwrite';

import { loadConfig as defaultLoadConfig } from './config.js';
import { AdMobSsvVerifier, SsvVerificationError } from './shared/admobSsv.js';
import {
  ApiError,
  chunkArray,
  isCode,
  normalizeHeaders,
  parseBody,
  runWithConcurrency,
  timingSafeEqualStr,
  validateId,
} from './shared/http.js';
import { extractFlowFromLinks } from './shared/linkTemplate.js';
import { QuotaClock } from './shared/quotaDay.js';
import { XuiClient, XuiError } from './shared/xuiClient.js';

const BULK_RESET_BATCH_SIZE = 150;
const CONCURRENCY = 10;
const PAGE_SIZE = 100;
const ADMOB_TX_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:/+=-]{3,127}$/;

const verifierCache = new Map();

function getSharedVerifier(config) {
  const key = `${config.ssvVerifierKeysUrl}|${config.ssvKeysTtlMs}`;
  let verifier = verifierCache.get(key);
  if (!verifier) {
    verifier = new AdMobSsvVerifier({
      keysUrl: config.ssvVerifierKeysUrl,
      ttlMs: config.ssvKeysTtlMs,
    });
    verifierCache.set(key, verifier);
  }
  return verifier;
}

/**
 * Builds the COMPLETE client payload required by 3x-ui's full-replace
 * `POST /panel/api/clients/update/{email}` endpoint.
 */
export function buildFullClientPayload(row, totalBytes) {
  const flow = extractFlowFromLinks(row.v2rayLinks);
  return {
    id: row.clientUuid,
    email: row.deviceHash,
    totalGB: totalBytes,
    expiryTime: 0,
    enable: true,
    ...(flow ? { flow } : {}),
  };
}

/**
 * Maps an AdMob transaction_id (up to 128 chars) to a valid Appwrite rowId
 * (max 36 chars). Short valid IDs are preserved verbatim; longer valid AdMob
 * transaction IDs are hashed deterministically.
 */
function resolveSsvRowId(transactionId) {
  if (validateId(transactionId)) return transactionId;
  if (typeof transactionId === 'string' && ADMOB_TX_ID_PATTERN.test(transactionId)) {
    const hash = createHash('sha256').update(transactionId, 'utf8').digest('hex').slice(0, 32);
    return `ssv_${hash}`;
  }
  throw new ApiError(400, 'invalid_transaction_id');
}

export function createHandler({
  loadConfig = defaultLoadConfig,
  createClients = (config, apiKey) => {
    const client = new Client()
      .setEndpoint(config.endpoint)
      .setProject(config.projectId)
      .setKey(apiKey);
    return { db: new TablesDB(client), messaging: new Messaging(client) };
  },
  createXui = (config, log) => new XuiClient(config, { warn: log }),
  getVerifier = (config) => getSharedVerifier(config),
  now = () => new Date(),
} = {}) {
  /**
   * Appwrite function entrypoint.
   *
   * Triggers:
   *   - Scheduled (`x-appwrite-trigger: schedule`, 00:00 Asia/Tehran):
   *     midnight quota reset (usedBytes=0, bonusQuotaBytes=0, totalBytes=baseQuotaBytes),
   *     3x-ui traffic reset + totalGB reset for bonus users, and push broadcast.
   *   - GET /ssv-webhook: production Google AdMob ECDSA SSV callback.
   *   - POST /ssv-webhook: legacy shared-secret route (disabled by default;
   *     only active when SSV_ALLOW_LEGACY_SECRET=true).
   *   - POST /bonus: temporary manual test route (disabled by default;
   *     only active when TEST_BONUS_ENABLED=true).
   */
  return async ({ req, res, error = () => {}, log = () => {} }) => {
    let config;
    try {
      config = loadConfig();
    } catch (e) {
      error(`Bad function config: ${e.message}`);
      return res.json({ error: 'server_misconfigured' }, 500);
    }

    const headers = normalizeHeaders(req.headers);
    const apiKey = headers['x-appwrite-key'] ?? process.env.APPWRITE_API_KEY ?? '';
    const { db, messaging } = createClients(config, apiKey);
    const xui = createXui(config, log);
    const clock = new QuotaClock(config.quotaTimezone, now);

    try {
      if (headers['x-appwrite-trigger'] === 'schedule') {
        const result = await midnightReset({ db, config, xui, messaging, clock, log, error, now });
        return res.json(result, 200);
      }

      const method = String(req.method ?? 'GET').toUpperCase();
      const path = String(req.path ?? '/');
      const route = `${method} ${path}`;

      if (route === 'GET /ssv-webhook') {
        const verifier = getVerifier(config);
        const verified = await verifier.verify(req);
        if (!verified.userId || typeof verified.userId !== 'string') {
          throw new ApiError(400, 'invalid_user_id');
        }
        if (
          verified.rewardAmount !== null &&
          (!Number.isFinite(verified.rewardAmount) || verified.rewardAmount <= 0)
        ) {
          throw new ApiError(400, 'invalid_reward_amount');
        }
        const txRowId = resolveSsvRowId(verified.transactionId);
        const result = await grantQuota({
          db,
          config,
          xui,
          clock,
          userId: verified.userId,
          transactionId: verified.transactionId,
          txRowId,
          source: 'admob_ssv',
          deltaBytes: config.rewardBytes,
          dailyMax: config.dailyMaxSsvRewards,
          log,
          now,
        });
        return res.json(result, 200);
      }

      if (route === 'POST /ssv-webhook') {
        if (!config.ssvAllowLegacySecret) {
          throw new ApiError(403, 'legacy_ssv_disabled');
        }
        if (!timingSafeEqualStr(headers['x-ssv-secret'] ?? '', config.ssvPlaceholderSecret)) {
          throw new ApiError(401, 'invalid_ssv_secret');
        }
        const body = parseBody(req);
        const { userId, transactionId } = body;
        if (typeof userId !== 'string' || !userId.trim()) {
          throw new ApiError(400, 'invalid_user_id');
        }
        if (!validateId(transactionId)) {
          throw new ApiError(400, 'invalid_transaction_id');
        }
        const result = await grantQuota({
          db,
          config,
          xui,
          clock,
          userId: userId.trim(),
          transactionId,
          txRowId: transactionId,
          source: 'admob_ssv',
          deltaBytes: config.rewardBytes,
          dailyMax: config.dailyMaxSsvRewards,
          log,
          now,
        });
        return res.json(result, 200);
      }

      if (route === 'POST /bonus') {
        const userId = headers['x-appwrite-user-id'] ?? '';
        if (!userId) throw new ApiError(401, 'unauthenticated');
        if (!config.testBonusEnabled) throw new ApiError(403, 'bonus_disabled');
        const body = parseBody(req);
        const { grantId } = body;
        if (!validateId(grantId)) {
          throw new ApiError(400, 'invalid_grant_id');
        }
        const result = await grantQuota({
          db,
          config,
          xui,
          clock,
          userId,
          transactionId: grantId,
          txRowId: grantId,
          source: 'test',
          deltaBytes: config.testBonusBytes,
          dailyMax: config.dailyMaxTestBonuses,
          log,
          now,
        });
        return res.json(result, 200);
      }

      throw new ApiError(404, 'not_found');
    } catch (e) {
      if (e instanceof ApiError) {
        return res.json({ error: e.code, ...(e.detail ? { message: e.detail } : {}) }, e.status);
      }
      if (e instanceof SsvVerificationError || e?.name === 'SsvVerificationError') {
        return res.json({ error: e.code }, e.status);
      }
      if (e instanceof XuiError || e?.name === 'XuiError') {
        error(`3x-ui panel error ${e.status}: ${e.message}`);
        return res.json({ error: 'panel_error' }, 502);
      }
      if (e instanceof AppwriteException || e?.name === 'AppwriteException') {
        error(`Appwrite error ${e.code} ${e.type}: ${e.message}`);
        return res.json({ error: 'backend_error' }, 500);
      }
      error(`Unexpected: ${e?.stack ?? e}`);
      return res.json({ error: 'internal' }, 500);
    } finally {
      await xui.close();
    }
  };
}

export default createHandler();

/**
 * Resets every user's 3x-ui traffic counters, zeroes `usedBytes` and
 * `bonusQuotaBytes`, restores `totalBytes` to `baseQuotaBytes`, lowers 3x-ui
 * `totalGB` back to `baseQuotaBytes` for users who held bonus quota, and fires
 * the `daily_quota_reset` push broadcast (never blocking the reset).
 */
async function midnightReset({ db, config, xui, messaging, clock, log, error, now }) {
  const rows = await listAllUsersQuota(db, config);
  const emails = rows.map((r) => r.deviceHash).filter(Boolean);

  let xuiFailures = 0;
  for (const batch of chunkArray(emails, BULK_RESET_BATCH_SIZE)) {
    try {
      await xui.bulkResetTraffic(batch);
    } catch (e) {
      xuiFailures += batch.length;
      error(`bulkResetTraffic batch (${batch.length}) failed: ${e?.message ?? e}`);
    }
  }

  // Lower 3x-ui totalGB back to baseQuotaBytes for users who had bonusQuotaBytes > 0.
  const rowsWithBonus = rows.filter((r) => Number(r.bonusQuotaBytes ?? 0) > 0);
  let bonusResetCount = 0;
  const bonusResults = await runWithConcurrency(rowsWithBonus, CONCURRENCY, async (row) => {
    const baseBytes = Number(row.baseQuotaBytes);
    await xui.updateClient(row.deviceHash, buildFullClientPayload(row, baseBytes));
  });
  for (let i = 0; i < bonusResults.length; i += 1) {
    if (bonusResults[i].status === 'fulfilled') {
      bonusResetCount += 1;
    } else {
      xuiFailures += 1;
      error(
        `3x-ui bonus reset updateClient failed for ${rowsWithBonus[i].$id}: ${
          bonusResults[i].reason?.message ?? bonusResults[i].reason
        }`,
      );
    }
  }

  const nowDate = now();
  const nowIso = nowDate.toISOString();
  const day = clock.dayOf(nowDate);

  let reset = 0;
  let failed = 0;
  const dbResults = await runWithConcurrency(rows, CONCURRENCY, async (row) => {
    const baseBytes = Number(row.baseQuotaBytes);
    await db.updateRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: row.$id,
      data: {
        usedBytes: 0,
        bonusQuotaBytes: 0,
        totalBytes: baseBytes,
        lastResetAt: nowIso,
      },
    });
  });
  for (let i = 0; i < dbResults.length; i += 1) {
    if (dbResults[i].status === 'fulfilled') {
      reset += 1;
    } else {
      failed += 1;
      error(
        `DB midnight reset failed for ${rows[i].$id}: ${
          dbResults[i].reason?.message ?? dbResults[i].reason
        }`,
      );
    }
  }

  try {
    await messaging.createPush({
      messageId: `daily-reset-${day.iso}`,
      title: 'Daily quota reset',
      body: 'Your VenderVPN data allowance has been refreshed for today.',
      topics: [config.pushTopicId],
    });
  } catch (e) {
    // Push delivery must never block the reset itself.
    log(`daily_quota_reset push failed (reset still applied): ${e?.message ?? e}`);
  }

  log(
    JSON.stringify({
      event: 'midnight_reset_completed',
      day: day.iso,
      totalRows: rows.length,
      reset,
      failed,
      bonusResetCount,
      xuiFailures,
    }),
  );

  return { ok: true, reset, failed, bonusResetCount, xuiFailures };
}

/**
 * Idempotent quota grant backed by `ssv_transactions` and aligned to the
 * `Asia/Tehran` calendar day. Enforces the daily cap with a post-insert
 * deterministic rank check (eliminating TOCTOU cap bypass) and rolls back the
 * transaction record if DB or 3x-ui updates fail.
 */
async function grantQuota({
  db,
  config,
  xui,
  clock,
  userId,
  transactionId,
  txRowId,
  source,
  deltaBytes,
  dailyMax,
  log,
  now,
}) {
  const row = await getUsersQuotaRow(db, config, userId);
  if (!row) throw new ApiError(404, 'user_not_provisioned');

  const nowDate = now();
  const day = clock.dayOf(nowDate);
  const dayStartIso = day.startsAt.toISOString();

  // Fast-path pre-check before inserting into ssv_transactions.
  const preCount = await countRewardsToday(db, config, dayStartIso, userId, source);
  if (preCount >= dailyMax) {
    throw new ApiError(429, 'daily_reward_limit_reached');
  }

  try {
    await db.createRow({
      databaseId: config.databaseId,
      tableId: config.ssvTransactionsTableId,
      rowId: txRowId,
      data: {
        transactionId,
        userId,
        rewardBytes: deltaBytes,
        source,
        verifiedAt: nowDate.toISOString(),
      },
    });
  } catch (e) {
    if (!isCode(e, 409)) throw e;
    // Already applied: idempotent no-op, return latest state.
    const latest = (await getUsersQuotaRow(db, config, userId)) ?? row;
    return view(latest);
  }

  // Post-insert TOCTOU check: list today's grants for this (userId, source)
  // in deterministic (verifiedAt, $id) order. Only the first `dailyMax` slots win.
  const { total: postTotal, rows: postRows } = await listRewardsToday(
    db,
    config,
    dayStartIso,
    userId,
    source,
    dailyMax + 25,
  );
  const myRank = postRows.findIndex(
    (r) => r.$id === txRowId || r.transactionId === transactionId,
  );
  const overCap = myRank >= 0 ? myRank >= dailyMax : postTotal > dailyMax;
  if (overCap) {
    await deleteQuietly(db, config, config.ssvTransactionsTableId, txRowId);
    throw new ApiError(429, 'daily_reward_limit_reached');
  }

  // Re-read row and reconcile against today's authoritative transactions so
  // concurrent grants cannot lose each other's bonus update.
  const freshRow = (await getUsersQuotaRow(db, config, userId)) ?? row;
  const { rows: allTodayRows } = await listRewardsToday(
    db,
    config,
    dayStartIso,
    userId,
    null,
    100,
  );
  const summedTodayBonus = allTodayRows.reduce(
    (sum, r) => sum + Number(r.rewardBytes ?? 0),
    0,
  );
  const previousBonus = Number(freshRow.bonusQuotaBytes ?? 0);
  const previousTotal = Number(freshRow.totalBytes ?? 0);
  const bonusQuotaBytes = Math.max(previousBonus + deltaBytes, summedTodayBonus);
  const totalBytes = Number(freshRow.baseQuotaBytes) + bonusQuotaBytes;

  let updated;
  try {
    updated = await db.updateRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: freshRow.$id,
      data: { bonusQuotaBytes, totalBytes },
    });
  } catch (e) {
    await deleteQuietly(db, config, config.ssvTransactionsTableId, txRowId);
    throw e;
  }

  try {
    await xui.updateClient(updated.deviceHash, buildFullClientPayload(updated, totalBytes));
  } catch (e) {
    // Compensate DB + transaction row so AdMob SSV retry can succeed cleanly.
    await deleteQuietly(db, config, config.ssvTransactionsTableId, txRowId);
    try {
      await db.updateRow({
        databaseId: config.databaseId,
        tableId: config.usersQuotaTableId,
        rowId: freshRow.$id,
        data: { bonusQuotaBytes: previousBonus, totalBytes: previousTotal },
      });
    } catch {
      // best effort rollback
    }
    throw e;
  }

  log(
    JSON.stringify({
      event: 'quota_granted',
      userId,
      source,
      day: day.iso,
      deltaBytes,
      bonusQuotaBytes,
      totalBytes,
    }),
  );

  return view(updated);
}

async function getUsersQuotaRow(db, config, userId) {
  try {
    return await db.getRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: userId,
    });
  } catch (e) {
    if (!isCode(e, 404)) throw e;
  }
  const { rows } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    queries: [Query.equal('userId', userId), Query.limit(1)],
  });
  return rows[0] ?? null;
}

async function countRewardsToday(db, config, dayStartIso, userId, source) {
  const { total } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.ssvTransactionsTableId,
    queries: [
      Query.equal('userId', userId),
      Query.greaterThanEqual('verifiedAt', dayStartIso),
      ...(source ? [Query.equal('source', source)] : []),
      Query.limit(1),
    ],
  });
  return Number(total ?? 0);
}

async function listRewardsToday(db, config, dayStartIso, userId, source, limit) {
  const res = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.ssvTransactionsTableId,
    queries: [
      Query.equal('userId', userId),
      Query.greaterThanEqual('verifiedAt', dayStartIso),
      ...(source ? [Query.equal('source', source)] : []),
      Query.orderAsc('verifiedAt'),
      Query.orderAsc('$id'),
      Query.limit(limit),
    ],
  });
  return {
    total: Number(res.total ?? res.rows?.length ?? 0),
    rows: Array.isArray(res.rows) ? res.rows : [],
  };
}

async function deleteQuietly(db, config, tableId, rowId) {
  try {
    await db.deleteRow({
      databaseId: config.databaseId,
      tableId,
      rowId,
    });
  } catch {
    // best effort cleanup
  }
}

async function listAllUsersQuota(db, config) {
  const all = [];
  let cursor;
  for (;;) {
    const queries = [Query.orderAsc('$id'), Query.limit(PAGE_SIZE)];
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

function view(row) {
  return {
    remainingBytes: Math.max(0, Number(row.totalBytes) - Number(row.usedBytes)),
    totalBytes: Number(row.totalBytes),
    bonusQuotaBytes: Number(row.bonusQuotaBytes ?? 0),
  };
}
