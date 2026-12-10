import 'package:dartz/dartz.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cache_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_probe_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

/// Checks whether the tunnel is currently up, and tears it down. Kept as a
/// pair of function hooks (bound in DI to the connection module's own
/// `GetServiceState`/`Disconnect` use cases) so `cdn_scanner` stays
/// decoupled from the `connection` feature's domain types.
typedef IsTunnelConnected = Future<bool> Function();
typedef DisconnectTunnel = Future<void> Function();

class CdnScannerRepoImpl implements CdnScannerRepo {
  CdnScannerRepoImpl(
    this._probe,
    this._cache,
    this._registry,
    this._isTunnelConnected,
    this._disconnectTunnel,
  );

  final CdnProbeDatasrc _probe;
  final CdnCacheDatasrc _cache;
  final CdnProviderRegistry _registry;
  final IsTunnelConnected _isTunnelConnected;
  final DisconnectTunnel _disconnectTunnel;
  DisconnectTunnel? _disconnectHandler;

  @override
  void setDisconnectHandler(DisconnectTunnel? handler) {
    _disconnectHandler = handler;
  }

  @override
  ConnectionMode getConnectionMode() => _cache.getConnectionMode();

  @override
  Future<void> setConnectionMode(ConnectionMode mode) =>
      _cache.setConnectionMode(mode);

  @override
  ResultFuture<Config> resolveConfig(Config config, ConnectionMode mode) =>
      _guard(() async {
        final provider = _providerFor(config);
        if (provider == null) return config;

        final cached = _cache.cachedWinner(provider.id);
        if (cached != null) {
          if (await _probe.verifyIp(config, cached.ip)) {
            return _probe.withResolvedAddress(config, cached.ip);
          }
          await _cache.forgetGoodIp(provider.id, cached.ip);
        }
        return _scanAndRewrite(config, provider, mode);
      });

  @override
  ResultFuture<List<Config>> resolveLocation(
    List<Config> nodes,
    ConnectionMode mode,
  ) => _guard(() async {
    // One scan per provider: the clean-IP pool is shared by every node
    // behind that provider, so the first node that scans successfully
    // supplies the IP for all of its siblings.
    final byProvider = <CdnProvider, List<Config>>{};
    final otherNodes = <Config>[];
    for (final node in nodes) {
      final provider = _providerFor(node);
      if (provider == null) {
        otherNodes.add(node);
      } else {
        byProvider.putIfAbsent(provider, () => []).add(node);
      }
    }
    if (byProvider.isEmpty) return nodes;

    final rewritten = <Config>[];
    final unscanned = <Config>[];
    for (final entry in byProvider.entries) {
      final ip = await _bestIpForGroup(entry.key, entry.value, mode);
      if (ip == null) {
        unscanned.addAll(entry.value);
      } else {
        rewritten.addAll(
          entry.value.map((node) => _probe.withResolvedAddress(node, ip)),
        );
      }
    }

    // Scanned CDN nodes first, then CDN nodes whose scan failed, then the
    // non-CDN nodes, each keeping the caller's (ping-ranked) order.
    return [...rewritten, ...unscanned, ...otherNodes];
  });

  @override
  ResultFuture<Config> scanBestIp(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
  }) => _guard(() async {
    final provider = _providerFor(config);
    if (provider == null) return config;
    return _scanAndRewrite(config, provider, mode, onProgress: onProgress);
  });

  /// The provider that handles [config], or null when [config] isn't
  /// CDN-capable or no provider claims it.
  CdnProvider? _providerFor(Config config) =>
      _probe.isCdnCapable(config) ? _registry.resolveFor(config) : null;

  /// The best IP for the nodes of one provider: the cached winner if it
  /// still works for one of them, otherwise the first successful scan.
  /// Null when nothing worked.
  Future<String?> _bestIpForGroup(
    CdnProvider provider,
    List<Config> group,
    ConnectionMode mode,
  ) async {
    final cached = _cache.cachedWinner(provider.id);
    if (cached != null) {
      for (final node in group) {
        if (await _probe.verifyIp(node, cached.ip)) return cached.ip;
      }
      await _cache.forgetGoodIp(provider.id, cached.ip);
    }

    // A node can be down even if its CDN is fine, so scan with each node in
    // turn until one yields a winner.
    for (final node in group) {
      final winner = await _scan(node, provider, mode);
      if (winner != null) return winner.ip;
    }
    return null;
  }

  Future<Config> _scanAndRewrite(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
  }) async {
    final winner = await _scan(config, provider, mode, onProgress: onProgress);
    if (winner == null) return config;
    onProgress?.call(
      CdnScanProgress(
        stage: CdnScanStage.done,
        scanned: 1,
        total: 1,
        bestResult: winner,
      ),
    );
    return _probe.withResolvedAddress(config, winner.ip);
  }

  /// Runs one scan for [config] and remembers what it learned: the winner,
  /// the IPs that passed end to end (for the next scan to retest first) and
  /// which subnets worked or failed on this network.
  Future<CdnScanResult?> _scan(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
  }) async {
    // Probing while the tunnel is up would measure the tunnel's own route,
    // not the ISP-level path to each candidate IP. Prefer the presentation
    // disconnect hook when registered so ConnectionAdapter state stays in sync.
    if (await _isTunnelConnected()) {
      final handler = _disconnectHandler;
      if (handler != null) {
        await handler();
      } else {
        await _disconnectTunnel();
      }
    }

    final outcome = await _probe.scan(
      config,
      provider,
      mode,
      cachedWinnerIp: _cache.cachedWinner(provider.id)?.ip,
      knownGood: _cache.knownGoodIps(provider.id),
      blockedSubnets: _cache.blockedSubnets(provider.id),
      onProgress: onProgress,
    );
    if (outcome == null) return null;

    await _cache.recordSubnetOutcomes(
      provider.id,
      probedIps: outcome.probedIps,
      passedIps: outcome.stage1PassedIps,
    );
    final winner = outcome.winner;
    if (winner == null) return null;

    await _cache.cacheWinner(winner);
    await _cache.rememberGoodIps(
      provider.id,
      _probe.sniOf(config) ?? '',
      outcome.confirmedIps,
    );
    return winner;
  }

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() run) async {
    try {
      return Right(await run());
    } on Object catch (e) {
      return Left(ServerFailure(message: e.toString(), statusCode: 0));
    }
  }
}
