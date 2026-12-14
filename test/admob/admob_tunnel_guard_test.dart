import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/core/common/app/riverpod/banner_ad.dart';
import 'package:vendervpn/core/common/entities/banner_ad_handle.dart';
import 'package:vendervpn/core/common/singelton/core.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/admob/domain/repo/admob_repo.dart';
import 'package:vendervpn/src/admob/domain/usecase/init.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/load_rewarded_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_banner_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_interstitial_ad.dart';
import 'package:vendervpn/src/admob/domain/usecase/show_rewarded_ad.dart';
import 'package:vendervpn/src/admob/presention/app/adapter/admob_adapter.dart';

class _SpyAdmobRepo implements AdmobRepo {
  final calls = <String>[];
  int disposedBanners = 0;
  Completer<void>? bannerGate;

  @override
  ResultFuture<void> init() async {
    calls.add('init');
    return const Right(null);
  }

  @override
  ResultFuture<void> loadInterstitialAd(
    void Function() onAdLoaded,
    void Function() onAdFailed,
  ) async {
    calls.add('loadInterstitialAd');
    onAdLoaded();
    return const Right(null);
  }

  @override
  ResultFuture<void> showInterstitialAd({
    required void Function() onAdDismissedFullScreenContent,
    required void Function() onAdFailedToShowFullScreenContent,
    required void Function() onAdShowedFullScreenContent,
  }) async {
    calls.add('showInterstitialAd');
    onAdShowedFullScreenContent();
    onAdDismissedFullScreenContent();
    return const Right(null);
  }

  @override
  ResultFuture<BannerAdHandle> showBannerAd(double width) async {
    calls.add('showBannerAd');
    if (bannerGate != null) {
      await bannerGate!.future;
    }
    return Right(
      BannerAdHandle(
        native: Object(),
        width: width,
        height: 50,
        dispose: () => disposedBanners++,
      ),
    );
  }

  @override
  ResultFuture<void> loadRewardedAd({
    String? userId,
    String? customData,
  }) async {
    calls.add('loadRewardedAd');
    return const Right(null);
  }

  @override
  ResultFuture<bool> showRewardedAd() async {
    calls.add('showRewardedAd');
    return const Right(true);
  }
}

void main() {
  late _SpyAdmobRepo spy;
  late ProviderContainer container;

  setUp(() {
    Cache.instance.setVpnDisconnected(true);
    spy = _SpyAdmobRepo();
    sl
      ..registerLazySingleton(() => Init(spy))
      ..registerLazySingleton(() => LoadInterstitialAd(spy))
      ..registerLazySingleton(() => ShowInterstitialAd(spy))
      ..registerLazySingleton(() => ShowBannerAd(spy))
      ..registerLazySingleton(() => LoadRewardedAd(spy))
      ..registerLazySingleton(() => ShowRewardedAd(spy));
    container = ProviderContainer();
  });

  tearDown(() async {
    Cache.instance.setVpnDisconnected(true);
    container.dispose();
    await sl.reset();
  });

  Future<void> exerciseAllAdMethods(AdmobAdapter ads) async {
    var interstitialFailed = false;
    var showFailed = false;

    expect(await ads.init(), isFalse);
    await ads.loadInterstitialAd(
      LoadInterstitialAdParams(() {}, () => interstitialFailed = true),
    );
    expect(interstitialFailed, isTrue);

    await ads.showInterstitialAd(
      ShowInterstitialAdParams(
        onAdShowedFullScreenContent: () {},
        onAdDismissedFullScreenContent: () {},
        onAdFailedToShowFullScreenContent: () => showFailed = true,
      ),
    );
    expect(showFailed, isTrue);

    await ads.showBannerAd(360);
    expect(await ads.loadRewardedAd(userId: 'u1', customData: 'b'), isFalse);
    expect(await ads.showRewardedAd(), isFalse);
  }

  group('AdmobAdapter strict VPN TUN fail-closed guard', () {
    test('blocks 100% of AdMob/UMP calls while disconnected', () async {
      final ads = container.read(admobAdapterProvider.notifier);
      await exerciseAllAdMethods(ads);
      expect(spy.calls, isEmpty);
    });

    test(
      'blocks 100% of AdMob/UMP calls before _serviceIsUp confirms TUN (pre-TUN window)',
      () async {
        // Core started, but _serviceIsUp() has not confirmed TUN yet.
        Cache.instance.setVpnDisconnected(false);
        expect(Cache.instance.isAppTrafficTunneled, isFalse);

        final ads = container.read(admobAdapterProvider.notifier);
        await exerciseAllAdMethods(ads);
        expect(spy.calls, isEmpty);
      },
    );

    test(
      'blocks 100% of AdMob/UMP calls in Proxy-Only or Per-App allowlist (excludeSelf) mode',
      () async {
        Cache.instance.setVpnDisconnected(false);
        Cache.instance.setAppTrafficTunneled(false);

        final ads = container.read(admobAdapterProvider.notifier);
        await exerciseAllAdMethods(ads);
        expect(spy.calls, isEmpty);
      },
    );

    test(
      'permits AdMob ONLY when VPN TUN is confirmed up and app is tunneled, and resets on disconnect',
      () async {
        Cache.instance.setVpnDisconnected(false);
        Cache.instance.setAppTrafficTunneled(true);
        expect(Cache.instance.isAppTrafficTunneled, isTrue);

        final ads = container.read(admobAdapterProvider.notifier);
        expect(await ads.init(), isTrue);
        expect(await ads.loadRewardedAd(userId: 'u1'), isTrue);
        expect(spy.calls, ['init', 'loadRewardedAd']);

        // Disconnecting automatically clears isAppTrafficTunneled
        Cache.instance.setVpnDisconnected(true);
        expect(Cache.instance.isAppTrafficTunneled, isFalse);
        expect(await ads.showRewardedAd(), isFalse);
        expect(spy.calls, ['init', 'loadRewardedAd']);
      },
    );

    test(
      'disposes in-flight banner if VPN disconnects before banner finishes loading',
      () async {
        Cache.instance.setVpnDisconnected(false);
        Cache.instance.setAppTrafficTunneled(true);
        spy.bannerGate = Completer<void>();

        final ads = container.read(admobAdapterProvider.notifier);
        final future = ads.showBannerAd(360);

        // Wait until banner request is in-flight, then disconnect VPN
        await Future<void>.delayed(Duration.zero);
        Cache.instance.setVpnDisconnected(true);
        spy.bannerGate!.complete();
        await future;

        expect(spy.disposedBanners, 1);
        expect(container.read(loadedBannerAdProvider), isNull);
      },
    );
  });
}
