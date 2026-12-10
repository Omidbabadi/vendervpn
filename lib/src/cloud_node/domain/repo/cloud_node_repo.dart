import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';

/// Server is the source of truth for v2ray links and their quota.
///
/// Cache-first: [ensureProfile] calls `provision-or-fetch-node` only on
/// first launch, a missing cache, or a `configVersion` bump; a normal open
/// with a current cache reads `users_quota` directly instead.
abstract class CloudNodeRepo {
  /// Cached profile, or [CloudNodeProfile.unknown] if never fetched.
  CloudNodeProfile cachedProfile();

  /// Returns the current profile, provisioning or refreshing as needed.
  ResultFuture<CloudNodeProfile> ensureProfile();

  /// Forces a fresh call to `provision-or-fetch-node` (e.g. the cached
  /// `configVersion` is known to be stale).
  ResultFuture<CloudNodeProfile> reprovision();

  /// TEMPORARY test grant of the rewarded-ad bonus (no ad verification),
  /// via `quota-manager`.
  ResultFuture<CloudNodeProfile> addTestRewardBonus();

  /// Returns the signed-in Appwrite user ID bound to this device (used for
  /// AdMob Server-Side Verification), or null if unavailable.
  Future<String?> getUserId();
}
