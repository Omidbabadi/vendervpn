import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/singelton/core.dart';
import 'package:vendervpn/core/extensions/string_ext.dart';
import 'package:vendervpn/core/extensions/theme_mode_ext.dart';
import 'package:vendervpn/core/utils/stable_hash.dart';

class CacheHelper {
  const CacheHelper(this._pref);
  final SharedPreferences _pref;

  static const _urlKey = 'url';
  static const _isFirstTimer = 'is_first_timer';
  static const _themeMode = 'theme_mode';
  static const _permissionKey = 'permission_key';
  static const _vpnStateKey = 'vpn_state_key';
  static const _configs = 'configs';
  static const _localConfigs = 'local_configs';
  static const _subscriptionUrls = 'subscription_urls';
  // v2: the v1 map could hold the user's own country for a node (recorded
  // when the tunnel lookup fell back to the real IP), so it is dropped.
  // v3: keyed by node link instead of address (v2 entries were shared by
  // every node on the same host/CDN and showed the wrong flag).
  static const _ipCountryCache = 'node_country_cache_v3';
  static const _localeKey = 'app_locale';
  static const _perAppProxyEnabledKey = 'per_app_proxy_enabled';
  static const _perAppProxyModeKey = 'per_app_proxy_mode';
  static const _perAppProxyAppsKey = 'per_app_proxy_apps';
  static const _proxyOnlyModeKey = 'proxy_only_mode';
  static const _userAllowedUsage = 'user_allowed_usage';
  static const _cloudUsageQuota = 'cloud_usage_quota';

  /// Session traffic total (upload + download, as V2Ray reports it) already
  /// added to the cloud quota. Lets a restarted app count what was used
  /// while it was closed instead of skipping it.
  static const _cloudTrafficCounted = 'cloud_traffic_counted';

  /// Last quota snapshot from the server (only a cache for the first frame).
  static const _cloudQuotaSnapshot = 'cloud_quota_snapshot_v2';

  /// Usage counted on this device but not yet acknowledged by the server.
  static const _cloudUsageOutbox = 'cloud_usage_outbox';

  /// Appwrite user ID whose session is already bound to this device.
  static const _quotaBoundUserId = 'quota_bound_user_id';

  /// Last node-provisioning profile from `provision-or-fetch-node` /
  /// `users_quota` (remainingBytes, totalBytes, v2rayLinks, configVersion).
  static const _cloudNodeProfile = 'cloud_node_profile';

  /// Appwrite user ID the cached [_cloudNodeProfile] belongs to, so a
  /// reinstall (new anonymous user) doesn't reuse another user's profile.
  static const _cloudNodeBoundUserId = 'cloud_node_bound_user_id';

  /// Client-side high-water mark of cloud quota used in the current Tehran
  /// day (`tehranDay`, `usedBytes`, `lastServerResetAt`, `boundUserId`).
  static const _cloudDailyUsageLedger = 'cloud_daily_usage_ledger';

  /// Winning IP per CDN provider from the Multi-CDN Clean IP Scanner
  /// (`cdn_scanner`), keyed by provider id. Each entry carries its own
  /// timestamp; the scanner enforces the 45-minute TTL.
  static const _cdnBestIpPrefix = 'cdn_best_ip:';

  /// IPs that passed the scanner's end-to-end test, per CDN provider id,
  /// most recent first. Kept across the winner's TTL and across sessions.
  static const _cdnGoodIpsPrefix = 'cdn_good_ips:';

  /// Per-/24 pass/fail history on this network, per CDN provider id, so
  /// scans stop sampling subnets the ISP keeps blocking.
  static const _cdnSubnetHealthPrefix = 'cdn_subnet_health:';

  /// The user's chosen [ConnectionMode] for the CDN Clean IP Scanner
  /// (`normal` or `aggressive`), saved as its enum name.
  static const _cdnConnectionMode = 'cdn_scanner_connection_mode';
  static const _cdnCustomCidrsKey = 'cdn_scanner_custom_cidrs';
  static const _cdnRemoteCidrsPrefix = 'cdn_remote_cidrs:';

  static const _directIranEnabledKey = 'direct_iran_enabled';
  static const _directCountryKey = 'direct_routing_country';
  static const _dnsPresetKey = 'dns_preset';
  static const _tlsFragmentEnabledKey = 'tls_fragment_enabled';
  static const _tlsFragmentPresetKey = 'tls_fragment_preset';
  static const _tlsFragmentPacketsKey = 'tls_fragment_packets';
  static const _tlsFragmentLengthKey = 'tls_fragment_length';
  static const _tlsFragmentIntervalKey = 'tls_fragment_interval';

  static const validDirectCountries = <String>{
    'off',
    'ir',
    'cn',
    'ru',
    'tr',
    'ae',
    'sa',
    'pk',
    'eg',
    'by',
    'tm',
    'vn',
    'id',
  };

  static const validDnsPresets = <String>{
    'auto',
    'cloudflare',
    'quad9',
    'adguard',
  };

  static const validTlsFragmentPresets = <String>{
    'tcp_1_3',
    'tlshello_small',
    'tlshello_medium',
    'custom',
  };

  Map<String, dynamic>? get cloudQuotaSnapshot => _readMap(_cloudQuotaSnapshot);

  Future<void> cacheCloudQuotaSnapshot(Map<String, dynamic> snapshot) async {
    await _pref.setString(_cloudQuotaSnapshot, json.encode(snapshot));
  }

  Map<String, dynamic>? get cloudUsageOutbox => _readMap(_cloudUsageOutbox);

  Future<void> cacheCloudUsageOutbox(Map<String, dynamic> outbox) async {
    await _pref.setString(_cloudUsageOutbox, json.encode(outbox));
  }

  String? get quotaBoundUserId => _pref.getString(_quotaBoundUserId);

  Future<void> cacheQuotaBoundUserId(String? userId) async {
    if (userId == null) {
      await _pref.remove(_quotaBoundUserId);
    } else {
      await _pref.setString(_quotaBoundUserId, userId);
    }
  }

  Map<String, dynamic>? get cloudNodeProfile => _readMap(_cloudNodeProfile);

  Future<void> cacheCloudNodeProfile(Map<String, dynamic> profile) async {
    await _pref.setString(_cloudNodeProfile, json.encode(profile));
  }

  String? get cloudNodeBoundUserId => _pref.getString(_cloudNodeBoundUserId);

  Future<void> cacheCloudNodeBoundUserId(String? userId) async {
    if (userId == null) {
      await _pref.remove(_cloudNodeBoundUserId);
    } else {
      await _pref.setString(_cloudNodeBoundUserId, userId);
    }
  }

  Map<String, dynamic>? get cloudDailyUsageLedger =>
      _readMap(_cloudDailyUsageLedger);

  Future<void> cacheCloudDailyUsageLedger(Map<String, dynamic>? ledger) async {
    if (ledger == null) {
      await _pref.remove(_cloudDailyUsageLedger);
    } else {
      await _pref.setString(_cloudDailyUsageLedger, json.encode(ledger));
    }
  }

  Map<String, dynamic>? _readMap(String key) {
    final raw = _pref.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Corrupt persisted JSON must never crash app startup.
    }
    return null;
  }

  int? get cloudTrafficCounted => _pref.getInt(_cloudTrafficCounted);

  Future<void> cacheCloudTrafficCounted(int? total) async {
    if (total == null) {
      await _pref.remove(_cloudTrafficCounted);
    } else {
      await _pref.setInt(_cloudTrafficCounted, total);
    }
  }

  Future<void> cacheCloudUsageQuota(Map<String, dynamic> quota) async {
    await _pref.setString(_cloudUsageQuota, json.encode(quota));
  }

  Map<String, dynamic>? get cloudUsageQuota => _readMap(_cloudUsageQuota);

  Future<void> cacheUserAllowedUsage(String usage) async {
    await _pref.setString(_userAllowedUsage, usage);
  }

  Future<void> cacheVpnState(String state) async {
    await _pref.setString(_vpnStateKey, state);
  }

  String get vpnState => _pref.getString(_vpnStateKey) ?? 'DISCONNECTED';

  Future<void> cacheConfigs(List<Map<String, String>> configs) async {
    final encoded = configs.map(json.encode).toList();
    await _pref.setStringList(_configs, encoded);
  }

  List<Map<String, dynamic>> get configs {
    final list = _pref.getStringList(_configs);
    if (list == null) return [];
    final result = <Map<String, dynamic>>[];
    for (final item in list) {
      try {
        final decoded = json.decode(item);
        if (decoded is Map) {
          result.add(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {
        // Skip corrupt entries instead of crashing startup.
      }
    }
    return result;
  }

  Future<void> cacheLocalConfigs(List<Map<String, String>> configs) async {
    final encoded = configs.map(json.encode).toList();
    await _pref.setStringList(_localConfigs, encoded);
  }

  List<Map<String, dynamic>> get localConfigs {
    final list = _pref.getStringList(_localConfigs);
    if (list == null) return [];
    final result = <Map<String, dynamic>>[];
    for (final item in list) {
      try {
        final decoded = json.decode(item);
        if (decoded is Map) {
          result.add(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {
        // Skip corrupt entries instead of crashing startup.
      }
    }
    return result;
  }

  Future<void> cacheSubscriptions(List<Map<String, dynamic>> subs) async {
    final encoded = subs.map(json.encode).toList();
    await _pref.setStringList(_subscriptionUrls, encoded);
  }

  List<Map<String, dynamic>> get subscriptions {
    final list = _pref.getStringList(_subscriptionUrls);
    if (list == null) return [];
    final result = <Map<String, dynamic>>[];
    for (final raw in list) {
      try {
        final decoded = json.decode(raw);
        if (decoded is Map) {
          result.add(Map<String, dynamic>.from(decoded));
          continue;
        }
      } catch (_) {
        // Legacy plain URL entry
      }
      if (raw.trim().isNotEmpty) {
        final trimmed = raw.trim();
        final uri = Uri.tryParse(trimmed);
        result.add({
          'id': 'sub_${stableHashHex(trimmed)}',
          'name': uri?.host.isNotEmpty == true ? uri!.host : 'Subscription',
          'url': trimmed,
          'intervalHours': 6,
          'lastUpdated': DateTime.now().toIso8601String(),
        });
      }
    }
    return result;
  }

  /// Countries verified by a tunnel IP lookup, keyed by the node's full link.
  /// Not keyed by address: nodes behind one CDN domain or relay share an
  /// address but exit in different countries.
  Map<String, String> get nodeCountryMap {
    final raw = _pref.getString(_ipCountryCache);
    if (raw == null || raw.isEmpty) return {};
    try {
      return Map<String, String>.from(json.decode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> cacheNodeCountry(String nodeUri, String countryCode) async {
    final map = nodeCountryMap;
    map[nodeUri] = countryCode;
    await _pref.setString(_ipCountryCache, json.encode(map));
  }

  Future<void> cachePermission(bool permission) async {
    await _pref.setBool(_permissionKey, permission);
  }

  Future<void> cacheId(String id) async {
    await _pref.setString(_urlKey, id);
  }

  Future<void> clearId() async {
    await _pref.remove(_urlKey);
  }

  Future<void> cacheIsFirstTimer(bool firstTime) async {
    await _pref.setBool(_isFirstTimer, firstTime);
  }

  Future<void> cacheThemeMode(ThemeMode theme) async {
    await _pref.setString(_themeMode, theme.themeStringValue);
    Cache.instance.setThemeMode(theme);
  }

  bool get permission => _pref.getBool(_permissionKey) ?? false;

  bool get firstTimer => _pref.getBool(_isFirstTimer) ?? true;

  String? get id => _pref.getString(_urlKey);

  ThemeMode get themeMode {
    final theme =
        _pref.getString(_themeMode)?.stringToTheme ?? ThemeMode.system;
    Cache.instance.setThemeMode(theme);
    return theme;
  }

  Future<void> cacheLocale(String languageCode) async {
    await _pref.setString(_localeKey, languageCode);
  }

  String get localeCode => _pref.getString(_localeKey) ?? 'en';

  Future<void> cachePerAppProxyEnabled(bool enabled) async {
    await _pref.setBool(_perAppProxyEnabledKey, enabled);
  }

  bool get perAppProxyEnabled => _pref.getBool(_perAppProxyEnabledKey) ?? false;

  Future<void> cachePerAppProxyMode(String mode) async {
    await _pref.setString(_perAppProxyModeKey, mode);
  }

  String get perAppProxyMode =>
      _pref.getString(_perAppProxyModeKey) ?? 'per_app';

  Future<void> cachePerAppProxyApps(List<String> apps) async {
    await _pref.setStringList(_perAppProxyAppsKey, apps);
  }

  List<String> get perAppProxyApps =>
      _pref.getStringList(_perAppProxyAppsKey) ?? const <String>[];

  Future<void> cacheProxyOnlyMode(bool proxyOnly) async {
    await _pref.setBool(_proxyOnlyModeKey, Platform.isIOS ? true : proxyOnly);
  }

  bool get proxyOnlyMode =>
      Platform.isIOS ? true : (_pref.getBool(_proxyOnlyModeKey) ?? false);

  /// Raw cached-winner JSON for CDN provider [providerId], or null if none
  /// is saved. The scanner decodes it and checks the TTL itself.
  String? cdnBestIpJson(String providerId) =>
      _pref.getString('$_cdnBestIpPrefix$providerId');

  Future<void> cacheCdnBestIpJson(String providerId, String json) async {
    await _pref.setString('$_cdnBestIpPrefix$providerId', json);
  }

  /// JSON list of known-good IP entries for [providerId], or null.
  String? cdnGoodIpsJson(String providerId) =>
      _pref.getString('$_cdnGoodIpsPrefix$providerId');

  String? cdnSubnetHealthJson(String providerId) =>
      _pref.getString('$_cdnSubnetHealthPrefix$providerId');

  Future<void> cacheCdnSubnetHealthJson(String providerId, String json) async {
    await _pref.setString('$_cdnSubnetHealthPrefix$providerId', json);
  }

  Future<void> cacheCdnGoodIpsJson(String providerId, String json) async {
    await _pref.setString('$_cdnGoodIpsPrefix$providerId', json);
  }

  Future<void> removeCdnCacheForKey(String providerKey) async {
    await _pref.remove('$_cdnBestIpPrefix$providerKey');
    await _pref.remove('$_cdnGoodIpsPrefix$providerKey');
    await _pref.remove('$_cdnSubnetHealthPrefix$providerKey');
  }

  String get cdnCustomCidrsRaw => _pref.getString(_cdnCustomCidrsKey) ?? '';

  Future<void> cacheCdnCustomCidrsRaw(String raw) async {
    await _pref.setString(_cdnCustomCidrsKey, raw);
  }

  String? cdnRemoteCidrsJson(String providerId) =>
      _pref.getString('$_cdnRemoteCidrsPrefix$providerId');

  Future<void> cacheCdnRemoteCidrsJson(String providerId, String json) async {
    await _pref.setString('$_cdnRemoteCidrsPrefix$providerId', json);
  }

  String? get cdnConnectionMode => _pref.getString(_cdnConnectionMode);

  Future<void> cacheCdnConnectionMode(String modeName) async {
    await _pref.setString(_cdnConnectionMode, modeName);
  }

  /// Selected domestic direct-bypass country code (`off` or one of
  /// [validDirectCountries]). Automatically migrates legacy
  /// `direct_iran_enabled = true` to `'ir'`.
  String get directCountry {
    final raw = _pref.getString(_directCountryKey)?.trim().toLowerCase();
    if (raw != null && validDirectCountries.contains(raw)) return raw;
    if (_pref.getBool(_directIranEnabledKey) == true) return 'ir';
    return 'off';
  }

  Future<void> setDirectCountry(String code) async {
    final normalized = code.trim().toLowerCase();
    final valid =
        validDirectCountries.contains(normalized) ? normalized : 'off';
    await _pref.setString(_directCountryKey, valid);
    await _pref.setBool(_directIranEnabledKey, valid == 'ir');
  }

  bool get directIranEnabled => directCountry == 'ir';

  Future<void> setDirectIranEnabled(bool v) =>
      setDirectCountry(v ? 'ir' : 'off');

  String get dnsPreset {
    final raw = _pref.getString(_dnsPresetKey);
    if (raw != null && validDnsPresets.contains(raw)) return raw;
    return 'auto';
  }

  Future<void> setDnsPreset(String v) async {
    final normalized = validDnsPresets.contains(v) ? v : 'auto';
    await _pref.setString(_dnsPresetKey, normalized);
  }

  bool get tlsFragmentEnabled =>
      _pref.getBool(_tlsFragmentEnabledKey) ?? false;

  Future<void> setTlsFragmentEnabled(bool v) async {
    await _pref.setBool(_tlsFragmentEnabledKey, v);
  }

  String get tlsFragmentPreset {
    final raw = _pref.getString(_tlsFragmentPresetKey);
    if (raw != null && validTlsFragmentPresets.contains(raw)) return raw;
    return 'tcp_1_3';
  }

  Future<void> setTlsFragmentPreset(String v) async {
    final normalized = validTlsFragmentPresets.contains(v) ? v : 'tcp_1_3';
    await _pref.setString(_tlsFragmentPresetKey, normalized);
  }

  String get tlsFragmentPackets =>
      _pref.getString(_tlsFragmentPacketsKey) ?? '1-3';

  Future<void> setTlsFragmentPackets(String v) async {
    await _pref.setString(_tlsFragmentPacketsKey, v);
  }

  String get tlsFragmentLength =>
      _pref.getString(_tlsFragmentLengthKey) ?? '10-20';

  Future<void> setTlsFragmentLength(String v) async {
    await _pref.setString(_tlsFragmentLengthKey, v);
  }

  String get tlsFragmentInterval =>
      _pref.getString(_tlsFragmentIntervalKey) ?? '10-20';

  Future<void> setTlsFragmentInterval(String v) async {
    await _pref.setString(_tlsFragmentIntervalKey, v);
  }
}
