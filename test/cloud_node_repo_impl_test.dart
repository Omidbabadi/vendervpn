import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_local_datasrc.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_remote_datasrc.dart';
import 'package:vendervpn/src/cloud_node/data/repo/cloud_node_repo_impl.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/local_quota_ledger.dart';

class _InMemoryCloudLocal implements CloudNodeLocalDatasrc {
  _InMemoryCloudLocal();

  @override
  CloudNodeProfile? snapshot;

  @override
  String? boundUserId;

  @override
  LocalQuotaLedger? dailyUsageLedger;

  @override
  Future<void> saveSnapshot(CloudNodeProfile profile) async {
    snapshot = profile;
  }

  @override
  Future<void> saveBoundUserId(String? userId) async {
    boundUserId = userId;
  }

  @override
  Future<void> saveDailyUsageLedger(LocalQuotaLedger? ledger) async {
    dailyUsageLedger = ledger;
  }
}

class _FakeCloudRemote implements CloudNodeRemoteDatasrc {
  String userId = 'user-1';
  int signInCalls = 0;
  int provisionCalls = 0;
  int fetchCachedRowCalls = 0;

  Future<CloudNodeProfile> Function()? onProvision;
  Future<CloudNodeProfile> Function(String userId)? onFetchCachedRow;
  Object? signInError;

  @override
  Future<String> ensureSignedIn() async {
    signInCalls++;
    final err = signInError;
    if (err != null) throw err;
    return userId;
  }

  @override
  Future<CloudNodeProfile> provisionOrFetch() async {
    provisionCalls++;
    if (onProvision != null) return onProvision!();
    return CloudNodeProfile(
      remainingBytes: 500,
      totalBytes: 1000,
      v2rayLinks: const ['vless://provisioned@104.16.1.1:443#N1'],
      configVersion: 1,
      fetchedAt: DateTime.now(),
      bonusQuotaBytes: 100,
    );
  }

  @override
  Future<CloudNodeProfile> fetchCachedRow(String userId) async {
    fetchCachedRowCalls++;
    if (onFetchCachedRow != null) return onFetchCachedRow!(userId);
    return CloudNodeProfile(
      remainingBytes: 450,
      totalBytes: 1000,
      v2rayLinks: const ['vless://cached@104.16.1.1:443#N1'],
      configVersion: 1,
      fetchedAt: DateTime.now(),
      bonusQuotaBytes: 100,
    );
  }

  @override
  Future<CloudNodeProfile> grantTestBonus(
    String grantId, {
    required List<String> currentLinks,
    required int currentConfigVersion,
  }) async {
    throw const ServerException(message: 'bonus_disabled', statusCode: 403);
  }
}

void main() {
  late _FakeCloudRemote remote;
  late _InMemoryCloudLocal local;
  late CloudNodeRepoImpl repo;

  setUp(() {
    remote = _FakeCloudRemote();
    local = _InMemoryCloudLocal();
    repo = CloudNodeRepoImpl(remote, local);
  });

  group('CloudNodeRepoImpl cache-first & coalescing', () {
    test('provisions on first launch when cache is empty', () async {
      final result = await repo.ensureProfile();

      expect(result.isRight(), isTrue);
      expect(remote.provisionCalls, 1);
      expect(remote.fetchCachedRowCalls, 0);
      expect(local.boundUserId, 'user-1');
      expect(local.snapshot?.remainingBytes, 500);
    });

    test(
      'uses fetchCachedRow instead of provisionOrFetch when cache is current and bound',
      () async {
        local.boundUserId = 'user-1';
        local.snapshot = CloudNodeProfile(
          remainingBytes: 500,
          totalBytes: 1000,
          v2rayLinks: const ['vless://old@104.16.1.1:443#N1'],
          configVersion: 1,
          fetchedAt: DateTime.now(),
        );

        final result = await repo.ensureProfile();

        expect(result.isRight(), isTrue);
        expect(remote.fetchCachedRowCalls, 1);
        expect(remote.provisionCalls, 0);
        expect(local.snapshot?.remainingBytes, 450);
      },
    );

    test('falls back to provisionOrFetch when fetchCachedRow returns 404', () async {
      local.boundUserId = 'user-1';
      local.snapshot = CloudNodeProfile(
        remainingBytes: 500,
        totalBytes: 1000,
        v2rayLinks: const ['vless://old@104.16.1.1:443#N1'],
        configVersion: 1,
        fetchedAt: DateTime.now(),
      );
      remote.onFetchCachedRow =
          (_) async => throw const ServerException(
            message: 'row_not_found',
            statusCode: 404,
          );

      final result = await repo.ensureProfile();

      expect(result.isRight(), isTrue);
      expect(remote.fetchCachedRowCalls, 1);
      expect(remote.provisionCalls, 1);
    });

    test('coalesces concurrent ensureProfile calls into one network round-trip', () async {
      final completer = Completer<CloudNodeProfile>();
      remote.onProvision = () => completer.future;

      final f1 = repo.ensureProfile();
      final f2 = repo.ensureProfile();
      final f3 = repo.ensureProfile();

      final profile = CloudNodeProfile(
        remainingBytes: 700,
        totalBytes: 1000,
        v2rayLinks: const ['vless://shared@104.16.1.1:443#N1'],
        configVersion: 1,
        fetchedAt: DateTime.now(),
      );
      completer.complete(profile);

      final results = await Future.wait([f1, f2, f3]);

      expect(remote.provisionCalls, 1);
      for (final res in results) {
        expect(res.fold((_) => null, (p) => p.remainingBytes), 700);
      }
    });

    test('maps 409 device binding conflicts and unexpected exceptions cleanly', () async {
      remote.onProvision =
          () async => throw const ServerException(
            message: 'already_bound_to_other_device',
            statusCode: 409,
          );

      final conflict = await repo.ensureProfile();
      final conflictFailure = conflict.fold((f) => f, (_) => null);
      expect(conflictFailure, isA<ServerFailure>());
      expect(conflictFailure!.statusCode, 409);
      expect(conflictFailure.message, 'already_bound_to_other_device');

      remote.onProvision = () async => throw Exception('unexpected boom');
      final generic = await repo.ensureProfile();
      final genericFailure = generic.fold((f) => f, (_) => null);
      expect(genericFailure, isA<ServerFailure>());
      expect(genericFailure!.statusCode, 500);
    });
  });

  group('CloudNodeProfile parsing', () {
    test('fromServer parses bonusQuotaBytes and lastResetAt', () {
      final profile = CloudNodeProfile.fromServer(
        {
          'remainingBytes': 800,
          'totalBytes': 1500,
          'bonusQuotaBytes': 500,
          'v2rayLinks': ['vless://a@104.16.1.1:443#A'],
          'configVersion': 1,
          'lastResetAt': '2026-12-10T20:30:00.000Z',
        },
        fetchedAt: DateTime.utc(2026, 12, 10, 21),
      );

      expect(profile.bonusQuotaBytes, 500);
      expect(profile.lastResetAt, DateTime.utc(2026, 12, 10, 20, 30));
      expect(
        CloudNodeProfile.fromCache(profile.toCache()).lastResetAt,
        profile.lastResetAt,
      );
    });
  });
}
