import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/entities/node_source.dart';
import 'package:vendervpn/core/common/entities/vpn_service_state.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_interstitial_ad.dart';
import 'package:vendervpn/src/admob/presention/app/adapter/admob_adapter.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/presention/adapter/cloud_node_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_error.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategy.dart';
import 'package:vendervpn/src/usage_quota/domain/repo/cloud_session_meter.dart';

/// Cloud nodes: gated by today's quota, followed by an ad once the tunnel is
/// up, and metered while connected.
class CloudConnectStrategy implements ConnectStrategy {
  CloudConnectStrategy(this._ref, this._meter);

  final Ref _ref;
  final CloudSessionMeter _meter;

  /// The connection being metered, while tracking.
  ConnectionHost? _host;

  static const _freshFor = Duration(minutes: 2);
  static const _connectCheckTimeout = Duration(seconds: 8);

  CloudNodeAdapter get _cloudNode => _ref.read(cloudNodeProvider.notifier);
  CloudNodeProfile get _cloudProfile => _ref.read(cloudNodeProvider);

  @override
  NodeSource get source => NodeSource.cloud;

  @override
  Future<ConnectGate> beforeConnect({required bool watchRewardedAd}) async {
    if (watchRewardedAd) {
      // Always offered; `quota-manager` is the one that enforces the daily
      // cap and rejects the grant once it's reached.
      return ConnectGate.allowed;
    }
    // Single source of truth: `provision-or-fetch-node` / `users_quota`.
    // Uses a recent snapshot if fresh, otherwise refreshes from Appwrite.
    var profile = _cloudProfile;
    final fetchedAt = profile.fetchedAt;
    final isFresh =
        profile.isKnown &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < _freshFor;
    if (!isFresh) {
      final loaded = await _cloudNode.refresh().timeout(
        _connectCheckTimeout,
        onTimeout: () => false,
      );
      if (!_ref.mounted) return ConnectGate.quotaUnavailable;
      profile = _cloudProfile;
      if (!loaded && !profile.isKnown) {
        return ConnectGate.quotaUnavailable;
      }
    }
    return profile.remainingBytes <= 0
        ? ConnectGate.quotaExceeded
        : ConnectGate.allowed;
  }

  /// A backstop for the Dart-side check, which can't run while the app is
  /// suspended or killed.
  ///
  /// With [watchRewardedAd] the quota is used up when we connect and the
  /// bonus is only added once the ad finishes (or the tunnel is torn down).
  /// Since the bonus amount isn't known client-side ahead of the grant, this
  /// just lets the plugin run a little past zero; the real cutoff is
  /// `_cloudProfile.isExhausted` checked after every traffic tick.
  @override
  int trafficLimit({required bool watchRewardedAd}) {
    final profile = _cloudProfile;
    final baseRemaining =
        profile.isKnown ? profile.remainingBytes.clamp(0, profile.totalBytes) : 0;
    // 0 means "no limit" to the plugin, so never pass it for a cloud node.
    return baseRemaining > 0 ? baseRemaining : 1;
  }

  /// Normally an interstitial. With [watchRewardedAd] (today's free data is
  /// used up) a rewarded ad, and finishing it adds the server's bonus.
  @override
  Future<AdStep> afterTunnelUp(
    ConnectAttempt attempt, {
    required bool watchRewardedAd,
  }) {
    return watchRewardedAd
        ? _runRewardedAdGate(attempt)
        : _runInterstitialGate(attempt);
  }

  /// The tunnel can stop during the ad step (e.g. the native traffic limit
  /// with only a little data left).
  @override
  bool get checksTunnelAfterAdStep => true;

  @override
  Future<void> onTunnelStoppedDuringAdStep(int sessionTotal) =>
      _meter.markEnded(sessionTotal);

  @override
  void onConnected(ConnectionHost host, {bool restored = false}) {
    _stopTracking();
    _host = host;
    if (restored) {
      _meter.resume();
    } else {
      _meter.start(host.status.value.totalTraffic);
    }
    host.status.addListener(_onTrafficUpdate);
    // The status may already hold live totals from the running service.
    if (restored) _onTrafficUpdate();
  }

  @override
  bool get isTrackingUsage => _meter.isTracking;

  /// Report counted usage before the OS may suspend or kill the app.
  @override
  void onAppLeaving() {}

  @override
  Future<bool> beforeUserDisconnect({required bool connected}) async => true;

  @override
  void onStopping() {
    _stopTracking();
  }

  /// Sends the session's last counted bytes now that the tunnel is down.
  @override
  void onStopped() {
    unawaited(_cloudNode.refresh());
  }

  // ─── A session that stopped on its own ───

  /// Ends the meter's session, live or left over from a killed app. Call it
  /// before the session is torn down, then pass the result to
  /// [settleEndedSession].
  MeteredSessionEnd endSession() {
    _host?.status.removeListener(_onTrafficUpdate);
    _host = null;
    return _meter.end();
  }

  /// Counts the usage of a session that stopped while we weren't looking.
  /// Returns true if today's quota is now used up.
  Future<bool> settleEndedSession(
    MeteredSessionEnd ended,
    VpnServiceState service,
  ) async {
    if (!ended.wasCloud) return false;
    final lastCounted = ended.lastCounted;
    if (!service.isTrafficLimitReached && lastCounted != null) {
      final total = service.totalTraffic;
      if (total > lastCounted) _cloudNode.addLocalUsage(total - lastCounted);
    }
    if (!_ref.mounted) return false;
    unawaited(_cloudNode.refresh());
    return service.isTrafficLimitReached || _cloudProfile.isExhausted;
  }

  // ─── Usage tracking ───

  void _stopTracking() {
    _host?.status.removeListener(_onTrafficUpdate);
    _host = null;
    _meter.stop();
  }

  void _onTrafficUpdate() {
    final host = _host;
    if (host == null) return;
    final current = host.status.value;
    // The plugin stopped the tunnel itself because the limit we passed at
    // connect time was used up (works even while the app is backgrounded).
    if (current.isTrafficLimitReached) {
      unawaited(_onNativeTrafficLimitReached(host));
      return;
    }
    // Ignore placeholder/disconnected updates (all zeros before the plugin
    // reports the running session), or they'd look like a counter restart.
    if (current.state != VpnConnectionState.connected) return;
    final newBytes = _meter.record(current.totalTraffic);
    if (newBytes > 0) unawaited(_recordUsage(host, newBytes));
  }

  Future<void> _recordUsage(ConnectionHost host, int bytes) async {
    _cloudNode.addLocalUsage(bytes);
    if (!_ref.mounted || !_meter.isTracking) return;
    if (_cloudProfile.isExhausted) {
      _stopTracking();
      await host.stopConnection();
      host.showQuotaExceeded();
    }
  }

  Future<void> _onNativeTrafficLimitReached(ConnectionHost host) async {
    if (!_meter.isTracking) return;
    _stopTracking();
    // The plugin used up the allowance we gave it: treat the profile as
    // exhausted locally until the next server sync confirms it.
    _cloudNode.addLocalUsage(_cloudProfile.remainingBytes);
    if (!_ref.mounted) return;
    await host.stopConnection();
    host.showQuotaExceeded();
  }

  // ─── Ad gates (the tunnel is already up) ───

  /// Passes only if the user finished the ad and the server added the bonus.
  Future<AdStep> _runRewardedAdGate(ConnectAttempt attempt) async {
    final ads = _ref.read(admobAdapterProvider.notifier);

    final isLoaded = await ads.loadRewardedAd();
    if (!attempt.isLive) return const AdStep.failed();
    if (!isLoaded || attempt.abortedByUser) return const AdStep.failed();

    // Leaving the app while a full-screen ad is open is expected,
    // so don't treat it as the user abandoning the connection.
    attempt.adShowingFullScreen = true;
    final earnedReward = await ads.showRewardedAd();
    attempt.adShowingFullScreen = false;
    if (!attempt.isLive || !earnedReward) return const AdStep.failed();

    // The server grants the bonus; if it refuses (daily cap) or can't be
    // reached, the tunnel is torn down and the reason shown.
    final error = await _cloudNode.grantRewardBonus();
    if (!attempt.isLive) return const AdStep.failed();
    return switch (error) {
      null => const AdStep.passed(),
      RewardBonusError.capReached => const AdStep.failed(
        ConnectionErrorCode.rewardCapReached,
      ),
      RewardBonusError.disabled => const AdStep.failed(
        ConnectionErrorCode.rewardDisabled,
      ),
      RewardBonusError.failed => const AdStep.failed(
        ConnectionErrorCode.rewardFailed,
      ),
    };
  }

  /// Fails only if the user left the app; an ad that fails to load or show
  /// still lets them connect.
  Future<AdStep> _runInterstitialGate(ConnectAttempt attempt) async {
    final ads = _ref.read(admobAdapterProvider.notifier);
    final gate = Completer<bool>();

    void completeOnce(bool allowConnection) {
      if (!gate.isCompleted) gate.complete(allowConnection);
    }

    unawaited(
      ads.loadInterstitialAd(
        LoadInterstitialAdParams(
          // onAdLoaded
          () {
            if (attempt.abortedByUser || !attempt.isLive) {
              completeOnce(false);
              return;
            }
            unawaited(
              ads.showInterstitialAd(
                ShowInterstitialAdParams(
                  onAdShowedFullScreenContent: () {
                    attempt.adShowingFullScreen = true;
                  },
                  onAdDismissedFullScreenContent: () {
                    attempt.adShowingFullScreen = false;
                    completeOnce(!attempt.abortedByUser);
                  },
                  onAdFailedToShowFullScreenContent: () {
                    attempt.adShowingFullScreen = false;
                    completeOnce(!attempt.abortedByUser);
                  },
                ),
              ),
            );
          },
          // onAdFailed: a load failure still lets them connect.
          () => completeOnce(!attempt.abortedByUser),
        ),
      ),
    );

    return await gate.future ? const AdStep.passed() : const AdStep.failed();
  }
}
