import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/res/styles/app_theme.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/cdn_scan_progress_provider.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/info_screen/presention/views/status_screen.dart';
import 'package:vendervpn/src/info_screen/presention/views/utils/status_utils.dart';
import 'package:vendervpn/src/ip/domain/entities/ip_info.dart';
import 'package:vendervpn/src/ip/domain/repo/ip_repo.dart';
import 'package:vendervpn/src/ip/domain/usecase/get_ip_info.dart';
import 'package:vendervpn/src/ip/presention/adapter/ip_provider.dart';

class _StubIpRepo implements IpRepo {
  @override
  ResultFuture<IpInfo> fetchIpInfo({
    int? localHttpProxyPort,
    bool isTunnel = false,
  }) async => const Left(ServerFailure(message: 'stub', statusCode: 500));

  @override
  ResultFuture<String> ipToCountry([String? ip]) async =>
      const Left(ServerFailure(message: 'stub', statusCode: 500));
}

class _FakeConnectionAdapter extends ConnectionAdapter {
  int stopCalls = 0;

  @override
  ValueNotifier<VpnStatus> get status => ValueNotifier<VpnStatus>(VpnStatus());

  @override
  ConnectionState build() => const ConnectionStateConnecting();

  @override
  Future<void> stopConnection() async {
    stopCalls++;
  }
}

class _FakeIpSessionNotifier extends IpSessionNotifier {
  @override
  IpSessionState build() => const IpSessionState();
}

class _FakeConnectionModeNotifier extends ConnectionModeNotifier {
  @override
  ConnectionMode build() => ConnectionMode.normal;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    if (!sl.isRegistered<CacheHelper>()) {
      sl.registerSingleton<CacheHelper>(CacheHelper(prefs));
    }
    if (!sl.isRegistered<GetIpInfo>()) {
      sl.registerSingleton<GetIpInfo>(GetIpInfo(_StubIpRepo()));
    }
  });

  tearDownAll(() async {
    await sl.reset();
  });

  testWidgets(
    'StatusScreen shows Cancel button while connecting and calls stopConnection on tap',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeAdapter = _FakeConnectionAdapter();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectionAdapterProvider.overrideWith(() => fakeAdapter),
            ipSessionProvider.overrideWith(_FakeIpSessionNotifier.new),
            connectionModeProvider.overrideWith(
              _FakeConnectionModeNotifier.new,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatusScreen(
              status: StatusUtils('Connecting...', Status.connecting),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final cancelBtn = find.byKey(const Key('status_cancel_button'));
      expect(cancelBtn, findsOneWidget);
      expect(find.byKey(const Key('status_cdn_scan_card')), findsNothing);

      await tester.tap(cancelBtn);
      await tester.pump(const Duration(milliseconds: 100));

      expect(fakeAdapter.stopCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StatusScreen renders CDN scan visual feedback card, progress, and best IP while scanning',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeAdapter = _FakeConnectionAdapter();
      final container = ProviderContainer(
        overrides: [
          connectionAdapterProvider.overrideWith(() => fakeAdapter),
          ipSessionProvider.overrideWith(_FakeIpSessionNotifier.new),
          connectionModeProvider.overrideWith(_FakeConnectionModeNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      container.read(cdnScanProgressProvider.notifier).update(
        const CdnScanProgress(
          stage: CdnScanStage.delayVerification,
          scanned: 2,
          total: 6,
          bestResult: CdnScanResult(
            ip: '104.16.12.34',
            providerId: 'cloudflare',
            avgLatencyMs: 92,
            jitterMs: 4,
            lossPercent: 0,
            score: 10.0,
          ),
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatusScreen(
              status: StatusUtils('Connecting...', Status.connecting),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('status_cdn_scan_card')), findsOneWidget);
      expect(find.text('CDN'), findsOneWidget);
      expect(find.text('104.16.12.34 • 92 ms'), findsOneWidget);
      expect(find.text('Verifying tunnel latency (2/6)'), findsOneWidget);
      expect(find.byKey(const Key('status_cancel_button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
