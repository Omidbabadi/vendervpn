# VenderVPN Cloud-Node Architecture

## 1. End-to-End Architecture & Security Boundary

```
Flutter App (Appwrite SDK) ──HTTPS──▶ Appwrite (vender.flutterdevs.top/v1) ──Bearer + Pinned TLS──▶ 3x-ui Panel
Google AdMob SSV ──────────GET (ECDSA-SHA256)──▶ Appwrite quota-manager (/ssv-webhook)
```

- **Strict Trust Boundary:** The Flutter client never communicates with 3x-ui directly and never bundles `XUI_PANEL_URL`, `XUI_API_TOKEN`, or `DEVICE_HASH_SALT`. All client build-time Appwrite and AdMob settings (`APPWRITE_ENDPOINT`, `APPWRITE_PROJECT_ID`, `APPWRITE_DATABASE_ID`, `APPWRITE_USERS_QUOTA_TABLE_ID`, `ADMOB_*_ID`) are injected via `--dart-define-from-file=dart_defines.json` and validated by `AppConfig.ensureConfigured()` in [app_config.dart](lib/core/config/app_config.dart). Release builds also fail fast if a production `ADMOB_ANDROID_APP_ID` / `ADMOB_IOS_APP_ID` is missing or equals Google's sample ID.
- **Hardened Shared Backend (`functions/_shared/`):** Common security and protocol logic lives in [functions/_shared/](functions/_shared/) (`admobSsv.js`, `http.js`, `linkTemplate.js`, `quotaDay.js`, `xuiClient.js`) and is synced into each deployable function's `src/shared/` via [sync-shared.mjs](functions/sync-shared.mjs). CI enforces drift-free sync (`node sync-shared.mjs --check`) and runs the Node 22 `node:test` suite (`functions/test/`).
- **Scoped TLS Pinning to 3x-ui:** Each Appwrite Function (`node-22`) instantiates `XuiClient` ([xuiClient.js](functions/_shared/xuiClient.js)) with `buildXuiDispatcher()` (scoped `undici.Agent`):
  - **Default:** strict TLS verification (`rejectUnauthorized: true`).
  - **`XUI_CA_CERT_PEM`:** trusts a custom/self-signed CA certificate with strict verification.
  - **`XUI_CERT_SHA256`:** pins the peer leaf certificate's 64-hex SHA-256 fingerprint inside the TLS `connect` callback before any HTTP request bytes (including `Authorization: Bearer`) are transmitted; can also be combined with `XUI_CA_CERT_PEM` (`ca_and_pin`).
  - **`XUI_INSECURE_SKIP_TLS_VERIFY=true`:** opt-in non-production fallback only, emitting a one-time security warning.
  - Every handler closes its `XuiClient` dispatcher in a `finally` block to avoid leaking idle sockets.
- **Appwrite Auth:** Functions authenticate to Appwrite via `APPWRITE_FUNCTION_API_ENDPOINT`, `APPWRITE_FUNCTION_PROJECT_ID`, and `x-appwrite-key` / `APPWRITE_API_KEY`.
- **DI Wiring:** `lib/core/services/injection_container.main.dart` registers `CloudNodeLocalDatasrcImpl`, `CloudNodeRemoteDatasrcImpl`, `CloudNodeRepoImpl`, `EnsureCloudNodeProfile`, `ReprovisionCloudNode`, and `GetCachedCloudNodeProfile` in `_cloudNodeInit()`, and injects `EnsureCloudNodeProfile` into `ConfigsRemoteDatasrcImpl` in `_configsInit()`.

---

## 2. Appwrite Schema & Deployed Functions

- **Endpoint & Project:** `https://vender.flutterdevs.top/v1` · Project `6b07171100033f5027f4`
- **Database `configs` (`6b071b2200201ca27bcb`):**
  - **`users_quota`** (`rowSecurity: true`, row ID = Appwrite `userId`, row permissions = `[Permission.read(Role.user(userId))]` when `ROW_PERMISSIONS_MODE=user_read`, or `[]` when `server_only`):
    - `userId` (`varchar(64)`, unique), `deviceHash` (`varchar(128)`, unique), `clientUuid` (`varchar(64)`, unique)
    - `baseQuotaBytes` (`integer`, default `524288000`), `bonusQuotaBytes` (`integer`, default `0`), `totalBytes` (`integer`, default `524288000`), `usedBytes` (`integer`, default `0`)
    - `v2rayLinks` (`text`, JSON array of share links), `configVersion` (`integer`, default `1`), `lastResetAt` (`datetime`)
  - **`ssv_transactions`** (server-only):
    - `transactionId` (`varchar(128)`, unique; `rowId` is `transactionId` if ≤36 valid Appwrite ID chars, else deterministic `ssv_<sha256(transactionId)[0..32]>`), `userId` (`varchar(64)`, indexed), `rewardBytes` (`integer`), `source` (`varchar(32)`), `verifiedAt` (`datetime`)
  - **`Url` (`6b071b3e001bb7849d16`)** *(Legacy / Read-Only Fallback)*: `v2rayLinks` (`text`), `country` (`string(4)`).
- **Appwrite Messaging:** Topic `daily_quota_reset` (Appwrite Push provider; client push registration is intentionally deferred).
- **Deployed Functions (`functions/*`, Runtime: `node-22`):**
  - **`provision-or-fetch-node`** (`execute: ["users"]`, `scopes: ["rows.read", "rows.write"]`): [main.js](functions/provision-or-fetch-node/src/main.js), [config.js](functions/provision-or-fetch-node/src/config.js), [deviceHash.js](functions/provision-or-fetch-node/src/deviceHash.js), `src/shared/*`.
  - **`sync-traffic-cron`** (`schedule: "*/3 * * * *"`, guarded by `x-appwrite-trigger: schedule`, `scopes: ["rows.read", "rows.write"]`): [main.js](functions/sync-traffic-cron/src/main.js), [config.js](functions/sync-traffic-cron/src/config.js), `src/shared/*`.
  - **`quota-manager`** (`execute: ["any"]` for Google AdMob SSV GET callbacks + `schedule: "30 20 * * *"` UTC = `00:00 Asia/Tehran` guarded by `x-appwrite-trigger: schedule`, `scopes: ["rows.read", "rows.write", "messages.write"]`): [main.js](functions/quota-manager/src/main.js), [config.js](functions/quota-manager/src/config.js), `src/shared/*`.

---

## 3. First-Launch Provisioning & Row Security

1. **Anonymous Auth:** `CloudNodeRemoteDatasrcImpl.ensureSignedIn()` ([cloud_node_remote_datasrc.dart](lib/src/cloud_node/data/datasrc/cloud_node_remote_datasrc.dart)) calls `Account.get()`, falling back to `Account.createAnonymousSession()` on `401`.
2. **Function Call:** `CloudNodeRemoteDatasrcImpl.provisionOrFetch()` executes `provision-or-fetch-node` (`POST /`) with `{ platform, deviceId }` from `DeviceIdentity`. The function trusts only the gateway-injected `x-appwrite-user-id` header (returns `401 unauthenticated` if missing) and validates `platform ∈ {'android', 'ios'}` and `deviceId` length (`8..128`).
3. **Device Ownership & Deterministic UUIDv5:**
   - `hashDevice(salt, platform, deviceId)` ([deviceHash.js](functions/provision-or-fetch-node/src/deviceHash.js)) computes `sha256("${salt}:${platform}:${deviceId}")` as `deviceHash`.
   - Before touching 3x-ui, the handler checks `findByUserId()` (`409 already_bound_to_other_device` if the user is bound to a different device) and `findByDeviceHash()` (`409 device_already_bound` unless `ALLOW_DEVICE_REBIND=true`).
   - If an existing row has `configVersion >= CONFIG_VERSION` (`1`), it returns `view(existing)` immediately.
   - Otherwise it reuses `existing.clientUuid` or derives a deterministic RFC-4122 **UUIDv5** via `deriveClientUuid(salt, deviceHash)` (fixed DNS namespace `6ba7b810-9dad-11d1-80b4-00c04fd430c8`), eliminating first-launch split-brain between concurrent requests and guaranteeing valid UUID format for Xray/VLESS/VMess.
4. **Dynamic Inbound Enumeration & Client Pool:** `provision()` calls `XuiClient.listInbounds()` (`GET /panel/api/inbounds/list`), filters `ib.enable === true`, resolves any required VLESS Reality/XTLS `flow` via `resolveClientFlow()`, and attaches one shared client (`{ id: clientUuid, email: deviceHash, totalGB: totalBytes, expiryTime: 0, enable: true, flow? }`) across all enabled inbound IDs via `updateClient(deviceHash, clientBody)` with `XuiError.isNotFound`-scoped fallback to `addClient(clientBody, inboundIds)` (`POST /panel/api/clients/add`).
5. **Link Serialization:** `buildClientLinkFromInbound(inbound, clientUuid, defaultHost)` ([linkTemplate.js](functions/_shared/linkTemplate.js)) serializes `vless://`, `trojan://`, or `vmess://` directly from each live inbound's `protocol`, `port`, `externalProxy`/`listen`/`defaultHost`, `settings`, `streamSettings`, and `inbound.remark`.
6. **Row-Secured Persistence:** `provision()` writes the `users_quota` row (keyed by `rowId: userId`) with row-level permissions `[Permission.read(Role.user(userId))]` (or `[]` in `server_only` mode), handles `409` races with ownership validation, and returns `{ remainingBytes, totalBytes, bonusQuotaBytes, v2rayLinks, configVersion, lastResetAt }`. `CloudNodeRepoImpl._provision()` caches the `CloudNodeProfile` snapshot and `boundUserId` via `CloudNodeLocalDatasrcImpl`.

---

## 4. Cache-First Lifecycle, Traffic Sync, ECDSA SSV Top-Up & Daily Reset

- **Cache-First Subsequent Launches:**
  - `CloudNodeAdapter.build()` ([cloud_node_adapter.dart](lib/src/cloud_node/presention/adapter/cloud_node_adapter.dart)) immediately returns `GetCachedCloudNodeProfile` and triggers `refresh()` (`EnsureCloudNodeProfile`) in a microtask.
  - `CloudNodeRepoImpl.ensureProfile()` ([cloud_node_repo_impl.dart](lib/src/cloud_node/data/repo/cloud_node_repo_impl.dart)) skips `provision-or-fetch-node` when `cached != null`, `boundUserId == userId`, and `cached.configVersion >= _knownConfigVersion` (`1`), calling `CloudNodeRemoteDatasrcImpl.fetchCachedRow(userId)` (`TablesDB.getRow` on `users_quota`, authorized by the row's `Permission.read(Role.user(userId))`) instead, falling back to `_provision(userId)` on `ServerException`.
- **Traffic Sync & Inbound Reconciliation (`sync-traffic-cron`):**
  - Runs every 3 minutes (`*/3 * * * *`) and rejects non-scheduled calls without `x-appwrite-trigger: schedule` (`403 forbidden`).
  - Skips execution during the Tehran midnight reset window (`20:29..20:32` UTC, configurable via `MIDNIGHT_SKIP_START_UTC_MIN` / `MIDNIGHT_SKIP_END_UTC_MIN`) and skips writing `usedBytes` for rows reset within `RECENT_RESET_GUARD_MS` (default `120000` ms) to prevent stale counters from clobbering freshly reset quotas.
  - Calls `Promise.all([xui.listInbounds(), xui.listClients()])`, reading authoritative per-client usage (`client.traffic.up + client.traffic.down`) and attached `inboundIds` directly from `listClients()`.
  - Auto-attaches known panel clients to newly enabled inbounds via `xui.attachClient(deviceHash, missing)` and only publishes `v2rayLinks` for inbounds confirmed attached, updating changed `users_quota` rows with bounded concurrency (`SYNC_CONCURRENCY`, default `10`).
  - Client-side, `CloudNodeProfile.isExhausted` ([cloud_node_profile.dart](lib/src/cloud_node/domain/entities/cloud_node_profile.dart)) evaluates `isKnown && remainingBytes <= 0`.
- **Daily Midnight Quota & Bonus Reset (`quota-manager`):**
  - Triggered strictly by `x-appwrite-trigger: schedule` at `30 20 * * *` UTC (`00:00 Asia/Tehran`, configurable via `QUOTA_TIMEZONE`).
  - Calls `xui.bulkResetTraffic()` in batches of `150` emails, lowers 3x-ui `totalGB` back to `baseQuotaBytes` via full-replace `buildFullClientPayload(row, baseBytes)` (preserving `flow` extracted from `v2rayLinks`) for every user who held `bonusQuotaBytes > 0`, resets `usedBytes = 0`, `bonusQuotaBytes = 0`, `totalBytes = baseQuotaBytes`, updates `lastResetAt`, and fires a non-blocking push broadcast to `daily_quota_reset` (`messageId: daily-reset-<YYYY-MM-DD>`).
- **Rewarded Ad ECDSA SSV Top-Up (`quota-manager`):**
  - **`GET /ssv-webhook` (Production):** `AdMobSsvVerifier` ([admobSsv.js](functions/_shared/admobSsv.js)) extracts the exact raw query string substring before `&signature=`, decodes the base64url ASN.1 DER ECDSA-SHA256 signature, fetches Google's public verifier keys from `https://gstatic.com/admob/reward/verifier-keys.json` (12-hour TTL cache with automatic one-shot refetch on unknown `key_id` for seamless key rotation), and verifies the signature via `node:crypto` `verify('sha256', ...)`.
  - **Idempotency, Cap & Rollback:** `grantQuota()` deduplicates via `ssv_transactions` (`409` → idempotent no-op returning current quota), enforces `DAILY_MAX_SSV_REWARDS` (default `3`) per `Asia/Tehran` calendar day with a post-insert deterministic `(verifiedAt, $id)` rank check (eliminating TOCTOU cap bypass), reconciles `bonusQuotaBytes` against today's authoritative transactions, updates `users_quota`, and sends the full client payload (`totalGB: totalBytes, enable: true, flow?`) to 3x-ui. If the 3x-ui call fails, both `ssv_transactions` and `users_quota` are rolled back cleanly so AdMob's retry succeeds.
  - **Disabled-by-Default Non-Prod Routes:** Legacy `POST /ssv-webhook` requires `SSV_ALLOW_LEGACY_SECRET=true` + `SSV_PLACEHOLDER_SECRET` (`403 legacy_ssv_disabled` by default); manual `POST /bonus` requires `TEST_BONUS_ENABLED=true` (`403 bonus_disabled` by default).
- **Remark Formatting:** `ConfigsRemoteDatasrcImpl._withCloudRemarks()` / `_cloudRemark()` ([configs_remote_datasrc.dart](lib/src/configs/data/datasrc/configs_remote_datasrc.dart)) extracts the regional-indicator flag emoji and ISO code via `V2rayImportHelper.countryFromRemarkFlag()`, relabeling cloud nodes as `Vender #<n> <ISO> <FLAG>` (or `Vender #<n>` when absent) so raw `deviceHash`/UUID remarks are never exposed.
- **Local vs. Cloud Isolation & Legacy `Url` Fallback:**
  - Cloud configs are tagged `NodeSource.cloudTag`, stored in `ConfigsRemoteDatasrcImpl` / `CacheHelper`, and isolated from `LocalNodesRepo` (`_configsInit()`).
  - In `ConfigsRemoteDatasrcImpl.getConfigs()`, if `EnsureCloudNodeProfile` fails or returns empty `v2rayLinks`, it silently falls back to `_getConfigsFromLegacyUrlTable()` reading `Url` (`6b071b3e001bb7849d16`).
