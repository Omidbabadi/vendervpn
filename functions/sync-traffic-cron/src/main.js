import { Client, Query, TablesDB } from 'node-appwrite';

import { loadConfig } from './config.js';
import { buildClientLinkFromInbound } from './linkTemplate.js';
import { XuiClient } from './xuiClient.js';

/**
 * Scheduled Appwrite function, every 3 minutes (see CLAUDE.md cron schedule).
 *
 * Fetches traffic stats in bulk from GET /panel/api/inbounds/list in a
 * single Bearer-authenticated call, diffs each client's `up + down` against
 * `users_quota.usedBytes` in memory, and writes back only the rows whose
 * usage actually changed since the last run.
 *
 * A single shared-pool client (clientUuid/deviceHash as email) can be
 * attached to several inbounds; its true usage is the sum of up+down across
 * every inbound it appears in, so stats are aggregated by email before
 * diffing — summing each inbound's figure independently would double- or
 * triple-count a multi-inbound client.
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
  const xui = new XuiClient(config);

  try {
    const inbounds = await xui.listInbounds();
    const totalsByEmail = new Map();
    // Which inbound ids each client (by email) is currently attached to.
    const inboundIdsByEmail = new Map();
    for (const inbound of inbounds) {
      for (const stat of inbound.clientStats ?? []) {
        const prior = totalsByEmail.get(stat.email) ?? 0;
        totalsByEmail.set(stat.email, prior + Number(stat.up ?? 0) + Number(stat.down ?? 0));
        if (!inboundIdsByEmail.has(stat.email)) inboundIdsByEmail.set(stat.email, new Set());
        inboundIdsByEmail.get(stat.email).add(inbound.id);
      }
    }
    const enabledInbounds = inbounds.filter((ib) => ib.enable === true);
    const enabledIds = enabledInbounds.map((ib) => ib.id);

    const rows = await listAllUsersQuota(db, config);
    let updated = 0;
    let attached = 0;
    let linksRefreshed = 0;
    for (const row of rows) {
      const data = {};

      const latestUsed = totalsByEmail.get(row.deviceHash);
      if (latestUsed !== undefined && latestUsed !== Number(row.usedBytes)) {
        data.usedBytes = latestUsed;
      }

      // Inbound sync: only for clients the panel already knows about, and
      // only when the panel has at least one enabled inbound (never wipe
      // links because of an empty/failed listing).
      if (enabledInbounds.length > 0 && row.clientUuid && inboundIdsByEmail.has(row.deviceHash)) {
        const current = inboundIdsByEmail.get(row.deviceHash);
        const missing = enabledIds.filter((id) => !current.has(id));
        if (missing.length > 0) {
          try {
            await xui.attachClient(row.deviceHash, missing);
            attached += 1;
          } catch (e) {
            error(`attach failed for ${row.$id}: ${e?.message ?? e}`);
          }
        }

        const links = JSON.stringify(
          enabledInbounds
            .map((ib) => buildClientLinkFromInbound(ib, row.clientUuid, config.defaultHost))
            .filter((link) => typeof link === 'string' && link.length > 0),
        );
        if (links !== '[]' && links !== row.v2rayLinks) {
          data.v2rayLinks = links;
          linksRefreshed += 1;
        }
      }

      if (Object.keys(data).length === 0) continue; // nothing changed, skip the write

      await db.updateRow({
        databaseId: config.databaseId,
        tableId: config.usersQuotaTableId,
        rowId: row.$id,
        data,
      });
      updated += 1;
    }

    log(
      `sync-traffic-cron: ${updated}/${rows.length} rows changed ` +
        `(attached=${attached}, linksRefreshed=${linksRefreshed})`,
    );
    return res.json({ ok: true, checked: rows.length, updated, attached, linksRefreshed }, 200);
  } catch (e) {
    error(`Unexpected: ${e?.stack ?? e}`);
    return res.json({ error: 'internal' }, 500);
  }
};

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
