# VenderVPN Cloud-Node Architecture

## 1. End-to-End Architecture & Security Boundary

```
Flutter App (Appwrite SDK) ──HTTPS──▶ Appwrite (vender.flutterdevs.top/v1) ──Bearer + TLS (self-signed IP)──▶ 3x-ui Panel
```

- **Strict Trust Boundary:** The Flutter client never communicates with 3x-ui directly and never bundles `XUI_PANEL_URL`, `XUI_API_TOKEN`, or `DEVICE_HASH_SALT`. All client build-time Appwrite settings (`APPWRITE_ENDPOINT`, `APPWRITE_PROJECT_ID`, `APPWRITE_DATABASE_ID`, `APPWRITE_USERS_QUOTA_TABLE_ID`) are injected via `--dart-define-from-file=dart_defines.json` and validated by `AppConfig.ensureConfigured()` in [app_config.dart](lib/core/config/app_config.dart).
- **Backend Isolation:** Each Appwrite Function (`node-22`) instantiates its own `XuiClient` (`undici` `Agent` with `rejectUnauthorized: false` scoped solely to the panel connection) and authenticates to Appwrite via `APPWRITE_FUNCTION_API_ENDPOINT`, `APPWRITE_FUNCTION_PROJECT_ID`, and `x-appwrite-key` / `APPWRITE_API_KEY`.
- **DI Wiring:** `lib/core/services/injection_container.main.dart` registers `CloudNodeLocalDatasrcImpl`, `CloudNodeRemoteDatasrcImpl`, `CloudNodeRepoImpl`, `EnsureCloudNodeProfile`, `ReprovisionCloudNode`, and `GetCachedCloudNodeProfile` in `_cloudNodeInit()`, and injects `EnsureCloudNodeProfile` into `ConfigsRemoteDatasrcImpl` in `_configsInit()`.

---

## 2. Appwrite Schema & Deployed Functions

- **Endpoint & Project:** `https://vender.flutterdevs.top/v1` · Project `6b07171100033f5027f4`
- **Database `configs` (`6b071b2200201ca27bcb`):**
  - **`users_quota`** (row ID = Appwrite `userId`):
    - `userId` (`varchar(64)`, unique), `deviceHash` (`varchar(128)`, unique), `clientUuid` (`varchar(64)`, unique)
    - `baseQuotaBytes` (`integer`, default `524288000`), `bonusQuotaBytes` (`integer`, default `0`), `totalBytes` (`integer`, default `524288000`), `usedBytes` (`integer`, default `0`)
    - `v2rayLinks` (`text`, JSON array of share links), `configVersion` (`integer`, default `1`), `lastResetAt` (`datetime`)
  - **`ssv_transactions`**:
    - `transactionId` (`varchar(128)`, unique, also used as `rowId`), `userId` (`varchar(64)`, indexed), `rewardBytes` (`integer`), `source` (`varchar(32)`), `verifiedAt` (`datetime`)
  - **`Url` (`6b071b3e001bb7849d16`)** *(Legacy / Read-Only Fallback)*: `v2rayLinks` (`text`), `country` (`string(4)`).
- **Appwrite Messaging:** Topic `daily_quota_reset` (Appwrite Push provider; client push registration is intentionally deferred).
- **Deployed Functions (`functions/*`, Runtime: `node-22`):**
  - **`provision-or-fetch-node`** (`execute: ["users", "any"]`, `scopes: ["rows.read", "rows.write"]`): [main.js](functions/provision-or-fetch-node/src/main.js), [config.js](functions/provision-or-fetch-node/src/config.js), [deviceHash.js](functions/provision-or-fetch-node/src/deviceHash.js), [linkTemplate.js](functions/provision-or-fetch-node/src/linkTemplate.js), [xuiClient.js](functions/provision-or-fetch-node/src/xuiClient.js).
  - **`sync-traffic-cron`** (`schedule: "*/3 * * * *"`, `scopes: ["rows.read", "rows.write"]`): [main.js](functions/sync-traffic-cron/src/main.js), [config.js](functions/sync-traffic-cron/src/config.js), [xuiClient.js](functions/sync-traffic-cron/src/xuiClient.js).
  - **`quota-manager`** (`execute: ["users", "any"]`, `schedule: "30 20 * * *"` UTC = `00:00 Asia/Tehran`, `scopes: ["rows.read", "rows.write", "messages.write"]`): [main.js](functions/quota-manager/src/main.js), [config.js](functions/quota-manager/src/config.js), [xuiClient.js](functions/quota-manager/src/xuiClient.js).

---

## 3. First-Launch Provisioning

1. **Anonymous Auth:** `CloudNodeRemoteDatasrcImpl.ensureSignedIn()` ([cloud_node_remote_datasrc.dart](lib/src/cloud_node/data/datasrc/cloud_node_remote_datasrc.dart)) calls `Account.get()`, falling back to `Account.createAnonymousSession()` on `401`.
2. **Function Call:** `CloudNodeRemoteDatasrcImpl.provisionOrFetch()` executes `provision-or-fetch-node` (`POST /`) with `{ platform, deviceId }` from `DeviceIdentity`. The function trusts only the gateway-injected `x-appwrite-user-id` header (returns `401 unauthenticated` if missing).
3. **Identity & Recovery:** `hashDevice(salt, platform, deviceId)` ([deviceHash.js](functions/provision-or-fetch-node/src/deviceHash.js)) computes `sha256("${salt}:${platform}:${deviceId}")` as `deviceHash`. `findByDeviceHash()` queries `users_quota`; if an existing row has `configVersion >= CONFIG_VERSION` (`1`), it returns `view(existing)` immediately. Otherwise it reuses `existing.clientUuid` or generates `ID.unique()`.
4. **Dynamic Inbound Enumeration & Client Pool:** `provision()` calls `XuiClient.listInbounds()` (`GET /panel/api/inbounds/list`), filters `ib.enable === true`, and attaches one shared client (`{ id: clientUuid, email: deviceHash, totalGB: baseQuotaBytes, expiryTime: 0, enable: true }`) across all enabled inbound IDs via `updateClient(deviceHash, clientBody)` with fallback to `addClient(clientBody, inboundIds)` (`POST /panel/api/clients/add`).
5. **Link Serialization:** `buildClientLinkFromInbound(inbound, clientUuid, defaultHost)` ([linkTemplate.js](functions/provision-or-fetch-node/src/linkTemplate.js)) serializes `vless://`, `trojan://`, or `vmess://` directly from each live inbound's `protocol`, `port`, `externalProxy`/`listen`/`defaultHost`, `settings`, `streamSettings`, and `inbound.remark`.
6. **Persistence:** `provision()` upserts the `users_quota` row (keyed by `rowId: userId`, handling `409` race via `findByDeviceHash()`) and returns `{ remainingBytes, totalBytes, v2rayLinks, configVersion }`. `CloudNodeRepoImpl._provision()` caches the `CloudNodeProfile` snapshot and `boundUserId` via `CloudNodeLocalDatasrcImpl`.

---

## 4. Cache-First Lifecycle, Traffic Sync, SSV Top-Up & Isolation

- **Cache-First Subsequent Launches:**
  - `CloudNodeAdapter.build()` ([cloud_node_adapter.dart](lib/src/cloud_node/presention/adapter/cloud_node_adapter.dart)) immediately returns `GetCachedCloudNodeProfile` and triggers `refresh()` (`EnsureCloudNodeProfile`) in a microtask.
  - `CloudNodeRepoImpl.ensureProfile()` ([cloud_node_repo_impl.dart](lib/src/cloud_node/data/repo/cloud_node_repo_impl.dart)) skips `provision-or-fetch-node` when `cached != null`, `boundUserId == userId`, and `cached.configVersion >= _knownConfigVersion` (`1`), calling `CloudNodeRemoteDatasrcImpl.fetchCachedRow(userId)` (`TablesDB.getRow` on `users_quota`) instead (falling back to `_provision(userId)` on `ServerException`).
- **Traffic Sync & Quota Exhaustion:**
  - Every 3 minutes, `sync-traffic-cron` ([main.js](functions/sync-traffic-cron/src/main.js)) calls `xui.listInbounds()`, aggregates `up + down` per `stat.email` across all inbounds (preventing multi-inbound double-counting), and updates `users_quota.usedBytes` only for rows whose usage changed.
  - Client-side, `CloudNodeProfile.isExhausted` ([cloud_node_profile.dart](lib/src/cloud_node/domain/entities/cloud_node_profile.dart)) evaluates `isKnown && remainingBytes <= 0`.
- **Midnight Reset & Rewarded Ad SSV Top-Up:**
  - `quota-manager` `midnightReset()` ([main.js](functions/quota-manager/src/main.js)) runs at `30 20 * * *` UTC (`00:00 Asia/Tehran`), calls `xui.bulkResetTraffic(emails)`, resets `usedBytes = 0` and `totalBytes = baseQuotaBytes + bonusQuotaBytes`, updates `lastResetAt`, and broadcasts to topic `daily_quota_reset` (push failures do not abort the reset).
  - `POST /ssv-webhook` (gated by `x-ssv-secret == SSV_PLACEHOLDER_SECRET`) invokes `grantQuota()`, enforcing `DAILY_MAX_SSV_REWARDS` (`3` per rolling 24h), deduplicating via `ssv_transactions` (`rowId: transactionId`, `409` → idempotent no-op), adding `REWARD_BYTES` (`524288000`) to `bonusQuotaBytes` & `totalBytes`, and calling `xui.updateClient(row.deviceHash, { totalGB: totalBytes, enable: true })`.
- **Remark Formatting:** `ConfigsRemoteDatasrcImpl._withCloudRemarks()` / `_cloudRemark()` ([configs_remote_datasrc.dart](lib/src/configs/data/datasrc/configs_remote_datasrc.dart)) extracts the regional-indicator flag emoji and ISO code via `V2rayImportHelper.countryFromRemarkFlag()`, relabeling cloud nodes as `Vender #<n> <ISO> <FLAG>` (or `Vender #<n>` when absent) so raw `deviceHash`/UUID remarks are never exposed.
- **Local vs. Cloud Isolation & Legacy `Url` Fallback:**
  - Cloud configs are tagged `NodeSource.cloudTag`, stored in `ConfigsRemoteDatasrcImpl` / `CacheHelper`, and isolated from `LocalNodesRepo` (`_configsInit()`).
  - In `ConfigsRemoteDatasrcImpl.getConfigs()`, if `EnsureCloudNodeProfile` fails or returns empty `v2rayLinks`, it silently falls back to `_getConfigsFromLegacyUrlTable()` reading `Url` (`6b071b3e001bb7849d16`).
