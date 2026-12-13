import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_local_datasrc.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/local_quota_ledger.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/add_test_reward_bonus.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cached_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cloud_node_user_id.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/reprovision_cloud_node.dart';
import 'package:vendervpn/src/cloud_node/presention/adapter/cloud_node_adapter.dart';

import '../helpers/fakes.dart';

class _ConfigurableCloudNodeRepo extends FakeCloudNodeRepo {
  _ConfigurableCloudNodeRepo({
    super.totalBytes = 500,
    super.remainingBytes = 500,
    this.configVersion = 0,
    this.autoAdvanceFallbackResetAt = false,
  });

  int configVersion;
  DateTime? lastResetAt;
  bool autoAdvanceFallbackResetAt;
  int _tick = 0;

  @override
  CloudNodeProfile get current {
    final reset =
        autoAdvanceFallbackResetAt
            ? DateTime.utc(2026, 12, 13, 10, 0, ++_tick)
            : lastResetAt;
    return CloudNodeProfile(
      remainingBytes: remainingBytes,
      totalBytes: totalBytes,
      v2rayLinks: v2rayLinks,
      configVersion: configVersion,
      fetchedAt: DateTime.utc(2026, 12, 13, 10, 0),
      bonusQuotaBytes: bonusQuotaBytes,
      lastResetAt: reset,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalQuotaLedger pure logic', () {
    test('aligns day key to Asia/Tehran midnight (20:30 UTC), not UTC midnight', () {
      // 20:29:59Z = 23:59:59 Tehran (+03:30)
      expect(
        LocalQuotaLedger.tehranDayKey(DateTime.utc(2026, 12, 13, 20, 29, 59)),
        '2026-12-13',
      );
      // 20:30:00Z = 00:00:00 next day in Tehran (+03:30)
      expect(
        LocalQuotaLedger.tehranDayKey(DateTime.utc(2026, 12, 13, 20, 30, 0)),
        '2026-12-14',
      );
    });

    test('never double-counts when 3x-ui sync-traffic-cron catches up', () {
      final now = DateTime.utc(2026, 12, 13, 10, 0);
      final resetAt = DateTime.utc(2026, 12, 12, 20, 30);
      CloudNodeProfile serverProfile(int serverUsed) => CloudNodeProfile(
        remainingBytes: 500 - serverUsed,
        totalBytes: 500,
        v2rayLinks: const ['vless://a@104.16.1.1:443#N1'],
        configVersion: 1,
        fetchedAt: now,
        lastResetAt: resetAt,
      );

      var ledger = LocalQuotaLedger.empty(now);
      // Initial server load: 0 used / 500 total
      var step = ledger.reconcileServer(serverProfile(0), now: now, userId: 'u1');
      ledger = step.ledger;
      var profile = step.profile;
      expect(profile.remainingBytes, 500);

      // Session 1 uses 40 MB
      step = ledger.recordDelta(profile, 40, now: now, userId: 'u1');
      ledger = step.ledger;
      profile = step.profile;
      expect(profile.remainingBytes, 460);
      expect(ledger.usedBytes, 40);

      // Disconnect refresh before sync-traffic-cron runs: server still reports 0 used
      step = ledger.reconcileServer(serverProfile(0), now: now, userId: 'u1');
      ledger = step.ledger;
      profile = step.profile;
      expect(profile.remainingBytes, 460);
      expect(ledger.usedBytes, 40);

      // sync-traffic-cron catches up with 41 MB (payload + TLS overhead):
      // watermark snaps to 41 MB instead of adding 41 + 40.
      step = ledger.reconcileServer(serverProfile(41), now: now, userId: 'u1');
      ledger = step.ledger;
      profile = step.profile;
      expect(profile.remainingBytes, 459);
      expect(ledger.usedBytes, 41);

      // Session 2 uses 30 MB -> 41 + 30 = 71 MB (NOT 41 + 40 + 30 = 111 MB)
      step = ledger.recordDelta(profile, 30, now: now, userId: 'u1');
      ledger = step.ledger;
      profile = step.profile;
      expect(profile.remainingBytes, 429);
      expect(ledger.usedBytes, 71);

      // Next sync-traffic-cron writes 72 MB -> snaps cleanly to 72 MB
      step = ledger.reconcileServer(serverProfile(72), now: now, userId: 'u1');
      ledger = step.ledger;
      profile = step.profile;
      expect(profile.remainingBytes, 428);
      expect(ledger.usedBytes, 72);
    });

    test('preserves full rewarded-ad bonus even after tick overshoot', () {
      final now = DateTime.utc(2026, 12, 13, 12, 0);
      final initial = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 500,
        v2rayLinks: const ['vless://a@104.16.1.1:443#N1'],
        configVersion: 1,
        fetchedAt: now,
      );

      var ledger = LocalQuotaLedger.empty(now);
      // Overshoot tick (700 > 500) must clamp local used to totalBytes (500)
      var step = ledger.recordDelta(initial, 700, now: now);
      ledger = step.ledger;
      expect(step.profile.remainingBytes, 0);
      expect(ledger.usedBytes, 500);

      // Rewarded ad SSV adds +500 MB bonus (totalBytes: 500 -> 1000)
      final withBonus = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 1000,
        bonusQuotaBytes: 500,
        v2rayLinks: const ['vless://a@104.16.1.1:443#N1'],
        configVersion: 1,
        fetchedAt: now,
      );
      step = ledger.reconcileServer(withBonus, now: now);
      expect(step.profile.remainingBytes, 500);
      expect(step.ledger.usedBytes, 500);
    });

    test('resets on live 3x-ui lastResetAt advance, but ignores fallback lastResetAt churn', () {
      final now = DateTime.utc(2026, 12, 13, 12, 0);

      // Fallback profile (configVersion == 0): lastResetAt changes on every call
      final fallback1 = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 500,
        v2rayLinks: const ['vless://fb@104.16.1.1:443#FB'],
        configVersion: 0,
        fetchedAt: now,
        lastResetAt: DateTime.utc(2026, 12, 13, 12, 0, 1),
      );
      final fallback2 = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 500,
        v2rayLinks: const ['vless://fb@104.16.1.1:443#FB'],
        configVersion: 0,
        fetchedAt: now,
        lastResetAt: DateTime.utc(2026, 12, 13, 12, 5, 0),
      );

      var ledger = LocalQuotaLedger.empty(now);
      var step = ledger.reconcileServer(fallback1, now: now);
      step = step.ledger.recordDelta(step.profile, 180, now: now);
      step = step.ledger.reconcileServer(fallback2, now: now);
      expect(step.profile.remainingBytes, 320);
      expect(step.ledger.usedBytes, 180);

      // Live 3x-ui profile (configVersion >= 1): lastResetAt advancing resets local ledger
      final live1 = CloudNodeProfile(
        remainingBytes: 300,
        totalBytes: 500,
        v2rayLinks: const ['vless://live@104.16.1.1:443#L'],
        configVersion: 1,
        fetchedAt: now,
        lastResetAt: DateTime.utc(2026, 12, 12, 20, 30),
      );
      final liveReset = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 500,
        v2rayLinks: const ['vless://live@104.16.1.1:443#L'],
        configVersion: 1,
        fetchedAt: now,
        lastResetAt: DateTime.utc(2026, 12, 13, 12, 10),
      );

      step = LocalQuotaLedger.empty(now).reconcileServer(live1, now: now);
      step = step.ledger.recordDelta(step.profile, 100, now: now);
      expect(step.ledger.usedBytes, 300);

      step = step.ledger.reconcileServer(liveReset, now: now);
      expect(step.profile.remainingBytes, 500);
      expect(step.ledger.usedBytes, 0);
    });

    test('resets when bound user ID changes', () {
      final now = DateTime.utc(2026, 12, 13, 12, 0);
      final profile = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 500,
        v2rayLinks: const ['vless://a@104.16.1.1:443#A'],
        configVersion: 1,
        fetchedAt: now,
      );

      var step = LocalQuotaLedger.empty(now).reconcileServer(
        profile,
        now: now,
        userId: 'user-old',
      );
      step = step.ledger.recordDelta(
        step.profile,
        250,
        now: now,
        userId: 'user-old',
      );
      expect(step.ledger.usedBytes, 250);

      step = step.ledger.reconcileServer(
        profile,
        now: now,
        userId: 'user-new',
      );
      expect(step.profile.remainingBytes, 500);
      expect(step.ledger.usedBytes, 0);
      expect(step.ledger.boundUserId, 'user-new');
    });
  });

  group('CloudNodeAdapter persisted daily ledger', () {
    late DateTime currentTime;
    late _ConfigurableCloudNodeRepo repo;
    late CloudNodeLocalDatasrcImpl localDatasrc;

    Future<ProviderContainer> createContainer() async {
      final container = ProviderContainer(
        overrides: [
          cloudNodeClockProvider.overrideWithValue(() => currentTime),
        ],
      );
      return container;
    }

    setUp(() async {
      currentTime = DateTime.utc(2026, 12, 13, 12, 0);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      localDatasrc = CloudNodeLocalDatasrcImpl(CacheHelper(prefs));
      await localDatasrc.saveBoundUserId('user-1');

      repo = _ConfigurableCloudNodeRepo(
        totalBytes: 500,
        remainingBytes: 500,
        configVersion: 0,
        autoAdvanceFallbackResetAt: true,
      );

      sl
        ..registerLazySingleton<CloudNodeLocalDatasrc>(() => localDatasrc)
        ..registerLazySingleton(() => GetCachedCloudNodeProfile(repo))
        ..registerLazySingleton(() => EnsureCloudNodeProfile(repo))
        ..registerLazySingleton(() => ReprovisionCloudNode(repo))
        ..registerLazySingleton(() => AddTestRewardBonus(repo))
        ..registerLazySingleton(() => GetCloudNodeUserId(repo));
    });

    tearDown(() async {
      await sl.reset();
    });

    test(
      'survives disconnect refresh AND cold app restart in fallback mode, then resets at Tehran midnight',
      () async {
        final c1 = await createContainer();
        c1.read(cloudNodeProvider);
        await settle();
        expect(c1.read(cloudNodeProvider).remainingBytes, 500);

        // Consume 120 bytes during session, then trigger disconnect refresh
        c1.read(cloudNodeProvider.notifier).addLocalUsage(120);
        expect(c1.read(cloudNodeProvider).remainingBytes, 380);

        await c1.read(cloudNodeProvider.notifier).refresh();
        expect(c1.read(cloudNodeProvider).remainingBytes, 380);
        await settle();
        expect(localDatasrc.dailyUsageLedger?.usedBytes, 120);
        c1.dispose();

        // Cold app restart on the same Tehran day (23:59:59 Tehran = 20:29:59Z)
        currentTime = DateTime.utc(2026, 12, 13, 20, 29, 59);
        final c2 = await createContainer();
        // Even before microtask refresh completes, first frame shows 380!
        expect(c2.read(cloudNodeProvider).remainingBytes, 380);
        await settle();
        expect(c2.read(cloudNodeProvider).remainingBytes, 380);

        // Cross Tehran midnight (00:00:00 Tehran = 20:30:00Z)
        currentTime = DateTime.utc(2026, 12, 13, 20, 30, 0);
        await c2.read(cloudNodeProvider.notifier).refresh();
        expect(c2.read(cloudNodeProvider).remainingBytes, 500);
        expect(localDatasrc.dailyUsageLedger?.usedBytes, 0);
        expect(localDatasrc.dailyUsageLedger?.tehranDay, '2026-12-14');
        c2.dispose();
      },
    );

    test(
      'syncs up to 3x-ui server usage without double-counting and resets on server lastResetAt advance',
      () async {
        repo
          ..configVersion = 1
          ..autoAdvanceFallbackResetAt = false
          ..lastResetAt = DateTime.utc(2026, 12, 12, 20, 30);

        final c = await createContainer();
        c.read(cloudNodeProvider);
        await settle();

        // Session 1 uses 40 -> disconnect before cron sync (server still 500)
        c.read(cloudNodeProvider.notifier).addLocalUsage(40);
        await c.read(cloudNodeProvider.notifier).refresh();
        expect(c.read(cloudNodeProvider).remainingBytes, 460);

        // Cron polls 3x-ui: server reports 41 used (459 left)
        repo.remainingBytes = 459;
        await c.read(cloudNodeProvider.notifier).refresh();
        expect(c.read(cloudNodeProvider).remainingBytes, 459);

        // Session 2 uses 30 -> 459 - 30 = 429 left (71 used, NOT 111)
        c.read(cloudNodeProvider.notifier).addLocalUsage(30);
        expect(c.read(cloudNodeProvider).remainingBytes, 429);

        // Server performs a daily reset (advances lastResetAt, remaining = 500)
        repo
          ..remainingBytes = 500
          ..lastResetAt = DateTime.utc(2026, 12, 13, 12, 5);
        await c.read(cloudNodeProvider.notifier).refresh();
        expect(c.read(cloudNodeProvider).remainingBytes, 500);
        expect(localDatasrc.dailyUsageLedger?.usedBytes, 0);
        c.dispose();
      },
    );
  });
}
