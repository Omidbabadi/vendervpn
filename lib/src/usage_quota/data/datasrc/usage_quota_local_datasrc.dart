import 'package:vendervpn/core/common/app/cache_helper.dart';

/// On-device session marker for [CloudSessionMeter], so traffic used while the
/// app was closed/killed is still counted on restart.
abstract class UsageQuotaLocalDatasrc {
  const UsageQuotaLocalDatasrc();

  /// Session total (upload + download) of the running cloud session that
  /// was already counted. Null when no cloud session is being metered.
  int? get sessionCounted;
  Future<void> saveSessionCounted(int? total);
}

class UsageQuotaLocalDatasrcImpl implements UsageQuotaLocalDatasrc {
  const UsageQuotaLocalDatasrcImpl(this._cacheHelper);
  final CacheHelper _cacheHelper;

  @override
  int? get sessionCounted => _cacheHelper.cloudTrafficCounted;

  @override
  Future<void> saveSessionCounted(int? total) =>
      _cacheHelper.cacheCloudTrafficCounted(total);
}
