import 'dart:convert';

import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';

/// Describes one CDN the Clean IP Scanner can probe against.
///
/// Kept intentionally small and declarative so a new provider (Fastly,
/// Gcore, ...) can be registered with [CdnProviderRegistry.register]
/// without touching the scanner's data sources.
abstract class CdnProvider {
  const CdnProvider();

  /// Stable identifier, e.g. `'cloudflare'`. Used as the cache key and the
  /// [CdnCidrSource] lookup key.
  String get id;

  /// Human-readable name, e.g. `'Cloudflare'`.
  String get displayName;

  /// Host used for the Aggressive-mode throughput probe (Stage 3), sent as
  /// the TLS SNI / `Host` header while the socket itself connects to the
  /// candidate IP.
  String get throughputProbeHost;

  /// Path requested on [throughputProbeHost] for the throughput probe, e.g.
  /// a ~200 KB download endpoint.
  String get throughputProbePath;

  /// Whether [config] is served by this provider and should be routed
  /// through the scanner (e.g. TLS + `sni`/`host` matching a known domain).
  bool matchesConfig(Config config);
}

/// Cloudflare: the default, always-registered provider.
class CloudflareProvider extends CdnProvider {
  const CloudflareProvider();

  static const List<String> _cloudflareDomainSuffixes = [
    'workers.dev',
    'pages.dev',
    'trycloudflare.com',
    'cloudflare.com',
    'cloudflare.net',
    'cloudflare-dns.com',
  ];

  static final RegExp _remarkMarkerPattern = RegExp(
    r'(^|[\s\[\(\-_•|/])(cf|cloudflare|cdn)([\s\]\)\-_•|/]|$)',
    caseSensitive: false,
  );

  @override
  String get id => 'cloudflare';

  @override
  String get displayName => 'Cloudflare';

  @override
  String get throughputProbeHost => 'speed.cloudflare.com';

  @override
  String get throughputProbePath => '/__down?bytes=200000';

  /// Matches only nodes with a Cloudflare indicator instead of hijacking
  /// unrelated non-Cloudflare VPS domains that happen to use TLS+WS/HTTPUpgrade:
  /// - VenderVPN managed cloud nodes (`config.isCloud`)
  /// - Connection/server IP inside Cloudflare's published IPv4 CIDR ranges
  /// - Address/SNI/Host under a known Cloudflare domain suffix
  /// - Explicit Cloudflare/CDN marker in the node remark (e.g. `CF`, `CDN`, `Cloudflare`)
  @override
  bool matchesConfig(Config config) {
    if (config.isCloud) return true;

    if (BundledCdnCidrSource.isCloudflareIp(config.address) ||
        BundledCdnCidrSource.isCloudflareIp(config.serverIp)) {
      return true;
    }

    if (_isCloudflareHost(config.address)) return true;

    for (final candidate in _extractConfigHostsAndAddresses(config)) {
      if (BundledCdnCidrSource.isCloudflareIp(candidate) ||
          _isCloudflareHost(candidate)) {
        return true;
      }
    }

    if (_remarkMarkerPattern.hasMatch(config.remark)) return true;

    return false;
  }

  static bool _isCloudflareHost(String? raw) {
    if (raw == null) return false;
    final host = raw.trim().toLowerCase();
    if (host.isEmpty) return false;
    for (final suffix in _cloudflareDomainSuffixes) {
      if (host == suffix || host.endsWith('.$suffix')) return true;
    }
    return false;
  }

  static List<String> _extractConfigHostsAndAddresses(Config config) {
    final results = <String>[];
    try {
      final decoded = jsonDecode(config.configjson);
      if (decoded is! Map) return results;
      final outbounds = decoded['outbounds'];
      if (outbounds is! List) return results;
      for (final outbound in outbounds) {
        if (outbound is! Map || outbound['tag'] != 'proxy') continue;
        final settings = outbound['settings'];
        if (settings is Map) {
          for (final key in const ['vnext', 'servers']) {
            final entries = settings[key];
            if (entries is List) {
              for (final entry in entries) {
                if (entry is Map && entry['address'] is String) {
                  results.add(entry['address'] as String);
                }
              }
            }
          }
        }
        final stream = outbound['streamSettings'];
        if (stream is Map) {
          final tls = stream['tlsSettings'];
          if (tls is Map && tls['serverName'] is String) {
            results.add(tls['serverName'] as String);
          }
          for (final key in const [
            'wsSettings',
            'httpupgradeSettings',
            'xhttpSettings',
          ]) {
            final transport = stream[key];
            if (transport is Map) {
              if (transport['host'] is String) {
                results.add(transport['host'] as String);
              }
              final headers = transport['headers'];
              if (headers is Map && headers['Host'] is String) {
                results.add(headers['Host'] as String);
              }
            }
          }
        }
      }
    } catch (_) {
      // Malformed configjson falls back to Config-level fields.
    }
    return results;
  }
}

/// Holds the set of known [CdnProvider]s. Starts with Cloudflare only;
/// call [register] to add Fastly, Gcore, etc. later without touching the
/// scanner's data/domain layers.
class CdnProviderRegistry {
  CdnProviderRegistry({List<CdnProvider>? initial})
    : _providers = [
        ...(initial ?? const [CloudflareProvider()]),
      ];

  final List<CdnProvider> _providers;

  List<CdnProvider> get all => List.unmodifiable(_providers);

  /// The currently active provider for new scans. Cloudflare until another
  /// provider is registered and selected.
  CdnProvider get active => _providers.first;

  CdnProvider? byId(String id) {
    for (final provider in _providers) {
      if (provider.id == id) return provider;
    }
    return null;
  }

  void register(CdnProvider provider) {
    if (byId(provider.id) != null) return;
    _providers.add(provider);
  }

  /// The provider that should handle [config], or null if none claims it.
  CdnProvider? resolveFor(Config config) {
    for (final provider in _providers) {
      if (provider.matchesConfig(config)) return provider;
    }
    return null;
  }
}
