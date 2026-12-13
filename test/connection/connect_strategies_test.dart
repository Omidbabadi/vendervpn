import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/node_source.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/admob/presention/app/adapter/admob_adapter.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/add_test_reward_bonus.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cached_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cloud_node_user_id.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/reprovision_cloud_node.dart';
import 'package:vendervpn/src/cloud_node/presention/adapter/cloud_node_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_error.dart';
import 'package:vendervpn/src/connection/presention/strategy/cloud_connect_strategy.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategies.dart';
import 'package:vendervpn/src/connection/presention/strategy/connect_strategy.dart';
import 'package:vendervpn/src/connection/presention/strategy/local_connect_strategy.dart';
import 'package:vendervpn/src/usage_quota/data/repo/cloud_session_meter_impl.dart';
import 'package:vendervpn/src/usage_quota/presention/adapter/cloud_session_meter_provider.dart';

import '../helpers/fakes.dart';

void main() {
  late FakeCloudNodeRepo repo;
  late FakeQuotaLocalDatasrc local;
  late ProviderContainer container;
  late FakeAdmobAdapter ads;
  late FakeConnectionHost host;
  late ConnectStrategies strategies;

  ConnectAttempt liveAttempt() => ConnectAttempt((_) => true);

  setUp(() {
    repo = FakeCloudNodeRepo(totalBytes: 1000, remainingBytes: 1000);
    local = FakeQuotaLocalDatasrc();
    sl
      ..registerLazySingleton(() => GetCachedCloudNodeProfile(repo))
      ..registerLazySingleton(() => EnsureCloudNodeProfile(repo))
      ..registerLazySingleton(() => ReprovisionCloudNode(repo))
      ..registerLazySingleton(() => AddTestRewardBonus(repo))
      ..registerLazySingleton(() => GetCloudNodeUserId(repo));

    container = ProviderContainer(
      overrides: [
        cloudSessionMeterProvider.overrideWithValue(
          CloudSessionMeterImpl(local),
        ),
        admobAdapterProvider.overrideWith(FakeAdmobAdapter.new),
        connectStrategiesProvider.overrideWith((ref) {
          final meter = ref.watch(cloudSessionMeterProvider);
          return ConnectStrategies(
            cloud: CloudConnectStrategy(
              ref,
              meter,
              ssvPollBackoff: const [
                Duration.zero,
                Duration.zero,
                Duration.zero,
              ],
            ),
            local: LocalConnectStrategy(ref, meter),
          );
        }),
      ],
    );
    ads = container.read(admobAdapterProvider.notifier) as FakeAdmobAdapter;
    strategies = container.read(connectStrategiesProvider);
    host = FakeConnectionHost();
  });

  tearDown(() async {
    host.dispose();
    container.dispose();
    await sl.reset();
  });

  group('choosing a strategy', () {
    Config node(String importedFrom) =>
        const Config.empty().copyWith(importedFrom: importedFrom);

    test('cloud nodes get the cloud strategy', () {
      final strategy = strategies.forConfig(node(NodeSource.cloudTag));
      expect(strategy.source, NodeSource.cloud);
      expect(strategy, same(strategies.cloud));
    });

    test('imported and subscription nodes get the local strategy', () {
      for (final tag in ['local', 'sub:work', 'clipboard', '']) {
        expect(strategies.forConfig(node(tag)), same(strategies.local));
      }
    });
  });

  group('local nodes', () {
    test('never touch the quota or rewarded ads', () async {
      final strategy = strategies.local;
      expect(
        await strategy.beforeConnect(watchRewardedAd: false),
        ConnectGate.allowed,
      );
      expect(strategy.trafficLimit(watchRewardedAd: false), 0);
      expect(strategy.checksTunnelAfterAdStep, isFalse);
      final adStep = await strategy.afterTunnelUp(
        liveAttempt(),
        watchRewardedAd: false,
      );
      expect(adStep.passed, isTrue);

      strategy.onConnected(host);
      host.report(5000);
      host.report(90000);
      expect(strategy.isTrackingUsage, isFalse);
      strategy.onAppLeaving();
      expect(await strategy.beforeUserDisconnect(connected: true), isTrue);
      strategy.onStopping();
      strategy.onStopped();
      await settle();

      expect(repo.calls, isEmpty);
      expect(container.exists(cloudNodeProvider), isFalse);
      expect(ads.rewardedLoads, 0);
      expect(ads.rewardedShows, 0);
    });

    test('a leftover cloud marker is dropped before connecting', () async {
      local.sessionCounted = 777;
      await strategies.local.beforeConnect(watchRewardedAd: false);
      expect(local.sessionCounted, isNull);
    });

    test('a loaded interstitial is shown on disconnect', () async {
      final strategy = strategies.local;
      strategy.onConnected(host);
      expect(ads.interstitialLoads, 1);
      expect(ads.interstitialShows, 0);

      expect(await strategy.beforeUserDisconnect(connected: true), isTrue);
      expect(ads.interstitialShows, 1);
    });

    test('disconnects at once when no ad loaded', () async {
      ads.interstitialLoadSucceeds = false;
      final strategy = strategies.local;
      strategy.onConnected(host);
      expect(await strategy.beforeUserDisconnect(connected: true), isTrue);
      expect(ads.interstitialShows, 0);
    });

    test('no ad once the session is stopping', () async {
      final strategy = strategies.local;
      strategy.onConnected(host);
      strategy.onStopping();
      expect(await strategy.beforeUserDisconnect(connected: true), isTrue);
      expect(ads.interstitialShows, 0);
    });
  });

  group('cloud nodes', () {
    test('count only new bytes toward local remaining quota', () async {
      container.read(cloudNodeProvider);
      await settle();
      strategies.cloud.onConnected(host);
      host.report(100);
      await settle();
      host.report(250);
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 750);
      expect(strategies.cloud.isTrackingUsage, isTrue);
      expect(host.stops, 0);
    });

    test('disconnect refresh does not reset locally counted quota', () async {
      container.read(cloudNodeProvider);
      await settle();
      strategies.cloud.onConnected(host);
      host.report(250);
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 750);

      // Disconnect triggers onStopping() + onStopped() -> cloudNode.refresh().
      // Even when the server still reports 1000 remaining (fallback or cron
      // lag), remainingBytes stays at 750 instead of jumping back to 1000.
      strategies.cloud.onStopping();
      strategies.cloud.onStopped();
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 750);
    });

    test('stop the tunnel once the quota is used up', () async {
      container.read(cloudNodeProvider);
      await settle();
      final cloud = strategies.cloud;
      cloud.onConnected(host);
      host.report(600);
      await settle();
      expect(host.stops, 0);

      host.report(1200);
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 0);
      expect(host.stops, 1);
      expect(host.quotaExceeded, 1);
      expect(cloud.isTrackingUsage, isFalse);

      // Updates after the cutoff are ignored.
      host.report(1500);
      await settle();
      expect(host.stops, 1);
    });

    test('the native traffic limit zeroes local remaining quota', () async {
      container.read(cloudNodeProvider);
      await settle();
      strategies.cloud.onConnected(host);
      host.report(300);
      await settle();
      host.report(350, limitReached: true);
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 0);
      expect(host.stops, 1);
      expect(host.quotaExceeded, 1);
    });

    test('a restored session counts what was used while killed', () async {
      container.read(cloudNodeProvider);
      await settle();
      local.sessionCounted = 400;
      host.report(900);
      strategies.cloud.onConnected(host, restored: true);
      await settle();
      expect(container.read(cloudNodeProvider).remainingBytes, 500);
    });

    test(
      'trafficLimit uses bounded 15 MB allowance for rewarded ad when exhausted (never 1 byte)',
      () async {
        repo.remainingBytes = 0;
        container.read(cloudNodeProvider);
        await settle();
        final cloud = strategies.cloud;

        expect(
          cloud.trafficLimit(watchRewardedAd: true),
          CloudConnectStrategy.rewardedAdLoadingAllowanceBytes,
        );
        expect(cloud.trafficLimit(watchRewardedAd: true), greaterThan(1));
        expect(cloud.trafficLimit(watchRewardedAd: false), 1);
      },
    );

    test('the interstitial step passes without a rewarded ad', () async {
      final adStep = await strategies.cloud.afterTunnelUp(
        liveAttempt(),
        watchRewardedAd: false,
      );
      expect(adStep.passed, isTrue);
      expect(ads.interstitialShows, 1);
      expect(ads.rewardedLoads, 0);
    });

    test(
      'rewarded ad passes Appwrite userId to SSV and polls refresh until credited',
      () async {
        repo.remainingBytes = 0;
        container.read(cloudNodeProvider);
        await settle();
        // Credit bonus on the 2nd refresh poll after ad reward is earned.
        ads.onRewardedEarned = () {
          repo.creditSsvAfterRefreshes = 2;
        };

        final adStep = await strategies.cloud.afterTunnelUp(
          liveAttempt(),
          watchRewardedAd: true,
        );

        expect(adStep.passed, isTrue);
        expect(ads.rewardedLoads, 1);
        expect(ads.rewardedShows, 1);
        expect(ads.lastRewardedUserId, 'appwrite-user-123');
        expect(ads.lastRewardedCustomData, 'quota_bonus');
        expect(
          container.read(cloudNodeProvider).remainingBytes,
          FakeCloudNodeRepo.perAdBonusBytes,
        );
        expect(
          strategies.cloud.trafficLimit(watchRewardedAd: false),
          FakeCloudNodeRepo.perAdBonusBytes,
        );
      },
    );

    test(
      'rewarded ad returns rewardFailed when SSV bonus does not arrive in time',
      () async {
        repo.remainingBytes = 0;
        container.read(cloudNodeProvider);
        await settle();

        final adStep = await strategies.cloud.afterTunnelUp(
          liveAttempt(),
          watchRewardedAd: true,
        );

        expect(adStep.passed, isFalse);
        expect(adStep.error, ConnectionErrorCode.rewardFailed);
      },
    );

    test(
      'rewarded ad returns adNotCompleted when user closes before earning reward',
      () async {
        repo.remainingBytes = 0;
        ads.rewardedEarned = false;
        container.read(cloudNodeProvider);
        await settle();

        final adStep = await strategies.cloud.afterTunnelUp(
          liveAttempt(),
          watchRewardedAd: true,
        );

        expect(adStep.passed, isFalse);
        expect(adStep.error, ConnectionErrorCode.adNotCompleted);
      },
    );
  });
}
