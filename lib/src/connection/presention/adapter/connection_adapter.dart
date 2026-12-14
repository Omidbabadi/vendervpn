import 'dart:async';
import 'dart:io';

import 'package:dartz/dartz.dart' show Left;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/vpn_service_state.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/common/singelton/core.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_probe_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';
import 'package:vendervpn/src/cdn_scanner/domain/usecases/get_connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/usecases/resolve_cdn_location.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/cdn_scan_progress_provider.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/connection/domain/usecase/connect.dart';
import 'package:vendervpn/src/connection/domain/usecase/disconnect.dart';
import 'package:vendervpn/src/connection/domain/usecase/get_service_state.dart';
import 'package:vendervpn/src/connection/domain/usecase/initialize_v2ay.dart';
import 'package:vendervpn/src/connection/domain/usecase/ping_nodes.dart';
import 'package:vendervpn/src/connection/domain/usecase/request_permission.dart';
import 'package:vendervpn/src/connection/domain/usecase/watch_vpn_status.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_error.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategies.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategy.dart';
import 'package:vendervpn/src/ip/presention/adapter/ip_provider.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';
import 'package:vendervpn/src/per_app_proxy/presention/app/adpter/per_app_proxy_adapter.dart';

export 'connection_error.dart';

part 'connection_adapter.g.dart';
part 'connection_state.dart';

/// Runs the tunnel lifecycle and holds the connection state. Everything
/// that depends on the node type (quota, ads, metering) is in the
/// [ConnectStrategy] picked for the node, so this class never checks it.
@Riverpod(keepAlive: true)
class ConnectionAdapter extends _$ConnectionAdapter
    with WidgetsBindingObserver
    implements ConnectionHost {
  @override
  ConnectionState build() {
    _connect = sl<Connect>();
    _disconnect = sl<Disconnect>();
    final watchStatus = sl<WatchVpnStatus>();
    _cacheHelper = sl<CacheHelper>();
    _requestPermission = sl<RequestPermission>();
    _initializeV2ay = sl<InitializeV2ay>();
    _getServiceState = sl<GetServiceState>();
    _resolveCdnLocation = sl<ResolveCdnLocation>();
    _getConnectionMode = sl<GetConnectionMode>();
    _strategies = ref.read(connectStrategiesProvider);
    _initializeV2ay.call();

    // The stream is synchronous, so the listeners below see every update
    // in the order the engine sent it.
    _status = ValueNotifier<VpnStatus>(watchStatus.current);
    final statusSub = watchStatus().listen((s) => _status.value = s);

    WidgetsBinding.instance.addObserver(this);
    status.addListener(_onServiceStatus);
    final cdnRepo =
        sl.isRegistered<CdnScannerRepo>() ? sl<CdnScannerRepo>() : null;
    cdnRepo?.setDisconnectHandler(_disconnectForCdnScan);
    ref.onDispose(() {
      _activeCdnCancelToken?.cancel();
      _activeCdnCancelToken = null;
      cdnRepo?.setDisconnectHandler(null);
      WidgetsBinding.instance.removeObserver(this);
      status.removeListener(_onServiceStatus);
      statusSub.cancel();
      _status.dispose();
    });

    return const ConnectionStateInitial();
  }

  late Connect _connect;
  late Disconnect _disconnect;
  late CacheHelper _cacheHelper;
  late RequestPermission _requestPermission;
  late InitializeV2ay _initializeV2ay;
  late GetServiceState _getServiceState;
  late ConnectStrategies _strategies;
  late ResolveCdnLocation _resolveCdnLocation;
  late GetConnectionMode _getConnectionMode;
  late ValueNotifier<VpnStatus> _status;

  /// The node-type steps of the current session, if there is one.
  ConnectStrategy? _active;

  /// The current attempt; null once it's stopped or settled.
  ConnectAttempt? _attempt;
  CdnCancelToken? _activeCdnCancelToken;
  bool _isWaitingForAd = false;
  bool _isSettlingStop = false;

  /// Monotonically incremented each time an attempt starts the native tunnel,
  /// so a cancelled attempt only stops the native service if no newer attempt
  /// has already taken ownership of the tunnel.
  int _tunnelOwnerId = 0;

  /// Live session status for the UI and the usage meter.
  @override
  ValueListenable<VpnStatus> get status => _status;

  bool _isLive(ConnectAttempt attempt) =>
      ref.mounted && identical(attempt, _attempt);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final leaving =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (leaving) _active?.onAppLeaving();
    // The tunnel may have stopped while we were in the background.
    if (state == AppLifecycleState.resumed) unawaited(_syncOnResume());

    final attempt = _attempt;
    if (!_isWaitingForAd || attempt == null) return;

    // Leaving the app while the tunnel is up and the ad step is pending
    // abandons the connection, unless a full-screen ad is what's showing.
    final userClosedApp = state == AppLifecycleState.detached;
    final userSwitchedAppBeforeAd =
        !attempt.adShowingFullScreen &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden);

    if (userClosedApp || userSwitchedAppBeforeAd) {
      appLog('Connection aborted: user left the app during the ad step');
      attempt.abortedByUser = true;
      attempt.adShowingFullScreen = false;
      _isWaitingForAd = false;
      unawaited(stopConnection());
    }
  }

  /// The app restarted with the tunnel still up.
  void restoreConnectedState(Config config) {
    final proxyOnly = Platform.isIOS || ref.read(perAppProxyProvider).proxyOnly;
    final routing =
        proxyOnly
            ? const PerAppProxyVpnRouting(excludeSelf: false)
            : ref.read(perAppProxyProvider.notifier).resolveRoutingForVpn();
    Cache.instance.setVpnDisconnected(false);
    Cache.instance.setAppTrafficTunneled(!proxyOnly && !routing.excludeSelf);

    final strategy = _strategies.forConfig(config);
    _active = strategy;
    state = ConnectionStateConnected(status, config);
    // Resolve the exit IP so the status card shows the node's real location
    // instead of a stale guess.
    unawaited(ref.read(ipSessionProvider.notifier).lookupAfterTun(config));
    strategy.onConnected(this, restored: true);
  }

  // ─── Real service state ───
  //
  // The saved 'CONNECTED' flag only says the app last saw the tunnel up. The
  // tunnel can stop without the app (traffic limit, notification button, the
  // OS, another VPN), and its stop update is lost if nothing is listening.
  // So on start and resume we ask the plugin, and settle a session that
  // ended while we weren't looking.

  /// Whether the plugin's service really runs. Null = can't tell.
  Future<VpnServiceState?> serviceState() => _getServiceState.call();

  Future<void> _syncOnResume() async {
    if (state is! ConnectionStateConnected || _isWaitingForAd) return;
    final service = await serviceState();
    if (service == null || service.isRunning || !ref.mounted) return;
    if (state is! ConnectionStateConnected) return;
    await settleStoppedSession(service);
  }

  /// A stop update arrived while connected and the app didn't ask for it.
  /// Traffic-limit stops of a metered session are the strategy's to handle.
  void _onServiceStatus() {
    if (state is! ConnectionStateConnected) return;
    // Our own disconnect sets this before it resets the status.
    if (Cache.instance.isVpnDisconnected) return;
    final current = status.value;
    if (current.state != VpnConnectionState.disconnected) return;
    if (current.isTrafficLimitReached && (_active?.isTrackingUsage ?? false)) {
      return;
    }
    unawaited(
      settleStoppedSession(
        VpnServiceState(
          isRunning: false,
          isTrafficLimitReached: current.isTrafficLimitReached,
          upload: current.upload,
          download: current.download,
        ),
      ),
    );
  }

  /// The tunnel already stopped on its own: count the cloud usage of that
  /// session, save the disconnected state and update the UI. Doesn't call the
  /// plugin's stop, since there is nothing left to stop.
  Future<void> settleStoppedSession(VpnServiceState service) async {
    if (_isSettlingStop) return;
    _isSettlingStop = true;
    try {
      // Always the cloud meter: a session left over from a killed app is
      // only known by its saved marker, not by an active strategy.
      final cloud = _strategies.cloud;
      final ended = cloud.endSession();
      _active?.onStopping();
      _active = null;
      _attempt = null;
      _isWaitingForAd = false;
      Cache.instance.setVpnDisconnected(true);
      _status.value = const VpnStatus();
      state = const ConnectionStateDisconnected();
      await _cacheHelper.cacheVpnState('DISCONNECTED');
      if (!ref.mounted) return;
      unawaited(ref.read(ipSessionProvider.notifier).onTunDisconnected());

      final exhausted = await cloud.settleEndedSession(ended, service);
      if (exhausted && ref.mounted) showQuotaExceeded();
    } finally {
      _isSettlingStop = false;
    }
  }

  Future<bool> requestPermission() async {
    final vpnPermission = await _requestPermission.call();
    return vpnPermission.fold((_) => false, (_) => true);
  }

  /// Builds the ordered list of cloud nodes to try when connecting (best first).
  ///
  /// - When a Cloud Nodes location is selected, resolves all nodes in that
  ///   country group (CDN-capable nodes scanned first, direct nodes ping-ranked).
  /// - When no country location is pinned, but the currently selected config is
  ///   a CDN-capable cloud node (e.g. startup auto-select / Fastest Server /
  ///   fallback pool), resolves that single CDN cloud node so the CDN scanner
  ///   still runs and reports live progress.
  /// - Local / custom nodes always return an empty list and connect as-is.
  Future<List<Config>> _buildLocationAttempts(
    CdnCancelToken cancelToken,
  ) async {
    final current = ref.read(currentConfigProvider);
    if (current == null || !current.isCloud) return const [];

    final cdnProbe =
        sl.isRegistered<CdnProbeDatasrc>() ? sl<CdnProbeDatasrc>() : null;
    final code = ref.read(selectedCloudLocationProvider);

    final List<Config> group;
    if (code != null) {
      if (CloudLocationGroup.keyFor(current) != code) {
        appLog(
          '[Connect] location flow skipped: current node is not in '
          'the selected location ($code)',
        );
        return const [];
      }
      group =
          ref
              .read(currentConfigsListProvider)
              .where((c) => c.isCloud && CloudLocationGroup.keyFor(c) == code)
              .toList();
    } else if (cdnProbe != null && cdnProbe.isCdnCapable(current)) {
      group = <Config>[current];
    } else {
      return const [];
    }
    if (group.isEmpty) return const [];

    final cdnNodes = <Config>[];
    final directNodes = <Config>[];
    for (final node in group) {
      if (cdnProbe != null && cdnProbe.isCdnCapable(node)) {
        cdnNodes.add(node);
      } else {
        directNodes.add(node);
      }
    }

    // Ping only direct (non-CDN) nodes up-front; CDN nodes get verified/scanned
    // on clean edge IPs directly instead of burning 2.5s on blocked raw IPs.
    final orderedDirect = <Config>[];
    if (directNodes.isNotEmpty) {
      final listNotifier = ref.read(currentConfigsListProvider.notifier);
      final ping = sl<PingNodes>();
      final results = await Future.wait(
        directNodes.map((node) async {
          final delay = await ping
              .single(node)
              .timeout(const Duration(milliseconds: 2500), onTimeout: () => -1);
          if (ref.mounted) listNotifier.updateConfigPing(node.id, delay);
          return (node: node.copyWith(ping: delay), delay: delay);
        }),
      );
      if (!ref.mounted || cancelToken.isCancelled) return const [];
      final reachable =
          results.where((r) => r.delay > 0).toList()
            ..sort((a, b) => a.delay.compareTo(b.delay));
      final unreachable = results.where((r) => r.delay <= 0).toList();
      orderedDirect.addAll([
        ...reachable.map((r) => r.node),
        ...unreachable.map((r) => r.node),
      ]);
    }

    if (cdnNodes.isEmpty) return orderedDirect;

    final ordered = [...cdnNodes, ...orderedDirect];
    final progressNotifier = ref.read(cdnScanProgressProvider.notifier);
    if (ref.mounted && !cancelToken.isCancelled) {
      progressNotifier.update(
        const CdnScanProgress(
          stage: CdnScanStage.sampling,
          scanned: 0,
          total: 1,
        ),
      );
    }
    try {
      final resolved = await _resolveCdnLocation.call(
        ResolveCdnLocationParams(
          nodes: ordered,
          mode: _getConnectionMode.call(),
          cancelToken: cancelToken,
          onProgress: (progress) {
            if (ref.mounted && !cancelToken.isCancelled) {
              progressNotifier.update(progress);
            }
          },
        ),
      );
      if (!ref.mounted || cancelToken.isCancelled) return const [];
      final List<Config> result = resolved.fold((_) => ordered, (list) => list);
      return result;
    } finally {
      if (ref.mounted) progressNotifier.clear();
    }
  }

  /// Connects to the selected node.
  ///
  /// [watchRewardedAd]: today's free cloud data is used up and the user
  /// chose to watch a rewarded ad for the server's per-ad bonus.
  Future<void> startConnection({bool watchRewardedAd = false}) async {
    // Claim the attempt slot IMMEDIATELY so any concurrent startConnection()
    // or stopConnection() during location ping / CDN scan / quota check
    // cleanly cancels the earlier call (including any in-flight CDN sockets).
    _activeCdnCancelToken?.cancel();
    final cancelToken = CdnCancelToken();
    _activeCdnCancelToken = cancelToken;
    final attempt = ConnectAttempt(_isLive);
    _attempt = attempt;
    _isWaitingForAd = false;

    // Show the connecting screen right away: the location ping/CDN scan and
    // the quota check below can take several seconds.
    state = const ConnectionStateConnecting();

    // The location's nodes, best first: CDN-capable nodes (scanned clean IP)
    // lead, the rest follow as fallbacks. Empty = just connect the current
    // config (local node, or no location chosen).
    final attempts = await _buildLocationAttempts(cancelToken);
    if (identical(_activeCdnCancelToken, cancelToken)) {
      _activeCdnCancelToken = null;
    }
    if (!attempt.isLive) return;
    if (attempts.isNotEmpty) {
      await ref
          .read(currentConfigProvider.notifier)
          .setCurrentConfig(attempts.first);
      if (!attempt.isLive) return;
    }
    final config = ref.read(currentConfigProvider);
    if (config == null) {
      appLog('Error: Config Not Found');
      if (attempt.isLive) state = const ConnectionStateDisconnected();
      return;
    }
    final strategy = _strategies.forConfig(config);

    final gate = await strategy.beforeConnect(watchRewardedAd: watchRewardedAd);
    if (!attempt.isLive) return;
    switch (gate) {
      case ConnectGate.quotaExceeded:
        state = const ConnectionStateDisconnected();
        showQuotaExceeded();
        return;
      case ConnectGate.quotaUnavailable:
        state = const ConnectionStateError(
          ConnectionErrorCode.quotaUnavailable,
        );
        return;
      case ConnectGate.allowed:
        break;
    }

    _active = strategy;
    state = const ConnectionStateConnecting();
    appLog('[Connect] connecting: ${config.remark} (${config.source.name})');

    await _initializeV2ay.call();
    appLog('[Connect] plugin initialized');
    if (!attempt.isLive) return;
    final proxyOnly = Platform.isIOS || ref.read(perAppProxyProvider).proxyOnly;
    if (!proxyOnly) {
      appLog('[Connect] requesting VPN permission');
      final permitted = await requestPermission();
      appLog('[Connect] VPN permission result: $permitted');
      if (!permitted || !attempt.isLive) {
        appLog('Error: VPN Permission Denied');
        if (attempt.isLive) state = const ConnectionStateDisconnected();
        return;
      }
    }

    if (ref.read(ipSessionProvider).beforeTun == null) {
      appLog('[Connect] looking up real IP before tunnel');
      // Display-only data: never let a slow or blocked lookup hold up the
      // tunnel. It keeps running and fills in the IP if it finishes later.
      await ref
          .read(ipSessionProvider.notifier)
          .lookupBeforeTun()
          .timeout(const Duration(seconds: 3), onTimeout: () {});
      appLog('[Connect] real IP lookup done (or skipped after 3s)');
      if (!attempt.isLive) return;
    }

    _isWaitingForAd = true;
    appLog('[Connect] resolving per-app proxy routing');
    final routing =
        proxyOnly
            ? const PerAppProxyVpnRouting(excludeSelf: false)
            : ref.read(perAppProxyProvider.notifier).resolveRoutingForVpn();
    appLog(
      '[Connect] routing resolved: blocked=${routing.blockedApps.length} '
      'allowed=${routing.allowedApplications.length} '
      'excludeSelf=${routing.excludeSelf}',
    );
    if (!attempt.isLive) return;

    // Try the location's nodes in order; a failed connect (the plugin's
    // pre-flight delay check or start error) moves on to the next node.
    // A location-less connect has exactly one candidate: the current config.
    final candidates = attempts.isNotEmpty ? attempts : [config];
    Config connected = candidates.first;
    Result<void>? lastResult;
    final initialTrafficLimit = strategy.trafficLimit(
      watchRewardedAd: watchRewardedAd,
    );
    var myTunnelId = 0;
    for (final candidate in candidates) {
      myTunnelId = ++_tunnelOwnerId;
      appLog('[Connect] starting core for ${candidate.remark}');
      final result = await _connect.call(
        ConnectionsParams(
          blockedApps: routing.blockedApps,
          allowedApplications: routing.allowedApplications,
          excludeSelf: routing.excludeSelf,
          bypassSubnets: const [],
          config: candidate.configjson,
          proxyOnly: proxyOnly,
          remark: candidate.remark,
          trafficLimitBytes: initialTrafficLimit,
        ),
      );
      appLog(
        '[Connect] core start returned for ${candidate.remark}: '
        '${result.isRight() ? 'ok' : 'failed'}',
      );
      if (!attempt.isLive) {
        appLog(
          '[Connect] attempt no longer live after core start '
          '(mounted=${ref.mounted}, replaced=${!identical(attempt, _attempt)}); abandoning',
        );
        if (result.isRight() && _tunnelOwnerId == myTunnelId) {
          await _stopQuietly();
        }
        return;
      }
      if (attempt.abortedByUser) {
        appLog('[Connect] aborted by user after core start');
        await stopConnection();
        return;
      }
      lastResult = result;
      if (result.isRight()) {
        // Confirm the native service is really running — even for a single or
        // last candidate — so broken local configs never transition to Connected.
        final isUp = await _serviceIsUp();
        if (!attempt.isLive) {
          if (_tunnelOwnerId == myTunnelId) await _stopQuietly();
          return;
        }
        if (isUp) {
          connected = candidate;
          // Only permit AdMob/UMP once a real VPN TUN is confirmed running AND
          // VenderVPN itself is routed inside the tunnel (never in Proxy-Only
          // or Per-App allowlist `excludeSelf` modes).
          Cache.instance.setAppTrafficTunneled(
            !proxyOnly && !routing.excludeSelf,
          );
          break;
        }
        appLog('Service not running for ${candidate.remark}, trying next node');
        await _stopQuietly();
        lastResult = const Left(
          ConnectionFailure(message: 'VPN service failed to start'),
        );
        continue;
      }
      appLog('Connect failed for ${candidate.remark}, trying next node');
    }

    // The node that actually connected becomes the current config, so the UI
    // and the session metadata match what is running.
    if (connected.id != config.id && ref.mounted) {
      await ref
          .read(currentConfigProvider.notifier)
          .setCurrentConfig(connected);
      if (!attempt.isLive) {
        if ((lastResult?.isRight() ?? false) && _tunnelOwnerId == myTunnelId) {
          await _stopQuietly();
        }
        return;
      }
    }

    await lastResult!.fold(
      (failure) async {
        _isWaitingForAd = false;
        _recordCdnFailureIfApplicable(connected);
        state = ConnectionStateError(
          ConnectionErrorCode.connectFailed,
          detail: failure.message,
        );
      },
      (_) => _finishConnect(
        attempt,
        strategy,
        connected,
        watchRewardedAd,
        routing: routing,
        proxyOnly: proxyOnly,
        appliedTrafficLimit: initialTrafficLimit,
        tunnelOwnerId: myTunnelId,
      ),
    );
  }

  /// Polls the plugin until its service reports running, for up to ~4 s.
  /// Null (can't tell) counts as up, so a plugin without service-state
  /// support never rejects a node.
  Future<bool> _serviceIsUp() async {
    for (var i = 0; i < 8; i++) {
      final service = await serviceState();
      if (service == null || service.isRunning) return true;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// Stops the core between fallback attempts without touching UI state.
  Future<void> _stopQuietly() async {
    try {
      await _disconnect.call();
    } catch (e) {
      appLog('Quiet stop failed: $e');
    }
  }

  /// Called by [CdnScannerRepoImpl] before scanning when a tunnel is active,
  /// keeping [ConnectionAdapter] state synchronized with the native service.
  Future<void> _disconnectForCdnScan() async {
    if (_attempt != null && state is ConnectionStateConnecting) {
      final strategy = _active;
      _active = null;
      strategy?.onStopping();
      await _disconnect.call();
      await _cacheHelper.cacheVpnState('DISCONNECTED');
      if (ref.mounted) {
        unawaited(ref.read(ipSessionProvider.notifier).onTunDisconnected());
      }
      strategy?.onStopped();
      return;
    }
    await stopConnection();
  }

  void _recordCdnFailureIfApplicable(Config config) {
    if (!ref.mounted || !config.isCloud) return;
    if (!sl.isRegistered<CdnProbeDatasrc>()) return;
    if (!sl<CdnProbeDatasrc>().isCdnCapable(config)) return;
    if (ref.read(connectionModeProvider) != ConnectionMode.normal) return;
    final locationCode = CloudLocationGroup.keyFor(config);
    ref.read(cdnFailureTrackerProvider.notifier).recordFailure(locationCode);
  }

  void _resetCdnFailuresIfApplicable(Config config) {
    if (!ref.mounted || !config.isCloud) return;
    ref.read(cdnFailureTrackerProvider.notifier).reset();
  }

  /// The tunnel is up: run the strategy's ad step, then go connected.
  Future<void> _finishConnect(
    ConnectAttempt attempt,
    ConnectStrategy strategy,
    Config config,
    bool watchRewardedAd, {
    required PerAppProxyVpnRouting routing,
    required bool proxyOnly,
    required int appliedTrafficLimit,
    required int tunnelOwnerId,
  }) async {
    appLog('[Connect] finishing connect for ${config.remark}');
    unawaited(ref.read(ipSessionProvider.notifier).lookupAfterTun(config));

    // Ads are only requested here, after the tunnel is up.
    final adStep = await strategy.afterTunnelUp(
      attempt,
      watchRewardedAd: watchRewardedAd,
    );
    appLog('[Connect] ad step passed=${adStep.passed}');
    if (!attempt.isLive) {
      appLog('[Connect] attempt no longer live after ad step; abandoning');
      if (_tunnelOwnerId == tunnelOwnerId) await _stopQuietly();
      return;
    }
    _isWaitingForAd = false;
    attempt.adShowingFullScreen = false;

    if (attempt.abortedByUser || !adStep.passed) {
      await stopConnection();
      if (watchRewardedAd && !attempt.abortedByUser && ref.mounted) {
        state = ConnectionStateError(
          adStep.error ?? ConnectionErrorCode.adNotCompleted,
        );
      }
      return;
    }

    // After a rewarded ad SSV bonus is credited, restart V2Ray with the real
    // server-confirmed `remainingBytes` traffic limit (replacing the temporary
    // ad-loading allowance).
    if (watchRewardedAd) {
      final updatedTrafficLimit = strategy.trafficLimit(watchRewardedAd: false);
      if (updatedTrafficLimit > 0 &&
          updatedTrafficLimit != appliedTrafficLimit) {
        appLog(
          '[Connect] restarting core with updated post-SSV traffic limit: '
          '$updatedTrafficLimit bytes',
        );
        await _stopQuietly();
        if (!attempt.isLive) return;
        final restartOwnerId = ++_tunnelOwnerId;
        final restartResult = await _connect.call(
          ConnectionsParams(
            blockedApps: routing.blockedApps,
            allowedApplications: routing.allowedApplications,
            excludeSelf: routing.excludeSelf,
            bypassSubnets: const [],
            config: config.configjson,
            proxyOnly: proxyOnly,
            remark: config.remark,
            trafficLimitBytes: updatedTrafficLimit,
          ),
        );
        if (!attempt.isLive) {
          if (restartResult.isRight() && _tunnelOwnerId == restartOwnerId) {
            await _stopQuietly();
          }
          return;
        }
        final isUp = restartResult.isRight() && await _serviceIsUp();
        if (!attempt.isLive) {
          if (restartResult.isRight() && _tunnelOwnerId == restartOwnerId) {
            await _stopQuietly();
          }
          return;
        }
        if (!isUp) {
          await _stopQuietly();
          state = const ConnectionStateError(ConnectionErrorCode.connectFailed);
          return;
        }
        Cache.instance.setAppTrafficTunneled(
          !proxyOnly && !routing.excludeSelf,
        );
        tunnelOwnerId = restartOwnerId;
      }
    }

    // The tunnel can stop during the ad step, and its stop update is
    // ignored while connecting, so ask before showing "connected".
    if (strategy.checksTunnelAfterAdStep) {
      final service = await serviceState();
      if (!attempt.isLive) {
        if (_tunnelOwnerId == tunnelOwnerId) await _stopQuietly();
        return;
      }
      if (service != null && !service.isRunning) {
        await strategy.onTunnelStoppedDuringAdStep(service.totalTraffic);
        await settleStoppedSession(service);
        return;
      }
    }

    _resetCdnFailuresIfApplicable(config);
    state = ConnectionStateConnected(status, config);
    appLog('[Connect] state -> connected: ${config.remark}');
    await _cacheHelper.cacheVpnState('CONNECTED');
    if (!attempt.isLive) {
      if (_tunnelOwnerId == tunnelOwnerId) await _stopQuietly();
      return;
    }
    strategy.onConnected(this);
  }

  /// The user tapped disconnect. The strategy may show an ad first.
  Future<void> disconnectByUser() async {
    final strategy = _active;
    if (strategy != null) {
      final proceed = await strategy.beforeUserDisconnect(
        connected: state is ConnectionStateConnected,
      );
      if (!proceed || !ref.mounted) return;
    }
    await stopConnection();
  }

  @override
  Future<void> stopConnection() async {
    _activeCdnCancelToken?.cancel();
    _activeCdnCancelToken = null;
    if (ref.mounted) ref.read(cdnScanProgressProvider.notifier).clear();
    final strategy = _active;
    _active = null;
    strategy?.onStopping();
    _attempt = null;
    _isWaitingForAd = false;
    await _disconnect.call();
    state = const ConnectionStateDisconnected();
    await _cacheHelper.cacheVpnState('DISCONNECTED');
    if (!ref.mounted) return;
    unawaited(ref.read(ipSessionProvider.notifier).onTunDisconnected());
    strategy?.onStopped();
  }

  @override
  void showQuotaExceeded() {
    if (ref.mounted) state = ConnectionStateQuotaExceeded(DateTime.now());
  }
}
