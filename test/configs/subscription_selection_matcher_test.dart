import 'dart:convert';

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/subscription_item.dart';
import 'package:vendervpn/core/common/entities/subscription_user_info.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/stable_hash.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/configs/domain/repo/local_nodes_repo.dart';
import 'package:vendervpn/src/configs/domain/subscription_selection_matcher.dart';
import 'package:vendervpn/src/configs/domain/usecases/extract_node_links.dart';
import 'package:vendervpn/src/configs/domain/usecases/fetch_subscription.dart';
import 'package:vendervpn/src/configs/domain/usecases/fetch_subscription_info.dart';
import 'package:vendervpn/src/configs/domain/usecases/get_local_nodes.dart';
import 'package:vendervpn/src/configs/domain/usecases/get_subscriptions.dart';
import 'package:vendervpn/src/configs/domain/usecases/parse_node_links.dart';
import 'package:vendervpn/src/configs/domain/usecases/save_local_nodes.dart';
import 'package:vendervpn/src/configs/domain/usecases/save_subscriptions.dart';

Config _node({
  required String id,
  required String uri,
  required String remark,
  String address = '104.16.1.1',
  int port = 443,
  String importedFrom = 'sub:sub_1',
  int ping = -1,
  String? serverIp,
}) => Config(
  configjson: '{}',
  importedFrom: importedFrom,
  remark: remark,
  port: port,
  address: address,
  uri: uri,
  dateAdded: '2026-12-13T10:00:00Z',
  id: id,
  isSelected: false,
  ping: ping,
  serverIp: serverIp,
);

String _vmessUri(Map<String, dynamic> fields) =>
    'vmess://${base64.encode(utf8.encode(json.encode(fields)))}';

class _FakeLocalNodesRepo implements LocalNodesRepo {
  List<Config> storedNodes = <Config>[];
  List<SubscriptionItem> storedSubs = <SubscriptionItem>[];
  List<String> nextFetchedLinks = <String>[];
  List<Config> Function(List<String> links, String importedFrom, String? scope)?
  onParse;

  @override
  List<Config> cachedNodes() => List<Config>.from(storedNodes);

  @override
  ResultFuture<void> saveNodes(List<Config> nodes) async {
    storedNodes = List<Config>.from(nodes);
    return const Right(null);
  }

  @override
  List<SubscriptionItem> cachedSubscriptions() =>
      List<SubscriptionItem>.from(storedSubs);

  @override
  ResultFuture<void> saveSubscriptions(List<SubscriptionItem> subs) async {
    storedSubs = List<SubscriptionItem>.from(subs);
    return const Right(null);
  }

  @override
  List<String> extractLinks(String raw) => raw.split('\n');

  @override
  ResultFuture<List<Config>> parseLinks({
    required List<String> links,
    required String importedFrom,
    String? idScope,
  }) async {
    if (onParse != null) {
      return Right(onParse!(links, importedFrom, idScope));
    }
    return Right([
      for (final raw in links)
        _node(
          id:
              idScope != null
                  ? 'local_${stableHashHex('$idScope|$raw')}'
                  : 'local_${stableHashHex(raw)}',
          uri: raw,
          remark: Uri.decodeComponent(raw.split('#').last),
          address: Uri.parse(raw).host,
          port: Uri.parse(raw).port == 0 ? 443 : Uri.parse(raw).port,
          importedFrom: importedFrom,
        ),
    ]);
  }

  @override
  ResultFuture<SubscriptionFetch> fetchSubscription(String url) async =>
      Right((links: nextFetchedLinks, userInfo: null));

  @override
  ResultFuture<SubscriptionUserInfo?> fetchSubscriptionInfo(String url) async =>
      const Right(null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sharedUuid = '11111111-2222-3333-4444-555555555555';

  group('SubscriptionSelectionMatcher (non-UUID cascade)', () {
    test(
      'matches VLESS node across remark-only change even when all nodes share the same UUID and CDN IP',
      () {
        final deOld = _node(
          id: 'old_de',
          uri:
              'vless://$sharedUuid@104.16.1.1:443?type=ws&path=%2Fde#DE%2050GB',
          remark: 'DE 50GB',
        );
        final nlNew = _node(
          id: 'new_nl',
          uri:
              'vless://$sharedUuid@104.16.1.1:443?type=ws&path=%2Fnl#NL%2048GB',
          remark: 'NL 48GB',
        );
        final deNew = _node(
          id: 'new_de',
          uri:
              'vless://$sharedUuid@104.16.1.1:443?type=ws&path=%2Fde#DE%2048GB',
          remark: 'DE 48GB',
        );

        final matched = SubscriptionSelectionMatcher.matchRefreshedNode(
          deOld,
          [nlNew, deNew],
        );
        expect(matched?.id, 'new_de');
      },
    );

    test('matches VMess node across ps-remark change with shared UUID', () {
      final oldVmess = _node(
        id: 'vm_old',
        uri: _vmessUri({
          'v': '2',
          'ps': 'Germany 1 (50GB)',
          'add': 'de.example.com',
          'port': '443',
          'id': sharedUuid,
          'net': 'ws',
          'path': '/ws-de',
        }),
        remark: 'Germany 1 (50GB)',
        address: 'de.example.com',
      );
      final otherVmess = _node(
        id: 'vm_nl',
        uri: _vmessUri({
          'v': '2',
          'ps': 'Netherlands 1 (48GB)',
          'add': 'nl.example.com',
          'port': '443',
          'id': sharedUuid,
          'net': 'ws',
          'path': '/ws-nl',
        }),
        remark: 'Netherlands 1 (48GB)',
        address: 'nl.example.com',
      );
      final refreshedVmess = _node(
        id: 'vm_de_new',
        uri: _vmessUri({
          'path': '/ws-de',
          'net': 'ws',
          'id': sharedUuid,
          'port': '443',
          'add': 'de.example.com',
          'ps': 'Germany 1 (48GB)',
          'v': '2',
        }),
        remark: 'Germany 1 (48GB)',
        address: 'de.example.com',
      );

      final matched = SubscriptionSelectionMatcher.matchRefreshedNode(
        oldVmess,
        [otherVmess, refreshedVmess],
      );
      expect(matched?.id, 'vm_de_new');
    });

    test('matches by unique exact remark when provider rotates IP/host', () {
      final oldDe = _node(
        id: 'old_de',
        uri: 'vless://$sharedUuid@1.1.1.1:443?type=ws#Germany%20Pro',
        remark: 'Germany Pro',
        address: '1.1.1.1',
      );
      final nl = _node(
        id: 'new_nl',
        uri: 'vless://$sharedUuid@2.2.2.2:443?type=ws#Netherlands%20Pro',
        remark: 'Netherlands Pro',
        address: '2.2.2.2',
      );
      final rotatedDe = _node(
        id: 'new_de',
        uri: 'vless://$sharedUuid@3.3.3.3:8443?type=ws#Germany%20Pro',
        remark: 'Germany Pro',
        address: '3.3.3.3',
        port: 8443,
      );

      final matched = SubscriptionSelectionMatcher.matchRefreshedNode(
        oldDe,
        [nl, rotatedDe],
      );
      expect(matched?.id, 'new_de');
    });

    test(
      'matches unique address:port+protocol, but skips ambiguous shared CDN edges',
      () {
        final oldUnique = _node(
          id: 'old_u',
          uri: 'vless://$sharedUuid@de-direct.example.com:2053?fp=chrome#Old',
          remark: 'Old',
          address: 'de-direct.example.com',
          port: 2053,
        );
        final other = _node(
          id: 'other',
          uri: 'vless://$sharedUuid@fr-direct.example.com:2053?fp=chrome#FR',
          remark: 'FR',
          address: 'fr-direct.example.com',
          port: 2053,
        );
        final renamedUnique = _node(
          id: 'new_u',
          uri:
              'vless://$sharedUuid@de-direct.example.com:2053?fp=firefox#Renamed',
          remark: 'Renamed',
          address: 'de-direct.example.com',
          port: 2053,
        );
        expect(
          SubscriptionSelectionMatcher.matchRefreshedNode(oldUnique, [
            other,
            renamedUnique,
          ])?.id,
          'new_u',
        );

        // When multiple nodes share the same CDN edge & remark changed, falls back
        // deterministically to candidates.first (staying in same subscription).
        final oldCdn = _node(
          id: 'old_cdn',
          uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fold#Removed',
          remark: 'Removed',
          address: '104.16.1.1',
        );
        final cdn1 = _node(
          id: 'cdn_1',
          uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fa#A',
          remark: 'A',
          address: '104.16.1.1',
        );
        final cdn2 = _node(
          id: 'cdn_2',
          uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fb#B',
          remark: 'B',
          address: '104.16.1.1',
        );
        expect(
          SubscriptionSelectionMatcher.matchRefreshedNode(oldCdn, [
            cdn1,
            cdn2,
          ])?.id,
          'cdn_1',
        );
      },
    );

    test('carryOverPings preserves latency across remark-only refresh', () {
      final oldDe = _node(
        id: 'old_de',
        uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fde#DE%2050GB',
        remark: 'DE 50GB',
        ping: 84,
        serverIp: '198.51.100.10',
      );
      final newDe = _node(
        id: 'new_de',
        uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fde#DE%2048GB',
        remark: 'DE 48GB',
      );

      final enriched = SubscriptionSelectionMatcher.carryOverPings(
        [oldDe],
        [newDe],
      );
      expect(enriched.single.ping, 84);
      expect(enriched.single.serverIp, '198.51.100.10');
    });
  });

  group('LocalConfigsList subscription refresh & delete selection', () {
    late CacheHelper cache;
    late _FakeLocalNodesRepo repo;
    late ProviderContainer container;
    late SubscriptionItem sub;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      cache = CacheHelper(prefs);
      repo = _FakeLocalNodesRepo();

      sub = SubscriptionItem(
        id: 'sub_abc',
        name: 'MySub',
        url: 'https://sub.example.com/u1',
        intervalHours: 24,
        lastUpdated: DateTime.now(),
      );
      repo.storedSubs = [sub];

      final manualNode = _node(
        id: 'manual_1',
        uri: 'vless://aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee@9.9.9.9:443#Manual',
        remark: 'Manual',
        address: '9.9.9.9',
        importedFrom: 'clipboard',
      );
      final subNode1 = _node(
        id:
            'local_${stableHashHex('sub:sub_abc|vless://$sharedUuid@104.16.1.1:443?path=%2Fnl#NL%2050GB')}',
        uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fnl#NL%2050GB',
        remark: 'NL 50GB',
        importedFrom: 'sub:sub_abc',
        ping: 120,
      );
      final subNode2 = _node(
        id:
            'local_${stableHashHex('sub:sub_abc|vless://$sharedUuid@104.16.1.1:443?path=%2Fde#DE%2050GB')}',
        uri: 'vless://$sharedUuid@104.16.1.1:443?path=%2Fde#DE%2050GB',
        remark: 'DE 50GB',
        importedFrom: 'sub:sub_abc',
        ping: 65,
      );
      repo.storedNodes = [manualNode, subNode1, subNode2];

      sl
        ..registerLazySingleton<CacheHelper>(() => cache)
        ..registerLazySingleton(() => GetLocalNodes(repo))
        ..registerLazySingleton(() => SaveLocalNodes(repo))
        ..registerLazySingleton(() => ParseNodeLinks(repo))
        ..registerLazySingleton(() => ExtractNodeLinks(repo))
        ..registerLazySingleton(() => FetchSubscription(repo))
        ..registerLazySingleton(() => FetchSubscriptionInfo(repo))
        ..registerLazySingleton(() => GetSubscriptions(repo))
        ..registerLazySingleton(() => SaveSubscriptions(repo));

      container = ProviderContainer();
      container.read(localConfigsListProvider);
      await container
          .read(currentConfigProvider.notifier)
          .setCurrentConfig(subNode2);
    });

    tearDown(() async {
      container.dispose();
      await sl.reset();
    });

    test(
      'refreshing subscription repoints to remark-updated node and preserves ping instead of jumping to manual node',
      () async {
        repo.nextFetchedLinks = [
          'vless://$sharedUuid@104.16.1.1:443?path=%2Fnl#NL%2047GB',
          'vless://$sharedUuid@104.16.1.1:443?path=%2Fde#DE%2047GB',
        ];

        await container
            .read(localConfigsListProvider.notifier)
            .refreshSubscription(sub);

        final selected = container.read(currentConfigProvider);
        expect(selected, isNotNull);
        expect(selected!.importedFrom, 'sub:sub_abc');
        expect(selected.remark, 'DE 47GB');
        expect(selected.ping, 65);
        expect(cache.id, selected.id);
      },
    );

    test(
      'removing the selected node upstream stays in the same subscription instead of jumping to unrelated local node',
      () async {
        repo.nextFetchedLinks = [
          'vless://$sharedUuid@104.16.1.1:443?path=%2Ffr#FR%2047GB',
        ];

        await container
            .read(localConfigsListProvider.notifier)
            .refreshSubscription(sub);

        final selected = container.read(currentConfigProvider);
        expect(selected, isNotNull);
        expect(selected!.importedFrom, 'sub:sub_abc');
        expect(selected.remark, 'FR 47GB');
        expect(cache.id, selected.id);
      },
    );

    test(
      'deleting the subscription switches to remaining local node, then cloud, then null',
      () async {
        await container
            .read(localConfigsListProvider.notifier)
            .removeSubscriptionAndNodes(sub);

        expect(container.read(currentConfigProvider)?.id, 'manual_1');

        final cloudNode = _node(
          id: 'cloud_1',
          uri: 'vless://cccccccc-0000-0000-0000-000000000001@1.2.3.4:443#Cloud',
          remark: 'Cloud',
          address: '1.2.3.4',
          importedFrom: 'cloud',
        );
        container
            .read(currentConfigsListProvider.notifier)
            .setConfigs([cloudNode]);

        await container
            .read(localConfigsListProvider.notifier)
            .removeConfig('manual_1');
        expect(container.read(currentConfigProvider)?.id, 'cloud_1');
      },
    );
  });
}
