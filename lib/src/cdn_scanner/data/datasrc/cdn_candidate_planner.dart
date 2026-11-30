import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/subnet_health.dart';

/// Decides which IPs a scan probes and in what order.
///
/// Order: remembered good IPs (retested first), then fresh IPs drawn half
/// from the curated seed ranges and half from the full published ranges,
/// never from a subnet this network has been blocking.
class CdnCandidatePlanner {
  CdnCandidatePlanner(this._cidrSource);
  final BundledCdnCidrSource _cidrSource;

  /// Saved IPs retested at the head of each scan.
  static const int maxKnownGoodRetests = 6;

  /// IPs already probed in this scan, so later batches never repeat them.
  final Set<String> _issued = {};

  /// Forgets what was issued; call at the start of every scan.
  void reset() => _issued.clear();

  /// IPs worth retesting first: the cached winner, then the freshest known
  /// good ones for [sni].
  List<String> retestFirst({
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required String sni,
  }) {
    final ips = <String>{
      if (cachedWinnerIp != null) cachedWinnerIp,
      for (final entry in knownGood)
        if (entry.appliesTo(sni)) entry.ip,
    }.take(maxKnownGoodRetests).toList();
    _issued.addAll(ips);
    return ips;
  }

  /// The next [count] fresh IPs for [providerId], skipping [blocked] subnets.
  Future<List<String>> nextBatch({
    required String providerId,
    required int count,
    required Set<String> blocked,
  }) async {
    final cidrs = await _cidrSource.getCidrs(providerId);
    if (cidrs.isEmpty || count <= 0) return const [];
    final seedCidrs = await _cidrSource.getSeedCidrs(providerId);

    final skip = <String>{
      ...blocked,
      ..._issued.map(SubnetHealth.subnetOf),
    };
    final seeded =
        seedCidrs.isEmpty
            ? const <String>[]
            : _cidrSource.sampleDistinctSubnetIps(
              seedCidrs,
              (count / 2).ceil(),
              skipSubnets: skip,
            );
    final remaining = _cidrSource.sampleDistinctSubnetIps(
      cidrs,
      count - seeded.length,
      skipSubnets: {...skip, ...seeded.map(SubnetHealth.subnetOf)},
    );

    final batch = [...seeded, ...remaining];
    _issued.addAll(batch);
    return batch;
  }
}
