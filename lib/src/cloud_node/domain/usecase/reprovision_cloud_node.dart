import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

/// Forces a fresh `provision-or-fetch-node` call (e.g. the cached
/// `configVersion` is known to be stale).
class ReprovisionCloudNode implements UsecaseWithOutParams<CloudNodeProfile> {
  const ReprovisionCloudNode(this._repo);

  final CloudNodeRepo _repo;

  @override
  ResultFuture<CloudNodeProfile> call() => _repo.reprovision();
}
