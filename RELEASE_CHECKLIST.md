# VenderVPN — Google Play First Beta Release Checklist

Package: `com.vender.vendervpn` · Version: `1.0.0-beta.1+1` · Branch: `master`

Legend: 🔴 blocker (Play will reject or the build is unsafe) · 🟠 high risk of policy rejection · 🟢 recommended

---

## Phase 0 — Product & Release Decisions

- [x] **Release branch:** `master` (all production/Play release changes land on `master`).
- [x] **Monetization:** Full AdMob enabled (real ECDSA SSV verification + UMP consent; release builds fail fast if production AdMob App IDs are missing).
- [x] **Daily bonus reset:** `bonusQuotaBytes` resets to `0` daily at `00:00 Asia/Tehran` (`30 20 * * *` UTC) alongside `usedBytes = 0` and 3x-ui `totalGB = baseQuotaBytes`.
- [x] **Platform priority:** Android v1 release focus (iOS CI hardened so builds fail cleanly without secrets instead of crashing on launch, plus ATT + SKAdNetwork metadata).
- [ ] Decide the Google Play beta track:
  - **Closed testing** (invite list / Google Group). Required first step for **new personal developer accounts**: at least 12 testers opted in for 14 consecutive days before applying for production.
  - **Open testing** (public opt-in link), once eligible.
- [ ] Confirm **Countries/regions** availability in Play Console (note sanctioned regions cannot be selected directly in Play Console).

---

## Phase 1 — Code, Native, Manifest & CI Preparation

### Signing 🔴
- [x] Added `android/key.properties.example` and configured `signingConfigs.create("release")` in `android/app/build.gradle.kts` (reads `android/key.properties` with CI env var fallback: `ANDROID_KEYSTORE_PATH`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`).
- [x] Added fail-fast Gradle `taskGraph.whenReady` guard on Release tasks (debug builds still work without keys; `-PallowDebugSigning=true` available only for local smoke tests).
- [x] Verified `key.properties`, `*.jks`, `*.keystore`, `secrets.properties`, and `dart_defines.json` are git-ignored.
- [ ] Generate the production upload keystore and back it up securely off-machine:
  `keytool -genkey -v -keystore ~/keys/vendervpn-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
- [ ] Add upload keystore + passwords to GitHub Actions Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) or local `android/key.properties`.
- [ ] Enroll in **Play App Signing** in Play Console (default for new apps).

### SDK Levels & Native Libs 🔴
- [x] Set explicit `minSdk = 24` (compatible with `flutter_v2ray_client` `minSdkVersion 21` and all Flutter/AdMob plugins) and explicit `targetSdk = 36` (`compileSdk = 36`) in `android/app/build.gradle.kts`.
- [x] **16 KB ELF page-size alignment verified (`0x4000`):** `libv2ray.aar` / `flutter_v2ray_client` native libraries (`arm64-v8a` & `x86_64`) are 16 KB aligned, and `.github/workflows/android-ci.yml` automatically asserts `PT_LOAD p_align >= 0x4000` on every 64-bit `.so` inside `app-release.aab`.

### Dependencies & Reproducibility 🔴
- [x] `pubspec_overrides.yaml` removed from repo.
- [x] Pinned `flutter_v2ray_client` in `pubspec.yaml` (and `pubspec.lock`) to immutable commit SHA `3b60163513fedbae1ea7da618dd91938829d0bc1` on `Omidbabadi/flutter_v2ray_client`.
- [ ] Run `flutter pub get` in a Flutter SDK environment / CI run to confirm exact lockfile resolution against the pinned commit.

### Manifest & Permissions 🟠
- [x] Localized app name via `android/app/src/main/res/values/strings.xml` and `values-fa/strings.xml` (`VenderVPN`) and wired `android:label="@string/app_name"` in `AndroidManifest.xml`.
- [x] Set `android:allowBackup="false"` on `<application>`.
- [x] Removed `android.permission.QUERY_ALL_PACKAGES` and added `<queries>` for `MAIN` / `LAUNCHER` intents (Per-App Proxy works without Play's restricted permission).
- [x] Removed `android.permission.READ_PHONE_STATE`.
- [x] Added `<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" tools:node="remove" />` defensively.
- [x] Confirmed no stale `appwrite-callback-*` OAuth scheme exists in `AndroidManifest.xml` or `ios/Runner/Info.plist`.
- [x] Automated merged-manifest verification in `.github/workflows/android-ci.yml` (asserts `QUERY_ALL_PACKAGES`, `READ_PHONE_STATE`, and Google's sample AdMob App ID are absent).
- [ ] Verify runtime permission prompts on Android 13–16: `CAMERA` (QR scanner only) and `POST_NOTIFICATIONS` (before VPN connect).
- [ ] Prepare Play Console **Foreground Service (FGS)** declaration for `specialUse` (`vpn` / `proxy` subtypes in `flutter_v2ray_client`), or evaluate migrating the plugin's VPN service to `systemExempted`.

### AdMob & iOS Hardening 🔴
- [x] Android release builds fail fast in `android/app/build.gradle.kts` if `ADMOB_ANDROID_APP_ID` is missing or equals Google's sample ID (`-PallowSampleAdMob=true` only for CI dry runs).
- [x] Removed sample AdMob App ID fallback from `ios/Flutter/Release.xcconfig` (must be supplied via `ios/Flutter/Secrets.xcconfig` or CI secret).
- [x] Updated `ios/Runner/Info.plist`: `CFBundleDisplayName` → `VenderVPN`, added `NSUserTrackingUsageDescription` (ATT), and added Google's 50 official AdMob `SKAdNetworkItems` (`cstr6suwn9.skadnetwork` + partner IDs).
- [x] Updated `android/app/proguard-rules.pro` with keep rules for `google_mobile_ads`, UMP, `appwrite`, `flutter_secure_storage`/Tink, Room/WorkManager, and `flutter_v2ray_client`/`libv2ray`.
- [ ] Supply real production **AdMob App IDs** (`ADMOB_ANDROID_APP_ID`, `ADMOB_IOS_APP_ID`) and **Ad Unit IDs** (`ADMOB_*_BANNER_ID`, `ADMOB_*_INTERSTITIAL_ID`, `ADMOB_*_REWARDED_ID`) in GitHub Secrets / local `secrets.properties` & `dart_defines.json`.
- [ ] Complete and verify **UMP consent** flow (`ConsentInformation`) in Flutter client before `MobileAds.initialize` (GDPR/EEA + US states) and confirm `AdRequest(nonPersonalizedAds: ...)` respects consent.
- [ ] Register test devices in AdMob so live ads are never clicked during QA.
- [ ] Publish `app-ads.txt` on the developer website.

### Backend Hardening & CI/CD 🟢
- [x] Hardened Appwrite Functions (`functions/_shared/`, TLS pinning, deterministic UUIDv5, `rowSecurity`, real ECDSA `GET /ssv-webhook`, daily `bonusQuotaBytes` reset at `00:00 Asia/Tehran`, `x-appwrite-trigger: schedule` guard, `sync-traffic-cron` `listClients()` & midnight skip window, 42 Node tests).
- [x] Guarded debug logging via `appLog` (debug-only); removed unused cleartext config & `assets/`.
- [x] Added `.github/workflows/android-ci.yml` (Node 22 `sync-shared.mjs --check` + `npm test`, Flutter `analyze` + `test`, signed Release AAB with obfuscation/symbols + 16 KB & manifest checks, and PR debug smoke build).
- [x] Hardened `.github/workflows/build-ios-ipa.yml` (restricted push trigger to `master`, validates required Appwrite & `ADMOB_IOS_APP_ID` secrets before building, injects `dart_defines.json` & `Secrets.xcconfig`).
- [ ] Add adaptive launcher icon (foreground + background) and monochrome/themed icon for Android 13+.

---

## Phase 4 — Live Appwrite Setup (MCP / Console)

- [ ] Deploy the hardened `provision-or-fetch-node`, `sync-traffic-cron`, and `quota-manager` functions from `master` to Appwrite project `6b07171100033f5027f4` (`https://vender.flutterdevs.top/v1`).
- [ ] Configure 3x-ui TLS pinning env vars (`XUI_CERT_SHA256` and/or `XUI_CA_CERT_PEM`) on all three functions and ensure `XUI_INSECURE_SKIP_TLS_VERIFY` is unset/`false`.
- [ ] On **`quota-manager`**:
  - Confirm `TEST_BONUS_ENABLED=false` (default in code; must never be `true` in production).
  - Confirm `SSV_ALLOW_LEGACY_SECRET=false` (default in code; only real ECDSA `GET /ssv-webhook` active).
  - Confirm schedule `30 20 * * *` (UTC = `00:00 Asia/Tehran`) and `QUOTA_TIMEZONE=Asia/Tehran`.
  - Confirm execute permission allows Google AdMob SSV GET webhook delivery (`GET /ssv-webhook`) while `midnightReset` remains gated on `x-appwrite-trigger: schedule`.
- [ ] Configure the **AdMob Rewarded Ad SSV callback URL** in the AdMob console to point to `quota-manager`'s `GET /ssv-webhook` endpoint and verify a live test callback succeeds (`200`).
- [ ] Enable `rowSecurity: true` on `users_quota` (and remove any overly broad table-level read permissions so users can only read their own row via `Permission.read(Role.user(userId))`). Keep `ssv_transactions` server-only.
- [ ] Register the Android app platform (`com.vender.vendervpn`) in Appwrite project `6b07171100033f5027f4`.
- [ ] Verify `sync-traffic-cron` runs on `*/3 * * * *` and cleanly skips the `20:29..20:32` UTC midnight reset window.

---

## Phase 6 — Device QA, Policy Compliance & Play Console Launch

### Release Build Verification & Device QA 🟢
- [ ] Configure required GitHub Repository Secrets and verify a green Release AAB build on `master` in `.github/workflows/android-ci.yml`.
- [ ] Retain `build/symbols/` + `mapping.txt` per release version (downloaded from CI artifact `vendervpn-release-symbols`) and upload R8 mapping + native debug symbols to Play Console.
- [ ] Smoke-test the **obfuscated Release build** on real Android devices: VPN connect/disconnect, subscription import, QR scanner, Per-App Proxy (verifying launchable app list works without `QUERY_ALL_PACKAGES`), AdMob banner/interstitial/rewarded + SSV quota credit, Appwrite anonymous login, cloud quota sync & exhaustion state.
- [ ] Test matrix: Android 8/10/13/14/15/16, one low-RAM device, Wi-Fi ↔ mobile switching, Always-on VPN, app kill/restart, battery saver, RTL (`fa`).
- [ ] Bump `versionCode` (`+N`) in `pubspec.yaml` for every Play upload (Play rejects reused codes).

### Policy & Compliance 🔴
- [ ] **Privacy policy** (public HTTPS URL, also linked in-app): cover VPN traffic handling (only accurate no-logging claims), Appwrite anonymous account & quota data, AdMob / advertising ID & UMP consent, camera (QR only), on-device installed-apps list (never transmitted off-device), and crash diagnostics.
- [ ] **VpnService declaration** in Play Console (VPN is core app functionality; no traffic manipulation for ads; no undisclosed data collection).
- [ ] **Data safety form** matching the privacy policy and bundled SDKs (AdMob, Appwrite, Google Play services).
- [ ] **Advertising ID (`AD_ID`)** & **"Contains ads"** declarations.
- [ ] **Content rating** (IARC) & **Target audience** (18+ or 13+, *not* children).
- [ ] **App access** instructions for Play reviewers (anonymous sign-in + working cloud node provisioning).
- [ ] Remaining Play declarations (News, Health, Financial features, Government — all "No").

### Play Console Store Listing & Rollout
- [ ] Verify developer account (identity, contact info, developer website hosting `app-ads.txt` + privacy policy).
- [ ] Create app (`VenderVPN`, Free, Category: Tools) and localized Store Listing (`en` + `fa`):
  - [ ] Title (≤30 chars), short description (≤80), full description (≤4000) — avoid misleading claims ("unlimited", "100% anonymous", "fastest").
  - [ ] App icon (512×512 PNG), feature graphic (1024×500), ≥4 phone screenshots (+ tablet screenshots if supported).
- [ ] Upload Release AAB + symbols to Closed/Open Testing track, review **Pre-launch report** (crashes, security, accessibility), add `en`/`fa` release notes for `1.0.0-beta.1`, and submit for review.
- [ ] Tag the shipped release in git (`v1.0.0-beta.1+1`).
- [ ] Complete Closed Testing (≥12 opted-in testers for 14 consecutive days for personal accounts), monitor Android Vitals (including `:RunSoLibV2RayDaemon` stability), iterate `beta.2+2` as needed, and apply for Production access.
