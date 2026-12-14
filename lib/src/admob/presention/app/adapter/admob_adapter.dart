import 'package:equatable/equatable.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:vendervpn/core/common/app/riverpod/banner_ad.dart';
import 'package:vendervpn/core/common/singelton/core.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_rewarded_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_banner_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_rewarded_ad.dart';

import '../../../../../core/services/injection_container.dart';
import '../../../domain/usecase/init.dart';
import 'package:vendervpn/core/utils/app_log.dart';

part 'admob_adapter.g.dart';
part 'admob_state.dart';

@Riverpod(keepAlive: true)
class AdmobAdapter extends _$AdmobAdapter {
  @override
  AdmobState build() {
    _init = sl<Init>();
    _loadInterstitialAd = sl<LoadInterstitialAd>();
    _showInterstitialAd = sl<ShowInterstitialAd>();
    _showBannerAd = sl<ShowBannerAd>();
    _loadRewardedAd = sl<LoadRewardedAd>();
    _showRewardedAd = sl<ShowRewardedAd>();
    return const AdmobInit();
  }

  late Init _init;
  late LoadInterstitialAd _loadInterstitialAd;
  late ShowInterstitialAd _showInterstitialAd;
  late ShowBannerAd _showBannerAd;
  late LoadRewardedAd _loadRewardedAd;
  late ShowRewardedAd _showRewardedAd;

  bool _isInitialized = false;

  /// Strict fail-closed guard: neither UMP consent, `MobileAds.initialize()`,
  /// nor any ad request may run unless a real VPN TUN is confirmed running AND
  /// VenderVPN's own traffic is routed through it (never disconnected,
  /// pre-TUN, Proxy-Only, or Per-App allowlist `excludeSelf` modes).
  bool get _isTunnelReadyForAds => Cache.instance.isAppTrafficTunneled;

  Future<bool> init() async {
    if (!_isTunnelReadyForAds) {
      appLog('Blocked AdMob init: app traffic is not routed through VPN TUN.');
      return false;
    }
    if (_isInitialized) return true;

    state = const AdmobInitialzing();
    final result = await _init.call();
    return result.fold(
      (left) {
        state = AdmobError(left.message);
        appLog(left.message);
        return false;
      },
      (right) {
        _isInitialized = true;
        appLog('Admob initialized successfully over V2Ray TUN');
        state = const AdmobInitialzed();
        return true;
      },
    );
  }

  Future<void> loadInterstitialAd(LoadInterstitialAdParams params) async {
    if (!_isTunnelReadyForAds) {
      appLog('Blocked InterstitialAd load: app traffic is not tunneled.');
      params.onAdFailed();
      return;
    }
    final ok = await init();
    if (!ok || !_isTunnelReadyForAds) {
      params.onAdFailed();
      return;
    }
    state = const InterstitialAdLoading();
    final result = await _loadInterstitialAd.call(params);
    result.fold(
      (left) {
        state = AdmobError(left.message);
      },
      (right) {
        state = InterstitialAdLoaded();
      },
    );
  }

  Future<void> showInterstitialAd(ShowInterstitialAdParams params) async {
    if (!_isTunnelReadyForAds) {
      params.onAdFailedToShowFullScreenContent();
      return;
    }
    state = const InterstitialAdShowing();
    final result = await _showInterstitialAd.call(params);
    result.fold(
      (left) {
        state = AdmobError(left.message);
      },
      (right) {
        state = const InterstitialAdShowed();
      },
    );
  }

  Future<void> showBannerAd(double width) async {
    if (!_isTunnelReadyForAds) {
      appLog('Blocked BannerAd load: app traffic is not tunneled.');
      return;
    }
    final ok = await init();
    if (!ok || !_isTunnelReadyForAds || !ref.mounted) return;

    final result = await _showBannerAd.call(width);
    if (!ref.mounted || !_isTunnelReadyForAds) {
      result.fold((_) {}, (handle) => handle.dispose());
      return;
    }
    result.fold(
      (failure) {
        appLog(failure.message);
      },
      (handle) =>
          ref.read(loadedBannerAdProvider.notifier).loadBannerAd(handle),
    );
  }

  /// Returns true when a rewarded ad is loaded and ready to show.
  Future<bool> loadRewardedAd({String? userId, String? customData}) async {
    if (!_isTunnelReadyForAds) {
      appLog('Blocked RewardedAd load: app traffic is not tunneled.');
      return false;
    }
    final ok = await init();
    if (!ok || !_isTunnelReadyForAds) return false;
    state = const RewardedAdLoading();
    final result = await _loadRewardedAd.call(
      userId: userId,
      customData: customData,
    );
    return result.fold(
      (failure) {
        state = AdmobError(failure.message);
        return false;
      },
      (_) {
        state = const RewardedAdLoaded();
        return true;
      },
    );
  }

  /// Returns true only if the user watched the ad to the end.
  Future<bool> showRewardedAd() async {
    if (!_isTunnelReadyForAds) return false;
    state = const RewardedAdShowing();
    final result = await _showRewardedAd.call();
    return result.fold(
      (failure) {
        state = AdmobError(failure.message);
        return false;
      },
      (earnedReward) {
        state = const RewardedAdShowed();
        return earnedReward;
      },
    );
  }
}
