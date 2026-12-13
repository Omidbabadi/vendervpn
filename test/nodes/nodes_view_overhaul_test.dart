import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/subscription_item.dart';
import 'package:vendervpn/core/res/styles/app_theme.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/home/presentation/views/widgets/config_tile.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/cloud_location_tile.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/fastest_server_card.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/subscription_expansion_card.dart';

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SizedBox(width: 320, child: child)),
    ),
  );
}

Config _sampleConfig({
  String id = 'n1',
  String remark = 'Germany Frankfurt VLESS',
  String importedFrom = 'clipboard',
  int? ping = 64,
}) {
  return Config(
    configjson: '{}',
    importedFrom: importedFrom,
    remark: remark,
    port: 443,
    address: 'de.example.com',
    uri: 'vless://11111111-1111-1111-1111-111111111111@de.example.com:443#DE',
    dateAdded: '2026-12-13T00:00:00Z',
    id: id,
    isSelected: false,
    ping: ping,
    country: 'DE',
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    if (!sl.isRegistered<CacheHelper>()) {
      sl.registerSingleton<CacheHelper>(CacheHelper(prefs));
    }
  });

  tearDownAll(() async {
    await sl.reset();
  });

  testWidgets(
    'ConfigTile uses a single dropdown menu for local node actions instead of inline edit/delete icons',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          ConfigTile(
            config: _sampleConfig(),
            isConnected: false,
            isLocal: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Inline edit/delete icon buttons are gone; replaced by one overflow button.
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);

      // Opening the dropdown reveals Ping, Copy, Edit, and Delete.
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.network_check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'CloudLocationTile exposes ping and scan mode actions inside its dropdown menu',
    (tester) async {
      var pingTapped = false;
      var scanModeTapped = false;
      final group = CloudLocationGroup(
        countryCode: 'US',
        countryName: 'United States',
        flagEmoji: '🇺🇸',
        nodes: [_sampleConfig(importedFrom: 'cloud', ping: 82)],
        bestPingMs: 82,
      );

      await tester.pumpWidget(
        _wrap(
          CloudLocationTile(
            group: group,
            isConnectedHere: false,
            isSelected: true,
            isTesting: false,
            isBusy: false,
            onTap: () {},
            onTestPing: () => pingTapped = true,
            onLongPress: () => scanModeTapped = true,
            isAggressiveMode: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('United States'), findsOneWidget);
      expect(find.text('CDN+'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.radar_rounded));
      await tester.pumpAndSettle();
      expect(scanModeTapped, isTrue);

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.network_check_rounded));
      await tester.pumpAndSettle();
      expect(pingTapped, isTrue);
    },
  );

  testWidgets(
    'SubscriptionExpansionCard moves refresh/delete into a dropdown and avoids duplicate sub badges on child tiles',
    (tester) async {
      final sub = SubscriptionItem(
        id: 'sub1',
        name: 'MySub',
        url: 'https://example.com/sub',
        intervalHours: 6,
        lastUpdated: DateTime(2026, 12, 13),
      );
      final childNode = _sampleConfig(
        id: 's1',
        remark: 'Sub Node 1',
        importedFrom: 'sub:sub1',
      );

      await tester.pumpWidget(
        _wrap(
          SubscriptionExpansionCard(
            groupKey: 'sub:sub1',
            name: sub.name,
            subscription: sub,
            nodes: [childNode],
            isExpanded: true,
            isConnected: false,
            surfaceColor: Colors.white,
            textColor: Colors.black,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header refresh/delete are inside the dropdown, not inline.
      expect(find.byIcon(Icons.refresh_rounded), findsNothing);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      // 1 dropdown on the subscription header + 1 dropdown on the child ConfigTile.
      expect(find.byIcon(Icons.more_vert_rounded), findsNWidgets(2));
      // Subscription name appears only once (in the card header), not duplicated on the child tile.
      expect(find.text('MySub'), findsOneWidget);
    },
  );

  testWidgets(
    'FastestServerCard renders compactly without overflow on 320px width',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          FastestServerCard(
            fastestNode: _sampleConfig(importedFrom: 'cloud', ping: 48),
            isAutoConnecting: false,
            isConnected: false,
            isSelected: false,
            onTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FastestServerCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
