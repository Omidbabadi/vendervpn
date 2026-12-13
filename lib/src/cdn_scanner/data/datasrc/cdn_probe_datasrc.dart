import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_config_parser.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_scanner_engine.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';

/// Entry point of the scanner's data layer: answers "can this node use the
/// scanner", rewrites a node to an IP, verifies an IP and runs scans.
/// Parsing lives in [CdnConfigParser] and the scan pipeline in
/// [CdnScannerEngine]; caching and ordering policy live in the repo.
class CdnProbeDatasrc {
  CdnProbeDatasrc(
    this._parser,
    this._engine,
    this._v2ray, {
    CacheHelper? cacheHelper,
  }) : _cacheHelper = cacheHelper;

  final CdnConfigParser _parser;
  final CdnScannerEngine _engine;

  /// Dedicated [V2ray] instance used only for `getServerDelay()` probes.
  /// `getServerDelay` doesn't require a live tunnel, so this instance never
  /// connects; it exists solely because the plugin API is instance-based.
  final V2ray _v2ray;
  final CacheHelper? _cacheHelper;

  /// Limit for the quick liveness check of a remembered IP.
  static const Duration _verifyTimeout = Duration(milliseconds: 2500);

  CacheHelper? _resolveCacheHelper() {
    if (_cacheHelper != null) return _cacheHelper;
    return sl.isRegistered<CacheHelper>() ? sl<CacheHelper>() : null;
  }

  /// Applies the user's active routing/anti-censorship preferences (TLS
  /// Fragment + custom DoH DNS) to [rawJson] so Stage 2 and cached-winner
  /// liveness checks measure the exact path the real tunnel will use.
  String _applyUserPatches(String rawJson) {
    final cache = _resolveCacheHelper();
    if (cache == null) return rawJson;
    return V2rayConfigPatcher.patch(
      rawJson,
      directIran: cache.directIranEnabled,
      dnsPreset: cache.dnsPreset,
      tlsFragment: cache.tlsFragmentEnabled,
      tlsFragmentPreset: cache.tlsFragmentPreset,
      customFragmentPackets: cache.tlsFragmentPackets,
      customFragmentLength: cache.tlsFragmentLength,
      customFragmentInterval: cache.tlsFragmentInterval,
    );
  }

  /// Whether [config] can be routed through the Multi-CDN Clean IP Scanner.
  bool isCdnCapable(Config config) => _parser.parseTarget(config) != null;

  /// The SNI/Host domain [config] targets, or null if it isn't CDN-capable.
  String? sniOf(Config config) => _parser.parseTarget(config)?.sni;

  /// [config] with its connection address swapped to [ip].
  Config withResolvedAddress(Config config, String ip) =>
      _parser.withAddress(config, ip);

  /// Quick liveness check of a remembered [ip] for [config]: a full
  /// end-to-end `getServerDelay` through that IP. True when it still works.
  Future<bool> verifyIp(
    Config config,
    String ip, {
    CdnCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return false;
    return await _delayThrough(config, ip, _verifyTimeout) > 0;
  }

  /// Runs the scan for [config] against [provider] and returns what it
  /// learned, or null when [config] has no usable SNI/Host.
  Future<CdnScanOutcome?> scan(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required Set<String> blockedSubnets,
    List<String> customIps = const [],
    List<String> customCidrs = const [],
    List<String> extraProviderCidrs = const [],
    ProgressCallback? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    final target = _parser.parseTarget(config);
    if (target == null) {
      appLog('[CDNScanner] scan aborted: node has no SNI/Host');
      return null;
    }
    return _engine.run(
      provider: provider,
      target: target,
      tuning: ScanTuning.forMode(mode),
      delayCheck: (ip, timeout) => _delayThrough(config, ip, timeout),
      cachedWinnerIp: cachedWinnerIp,
      knownGood: knownGood,
      blockedSubnets: blockedSubnets,
      customIps: customIps,
      customCidrs: customCidrs,
      extraProviderCidrs: extraProviderCidrs,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  Future<int> _delayThrough(Config config, String ip, Duration timeout) {
    final rewritten = withResolvedAddress(config, ip).configjson;
    final patched = _applyUserPatches(rewritten);
    return _v2ray
        .getServerDelay(config: patched)
        .timeout(timeout, onTimeout: () => -1);
  }
}
