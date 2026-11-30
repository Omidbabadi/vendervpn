import 'dart:convert';

import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/subnet_health.dart';

/// Persists the scanner's memory via [CacheHelper]: the winning IP and the
/// known-good IPs per CDN provider, per-subnet health on this network, and
/// the user's chosen [ConnectionMode].
class CdnCacheDatasrc {
  const CdnCacheDatasrc(this._cache);
  final CacheHelper _cache;

  static const Duration winnerTtl = Duration(minutes: 45);

  /// Known-good IPs older than this are dropped: edge IPs rotate and ISP
  /// filtering changes, so an old confirmation says little.
  static const Duration goodIpTtl = Duration(days: 3);

  /// Most IPs kept per provider in the known-good list.
  static const int maxGoodIps = 30;

  /// Most subnets tracked per provider; the stalest are dropped first.
  static const int maxTrackedSubnets = 400;

  /// The cached winner for [providerId], or null if there is none or it
  /// has expired past [winnerTtl].
  CdnScanResult? cachedWinner(String providerId) {
    final raw = _cache.cdnBestIpJson(providerId);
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

  Future<void> cacheWinner(CdnScanResult result) async {
    final stamped = result.copyWith(foundAt: DateTime.now());
    await _cache.cacheCdnBestIpJson(
      stamped.providerId,
      jsonEncode(stamped.toCache()),
    );
  }

  /// Unexpired IPs that passed the end-to-end test for [providerId], most
  /// recently confirmed first.
  List<KnownGoodIp> knownGoodIps(String providerId) {
    final entries =
        _decodeList(_cache.cdnGoodIpsJson(providerId), KnownGoodIp.fromCache)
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
    List<String> passedIps,
  ) async {
    if (passedIps.isEmpty) return;
    final now = DateTime.now();
    final fresh = [
      for (final ip in passedIps)
        KnownGoodIp(ip: ip, sni: sni, confirmedAt: now),
    ];
    final kept = knownGoodIps(
      providerId,
    ).where((old) => !passedIps.contains(old.ip));
    await _saveGoodIps(providerId, [...fresh, ...kept].take(maxGoodIps));
  }

  /// Drops [ip] from the saved list, e.g. when it stopped working.
  Future<void> forgetGoodIp(String providerId, String ip) async {
    final remaining = knownGoodIps(providerId).where((e) => e.ip != ip);
    await _saveGoodIps(providerId, remaining);
  }

  Future<void> _saveGoodIps(String providerId, Iterable<KnownGoodIp> entries) =>
      _cache.cacheCdnGoodIpsJson(
        providerId,
        jsonEncode([for (final entry in entries) entry.toCache()]),
      );

  /// Subnets this network has been blocking for [providerId], to skip when
  /// sampling.
  Set<String> blockedSubnets(String providerId) => {
    for (final health in _subnetHealth(providerId))
      if (health.isBlocked()) health.subnet,
  };

  /// Folds one scan's outcome into the subnet history: subnets of
  /// [passedIps] count as passes, subnets of the other [probedIps] as
  /// failures.
  Future<void> recordSubnetOutcomes(
    String providerId, {
    required Iterable<String> probedIps,
    required Iterable<String> passedIps,
  }) async {
    final bySubnet = {
      for (final health in _subnetHealth(providerId)) health.subnet: health,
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
      providerId,
      jsonEncode([
        for (final health in newestFirst.take(maxTrackedSubnets))
          health.toCache(),
      ]),
    );
  }

  List<SubnetHealth> _subnetHealth(String providerId) => _decodeList(
    _cache.cdnSubnetHealthJson(providerId),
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
