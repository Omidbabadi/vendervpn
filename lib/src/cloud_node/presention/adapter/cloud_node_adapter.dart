import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_local_datasrc.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/local_quota_ledger.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/add_test_reward_bonus.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cached_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cloud_node_user_id.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/reprovision_cloud_node.dart';

/// Debug-only override for testing without real AdMob SSV (`--dart-define=FAKE_REWARDED_ADS=true`).
/// Always `false` in release/profile builds and by default in debug builds.
const bool _fakeRewardedAdsFlag = bool.fromEnvironment('FAKE_REWARDED_ADS');
bool get kFakeRewardedAds => kDebugMode && _fakeRewardedAdsFlag;

/// Why the server didn't add the rewarded-ad bonus.
enum RewardBonusError {
  /// The daily bonus cap is reached (HTTP 429).
  capReached,

  /// The bonus is turned off on the server (HTTP 403).
  disabled,

  /// Network or other server error.
  failed,
}

/// Clock provider for [CloudNodeAdapter] so Tehran midnight quota rollovers
/// are deterministic in tests.
final cloudNodeClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final cloudNodeProvider =
    NotifierProvider<CloudNodeAdapter, CloudNodeProfile>(CloudNodeAdapter.new);

/// Holds the server-managed v2ray links and their quota for the UI and the
/// connection flow. Cache-first: [build] seeds from the on-device cache and
/// refreshes in the background, calling `provision-or-fetch-node` only when
/// the cache is missing, unbound, or its `configVersion` is stale — see
/// `CloudNodeRepoImpl`.
class CloudNodeAdapter extends Notifier<CloudNodeProfile> {
  static const _refreshInterval = Duration(minutes: 3);

  late GetCachedCloudNodeProfile _getCachedProfile;
  late EnsureCloudNodeProfile _ensureProfile;
  late ReprovisionCloudNode _reprovision;
  late AddTestRewardBonus _addTestRewardBonus;
  late GetCloudNodeUserId _getUserId;
  CloudNodeLocalDatasrc? _localDatasrc;
  late DateTime Function() _clock;
  late LocalQuotaLedger _ledger;

  Timer? _refreshTimer;

  @override
  CloudNodeProfile build() {
    _getCachedProfile = sl<GetCachedCloudNodeProfile>();
    _ensureProfile = sl<EnsureCloudNodeProfile>();
    _reprovision = sl<ReprovisionCloudNode>();
    _addTestRewardBonus = sl<AddTestRewardBonus>();
    _getUserId = sl<GetCloudNodeUserId>();
    _localDatasrc =
        sl.isRegistered<CloudNodeLocalDatasrc>()
            ? sl<CloudNodeLocalDatasrc>()
            : null;
    _clock = ref.read(cloudNodeClockProvider);

    final now = _clock();
    final storedLedger = _localDatasrc?.dailyUsageLedger;
    _ledger = storedLedger ?? LocalQuotaLedger.empty(now);

    ref.onDispose(() => _refreshTimer?.cancel());
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => unawaited(refresh()));
    Future.microtask(refresh);

    final cached = _getCachedProfile.call();
    final reconciled = _ledger.reconcileServer(
      cached,
      now: now,
      userId: _localDatasrc?.boundUserId,
    );
    _ledger = reconciled.ledger;
    if (storedLedger != null && reconciled.ledger != storedLedger) {
      unawaited(_persistLedger(_ledger));
    }
    return reconciled.profile;
  }

  /// Ensures a current profile is loaded, provisioning only if needed.
  Future<bool> refresh() async => _apply(await _ensureProfile.call());

  /// Forces a fresh `provision-or-fetch-node` call.
  Future<bool> forceReprovision() async => _apply(await _reprovision.call());

  /// Signed-in Appwrite user ID for AdMob Server-Side Verification (SSV).
  Future<String?> getUserId() => _getUserId.call();

  /// Counts traffic a cloud session has used since the last server sync and
  /// persists the monotonic high-water mark for the current Tehran quota day
  /// so disconnect/periodic refreshes cannot wipe usage back to a stale or
  /// fallback server value.
  void addLocalUsage(int bytes) {
    if (!ref.mounted || bytes <= 0) return;
    final profile = state;
    if (!profile.isKnown) return;
    final updated = _ledger.recordDelta(
      profile,
      bytes,
      now: _clock(),
      userId: _localDatasrc?.boundUserId,
    );
    final ledgerChanged = updated.ledger != _ledger;
    _ledger = updated.ledger;
    state = updated.profile;
    if (ledgerChanged) {
      unawaited(_persistLedger(_ledger));
    }
  }

  /// Debug-only test bonus endpoint (`POST /bonus`). In production, bonuses
  /// are credited by Google AdMob SSV (`GET /ssv-webhook`) and picked up via
  /// [refresh].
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
        _applyProfile(profile);
        return null;
      },
    );
  }

  bool _apply(Result<CloudNodeProfile> result) {
    return result.fold(
      (failure) {
        appLog('Cloud node profile error: ${failure.errorMessage}');
        // Stop periodic retries on permanent device-binding conflicts (409).
        if (failure.statusCode == 409 &&
            (failure.message == 'already_bound_to_other_device' ||
                failure.message == 'device_already_bound')) {
          _refreshTimer?.cancel();
          _refreshTimer = null;
        }
        return false;
      },
      (profile) {
        _applyProfile(profile);
        return true;
      },
    );
  }

  void _applyProfile(CloudNodeProfile serverProfile) {
    if (!ref.mounted) return;
    final reconciled = _ledger.reconcileServer(
      serverProfile,
      now: _clock(),
      userId: _localDatasrc?.boundUserId,
    );
    final ledgerChanged = reconciled.ledger != _ledger;
    _ledger = reconciled.ledger;
    state = reconciled.profile;
    if (ledgerChanged) {
      unawaited(_persistLedger(_ledger));
    }
  }

  Future<void> _persistLedger(LocalQuotaLedger ledger) async {
    final local = _localDatasrc;
    if (local == null) return;
    try {
      await local.saveDailyUsageLedger(ledger);
    } catch (e) {
      appLog('Failed to persist daily quota ledger: $e');
    }
  }
}
