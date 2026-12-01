import { AppwriteException, Client, ID, Query, TablesDB } from 'node-appwrite';

import { loadConfig } from './config.js';
import { hashDevice } from './deviceHash.js';
import { buildClientLinkFromInbound } from './linkTemplate.js';
import { XuiClient, XuiError } from './xuiClient.js';

/** Bumped only when a reprovision (not just a cache refresh) is required. */
const CONFIG_VERSION = 1;
const PLATFORMS = new Set(['android', 'ios']);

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
 * Triggered only on first install, missing local profile, reinstall
 * recovery, or a configVersion bump — the app otherwise reads its cached
 * profile. Request body: { platform: 'android'|'ios', deviceId: string }.
 *
 * Response: { remainingBytes, totalBytes, v2rayLinks, configVersion }.
 */
export default async ({ req, res, error }) => {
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

  const xui = new XuiClient(config);

  const userId = headers['x-appwrite-user-id'] ?? '';
  if (!userId) {
    return res.json({ error: 'unauthenticated' }, 401);
  }

  const client = new Client()
    .setEndpoint(config.endpoint)
    .setProject(config.projectId)
    .setKey(headers['x-appwrite-key'] ?? process.env.APPWRITE_API_KEY ?? '');
  const db = new TablesDB(client);

  try {
    const body = parseBody(req);
    const { platform, deviceId } = body;
    if (typeof platform !== 'string' || !PLATFORMS.has(platform)) {
      throw new ApiError(400, 'invalid_platform');
    }
    if (typeof deviceId !== 'string' || deviceId.length < 8 || deviceId.length > 128) {
      throw new ApiError(400, 'invalid_device_id');
    }

    const deviceHash = hashDevice(config.deviceHashSalt, platform, deviceId);
    let existing = await findByDeviceHash(db, config, deviceHash);

    if (existing && Number(existing.configVersion) >= CONFIG_VERSION) {
      if (existing.userId !== userId) {
        existing = await db.updateRow({
          databaseId: config.databaseId,
          tableId: config.usersQuotaTableId,
          rowId: existing.$id,
          data: { userId },
        });
      }
      return res.json(view(existing), 200);
    }

    const clientUuid = existing?.clientUuid ?? ID.unique();
    const row = await provision({ db, config, xui, userId, deviceHash, clientUuid, existingRow: existing });
    return res.json(view(row), 200);
  } catch (e) {
    if (e instanceof ApiError) {
      return res.json({ error: e.code, ...(e.detail ? { message: e.detail } : {}) }, e.status);
    }
    if (e instanceof XuiError) {
      error(`3x-ui panel error ${e.status}: ${e.message}`);
      return res.json({ error: 'panel_error' }, 502);
    }
    if (e instanceof AppwriteException) {
      error(`Appwrite error ${e.code} ${e.type}: ${e.message}`);
      return res.json({ error: 'backend_error' }, 500);
    }
    error(`Unexpected: ${e?.stack ?? e}`);
    return res.json({ error: 'internal' }, 500);
  }
};

/**
 * Creates/recovers the 3x-ui client across every currently enabled inbound
 * on the panel, builds the per-user v2rayLinks straight from those live
 * inbounds, and upserts `users_quota`.
 *
 * Links are never read from a stored template: each is serialized fresh
 * from the inbound's own protocol/settings/streamSettings, with only the
 * uuid segment and the `#remark` fragment made per-user. This keeps the
 * links correct as the panel's inbound set, ports, or stream settings
 * change over time, and the client is attached to every inbound currently
 * enabled (whatever the panel has right now).
 */
async function provision({ db, config, xui, userId, deviceHash, clientUuid, existingRow }) {
  const inbounds = await xui.listInbounds();
  const enabledInbounds = inbounds.filter((ib) => ib.enable === true);
  const inboundIds = enabledInbounds.map((ib) => ib.id);
  if (inboundIds.length === 0) {
    throw new Error('no enabled 3x-ui inbounds found on the panel');
  }

  const clientBody = {
    id: clientUuid,
    email: deviceHash,
    totalGB: config.baseQuotaBytes,
    expiryTime: 0,
    enable: true,
  };

  try {
    await xui.updateClient(deviceHash, clientBody);
  } catch (e) {
    // Not found on the panel yet (first provision, or panel-side reset) — create it.
    if (!(e instanceof XuiError) || e.status !== 404) {
      // update/{email} reports failures with a free-form message rather than
      // a structured code; fall through to add on any failure and only
      // surface the add's own error if that fails too.
    }
    await xui.addClient(clientBody, inboundIds);
  }

  const v2rayLinks = JSON.stringify(
    enabledInbounds
      .map((inbound) => buildClientLinkFromInbound(inbound, clientUuid, config.defaultHost))
      .filter((link) => typeof link === 'string' && link.length > 0),
  );

  const data = {
    userId,
    deviceHash,
    clientUuid,
    baseQuotaBytes: config.baseQuotaBytes,
    bonusQuotaBytes: existingRow?.bonusQuotaBytes ?? 0,
    totalBytes: config.baseQuotaBytes + (existingRow?.bonusQuotaBytes ?? 0),
    usedBytes: 0,
    v2rayLinks,
    configVersion: CONFIG_VERSION,
    lastResetAt: new Date().toISOString(),
  };

  if (existingRow) {
    return db.updateRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: existingRow.$id,
      data,
    });
  }
  try {
    return await db.createRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: userId,
      data,
    });
  } catch (e) {
    if (!isCode(e, 409)) throw e;
    // Another concurrent provision for the same user won the race.
    return findByDeviceHash(db, config, deviceHash);
  }
}

export { findByDeviceHash };

/** Looks up an existing users_quota row by its unique deviceHash index. */
async function findByDeviceHash(db, config, deviceHash) {
  const { rows } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    queries: [Query.equal('deviceHash', deviceHash), Query.limit(1)],
  });
  return rows[0] ?? null;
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
  const links = JSON.parse(row.v2rayLinks);
  return {
    remainingBytes: Math.max(0, Number(row.totalBytes) - Number(row.usedBytes)),
    totalBytes: Number(row.totalBytes),
    bonusQuotaBytes: Number(row.bonusQuotaBytes ?? 0),
    v2rayLinks: links,
    configVersion: Number(row.configVersion),
    lastResetAt: row.lastResetAt ?? null,
  };
}
