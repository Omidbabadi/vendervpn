import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/add_test_reward_bonus.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cached_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/reprovision_cloud_node.dart';

/// TEMPORARY (testing): rewarded ads are simulated and the bonus comes from
/// `quota-manager`'s test endpoint without ad verification. Turn this off
/// together with TEST_BONUS_ENABLED on the server once AdMob verification
/// exists.
const bool kFakeRewardedAds = true;

/// Why the server didn't add the rewarded-ad bonus.
enum RewardBonusError {
  /// The daily bonus cap is reached (HTTP 429).
  capReached,

  /// The bonus is turned off on the server (HTTP 403).
  disabled,

  /// Network or other server error.
  failed,
}

final cloudNodeProvider =
    NotifierProvider<CloudNodeAdapter, CloudNodeProfile>(CloudNodeAdapter.new);

/// Holds the server-managed v2ray links and their quota for the UI and the
/// connection flow. Cache-first: [build] seeds from the on-device cache and
/// refreshes in the background, calling `provision-or-fetch-node` only when
/// the cache is missing, unbound, or its `configVersion` is stale — see
/// `CloudNodeRepoImpl`.
class CloudNodeAdapter extends Notifier<CloudNodeProfile> {
  static const _refreshInterval = Duration(minutes: 3);

  final _getCachedProfile = sl<GetCachedCloudNodeProfile>();
  final _ensureProfile = sl<EnsureCloudNodeProfile>();
  final _reprovision = sl<ReprovisionCloudNode>();
  final _addTestRewardBonus = sl<AddTestRewardBonus>();

  Timer? _refreshTimer;

  @override
  CloudNodeProfile build() {
    ref.onDispose(() => _refreshTimer?.cancel());
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => unawaited(refresh()));
    Future.microtask(refresh);
    return _getCachedProfile.call();
  }

  /// Ensures a current profile is loaded, provisioning only if needed.
  Future<bool> refresh() async => _apply(await _ensureProfile.call());

  /// Forces a fresh `provision-or-fetch-node` call.
  Future<bool> forceReprovision() async => _apply(await _reprovision.call());

  /// Counts traffic a cloud session has used since the last server sync, so
  /// the quota meter keeps moving between the periodic refreshes instead of
  /// jumping only every [_refreshInterval]. Display-only: never persisted,
  /// and overwritten by the next [refresh]/[forceReprovision].
  void addLocalUsage(int bytes) {
    if (!ref.mounted || bytes <= 0) return;
    final profile = state;
    if (!profile.isKnown) return;
    state = profile.withRemainingBytes(profile.remainingBytes - bytes);
  }

  /// Asks `quota-manager` for the TEMPORARY test rewarded-ad bonus. Returns
  /// null on success, otherwise why it wasn't added (the UI picks the text).
  Future<RewardBonusError?> grantRewardBonus() async {
    final result = await _addTestRewardBonus.call();
    return result.fold(
      (failure) {
        appLog('Reward bonus error: ${failure.errorMessage}');
        return switch (failure.statusCode) {
          429 => RewardBonusError.capReached,
          403 => RewardBonusError.disabled,
          _ => RewardBonusError.failed,
        };
      },
      (profile) {
        if (ref.mounted) state = profile;
        return null;
      },
    );
  }

  bool _apply(Result<CloudNodeProfile> result) {
    return result.fold(
      (failure) {
        appLog('Cloud node profile error: ${failure.errorMessage}');
        return false;
      },
      (profile) {
        if (!ref.mounted) return true;
        state = profile;
        return true;
      },
    );
  }
}
