import 'dart:convert';

import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_network_fingerprint.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/subnet_health.dart';

/// Persists the scanner's memory via [CacheHelper]: the winning IP and the
/// known-good IPs per CDN provider & network scope (`wifi` / `cell` / `default`),
/// per-subnet health on that network, custom user CIDRs/IPs, remote CIDR cache,
/// and the user's chosen [ConnectionMode].
class CdnCacheDatasrc {
  const CdnCacheDatasrc(this._cache);
  final CacheHelper _cache;

  static const Duration winnerTtl = Duration(minutes: 45);

  /// Known-good IPs older than this are dropped: edge IPs rotate and ISP
  /// filtering changes, so an old confirmation says little.
  static const Duration goodIpTtl = Duration(days: 3);

  /// Remote published CIDR list cache TTL.
  static const Duration remoteCidrsTtl = Duration(hours: 24);

  /// Most IPs kept per provider in the known-good list.
  static const int maxGoodIps = 30;

  /// Most subnets tracked per provider; the stalest are dropped first.
  static const int maxTrackedSubnets = 400;

  static String scopedKey(String providerId, String networkScope) {
    final normalized = networkScope.trim().toLowerCase();
    if (normalized.isEmpty || normalized == CdnNetworkFingerprint.scopeDefault) {
      return providerId;
    }
    return '$providerId@$normalized';
  }

  /// The cached winner for [providerId] on [networkScope], or null if there
  /// is none or it has expired past [winnerTtl].
  CdnScanResult? cachedWinner(
    String providerId, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) {
    final raw = _cache.cdnBestIpJson(scopedKey(providerId, networkScope));
    if (raw == null) return null;
    try {
      final result = CdnScanResult.fromCache(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final foundAt = result.foundAt;
      if (foundAt == null) return null;
      if (DateTime.now().difference(foundAt) > winnerTtl) return null;
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheWinner(
    CdnScanResult result, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) async {
    final stamped = result.copyWith(foundAt: DateTime.now());
    await _cache.cacheCdnBestIpJson(
      scopedKey(stamped.providerId, networkScope),
      jsonEncode(stamped.toCache()),
    );
  }

  /// Unexpired IPs that passed the end-to-end test for [providerId] on
  /// [networkScope], most recently confirmed first.
  List<KnownGoodIp> knownGoodIps(
    String providerId, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) {
    final entries =
        _decodeList(
              _cache.cdnGoodIpsJson(scopedKey(providerId, networkScope)),
              KnownGoodIp.fromCache,
            )
            .where((entry) => !entry.isExpired(goodIpTtl))
            .toList()
          ..sort((a, b) => b.confirmedAt.compareTo(a.confirmedAt));
    return entries;
  }

  /// Merges [passedIps] (best first) confirmed for [sni] into the saved
  /// list: they move to the front stamped now, duplicates are dropped and
  /// the list is capped at [maxGoodIps].
  Future<void> rememberGoodIps(
    String providerId,
    String sni,
    List<String> passedIps, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) async {
    if (passedIps.isEmpty) return;
    final now = DateTime.now();
    final fresh = [
      for (final ip in passedIps)
        KnownGoodIp(ip: ip, sni: sni, confirmedAt: now),
    ];
    final kept = knownGoodIps(
      providerId,
      networkScope: networkScope,
    ).where((old) => !passedIps.contains(old.ip));
    await _saveGoodIps(
      scopedKey(providerId, networkScope),
      [...fresh, ...kept].take(maxGoodIps),
    );
  }

  /// Drops [ip] from the saved list, e.g. when it stopped working.
  Future<void> forgetGoodIp(
    String providerId,
    String ip, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) async {
    final remaining = knownGoodIps(
      providerId,
      networkScope: networkScope,
    ).where((e) => e.ip != ip);
    await _saveGoodIps(scopedKey(providerId, networkScope), remaining);
  }

  Future<void> _saveGoodIps(String scopedProviderKey, Iterable<KnownGoodIp> entries) =>
      _cache.cacheCdnGoodIpsJson(
        scopedProviderKey,
        jsonEncode([for (final entry in entries) entry.toCache()]),
      );

  /// Subnets this network has been blocking for [providerId], to skip when
  /// sampling.
  Set<String> blockedSubnets(
    String providerId, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) => {
    for (final health in _subnetHealth(providerId, networkScope: networkScope))
      if (health.isBlocked()) health.subnet,
  };

  /// Folds one scan's outcome into the subnet history: subnets of
  /// [passedIps] count as passes, subnets of the other [probedIps] as
  /// failures.
  Future<void> recordSubnetOutcomes(
    String providerId, {
    required Iterable<String> probedIps,
    required Iterable<String> passedIps,
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) async {
    final bySubnet = {
      for (final health in _subnetHealth(providerId, networkScope: networkScope))
        health.subnet: health,
    };
    final passedSubnets = passedIps.map(SubnetHealth.subnetOf).toSet();
    for (final subnet in probedIps.map(SubnetHealth.subnetOf).toSet()) {
      final current = bySubnet[subnet] ?? SubnetHealth(subnet: subnet);
      bySubnet[subnet] =
          passedSubnets.contains(subnet)
              ? current.recordPass()
              : current.recordFailure();
    }
    final newestFirst =
        bySubnet.values.toList()..sort(
          (a, b) => (b.lastFailureAt ?? DateTime(0)).compareTo(
            a.lastFailureAt ?? DateTime(0),
          ),
        );
    await _cache.cacheCdnSubnetHealthJson(
      scopedKey(providerId, networkScope),
      jsonEncode([
        for (final health in newestFirst.take(maxTrackedSubnets))
          health.toCache(),
      ]),
    );
  }

  /// Clears cached winner, known-good IPs, and blocked-subnet history for
  /// [providerId] across all network scopes.
  Future<void> clearProviderMemory(String providerId) async {
    for (final scope in CdnNetworkFingerprint.allScopes) {
      await _cache.removeCdnCacheForKey(scopedKey(providerId, scope));
    }
  }

  String get customCidrsRaw => _cache.cdnCustomCidrsRaw;

  Future<void> setCustomCidrsRaw(String raw) =>
      _cache.cacheCdnCustomCidrsRaw(raw.trim());

  /// Returns cached remote CIDRs if still within [remoteCidrsTtl], else null.
  List<String>? cachedRemoteCidrs(String providerId) {
    final raw = _cache.cdnRemoteCidrsJson(providerId);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final fetchedAt = DateTime.tryParse(decoded['fetchedAt'] as String? ?? '');
      if (fetchedAt == null ||
          DateTime.now().difference(fetchedAt) > remoteCidrsTtl) {
        return null;
      }
      final cidrs =
          (decoded['cidrs'] as List?)?.whereType<String>().toList() ?? const [];
      return cidrs.isEmpty ? null : cidrs;
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheRemoteCidrs(String providerId, List<String> cidrs) async {
    if (cidrs.isEmpty) return;
    await _cache.cacheCdnRemoteCidrsJson(
      providerId,
      jsonEncode({
        'fetchedAt': DateTime.now().toIso8601String(),
        'cidrs': cidrs,
      }),
    );
  }

  List<SubnetHealth> _subnetHealth(
    String providerId, {
    String networkScope = CdnNetworkFingerprint.scopeDefault,
  }) => _decodeList(
    _cache.cdnSubnetHealthJson(scopedKey(providerId, networkScope)),
    SubnetHealth.fromCache,
  );

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    if (raw == null) return const [];
    try {
      return [
        for (final item in jsonDecode(raw) as List)
          fromJson(item as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }

  ConnectionMode getConnectionMode() {
    final raw = _cache.cdnConnectionMode;
    return ConnectionMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ConnectionMode.normal,
    );
  }

  Future<void> setConnectionMode(ConnectionMode mode) =>
      _cache.cacheCdnConnectionMode(mode.name);
}
