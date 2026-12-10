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
  CloudConnectStrategy(
    this._ref,
    this._meter, {
    List<Duration>? ssvPollBackoff,
  }) : _ssvPollBackoff = ssvPollBackoff ?? defaultSsvPollBackoff;

  final Ref _ref;
  final CloudSessionMeter _meter;
  final List<Duration> _ssvPollBackoff;

  /// The connection being metered, while tracking.
  ConnectionHost? _host;

  /// Bounded temporary allowance used ONLY while loading/watching a rewarded ad
  /// when today's quota is exhausted (never 1 byte, which kills the ad fetch).
  static const int rewardedAdLoadingAllowanceBytes = 15 * 1024 * 1024;

  static const List<Duration> defaultSsvPollBackoff = [
    Duration(milliseconds: 1500),
    Duration(milliseconds: 2000),
    Duration(milliseconds: 2000),
    Duration(milliseconds: 2000),
    Duration(milliseconds: 2000),
  ];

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
  /// When [watchRewardedAd] is true (quota exhausted and user chose to watch a
  /// rewarded ad), we grant a bounded 15 MB temporary allowance ONLY for the
  /// ad-loading phase so AdMob can fetch and play the video ad. Once SSV
  /// credits the bonus, `ConnectionAdapter` restarts V2Ray with the updated
  /// real `remainingBytes` traffic limit.
  @override
  int trafficLimit({required bool watchRewardedAd}) {
    final profile = _cloudProfile;
    final baseRemaining =
        profile.isKnown ? profile.remainingBytes.clamp(0, profile.totalBytes) : 0;
    if (watchRewardedAd) {
      return baseRemaining > rewardedAdLoadingAllowanceBytes
          ? baseRemaining
          : rewardedAdLoadingAllowanceBytes;
    }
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

  /// Passes only if the user finished the ad and the server credited the bonus
  /// via Google AdMob Server-Side Verification (`GET /ssv-webhook`).
  Future<AdStep> _runRewardedAdGate(ConnectAttempt attempt) async {
    final beforeProfile = _cloudProfile;

    // Debug-only override (`--dart-define=FAKE_REWARDED_ADS=true` in debug).
    if (kFakeRewardedAds) {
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

    final userId = await _cloudNode.getUserId();
    if (!attempt.isLive) return const AdStep.failed();
    if (userId == null || userId.isEmpty) {
      return const AdStep.failed(ConnectionErrorCode.rewardFailed);
    }

    final ads = _ref.read(admobAdapterProvider.notifier);

    final isLoaded = await ads.loadRewardedAd(
      userId: userId,
      customData: 'quota_bonus',
    );
    if (!attempt.isLive) return const AdStep.failed();
    if (!isLoaded || attempt.abortedByUser) {
      return const AdStep.failed(ConnectionErrorCode.rewardFailed);
    }

    // Leaving the app while a full-screen ad is open is expected,
    // so don't treat it as the user abandoning the connection.
    attempt.adShowingFullScreen = true;
    final earnedReward = await ads.showRewardedAd();
    attempt.adShowingFullScreen = false;
    if (!attempt.isLive) return const AdStep.failed();
    if (!earnedReward) {
      return const AdStep.failed(ConnectionErrorCode.adNotCompleted);
    }

    // Poll `CloudNodeAdapter.refresh()` waiting for Google AdMob SSV
    // (`GET /ssv-webhook`) to credit `bonusQuotaBytes` in `users_quota`.
    final credited = await _pollForSsvCredit(
      attempt,
      beforeBonusBytes: beforeProfile.bonusQuotaBytes,
      beforeRemainingBytes: beforeProfile.remainingBytes,
    );
    if (!attempt.isLive) return const AdStep.failed();
    return credited
        ? const AdStep.passed()
        : const AdStep.failed(ConnectionErrorCode.rewardFailed);
  }

  Future<bool> _pollForSsvCredit(
    ConnectAttempt attempt, {
    required int beforeBonusBytes,
    required int beforeRemainingBytes,
  }) async {
    for (final delay in _ssvPollBackoff) {
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      if (!attempt.isLive) return false;
      await _cloudNode.refresh();
      if (!attempt.isLive) return false;
      final updated = _cloudProfile;
      final hasMoreQuota =
          updated.bonusQuotaBytes > beforeBonusBytes ||
          updated.remainingBytes > beforeRemainingBytes;
      if (updated.remainingBytes > 0 && hasMoreQuota) {
        return true;
      }
    }
    return false;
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
