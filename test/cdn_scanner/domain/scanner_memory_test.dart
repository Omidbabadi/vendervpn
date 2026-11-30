import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/subnet_health.dart';

void main() {
  final now = DateTime(2026, 11, 30, 12);

  group('SubnetHealth', () {
    test('subnetOf drops the host octet', () {
      expect(SubnetHealth.subnetOf('104.16.1.37'), '104.16.1');
    });

    test('is blocked after repeated failures with no pass', () {
      var health = const SubnetHealth(subnet: '104.16.1');
      for (var i = 0; i < SubnetHealth.blockAfterFailures; i++) {
        expect(health.isBlocked(now), isFalse);
        health = health.recordFailure(now);
      }

      expect(health.isBlocked(now), isTrue);
    });

    test('is retried once the block period has passed', () {
      var health = const SubnetHealth(subnet: '104.16.1');
      for (var i = 0; i < SubnetHealth.blockAfterFailures; i++) {
        health = health.recordFailure(now);
      }

      final later = now.add(SubnetHealth.blockDuration);

      expect(health.isBlocked(later), isFalse);
    });

    test('a pass resets the failure streak and unblocks', () {
      var health = const SubnetHealth(subnet: '104.16.1');
      for (var i = 0; i < SubnetHealth.blockAfterFailures; i++) {
        health = health.recordFailure(now);
      }

      health = health.recordPass();

      expect(health.failures, 0);
      expect(health.isBlocked(now), isFalse);
    });

    test('a subnet that has ever passed is not blocked by later failures', () {
      var health = const SubnetHealth(subnet: '104.16.1').recordPass();
      for (var i = 0; i < SubnetHealth.blockAfterFailures + 2; i++) {
        health = health.recordFailure(now);
      }

      expect(health.isBlocked(now), isFalse);
    });

    test('survives a cache round trip', () {
      final health = const SubnetHealth(
        subnet: '104.16.1',
      ).recordFailure(now);

      expect(SubnetHealth.fromCache(health.toCache()), health);
    });
  });

  group('KnownGoodIp', () {
    test('a scoped entry only applies to its own SNI', () {
      final entry = KnownGoodIp(ip: '1.1.1.1', sni: 'a.com', confirmedAt: now);

      expect(entry.appliesTo('a.com'), isTrue);
      expect(entry.appliesTo('b.com'), isFalse);
    });

    test('an entry saved before SNI tracking applies to any SNI', () {
      final legacy = KnownGoodIp.fromCache({'ip': '1.1.1.1'});

      expect(legacy.sni, isEmpty);
      expect(legacy.appliesTo('anything.com'), isTrue);
    });

    test('expires after the ttl', () {
      final entry = KnownGoodIp(ip: '1.1.1.1', sni: 'a.com', confirmedAt: now);
      const ttl = Duration(days: 3);

      expect(entry.isExpired(ttl, now.add(const Duration(days: 2))), isFalse);
      expect(entry.isExpired(ttl, now.add(const Duration(days: 4))), isTrue);
    });

    test('survives a cache round trip', () {
      final entry = KnownGoodIp(ip: '1.1.1.1', sni: 'a.com', confirmedAt: now);

      expect(KnownGoodIp.fromCache(entry.toCache()), entry);
    });
  });
}
