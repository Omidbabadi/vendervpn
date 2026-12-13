import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CacheHelper corrupt JSON resilience', () {
    test('returns null for corrupt map entries instead of throwing', () async {
      SharedPreferences.setMockInitialValues({
        'cloud_node_profile': '{not valid json',
        'cloud_daily_usage_ledger': '{broken ledger',
        'cloud_quota_snapshot_v2': '["list_instead_of_map"]',
        'cloud_usage_outbox': '12345',
        'cloud_usage_quota': '{{{broken',
        'node_country_cache_v3': '{bad',
      });
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheHelper(prefs);

      expect(cache.cloudNodeProfile, isNull);
      expect(cache.cloudDailyUsageLedger, isNull);
      expect(cache.cloudQuotaSnapshot, isNull);
      expect(cache.cloudUsageOutbox, isNull);
      expect(cache.cloudUsageQuota, isNull);
      expect(cache.nodeCountryMap, isEmpty);
    });

    test('skips corrupt entries in configs and localConfigs lists', () async {
      final validEntry = json.encode({'id': 'node-1', 'uri': 'vless://ok'});
      SharedPreferences.setMockInitialValues({
        'configs': ['{corrupt', '"not_a_map"', validEntry],
        'local_configs': ['[1,2,3]', validEntry, 'truncated{'],
      });
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheHelper(prefs);

      expect(cache.configs, hasLength(1));
      expect(cache.configs.first['id'], 'node-1');
      expect(cache.localConfigs, hasLength(1));
      expect(cache.localConfigs.first['id'], 'node-1');
    });

    test('migrates legacy plain-URL subscriptions with deterministic IDs', () async {
      SharedPreferences.setMockInitialValues({
        'subscription_urls': ['https://example.com/sub/alpha'],
      });
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheHelper(prefs);

      final subs1 = cache.subscriptions;
      final subs2 = cache.subscriptions;
      expect(subs1, hasLength(1));
      expect(subs1.first['id'], subs2.first['id']);
      expect(subs1.first['id'], startsWith('sub_'));
      expect(subs1.first['name'], 'example.com');
    });

    test('clearId removes the persisted selected node id', () async {
      SharedPreferences.setMockInitialValues({'url': 'node-123'});
      final prefs = await SharedPreferences.getInstance();
      final cache = CacheHelper(prefs);

      expect(cache.id, 'node-123');
      await cache.clearId();
      expect(cache.id, isNull);
    });
  });
}
