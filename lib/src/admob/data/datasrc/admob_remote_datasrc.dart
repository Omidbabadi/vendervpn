import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:vendervpn/core/config/app_config.dart';
import 'package:vendervpn/core/common/entities/banner_ad_handle.dart';
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/utils/app_log.dart';

abstract class AdmobRemoteDatasrc {
  Future<void> init();
  Future<void> loadInterstitialAd(
    void Function() onAdLoaded,
    void Function() onAdFailed,
  );
  Future<void> showInterstitialAd({
    required void Function() onAdDismissedFullScreenContent,
    required void Function() onAdFailedToShowFullScreenContent,
    required void Function() onAdShowedFullScreenContent,
  });
  Future<BannerAdHandle> showBannerAd(double width);
  Future<void> loadRewardedAd({String? userId, String? customData});

  /// Returns true if the user watched the ad to the end (earned the reward).
  Future<bool> showRewardedAd();
}

class AdmobRemoteDatasrcImpl implements AdmobRemoteDatasrc {
  AdmobRemoteDatasrcImpl();
  static final _mobileAds = MobileAds.instance;

  static final AdRequest request = AdRequest(nonPersonalizedAds: false);
  static const Duration _consentTimeout = Duration(seconds: 10);
  static const Duration _showTimeout = Duration(seconds: 60);

  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;
  bool _canRequestAds = false;

  int _numInterstitialLoadAttempts = 0;

  int maxFailedLoadAttempts = 3;

  Future<bool> _gatherConsent() async {
    final completer = Completer<bool>();
    void completeOnce(bool allowed) {
      if (!completer.isCompleted) completer.complete(allowed);
    }

    try {
      final params = ConsentRequestParameters();
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () {
          ConsentForm.loadAndShowConsentFormIfRequired((
            FormError? loadAndShowError,
          ) async {
            if (loadAndShowError != null) {
              appLog('UMP consent form error: ${loadAndShowError.message}');
            }
            try {
              completeOnce(await ConsentInformation.instance.canRequestAds());
            } catch (_) {
              completeOnce(false);
            }
          });
        },
        (FormError error) async {
          appLog('UMP consent info update error: ${error.message}');
          try {
            // Per UMP docs: check cached consent status from previous session.
            completeOnce(await ConsentInformation.instance.canRequestAds());
          } catch (_) {
            completeOnce(false);
          }
        },
      );
    } catch (e) {
      appLog('UMP consent exception: $e');
      completeOnce(false);
    }

    return completer.future.timeout(
      _consentTimeout,
      onTimeout: () async {
        appLog('UMP consent check timed out');
        try {
          return await ConsentInformation.instance.canRequestAds();
        } catch (_) {
          return false;
        }
      },
    );
  }

  @override
  Future<void> init() async {
    try {
      final allowed = await _gatherConsent();
      _canRequestAds = allowed;
      if (!allowed) {
        throw const AdmobException(
          null,
          message: 'AdMob consent not granted or unavailable',
        );
      }
      await _mobileAds.initialize();
      appLog('AdMob initialized after UMP consent');
    } on AdmobException {
      rethrow;
    } catch (e) {
      throw AdmobException(null, message: 'Admob initialization failed: $e');
    }
  }

  @override
  Future<void> loadInterstitialAd(
    void Function() onAdLoaded,
    void Function() onAdFailed,
  ) async {
    if (!_canRequestAds) {
      onAdFailed();
      throw const AdmobException(null, message: 'Cannot request ads without consent');
    }
    final adUnitId = AppConfig.interstitialAdUnitId;
    if (adUnitId == null || adUnitId.isEmpty) {
      onAdFailed();
      throw const AdmobException(
        null,
        message: 'No interstitial ad unit configured',
      );
    }

    final completer = Completer<void>();
    var timedOut = false;

    void attemptLoad() {
      if (timedOut) return;
      try {
        InterstitialAd.load(
          adUnitId: adUnitId,
          request: request,
          adLoadCallback: InterstitialAdLoadCallback(
            onAdLoaded: (InterstitialAd ad) {
              if (timedOut) {
                ad.dispose();
                return;
              }
              _interstitialAd?.dispose();
              _interstitialAd = ad;
              _numInterstitialLoadAttempts = 0;
              _interstitialAd!.setImmersiveMode(true);

              onAdLoaded();
              if (!completer.isCompleted) {
                completer.complete();
              }
            },
            onAdFailedToLoad: (LoadAdError error) {
              if (timedOut) return;
              _numInterstitialLoadAttempts += 1;
              _interstitialAd = null;

              if (_numInterstitialLoadAttempts < maxFailedLoadAttempts) {
                attemptLoad();
                return;
              }
              _numInterstitialLoadAttempts = 0;
              appLog(error.message);
              onAdFailed();

              if (!completer.isCompleted) {
                completer.completeError(
                  AdmobException(error, message: error.message),
                );
              }
            },
          ),
        );
      } catch (e) {
        if (timedOut) return;
        _numInterstitialLoadAttempts = 0;
        onAdFailed();
        if (!completer.isCompleted) {
          completer.completeError(AdmobException(null, message: e.toString()));
        }
      }
    }

    attemptLoad();
    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        timedOut = true;
        _numInterstitialLoadAttempts = 0;
        onAdFailed();
        throw const AdmobException(
          null,
          message: 'Interstitial ad load timed out',
        );
      },
    );
  }

  @override
  Future<void> showInterstitialAd({
    required void Function() onAdDismissedFullScreenContent,
    required void Function() onAdFailedToShowFullScreenContent,
    required void Function() onAdShowedFullScreenContent,
  }) async {
    final ad = _interstitialAd;
    if (ad == null) {
      onAdFailedToShowFullScreenContent();
      return;
    }
    _interstitialAd = null;

    final completer = Completer<void>();
    var disposed = false;
    void disposeAd() {
      if (!disposed) {
        disposed = true;
        ad.dispose();
      }
    }

    try {
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent:
            (InterstitialAd shownAd) => onAdShowedFullScreenContent(),
        onAdDismissedFullScreenContent: (InterstitialAd closedAd) {
          disposeAd();
          onAdDismissedFullScreenContent();
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onAdFailedToShowFullScreenContent: (
          InterstitialAd failedAd,
          AdError error,
        ) {
          appLog('$failedAd onAdFailedToShowFullScreenContent: $error');
          disposeAd();
          onAdFailedToShowFullScreenContent();
          if (!completer.isCompleted) {
            completer.completeError(
              AdmobException(error, message: error.message),
            );
          }
        },
      );
      await ad.show();
      await completer.future.timeout(
        _showTimeout,
        onTimeout: () {
          appLog('Interstitial ad display timed out');
          disposeAd();
          onAdDismissedFullScreenContent();
        },
      );
    } on AdmobException {
      disposeAd();
      rethrow;
    } catch (e) {
      disposeAd();
      onAdFailedToShowFullScreenContent();
      throw AdmobException(null, message: e.toString());
    }
  }

  @override
  Future<BannerAdHandle> showBannerAd(double width) async {
    if (!_canRequestAds) {
      throw const AdmobException(
        null,
        message: 'Cannot request banner ad without consent',
      );
    }
    try {
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(
        width.truncate(),
      );

      if (size == null) {
        throw const AdmobException(
          null,
          message: 'Unable to get width of anchored banner',
        );
      }
      final adUnitId = AppConfig.bannerAdUnitId;
      if (adUnitId == null || adUnitId.isEmpty) {
        throw const AdmobException(
          null,
          message: 'No banner ad unit configured',
        );
      }
      final completer = Completer<BannerAd>();
      await BannerAd(
        size: size,
        adUnitId: adUnitId,
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (completer.isCompleted) {
              ad.dispose();
            } else {
              completer.complete(ad as BannerAd);
            }
          },
          onAdFailedToLoad: (ad, loadError) {
            ad.dispose();
            appLog('Banner Ad Failed To Load: ${loadError.message}');
            if (!completer.isCompleted) {
              completer.completeError(
                AdmobException(
                  loadError,
                  message: 'Banner Ad Failed To Load: ${loadError.message}',
                ),
              );
            }
          },
        ),
        request: const AdRequest(),
      ).load();
      final banner = await completer.future;
      return BannerAdHandle(
        native: banner,
        width: banner.size.width.toDouble(),
        height: banner.size.height.toDouble(),
        dispose: banner.dispose,
      );
    } on AdmobException {
      rethrow;
    } catch (e, s) {
      appLogStack(stackTrace: s);
      throw AdmobException(null, message: e.toString());
    }
  }

  @override
  Future<void> loadRewardedAd({String? userId, String? customData}) async {
    if (!_canRequestAds) {
      throw const AdmobException(
        null,
        message: 'Cannot request rewarded ad without consent',
      );
    }
    final adUnitId = AppConfig.rewardedAdUnitId;
    if (adUnitId == null || adUnitId.isEmpty) {
      throw const AdmobException(
        null,
        message: 'No rewarded ad unit configured',
      );
    }
    final completer = Completer<void>();
    var timedOut = false;

    RewardedAd.load(
      adUnitId: adUnitId,
      request: request,
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) async {
          if (timedOut) {
            ad.dispose();
            return;
          }
          try {
            if ((userId != null && userId.isNotEmpty) ||
                (customData != null && customData.isNotEmpty)) {
              await ad.setServerSideOptions(
                ServerSideVerificationOptions(
                  userId: userId,
                  customData: customData,
                ),
              );
            }
          } catch (e) {
            appLog('Failed to set SSV options on rewarded ad: $e');
            ad.dispose();
            if (!completer.isCompleted) {
              completer.completeError(
                AdmobException(null, message: 'Failed to configure SSV: $e'),
              );
            }
            return;
          }
          if (timedOut) {
            ad.dispose();
            return;
          }
          _rewardedAd?.dispose();
          _rewardedAd = ad;
          if (!completer.isCompleted) completer.complete();
        },
        onAdFailedToLoad: (error) {
          if (timedOut) return;
          appLog('Rewarded ad failed to load: ${error.message}');
          if (!completer.isCompleted) {
            completer.completeError(
              AdmobException(error, message: error.message),
            );
          }
        },
      ),
    );
    return completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        timedOut = true;
        throw const AdmobException(
          null,
          message: 'Rewarded ad load timed out',
        );
      },
    );
  }

  @override
  Future<bool> showRewardedAd() async {
    final ad = _rewardedAd;
    if (ad == null) {
      throw const AdmobException(null, message: 'No rewarded ad is loaded');
    }
    // An ad can only be shown once, so forget it right away.
    _rewardedAd = null;

    final completer = Completer<bool>();
    var earnedReward = false;
    var disposed = false;
    void disposeAd() {
      if (!disposed) {
        disposed = true;
        ad.dispose();
      }
    }

    try {
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (closedAd) {
          disposeAd();
          if (!completer.isCompleted) completer.complete(earnedReward);
        },
        onAdFailedToShowFullScreenContent: (failedAd, error) {
          appLog('Rewarded ad failed to show: $error');
          disposeAd();
          if (!completer.isCompleted) {
            completer.completeError(
              AdmobException(error, message: error.message),
            );
          }
        },
      );

      await ad.show(
        onUserEarnedReward: (shownAd, reward) {
          earnedReward = true;
        },
      );
      // Wait until the user closes the ad (bounded so we never wedge).
      return await completer.future.timeout(
        _showTimeout,
        onTimeout: () {
          appLog('Rewarded ad display timed out');
          disposeAd();
          return earnedReward;
        },
      );
    } on AdmobException {
      disposeAd();
      rethrow;
    } catch (e) {
      disposeAd();
      throw AdmobException(null, message: e.toString());
    }
  }
}
