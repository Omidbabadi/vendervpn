import 'dart:convert';
import 'dart:io';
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

  static const List<String> gcoreIpv4Cidrs = [
    '92.223.64.0/19',
    '92.223.96.0/19',
    '92.38.128.0/18',
    '5.188.184.0/21',
    '199.247.0.0/16',
  ];

  static const List<String> fastlyIpv4Cidrs = [
    '151.101.0.0/16',
    '199.232.0.0/16',
    '146.75.0.0/16',
    '23.235.32.0/20',
  ];

  /// Returns true if [ip] is a valid IPv4 address within Cloudflare's
  /// published IPv4 CIDR ranges.
  static bool isCloudflareIp(String? ip) => _isIpInAny(ip, cloudflareIpv4Cidrs);

  static bool isGcoreIp(String? ip) => _isIpInAny(ip, gcoreIpv4Cidrs);

  static bool isFastlyIp(String? ip) => _isIpInAny(ip, fastlyIpv4Cidrs);

  static bool _isIpInAny(String? ip, List<String> cidrs) {
    if (ip == null) return false;
    final parsed = _parseIpv4(ip.trim());
    if (parsed == null) return false;
    for (final cidr in cidrs) {
      if (_ipv4InCidr(parsed, cidr)) return true;
    }
    return false;
  }

  /// Parses user-provided newline/comma/space-separated IPv4 addresses and
  /// IPv4 CIDR blocks, filtering out invalid, loopback, or private RFC1918 IPs.
  static ({List<String> ips, List<String> cidrs}) parseCustomInput(String raw) {
    final ips = <String>{};
    final cidrs = <String>{};
    final tokens = raw.split(RegExp(r'[\s,;]+'));
    for (final rawToken in tokens) {
      final token = rawToken.trim();
      if (token.isEmpty || token.startsWith('#')) continue;
      if (token.contains('/')) {
        final parts = token.split('/');
        if (parts.length != 2) continue;
        final prefix = int.tryParse(parts[1]);
        final parsed = _parseIpv4(parts[0]);
        if (parsed == null || prefix == null || prefix < 8 || prefix > 32) {
          continue;
        }
        if (_isPrivateOrReserved(parsed)) continue;
        if (prefix == 32) {
          ips.add(parts[0]);
        } else {
          cidrs.add('${parts[0]}/$prefix');
        }
      } else {
        final parsed = _parseIpv4(token);
        if (parsed == null || _isPrivateOrReserved(parsed)) continue;
        ips.add(token);
      }
    }
    return (ips: ips.toList(), cidrs: cidrs.toList());
  }

  static bool _isPrivateOrReserved(int ip) {
    final a = (ip >> 24) & 0xFF;
    final b = (ip >> 16) & 0xFF;
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 169 && b == 254) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a >= 224) return true;
    return false;
  }

  /// Best-effort fetch of Cloudflare's live published IPv4 CIDR list with a
  /// short timeout. Returns `null` on failure so callers keep bundled ranges.
  Future<List<String>?> fetchRemoteCloudflareCidrs({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .getUrl(Uri.parse('https://www.cloudflare.com/ips-v4'))
          .timeout(timeout);
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join().timeout(timeout);
      final parsed = parseCustomInput(body);
      return parsed.cidrs.isEmpty ? null : parsed.cidrs;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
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
      case 'gcore':
        return gcoreIpv4Cidrs;
      case 'fastly':
        return fastlyIpv4Cidrs;
      default:
        return const [];
    }
  }

  @override
  Future<List<String>> getSeedCidrs(String providerId) async {
    switch (providerId) {
      case 'cloudflare':
        return _cloudflareSeeds;
      case 'gcore':
        return gcoreIpv4Cidrs;
      case 'fastly':
        return fastlyIpv4Cidrs;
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

    // Expand each CIDR into uniformly sampled /24 base addresses, then shuffle
    // across all CIDRs combined so large blocks (/13, /14) are sampled across
    // their entire space instead of only their lowest subnets.
    final allSubnetBases = <String>[];
    for (final cidr in cidrs) {
      allSubnetBases.addAll(_subnet24BasesFor(cidr, random));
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

  /// `/24` base addresses (e.g. `'104.16.1'`) contained in [cidr].
  /// For very large blocks (larger than [_maxBasesPerCidr] `/24`s), samples
  /// uniformly across the entire `[0, subnetCount)` range so upper `/24`s are
  /// equally represented.
  static const int _maxBasesPerCidr = 512;

  List<String> _subnet24BasesFor(String cidr, Random random) {
    final parts = cidr.split('/');
    if (parts.length != 2) return const [];
    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix > 32 || prefix < 0) return const [];
    final octets = parts[0].split('.').map(int.tryParse).toList();
    if (octets.length != 4 || octets.any((o) => o == null || o < 0 || o > 255)) {
      return const [];
    }

    final baseInt =
        (octets[0]! << 24) |
        (octets[1]! << 16) |
        (octets[2]! << 8) |
        octets[3]!;
    final hostBits = 32 - prefix;
    // Number of /24 subnets in this block (at least 1).
    final subnet24Bits = hostBits > 8 ? hostBits - 8 : 0;
    final subnetCount = subnet24Bits > 0 ? (1 << subnet24Bits) : 1;
    final maskedBase = baseInt & (prefix == 0 ? 0 : (0xFFFFFFFF << hostBits));

    final bases = <String>[];
    if (subnetCount <= _maxBasesPerCidr) {
      for (var i = 0; i < subnetCount; i++) {
        bases.add(_formatSubnet24(maskedBase + (i << 8)));
      }
      return bases;
    }

    final picked = <int>{};
    while (picked.length < _maxBasesPerCidr) {
      picked.add(random.nextInt(subnetCount));
    }
    for (final offset in picked) {
      bases.add(_formatSubnet24(maskedBase + (offset << 8)));
    }
    return bases;
  }

  String _formatSubnet24(int subnetBase) {
    final a = (subnetBase >> 24) & 0xFF;
    final b = (subnetBase >> 16) & 0xFF;
    final c = (subnetBase >> 8) & 0xFF;
    return '$a.$b.$c';
  }
}
