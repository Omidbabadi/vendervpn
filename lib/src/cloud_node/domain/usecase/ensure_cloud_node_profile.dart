import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

/// Cache-first: provisions only on first launch, a missing cache, or a
/// `configVersion` bump; otherwise reads `users_quota` directly.
class EnsureCloudNodeProfile implements UsecaseWithOutParams<CloudNodeProfile> {
  const EnsureCloudNodeProfile(this._repo);

  final CloudNodeRepo _repo;

  @override
  ResultFuture<CloudNodeProfile> call() => _repo.ensureProfile();
}
