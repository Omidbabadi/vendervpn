import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_report.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';

/// Multi-CDN Clean IP Scanner: finds a clean IP for a CDN-capable [Config]
/// and rewrites its connection address to it.
abstract class CdnScannerRepo {
  /// Returns [config] unchanged if it isn't CDN-capable. Otherwise returns
  /// it rewritten to a clean IP: the cached winner if still within its TTL,
  /// else a fresh scan's winner (and caches that winner for next time).
  ResultFuture<Config> resolveConfig(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  });

  /// Location-level resolve. [nodes] are the cloud nodes of one location.
  /// CDN-capable nodes get the best clean IP (one scan per provider, cached
  /// winner reused only if it still passes a quick liveness probe) and come
  /// first in the returned list; the remaining nodes follow as fallbacks.
  /// [isPreferred] ordering within each group is preserved from [nodes].
  /// Returns [nodes] unchanged when none is CDN-capable.
  ResultFuture<List<Config>> resolveLocation(
    List<Config> nodes,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  });

  /// Forces a fresh scan (ignoring any cached winner) and returns the best
  /// IP found for [config]'s provider. [onProgress], when given, is called
  /// as each stage advances.
  ResultFuture<Config> scanBestIp(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  });

  /// Forces a fresh scan for [config] (works for both Cloud and Local/Sub
  /// CDN-capable configs) and returns all end-to-end verified clean IPs ranked
  /// best-first for the interactive Clean IP Scanner UI.
  ResultFuture<CdnScanReport> scanRankedIps(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  });

  /// Pins a user-chosen clean IP as the active cached winner for the current
  /// network scope and rewrites [config] to use that IP.
  Future<Config> applyCleanIp(Config config, CdnScanResult result);

  /// Clears cached winner, known-good IPs, and blocked subnet history.
  Future<void> clearScannerMemory({String providerId = 'cloudflare'});

  /// User-supplied custom CIDRs and clean IPs (raw text).
  String getCustomCidrsRaw();
  Future<void> setCustomCidrsRaw(String raw);

  /// Current detected network scope (`wifi`, `cell`, or `default`).
  Future<String> currentNetworkScope();

  /// Whether [config] is eligible for CDN Clean IP scanning.
  bool isCdnCapable(Config config);

  /// The user's saved [ConnectionMode] (defaults to [ConnectionMode.normal]).
  ConnectionMode getConnectionMode();

  Future<void> setConnectionMode(ConnectionMode mode);

  /// Optional presentation-layer hook invoked before a scan tears down an
  /// active tunnel so UI/adapter state stays synchronized.
  void setDisconnectHandler(Future<void> Function()? handler);
}
