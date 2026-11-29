import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

/// The last known node profile, without a network call (for the first
/// frame).
class GetCachedCloudNodeProfile
    extends UsecaseWithOutParamsNotFuture<CloudNodeProfile> {
  const GetCachedCloudNodeProfile(this._repo);
  final CloudNodeRepo _repo;

  @override
  CloudNodeProfile call() => _repo.cachedProfile();
}
