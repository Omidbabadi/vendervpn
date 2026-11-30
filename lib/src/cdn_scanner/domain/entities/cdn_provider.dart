import 'package:vendervpn/core/common/entities/config.dart';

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

  @override
  String get id => 'cloudflare';

  @override
  String get displayName => 'Cloudflare';

  @override
  String get throughputProbeHost => 'speed.cloudflare.com';

  @override
  String get throughputProbePath => '/__down?bytes=200000';

  /// Cloudflare fronts an enormous number of unrelated domains, so there is
  /// no reliable hostname signature; whether a config is CDN-capable at all
  /// is decided by `CdnProbeDatasrc.isCdnCapable`. Once a config is
  /// CDN-capable, Cloudflare is the only registered provider, so it always
  /// matches.
  @override
  bool matchesConfig(Config config) => true;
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
