import 'package:dartz/dartz.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cache_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_network_fingerprint.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_probe_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_scanner_engine.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_report.dart';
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
    this._disconnectTunnel, {
    CdnNetworkFingerprint? networkFingerprint,
    BundledCdnCidrSource? cidrSource,
  }) : _networkFingerprint =
           networkFingerprint ?? const CdnNetworkFingerprint(),
       _cidrSource = cidrSource ?? const BundledCdnCidrSource();

  final CdnProbeDatasrc _probe;
  final CdnCacheDatasrc _cache;
  final CdnProviderRegistry _registry;
  final IsTunnelConnected _isTunnelConnected;
  final DisconnectTunnel _disconnectTunnel;
  final CdnNetworkFingerprint _networkFingerprint;
  final BundledCdnCidrSource _cidrSource;
  DisconnectTunnel? _disconnectHandler;

  /// Max sibling nodes to attempt a full provider scan on inside one location
  /// group so a blocked network never triggers 4+ sequential 120-IP storms.
  static const int _maxNodeScansPerProviderGroup = 2;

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
  bool isCdnCapable(Config config) => _probe.isCdnCapable(config);

  @override
  String getCustomCidrsRaw() => _cache.customCidrsRaw;

  @override
  Future<void> setCustomCidrsRaw(String raw) => _cache.setCustomCidrsRaw(raw);

  @override
  Future<String> currentNetworkScope() => _networkFingerprint.currentScope();

  @override
  Future<void> clearScannerMemory({String providerId = 'cloudflare'}) =>
      _cache.clearProviderMemory(providerId);

  @override
  Future<Config> applyCleanIp(Config config, CdnScanResult result) async {
    final scope = await _networkFingerprint.currentScope();
    await _cache.cacheWinner(result, networkScope: scope);
    final sni = _probe.sniOf(config) ?? '';
    await _cache.rememberGoodIps(
      result.providerId,
      sni,
      [result.ip],
      networkScope: scope,
    );
    return _probe.withResolvedAddress(config, result.ip);
  }

  @override
  ResultFuture<Config> resolveConfig(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) => _guard(() async {
    final provider = _providerFor(config);
    if (provider == null) return config;

    final scope = await _networkFingerprint.currentScope();
    final cached = _cache.cachedWinner(provider.id, networkScope: scope);
    if (cached != null) {
      if (await _probe.verifyIp(
        config,
        cached.ip,
        cancelToken: cancelToken,
      )) {
        return _probe.withResolvedAddress(config, cached.ip);
      }
      if (cancelToken?.isCancelled ?? false) return config;
      await _cache.forgetGoodIp(provider.id, cached.ip, networkScope: scope);
    }
    return _scanAndRewrite(
      config,
      provider,
      mode,
      networkScope: scope,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  });

  @override
  ResultFuture<List<Config>> resolveLocation(
    List<Config> nodes,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) => _guard(() async {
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

    final scope = await _networkFingerprint.currentScope();
    final rewritten = <Config>[];
    final unscanned = <Config>[];
    for (final entry in byProvider.entries) {
      if (cancelToken?.isCancelled ?? false) return nodes;
      final ip = await _bestIpForGroup(
        entry.key,
        entry.value,
        mode,
        networkScope: scope,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      if (ip == null) {
        unscanned.addAll(entry.value);
      } else {
        rewritten.addAll(
          entry.value.map((node) => _probe.withResolvedAddress(node, ip)),
        );
      }
    }

    // Scanned CDN nodes first, then CDN nodes whose scan failed, then the
    // non-CDN nodes, each keeping the caller's ordering.
    return [...rewritten, ...unscanned, ...otherNodes];
  });

  @override
  ResultFuture<Config> scanBestIp(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) => _guard(() async {
    final provider = _providerFor(config) ?? _fallbackProviderForManualScan(config);
    if (provider == null) return config;
    final scope = await _networkFingerprint.currentScope();
    return _scanAndRewrite(
      config,
      provider,
      mode,
      networkScope: scope,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  });

  @override
  ResultFuture<CdnScanReport> scanRankedIps(
    Config config,
    ConnectionMode mode, {
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) => _guard(() async {
    final scope = await _networkFingerprint.currentScope();
    final provider =
        _providerFor(config) ?? _fallbackProviderForManualScan(config);
    if (provider == null) {
      return CdnScanReport(
        providerId: _registry.active.id,
        networkScope: scope,
        results: const [],
        probedCount: 0,
        stage1PassedCount: 0,
      );
    }
    final outcome = await _scan(
      config,
      provider,
      mode,
      networkScope: scope,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    if (outcome == null) {
      return CdnScanReport(
        providerId: provider.id,
        networkScope: scope,
        results: const [],
        probedCount: 0,
        stage1PassedCount: 0,
      );
    }
    onProgress?.call(
      CdnScanProgress(
        stage: CdnScanStage.done,
        scanned: outcome.rankedResults.length,
        total: outcome.rankedResults.length,
        bestResult: outcome.winner,
      ),
    );
    return CdnScanReport(
      providerId: provider.id,
      networkScope: scope,
      results: outcome.rankedResults,
      probedCount: outcome.probedIps.length,
      stage1PassedCount: outcome.stage1PassedIps.length,
      cancelled: outcome.cancelled,
    );
  });

  /// The provider that handles [config], or null when [config] isn't
  /// CDN-capable or no provider claims it.
  CdnProvider? _providerFor(Config config) =>
      _probe.isCdnCapable(config) ? _registry.resolveFor(config) : null;

  /// When a user explicitly invokes the manual Clean IP Scanner on a local/sub
  /// TLS+WS/HTTPUpgrade/XHTTP node whose domain doesn't carry a CF marker,
  /// allow scanning against the active default provider (Cloudflare).
  CdnProvider? _fallbackProviderForManualScan(Config config) =>
      _probe.isCdnCapable(config) ? _registry.active : null;

  /// The best IP for the nodes of one provider: the cached winner if it
  /// still works for one of them, otherwise a bounded scan across the group.
  Future<String?> _bestIpForGroup(
    CdnProvider provider,
    List<Config> group,
    ConnectionMode mode, {
    required String networkScope,
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    final cached = _cache.cachedWinner(provider.id, networkScope: networkScope);
    if (cached != null) {
      for (final node in group) {
        if (cancelToken?.isCancelled ?? false) return null;
        if (await _probe.verifyIp(
          node,
          cached.ip,
          cancelToken: cancelToken,
        )) {
          return cached.ip;
        }
      }
      if (cancelToken?.isCancelled ?? false) return null;
      await _cache.forgetGoodIp(
        provider.id,
        cached.ip,
        networkScope: networkScope,
      );
    }

    // Cap retries across sibling nodes: if 0 IPs passed Stage 1 on the first
    // node, the ISP is blocking the provider's probe path so repeating the
    // full scan for siblings would just waste radio/time.
    var attempts = 0;
    for (final node in group) {
      if (cancelToken?.isCancelled ?? false) return null;
      if (attempts >= _maxNodeScansPerProviderGroup) break;
      attempts++;
      final outcome = await _scan(
        node,
        provider,
        mode,
        networkScope: networkScope,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      if (outcome == null || outcome.cancelled) return null;
      if (outcome.winner != null) {
        onProgress?.call(
          CdnScanProgress(
            stage: CdnScanStage.done,
            scanned: 1,
            total: 1,
            bestResult: outcome.winner,
          ),
        );
        return outcome.winner!.ip;
      }
      if (outcome.stage1PassedIps.isEmpty) {
        break;
      }
    }
    return null;
  }

  Future<Config> _scanAndRewrite(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    required String networkScope,
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    final outcome = await _scan(
      config,
      provider,
      mode,
      networkScope: networkScope,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    final winner = outcome?.winner;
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
  /// which subnets worked or failed on this network scope.
  Future<CdnScanOutcome?> _scan(
    Config config,
    CdnProvider provider,
    ConnectionMode mode, {
    required String networkScope,
    void Function(CdnScanProgress progress)? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;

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
    if (cancelToken?.isCancelled ?? false) return null;

    final parsedCustom = BundledCdnCidrSource.parseCustomInput(
      _cache.customCidrsRaw,
    );
    final extraCidrs = await _loadRemoteCidrsIfAvailable(provider.id);

    final outcome = await _probe.scan(
      config,
      provider,
      mode,
      cachedWinnerIp:
          _cache.cachedWinner(provider.id, networkScope: networkScope)?.ip,
      knownGood: _cache.knownGoodIps(provider.id, networkScope: networkScope),
      blockedSubnets: _cache.blockedSubnets(
        provider.id,
        networkScope: networkScope,
      ),
      customIps: parsedCustom.ips,
      customCidrs: parsedCustom.cidrs,
      extraProviderCidrs: extraCidrs,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    if (outcome == null || outcome.cancelled) return outcome;

    await _cache.recordSubnetOutcomes(
      provider.id,
      probedIps: outcome.probedIps,
      passedIps: outcome.stage1PassedIps,
      networkScope: networkScope,
    );
    final winner = outcome.winner;
    if (winner == null) return outcome;

    await _cache.cacheWinner(winner, networkScope: networkScope);
    await _cache.rememberGoodIps(
      provider.id,
      _probe.sniOf(config) ?? '',
      outcome.confirmedIps,
      networkScope: networkScope,
    );
    return outcome;
  }

  Future<List<String>> _loadRemoteCidrsIfAvailable(String providerId) async {
    if (providerId != 'cloudflare') return const [];
    final cached = _cache.cachedRemoteCidrs(providerId);
    if (cached != null) return cached;
    // Non-blocking background refresh so a slow/blocked cloudflare.com never
    // delays the current scan; next scan picks up the refreshed ranges.
    _cidrSource.fetchRemoteCloudflareCidrs().then((fresh) {
      if (fresh != null && fresh.isNotEmpty) {
        _cache.cacheRemoteCidrs(providerId, fresh);
      }
    });
    return const [];
  }

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() run) async {
    try {
      return Right(await run());
    } on Object catch (e) {
      return Left(ServerFailure(message: e.toString(), statusCode: 0));
    }
  }
}
