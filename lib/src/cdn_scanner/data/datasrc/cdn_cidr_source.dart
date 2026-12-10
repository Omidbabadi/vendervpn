import 'dart:math';

/// Supplies the CIDR ranges to sample for a given CDN provider id.
///
/// Kept behind an interface so the bundled list below can later be
/// replaced or layered with a remote/Appwrite-fetched or user-supplied
/// CIDR source without touching the rest of the scanner.
abstract class CdnCidrSource {
  Future<List<String>> getCidrs(String providerId);

  /// Curated ranges that tend to hold working edge IPs for [providerId].
  /// Sampled first, ahead of the full published ranges.
  Future<List<String>> getSeedCidrs(String providerId);
}

/// Initial bundled source: a hardcoded snapshot of Cloudflare's published
/// IPv4 ranges. This is a stopgap — a future `RemoteCdnCidrSource` (backed
/// by Appwrite or the provider's own IP-ranges endpoint) or a user-supplied
/// list can be registered ahead of or instead of this one.
class BundledCdnCidrSource implements CdnCidrSource {
  const BundledCdnCidrSource();

  static const List<String> _cloudflareIpv4 = [
    '103.31.4.0/22',
    '104.16.0.0/13',
    '104.24.0.0/14',
    '172.64.0.0/13',
    '162.158.0.0/15',
    '188.114.96.0/20',
    '141.101.64.0/18',
    '198.41.128.0/17',
    '108.162.192.0/18',
    '173.245.48.0/20',
  ];

  /// Full list of Cloudflare's published IPv4 CIDR blocks (used for checking
  /// whether an endpoint IP belongs to Cloudflare).
  static const List<String> cloudflareIpv4Cidrs = [
    ..._cloudflareIpv4,
    '103.21.244.0/22',
    '103.22.200.0/22',
    '190.93.240.0/20',
    '197.234.240.0/22',
    '131.0.72.0/22',
  ];

  /// Returns true if [ip] is a valid IPv4 address within Cloudflare's
  /// published IPv4 CIDR ranges.
  static bool isCloudflareIp(String? ip) {
    if (ip == null) return false;
    final parsed = _parseIpv4(ip.trim());
    if (parsed == null) return false;
    for (final cidr in cloudflareIpv4Cidrs) {
      if (_ipv4InCidr(parsed, cidr)) return true;
    }
    return false;
  }

  static int? _parseIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    var value = 0;
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return null;
      value = ((value << 8) | octet) & 0xFFFFFFFF;
    }
    return value;
  }

  static bool _ipv4InCidr(int ipInt, String cidr) {
    final parts = cidr.split('/');
    if (parts.length != 2) return false;
    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix < 0 || prefix > 32) return false;
    final baseInt = _parseIpv4(parts[0]);
    if (baseInt == null) return false;
    if (prefix == 0) return true;
    final mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    return (ipInt & mask) == (baseInt & mask);
  }

  /// Cloudflare anycast ranges that commonly serve proxied traffic. A subset
  /// of [_cloudflareIpv4] (plus a few well-known /24s), so seeding from them
  /// raises the odds that the first batch hits live edge IPs.
  static const List<String> _cloudflareSeeds = [
    '104.16.0.0/13',
    '104.24.0.0/14',
    '172.64.0.0/13',
    '162.159.192.0/24',
    '188.114.96.0/22',
    '198.41.128.0/17',
  ];

  @override
  Future<List<String>> getCidrs(String providerId) async {
    switch (providerId) {
      case 'cloudflare':
        return _cloudflareIpv4;
      default:
        return const [];
    }
  }

  @override
  Future<List<String>> getSeedCidrs(String providerId) async {
    switch (providerId) {
      case 'cloudflare':
        return _cloudflareSeeds;
      default:
        return const [];
    }
  }

  /// Picks [count] random host IPs from [cidrs], each from a distinct `/24`
  /// subnet (so a bad neighborhood doesn't dominate the sample), using
  /// `.1`-`.254` as the host part. [excludeIps] (e.g. a cached winner
  /// that should be re-tested) are added on top of [count], not counted
  /// against it.
  List<String> sampleDistinctSubnetIps(
    List<String> cidrs,
    int count, {
    List<String> excludeIps = const [],
    Set<String> skipSubnets = const {},
    int? seed,
  }) {
    if (cidrs.isEmpty) return List.of(excludeIps);
    final random = Random(seed);
    final usedSubnets = <String>{...skipSubnets};
    final result = <String>[...excludeIps];
    for (final ip in excludeIps) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        usedSubnets.add('${parts[0]}.${parts[1]}.${parts[2]}');
      }
    }

    // Expand each CIDR into its set of possible /24 base addresses, then
    // shuffle across all CIDRs combined so the sample isn't biased toward
    // the first (usually largest) range.
    final allSubnetBases = <String>[];
    for (final cidr in cidrs) {
      allSubnetBases.addAll(_subnet24BasesFor(cidr));
    }
    allSubnetBases.shuffle(random);

    for (final base in allSubnetBases) {
      if (result.length - excludeIps.length >= count) break;
      if (usedSubnets.contains(base)) continue;
      usedSubnets.add(base);
      final host = 1 + random.nextInt(254); // .1 - .254
      result.add('$base.$host');
    }
    return result;
  }

  /// All `/24` base addresses (e.g. `'104.16.1'`) contained in [cidr].
  /// Caps the expansion for very large blocks (e.g. `/13`) so this stays
  /// cheap; a random subset of that cap's worth of bases is still plenty
  /// of diversity for sampling purposes.
  static const int _maxBasesPerCidr = 4096;

  List<String> _subnet24BasesFor(String cidr) {
    final parts = cidr.split('/');
    if (parts.length != 2) return const [];
    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix > 32 || prefix < 0) return const [];
    final octets = parts[0].split('.').map(int.parse).toList();
    if (octets.length != 4) return const [];

    final baseInt =
        (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3];
    final hostBits = 32 - prefix;
    // Number of /24 subnets in this block (at least 1).
    final subnet24Bits = hostBits > 8 ? hostBits - 8 : 0;
    final subnetCount = subnet24Bits > 0 ? (1 << subnet24Bits) : 1;
    final maskedBase = baseInt & (prefix == 0 ? 0 : (0xFFFFFFFF << hostBits));

    final bases = <String>[];
    final cap = min(subnetCount, _maxBasesPerCidr);
    for (var i = 0; i < cap; i++) {
      final subnetBase = maskedBase + (i << 8);
      final a = (subnetBase >> 24) & 0xFF;
      final b = (subnetBase >> 16) & 0xFF;
      final c = (subnetBase >> 8) & 0xFF;
      bases.add('$a.$b.$c');
    }
    return bases;
  }
}
