import { AppwriteException, Client, Query, TablesDB } from 'node-appwrite';

import { loadConfig as defaultLoadConfig } from './config.js';
import { normalizeHeaders, runWithConcurrency } from './shared/http.js';
import { buildClientLinkFromInbound } from './shared/linkTemplate.js';
import { XuiClient, XuiError } from './shared/xuiClient.js';

const PAGE_SIZE = 100;

/**
 * Returns true if `date` falls within the inclusive UTC minute-of-day window
 * `[startMin, endMin]` reserved for `quota-manager`'s `midnightReset`.
 */
export function isInMidnightResetWindow(date, startMin, endMin) {
  const utcMin = date.getUTCHours() * 60 + date.getUTCMinutes();
  if (startMin <= endMin) {
    return utcMin >= startMin && utcMin <= endMin;
  }
  // Wrap-around window across 00:00 UTC.
  return utcMin >= startMin || utcMin <= endMin;
}

function wasRecentlyReset(lastResetAt, runStartedAt, guardMs) {
  if (!lastResetAt) return false;
  const resetMs = Date.parse(lastResetAt);
  if (!Number.isFinite(resetMs)) return false;
  const runMs = runStartedAt.getTime();
  return resetMs >= runMs || runMs - resetMs < guardMs;
}

export function createHandler({
  loadConfig = defaultLoadConfig,
  createDb = (config, apiKey) => {
    const client = new Client()
      .setEndpoint(config.endpoint)
      .setProject(config.projectId)
      .setKey(apiKey);
    return new TablesDB(client);
  },
  createXui = (config, log) => new XuiClient(config, { warn: log }),
  now = () => new Date(),
} = {}) {
  /**
   * Scheduled Appwrite function, every 3 minutes.
   *
   * Requires `x-appwrite-trigger: schedule`. Skips runs during the Tehran
   * midnight reset window, guards rows reset within the last 2 minutes,
   * syncs valid non-negative traffic counters with bounded concurrency, and
   * only publishes v2rayLinks for inbounds where the client is confirmed attached.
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
    if (headers['x-appwrite-trigger'] !== 'schedule') {
      return res.json({ error: 'forbidden' }, 403);
    }

    const runStartedAt = now();
    if (
      isInMidnightResetWindow(
        runStartedAt,
        config.midnightSkipStartUtcMin,
        config.midnightSkipEndUtcMin,
      )
    ) {
      log(
        JSON.stringify({
          event: 'sync_traffic_skipped',
          reason: 'midnight_reset_window',
          at: runStartedAt.toISOString(),
        }),
      );
      return res.json({ ok: true, skipped: 'midnight_reset_window' }, 200);
    }

    const apiKey = headers['x-appwrite-key'] ?? process.env.APPWRITE_API_KEY ?? '';
    const db = createDb(config, apiKey);
    const xui = createXui(config, log);

    try {
      const [inbounds, clients] = await Promise.all([
        xui.listInbounds(),
        xui.listClients(),
      ]);

      const totalsByEmail = new Map();
      const inboundIdsByEmail = new Map();
      for (const clientItem of clients ?? []) {
        if (!clientItem?.email) continue;
        const up = Number(clientItem.traffic?.up ?? 0);
        const down = Number(clientItem.traffic?.down ?? 0);
        const used = up + down;
        if (Number.isFinite(used) && used >= 0) {
          totalsByEmail.set(clientItem.email, used);
        }
        inboundIdsByEmail.set(
          clientItem.email,
          new Set(Array.isArray(clientItem.inboundIds) ? clientItem.inboundIds : []),
        );
      }

      const enabledInbounds = (inbounds ?? []).filter((ib) => ib.enable === true);
      const enabledIds = enabledInbounds.map((ib) => ib.id);
      const rows = await listAllUsersQuota(db, config);

      let updated = 0;
      let attached = 0;
      let linksRefreshed = 0;
      let failed = 0;
      let skippedRecentReset = 0;

      const results = await runWithConcurrency(rows, config.syncConcurrency, async (row) => {
        const data = {};

        const latestUsed = totalsByEmail.get(row.deviceHash);
        if (latestUsed !== undefined && latestUsed !== Number(row.usedBytes)) {
          if (wasRecentlyReset(row.lastResetAt, runStartedAt, config.recentResetGuardMs)) {
            skippedRecentReset += 1;
          } else {
            data.usedBytes = latestUsed;
          }
        }

        // Inbound sync: only for clients the panel already knows about, and
        // only publish links for inbounds confirmed attached.
        if (enabledInbounds.length > 0 && row.clientUuid && inboundIdsByEmail.has(row.deviceHash)) {
          const attachedIds = new Set(inboundIdsByEmail.get(row.deviceHash));
          const missing = enabledIds.filter((id) => !attachedIds.has(id));
          if (missing.length > 0) {
            try {
              await xui.attachClient(row.deviceHash, missing);
              for (const id of missing) attachedIds.add(id);
              attached += 1;
            } catch (e) {
              error(`attach failed for ${row.$id}: ${e?.message ?? e}`);
            }
          }

          const attachedInbounds = enabledInbounds.filter((ib) => attachedIds.has(ib.id));
          const links = JSON.stringify(
            attachedInbounds
              .map((ib) => buildClientLinkFromInbound(ib, row.clientUuid, config.defaultHost))
              .filter((link) => typeof link === 'string' && link.length > 0),
          );
          if (links !== '[]' && links !== row.v2rayLinks) {
            data.v2rayLinks = links;
            linksRefreshed += 1;
          }
        }

        if (Object.keys(data).length === 0) return false;

        await db.updateRow({
          databaseId: config.databaseId,
          tableId: config.usersQuotaTableId,
          rowId: row.$id,
          data,
        });
        return true;
      });

      for (let i = 0; i < results.length; i += 1) {
        if (results[i].status === 'fulfilled') {
          if (results[i].value === true) updated += 1;
        } else {
          failed += 1;
          error(
            `sync row failed for ${rows[i].$id}: ${
              results[i].reason?.message ?? results[i].reason
            }`,
          );
        }
      }

      log(
        `sync-traffic-cron: ${updated}/${rows.length} rows changed ` +
          `(attached=${attached}, linksRefreshed=${linksRefreshed}, failed=${failed}, skippedRecentReset=${skippedRecentReset})`,
      );
      return res.json(
        {
          ok: true,
          checked: rows.length,
          updated,
          attached,
          linksRefreshed,
          failed,
          skippedRecentReset,
        },
        200,
      );
    } catch (e) {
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
