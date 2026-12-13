import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/subnet_health.dart';

/// Decides which IPs a scan probes and in what order.
///
/// Order: remembered good IPs + user-supplied custom IPs (retested first),
/// then fresh IPs drawn from custom CIDRs (if given), curated seed ranges,
/// and full published ranges, never from a subnet this network has been
/// blocking.
class CdnCandidatePlanner {
  CdnCandidatePlanner(this._cidrSource);
  final BundledCdnCidrSource _cidrSource;

  /// Saved IPs retested at the head of each scan.
  static const int maxKnownGoodRetests = 6;

  /// Max explicit user-supplied individual IPs prepended to a scan.
  static const int maxCustomIps = 30;

  /// IPs already probed in this scan, so later batches never repeat them.
  final Set<String> _issued = {};

  /// Forgets what was issued; call at the start of every scan.
  void reset() => _issued.clear();

  /// IPs worth retesting first: explicit [customIps], the cached winner, then
  /// the freshest known good ones for [sni].
  List<String> retestFirst({
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required String sni,
    List<String> customIps = const [],
  }) {
    final ips = <String>{
      ...customIps.take(maxCustomIps),
      if (cachedWinnerIp != null) cachedWinnerIp,
      for (final entry in knownGood)
        if (entry.appliesTo(sni)) entry.ip,
    }.take(maxCustomIps + maxKnownGoodRetests).toList();
    _issued.addAll(ips);
    return ips;
  }

  /// The next [count] fresh IPs for [providerId], skipping [blocked] subnets.
  /// When [customCidrs] is non-empty, samples from those ranges first before
  /// drawing from the provider's seed & published ranges.
  Future<List<String>> nextBatch({
    required String providerId,
    required int count,
    required Set<String> blocked,
    List<String> customCidrs = const [],
    List<String> extraProviderCidrs = const [],
  }) async {
    if (count <= 0) return const [];
    final bundledCidrs = await _cidrSource.getCidrs(providerId);
    final cidrs =
        extraProviderCidrs.isNotEmpty
            ? <String>{...extraProviderCidrs, ...bundledCidrs}.toList()
            : bundledCidrs;
    if (cidrs.isEmpty && customCidrs.isEmpty) return const [];
    final seedCidrs = await _cidrSource.getSeedCidrs(providerId);

    final skip = <String>{
      ...blocked,
      ..._issued.map(SubnetHealth.subnetOf),
    };

    final picked = <String>[];
    if (customCidrs.isNotEmpty) {
      picked.addAll(
        _cidrSource.sampleDistinctSubnetIps(
          customCidrs,
          count,
          skipSubnets: skip,
        ),
      );
    }

    final remainingAfterCustom = count - picked.length;
    if (remainingAfterCustom > 0 && cidrs.isNotEmpty) {
      final skipAfterCustom = {
        ...skip,
        ...picked.map(SubnetHealth.subnetOf),
      };
      final seeded =
          seedCidrs.isEmpty
              ? const <String>[]
              : _cidrSource.sampleDistinctSubnetIps(
                seedCidrs,
                (remainingAfterCustom / 2).ceil(),
                skipSubnets: skipAfterCustom,
              );
      picked.addAll(seeded);
      final remaining = count - picked.length;
      if (remaining > 0) {
        picked.addAll(
          _cidrSource.sampleDistinctSubnetIps(
            cidrs,
            remaining,
            skipSubnets: {...skipAfterCustom, ...seeded.map(SubnetHealth.subnetOf)},
          ),
        );
      }
    }

    _issued.addAll(picked);
    return picked;
  }
}
