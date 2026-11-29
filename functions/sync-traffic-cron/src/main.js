import { Client, Query, TablesDB } from 'node-appwrite';

import { loadConfig } from './config.js';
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
    for (const inbound of inbounds) {
      for (const stat of inbound.clientStats ?? []) {
        const prior = totalsByEmail.get(stat.email) ?? 0;
        totalsByEmail.set(stat.email, prior + Number(stat.up ?? 0) + Number(stat.down ?? 0));
      }
    }

    const rows = await listAllUsersQuota(db, config);
    let updated = 0;
    for (const row of rows) {
      const latestUsed = totalsByEmail.get(row.deviceHash);
      if (latestUsed === undefined) continue; // no panel stats for this client yet
      if (latestUsed === Number(row.usedBytes)) continue; // unchanged, skip the write

      await db.updateRow({
        databaseId: config.databaseId,
        tableId: config.usersQuotaTableId,
        rowId: row.$id,
        data: { usedBytes: latestUsed },
      });
      updated += 1;
    }

    log(`sync-traffic-cron: ${updated}/${rows.length} rows changed`);
    return res.json({ ok: true, checked: rows.length, updated }, 200);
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
