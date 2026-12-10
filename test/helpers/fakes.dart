// ignore_for_file: avoid_public_notifier_properties
import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_interstitial_ad.dart';
import 'package:vendervpn/src/admob/presention/app/adapter/admob_adapter.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategy.dart';
import 'package:vendervpn/src/usage_quota/data/datasrc/usage_quota_local_datasrc.dart';

/// In-memory session marker store for [CloudSessionMeterImpl].
class FakeQuotaLocalDatasrc implements UsageQuotaLocalDatasrc {
  FakeQuotaLocalDatasrc({this.sessionCounted});

  @override
  int? sessionCounted;

  @override
  Future<void> saveSessionCounted(int? total) async => sessionCounted = total;
}

/// In-memory cloud node repository for strategy tests.
class FakeCloudNodeRepo implements CloudNodeRepo {
  FakeCloudNodeRepo({
    this.totalBytes = 1000,
    this.remainingBytes = 1000,
    this.bonusQuotaBytes = 0,
    this.userId = 'appwrite-user-123',
    this.v2rayLinks = const ['vless://example@104.16.1.1:443#Node1'],
  });

  static const int perAdBonusBytes = 500;

  int totalBytes;
  int remainingBytes;
  int bonusQuotaBytes;
  String? userId;
  List<String> v2rayLinks;

  Failure? ensureFailure;
  Failure? bonusFailure;

  /// If set, credits [perAdBonusBytes] after this many subsequent [ensureProfile]
  /// calls (simulating asynchronous Google AdMob SSV webhook arrival).
  int? creditSsvAfterRefreshes;

  final calls = <String>[];

  CloudNodeProfile get current => CloudNodeProfile(
    remainingBytes: remainingBytes,
    totalBytes: totalBytes,
    v2rayLinks: v2rayLinks,
    configVersion: 1,
    fetchedAt: DateTime.now(),
    bonusQuotaBytes: bonusQuotaBytes,
  );

  @override
  CloudNodeProfile cachedProfile() {
    calls.add('cachedProfile');
    return current;
  }

  @override
  ResultFuture<CloudNodeProfile> ensureProfile() async {
    calls.add('ensureProfile');
    final failure = ensureFailure;
    if (failure != null) return Left(failure);
    final pending = creditSsvAfterRefreshes;
    if (pending != null) {
      if (pending <= 1) {
        creditSsvAfterRefreshes = null;
        bonusQuotaBytes += perAdBonusBytes;
        totalBytes += perAdBonusBytes;
        remainingBytes += perAdBonusBytes;
      } else {
        creditSsvAfterRefreshes = pending - 1;
      }
    }
    return Right(current);
  }

  @override
  ResultFuture<CloudNodeProfile> reprovision() async {
    calls.add('reprovision');
    final failure = ensureFailure;
    if (failure != null) return Left(failure);
    return Right(current);
  }

  @override
  ResultFuture<CloudNodeProfile> addTestRewardBonus() async {
    calls.add('addTestRewardBonus');
    final failure = bonusFailure;
    if (failure != null) return Left(failure);
    bonusQuotaBytes += perAdBonusBytes;
    totalBytes += perAdBonusBytes;
    remainingBytes += perAdBonusBytes;
    return Right(current);
  }

  @override
  Future<String?> getUserId() async {
    calls.add('getUserId');
    return userId;
  }
}

/// Ads that load and close at once, and record SSV parameters & call counts.
class FakeAdmobAdapter extends AdmobAdapter {
  bool interstitialLoadSucceeds = true;
  bool rewardedLoadSucceeds = true;
  bool rewardedEarned = true;
  void Function()? onRewardedEarned;

  int interstitialLoads = 0;
  int interstitialShows = 0;
  int rewardedLoads = 0;
  int rewardedShows = 0;
  String? lastRewardedUserId;
  String? lastRewardedCustomData;

  @override
  AdmobState build() => const AdmobInit();

  @override
  Future<void> loadInterstitialAd(LoadInterstitialAdParams params) async {
    interstitialLoads++;
    interstitialLoadSucceeds ? params.onAdLoaded() : params.onAdFailed();
  }

  @override
  Future<void> showInterstitialAd(ShowInterstitialAdParams params) async {
    interstitialShows++;
    params.onAdShowedFullScreenContent();
    params.onAdDismissedFullScreenContent();
  }

  @override
  Future<bool> loadRewardedAd({String? userId, String? customData}) async {
    rewardedLoads++;
    lastRewardedUserId = userId;
    lastRewardedCustomData = customData;
    return rewardedLoadSucceeds;
  }

  @override
  Future<bool> showRewardedAd() async {
    rewardedShows++;
    if (rewardedEarned) {
      onRewardedEarned?.call();
    }
    return rewardedEarned;
  }
}

/// Stands in for the connection adapter.
class FakeConnectionHost implements ConnectionHost {
  final _status = ValueNotifier<VpnStatus>(
    const VpnStatus(state: VpnConnectionState.connected),
  );

  int stops = 0;
  int quotaExceeded = 0;

  @override
  ValueListenable<VpnStatus> get status => _status;

  @override
  Future<void> stopConnection() async => stops++;

  @override
  void showQuotaExceeded() => quotaExceeded++;

  /// The engine reports a session total of [total] bytes.
  void report(int total, {bool limitReached = false}) {
    _status.value = VpnStatus(
      state:
          limitReached
              ? VpnConnectionState.disconnected
              : VpnConnectionState.connected,
      upload: total,
      isTrafficLimitReached: limitReached,
    );
  }

  void dispose() => _status.dispose();
}

/// Lets pending async work (unawaited futures, microtasks) finish.
Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
