import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_config_parser.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_scanner_engine.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';

/// Entry point of the scanner's data layer: answers "can this node use the
/// scanner", rewrites a node to an IP, verifies an IP and runs scans.
/// Parsing lives in [CdnConfigParser] and the scan pipeline in
/// [CdnScannerEngine]; caching and ordering policy live in the repo.
class CdnProbeDatasrc {
  CdnProbeDatasrc(this._parser, this._engine, this._v2ray);
  final CdnConfigParser _parser;
  final CdnScannerEngine _engine;

  /// Dedicated [V2ray] instance used only for `getServerDelay()` probes.
  /// `getServerDelay` doesn't require a live tunnel, so this instance never
  /// connects; it exists solely because the plugin API is instance-based.
  final V2ray _v2ray;

  /// Limit for the quick liveness check of a remembered IP.
  static const Duration _verifyTimeout = Duration(milliseconds: 2500);

  /// Whether [config] can be routed through the Multi-CDN Clean IP Scanner.
  bool isCdnCapable(Config config) => _parser.parseTarget(config) != null;

  /// The SNI/Host domain [config] targets, or null if it isn't CDN-capable.
  String? sniOf(Config config) => _parser.parseTarget(config)?.sni;

  /// [config] with its connection address swapped to [ip].
  Config withResolvedAddress(Config config, String ip) =>
      _parser.withAddress(config, ip);

  /// Quick liveness check of a remembered [ip] for [config]: a full
  /// end-to-end `getServerDelay` through that IP. True when it still works.
  Future<bool> verifyIp(Config config, String ip) async =>
      await _delayThrough(config, ip, _verifyTimeout) > 0;

  /// Runs the scan for [config] against [provider] and returns what it
  /// learned, or null when [config] has no usable SNI/Host.
  Future<CdnScanOutcome?> scan(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required Set<String> blockedSubnets,
    ProgressCallback? onProgress,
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
      onProgress: onProgress,
    );
  }

  Future<int> _delayThrough(Config config, String ip, Duration timeout) =>
      _v2ray
          .getServerDelay(config: withResolvedAddress(config, ip).configjson)
          .timeout(timeout, onTimeout: () => -1);
}
