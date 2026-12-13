import { AppwriteException, Client, Permission, Query, Role, TablesDB } from 'node-appwrite';

import { loadConfig as defaultLoadConfig } from './config.js';
import { deriveClientUuid, hashDevice } from './deviceHash.js';
import { ApiError, isCode, normalizeHeaders, parseBody } from './shared/http.js';
import { buildClientLinkFromInbound, resolveClientFlow } from './shared/linkTemplate.js';
import { XuiClient, XuiError } from './shared/xuiClient.js';

/** Bumped only when a reprovision (not just a cache refresh) is required. */
export const CONFIG_VERSION = 1;
const PLATFORMS = new Set(['android', 'ios']);

function buildRowPermissions(config, userId) {
  if (config.rowPermissionsMode === 'server_only') {
    return [];
  }
  return [Permission.read(Role.user(userId))];
}

function audit(log, event, fields) {
  if (typeof log !== 'function') return;
  log(JSON.stringify({ event, ...fields }));
}

/**
 * Builds the Appwrite function handler with injectable dependencies for
 * hermetic unit testing while keeping the default export production-ready.
 */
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
   * Appwrite function entrypoint.
   *
   * Triggered only on first install, missing local profile, reinstall
   * recovery, or a configVersion bump — the app otherwise reads its cached
   * profile. Request body: { platform: 'android'|'ios', deviceId: string }.
   *
   * Response: { remainingBytes, totalBytes, bonusQuotaBytes, v2rayLinks, configVersion, lastResetAt }.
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
    const userId = headers['x-appwrite-user-id'] ?? '';
    if (!userId) {
      return res.json({ error: 'unauthenticated' }, 401);
    }

    const apiKey = headers['x-appwrite-key'] ?? process.env.APPWRITE_API_KEY ?? '';
    const db = createDb(config, apiKey);
    const xuiConfigured = config.xuiConfigured !== false && Boolean(config.panelUrl);
    const xui = xuiConfigured ? createXui(config, log) : null;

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
      const deviceHashPrefix = deviceHash.slice(0, 12);

      // 1. Check existing row by userId BEFORE touching 3x-ui to prevent
      // orphaned panel clients and rowId collision crashes.
      const existingByUser = await findByUserId(db, config, userId);
      if (existingByUser && existingByUser.deviceHash !== deviceHash) {
        audit(log, 'provision_rejected_user_bound_other_device', {
          userId,
          deviceHashPrefix,
        });
        throw new ApiError(409, 'already_bound_to_other_device');
      }

      // 2. Check existing row by deviceHash to prevent cross-user config hijacking.
      const existingByDevice = existingByUser ?? (await findByDeviceHash(db, config, deviceHash));
      if (existingByDevice && existingByDevice.userId !== userId) {
        if (!config.allowDeviceRebind) {
          audit(log, 'provision_rejected_device_already_bound', {
            userId,
            deviceHashPrefix,
          });
          throw new ApiError(409, 'device_already_bound');
        }
        audit(log, 'provision_device_rebind_allowed', {
          userId,
          previousUserId: existingByDevice.userId,
          deviceHashPrefix,
        });
      }

      let existing = existingByDevice;
      if (existing && Number(existing.configVersion) >= CONFIG_VERSION) {
        if (existing.userId !== userId) {
          existing = await db.updateRow({
            databaseId: config.databaseId,
            tableId: config.usersQuotaTableId,
            rowId: existing.$id,
            data: { userId },
            permissions: buildRowPermissions(config, userId),
          });
        }
        audit(log, 'provision_returned_existing', {
          userId,
          deviceHashPrefix,
          configVersion: Number(existing.configVersion),
        });
        return res.json(view(existing), 200);
      }

      const clientUuid = existing?.clientUuid || deriveClientUuid(config.deviceHashSalt, deviceHash);
      try {
        if (!xui) {
          throw new XuiError(503, '3x-ui panel is not configured');
        }
        const row = await provision({
          db,
          config,
          xui,
          userId,
          deviceHash,
          clientUuid,
          existingRow: existing,
          log,
          now,
        });
        audit(log, existing ? 'provision_upgraded' : 'provision_created', {
          userId,
          deviceHashPrefix,
          configVersion: Number(row.configVersion),
        });
        return res.json(view(row), 200);
      } catch (e) {
        if (!(e instanceof XuiError || e?.name === 'XuiError') || !config.fallbackConfigsTableId) {
          throw e;
        }
        error(`3x-ui panel unavailable (${e.status}): ${e.message}; attempting fallback configs table`);
        const fallbackLinks = await loadFallbackLinks(db, config, error);
        if (fallbackLinks.length === 0) {
          throw e;
        }
        audit(log, 'provision_panel_fallback_served', {
          userId,
          deviceHashPrefix,
          xuiStatus: e.status ?? 502,
          fallbackCount: fallbackLinks.length,
        });
        return res.json(fallbackView({ config, existingRow: existing, links: fallbackLinks, now }), 200);
      }
    } catch (e) {
      if (e instanceof ApiError) {
        return res.json({ error: e.code, ...(e.detail ? { message: e.detail } : {}) }, e.status);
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
      if (xui) await xui.close();
    }
  };
}

export default createHandler();

/**
 * Creates/recovers the 3x-ui client across every currently enabled inbound
 * on the panel, builds the per-user v2rayLinks straight from those live
 * inbounds, and upserts `users_quota`.
 */
async function provision({ db, config, xui, userId, deviceHash, clientUuid, existingRow, log, now }) {
  const inbounds = await xui.listInbounds();
  const enabledInbounds = (inbounds ?? []).filter((ib) => ib.enable === true);
  const inboundIds = enabledInbounds.map((ib) => ib.id);
  if (inboundIds.length === 0) {
    throw new XuiError(502, 'no enabled 3x-ui inbounds found on the panel');
  }

  const preservedBonus = Math.max(0, Number(existingRow?.bonusQuotaBytes ?? 0));
  const preservedUsed = Math.max(0, Number(existingRow?.usedBytes ?? 0));
  const totalBytes = config.baseQuotaBytes + preservedBonus;
  const flow = resolveClientFlow(enabledInbounds);

  const clientBody = {
    id: clientUuid,
    email: deviceHash,
    totalGB: totalBytes,
    expiryTime: 0,
    enable: true,
    ...(flow ? { flow } : {}),
  };

  try {
    await xui.updateClient(deviceHash, clientBody);
  } catch (e) {
    if (!XuiError.isNotFound(e)) {
      throw e;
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
    bonusQuotaBytes: preservedBonus,
    totalBytes,
    usedBytes: preservedUsed,
    v2rayLinks,
    configVersion: CONFIG_VERSION,
    lastResetAt: existingRow?.lastResetAt ?? now().toISOString(),
  };

  const permissions = buildRowPermissions(config, userId);

  if (existingRow) {
    return db.updateRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: existingRow.$id,
      data,
      permissions,
    });
  }

  try {
    return await db.createRow({
      databaseId: config.databaseId,
      tableId: config.usersQuotaTableId,
      rowId: userId,
      data,
      permissions,
    });
  } catch (e) {
    if (!isCode(e, 409)) throw e;
    // Another concurrent provision won the race; re-read and validate ownership.
    const winner =
      (await findByDeviceHash(db, config, deviceHash)) ??
      (await findByUserId(db, config, userId));
    if (!winner) {
      throw new ApiError(409, 'provision_conflict');
    }
    if (winner.deviceHash !== deviceHash) {
      audit(log, 'provision_race_other_device', { userId, deviceHashPrefix: deviceHash.slice(0, 12) });
      throw new ApiError(409, 'already_bound_to_other_device');
    }
    if (winner.userId !== userId && !config.allowDeviceRebind) {
      audit(log, 'provision_race_other_user', { userId, deviceHashPrefix: deviceHash.slice(0, 12) });
      throw new ApiError(409, 'device_already_bound');
    }
    return winner;
  }
}

export { extractFallbackLinksFromRow, findByDeviceHash, findByUserId };

const SUPPORTED_LINK_RE = /(?:vless|vmess|trojan|ss|hysteria2|hy2|socks):\/\/[^\s"'<>]+/gi;

/** Extracts valid V2Ray/VLESS share links from a fallback `configs` table row. */
function extractFallbackLinksFromRow(row) {
  if (!row || typeof row !== 'object') return [];
  if (row.enable === false || row.enabled === false || row.isActive === false) {
    return [];
  }
  const raw =
    row.v2raylinks ??
    row.v2rayLinks ??
    row.v2ray_links ??
    row.url ??
    row.links ??
    row.link ??
    row.config;
  if (raw == null) return [];

  const chunks = [];
  if (Array.isArray(raw)) {
    for (const item of raw) {
      if (item != null) chunks.push(String(item));
    }
  } else if (typeof raw === 'string') {
    const trimmed = raw.trim();
    if (trimmed.startsWith('[')) {
      try {
        const parsed = JSON.parse(trimmed);
        if (Array.isArray(parsed)) {
          for (const item of parsed) {
            if (item != null) chunks.push(String(item));
          }
        } else {
          chunks.push(trimmed);
        }
      } catch {
        chunks.push(trimmed);
      }
    } else {
      chunks.push(trimmed);
    }
  }

  const found = [];
  for (const chunk of chunks) {
    const matches = chunk.match(SUPPORTED_LINK_RE);
    if (matches) {
      for (const m of matches) {
        found.push(m.trim());
      }
    }
  }
  return found;
}

/**
 * Reads emergency fallback VLESS/V2Ray links from the Appwrite `configs` table
 * when 3x-ui does not respond. Returns `[]` on empty table or read error so
 * the caller can cleanly propagate the original `502 panel_error`.
 */
async function loadFallbackLinks(db, config, error) {
  try {
    const { rows } = await db.listRows({
      databaseId: config.databaseId,
      tableId: config.fallbackConfigsTableId,
      queries: [Query.limit(100)],
    });
    const deduped = new Set();
    for (const row of rows ?? []) {
      for (const link of extractFallbackLinksFromRow(row)) {
        deduped.add(link);
      }
    }
    return Array.from(deduped);
  } catch (err) {
    error(`Fallback configs table read failed (${config.fallbackConfigsTableId}): ${err?.message ?? err}`);
    return [];
  }
}

/**
 * Builds a fallback response with `configVersion: 0` (< CONFIG_VERSION) so the
 * Flutter app connects immediately while automatically retrying real 3x-ui
 * provisioning on the next open/refresh once the panel recovers.
 */
function fallbackView({ config, existingRow, links, now }) {
  const bonusQuotaBytes = Math.max(0, Number(existingRow?.bonusQuotaBytes ?? 0));
  const totalBytes = existingRow
    ? Math.max(0, Number(existingRow.totalBytes ?? config.baseQuotaBytes + bonusQuotaBytes))
    : config.baseQuotaBytes;
  const usedBytes = Math.max(0, Number(existingRow?.usedBytes ?? 0));
  return {
    remainingBytes: Math.max(0, totalBytes - usedBytes),
    totalBytes,
    bonusQuotaBytes,
    v2rayLinks: links,
    configVersion: 0,
    lastResetAt: existingRow?.lastResetAt ?? now().toISOString(),
    source: 'fallback_configs',
  };
}

/** Looks up an existing users_quota row by userId (direct rowId lookup + index fallback). */
async function findByUserId(db, config, userId) {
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

/** Looks up an existing users_quota row by its unique deviceHash index. */
async function findByDeviceHash(db, config, deviceHash) {
  const { rows } = await db.listRows({
    databaseId: config.databaseId,
    tableId: config.usersQuotaTableId,
    queries: [Query.equal('deviceHash', deviceHash), Query.limit(1)],
  });
  return rows[0] ?? null;
}

function view(row) {
  const links = typeof row.v2rayLinks === 'string' ? JSON.parse(row.v2rayLinks) : row.v2rayLinks;
  return {
    remainingBytes: Math.max(0, Number(row.totalBytes) - Number(row.usedBytes)),
    totalBytes: Number(row.totalBytes),
    bonusQuotaBytes: Number(row.bonusQuotaBytes ?? 0),
    v2rayLinks: Array.isArray(links) ? links : [],
    configVersion: Number(row.configVersion),
    lastResetAt: row.lastResetAt ?? null,
  };
}
