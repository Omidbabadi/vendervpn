import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';

/// Multi-CDN Clean IP Scanner: finds a clean IP for a CDN-capable [Config]
/// and rewrites its connection address to it.
abstract class CdnScannerRepo {
  /// Returns [config] unchanged if it isn't CDN-capable. Otherwise returns
  /// it rewritten to a clean IP: the cached winner if still within its TTL,
  /// else a fresh scan's winner (and caches that winner for next time).
  ResultFuture<Config> resolveConfig(Config config, ConnectionMode mode);

  /// Location-level resolve. [nodes] are the cloud nodes of one location.
  /// CDN-capable nodes get the best clean IP (one scan per provider, cached
  /// winner reused only if it still passes a quick liveness probe) and come
  /// first in the returned list; the remaining nodes follow as fallbacks.
  /// [isPreferred] ordering within each group is preserved from [nodes].
  /// Returns [nodes] unchanged when none is CDN-capable.
  ResultFuture<List<Config>> resolveLocation(
    List<Config> nodes,
    ConnectionMode mode,
  );

  /// Forces a fresh scan (ignoring any cached winner) and returns the best
  /// IP found for [config]'s provider. [onProgress], when given, is called
  /// as each stage advances.
  ResultFuture<Config> scanBestIp(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
  });

  /// The user's saved [ConnectionMode] (defaults to [ConnectionMode.normal]).
  ConnectionMode getConnectionMode();

  Future<void> setConnectionMode(ConnectionMode mode);

  /// Optional presentation-layer hook invoked before a scan tears down an
  /// active tunnel so UI/adapter state stays synchronized.
  void setDisconnectHandler(Future<void> Function()? handler);
}
