import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/local_quota_ledger.dart';

/// On-device cache for the node-provisioning profile, so the app has
/// something to show immediately on a normal open.
abstract class CloudNodeLocalDatasrc {
  const CloudNodeLocalDatasrc();

  CloudNodeProfile? get snapshot;

  Future<void> saveSnapshot(CloudNodeProfile profile);

  /// The Appwrite user ID this device's profile was last fetched for, so a
  /// reinstall (new anonymous user) is detected instead of reusing a stale
  /// cache tied to a different user.
  String? get boundUserId;

  Future<void> saveBoundUserId(String? userId);

  /// Persisted monotonic daily quota usage watermark for this device.
  LocalQuotaLedger? get dailyUsageLedger;

  Future<void> saveDailyUsageLedger(LocalQuotaLedger? ledger);
}

class CloudNodeLocalDatasrcImpl implements CloudNodeLocalDatasrc {
  const CloudNodeLocalDatasrcImpl(this._cache);

  final CacheHelper _cache;

  @override
  CloudNodeProfile? get snapshot {
    final json = _cache.cloudNodeProfile;
    if (json == null) return null;
    try {
      return CloudNodeProfile.fromCache(json);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSnapshot(CloudNodeProfile profile) =>
      _cache.cacheCloudNodeProfile(profile.toCache());

  @override
  String? get boundUserId => _cache.cloudNodeBoundUserId;

  @override
  Future<void> saveBoundUserId(String? userId) =>
      _cache.cacheCloudNodeBoundUserId(userId);

  @override
  LocalQuotaLedger? get dailyUsageLedger {
    final json = _cache.cloudDailyUsageLedger;
    if (json == null) return null;
    try {
      return LocalQuotaLedger.fromCache(json);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveDailyUsageLedger(LocalQuotaLedger? ledger) =>
      _cache.cacheCloudDailyUsageLedger(ledger?.toCache());
}
