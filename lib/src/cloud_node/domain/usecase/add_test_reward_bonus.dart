import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

/// TEMPORARY test grant of the rewarded-ad bonus (no ad verification),
/// via `quota-manager`'s `/bonus` route.
class AddTestRewardBonus implements UsecaseWithOutParams<CloudNodeProfile> {
  const AddTestRewardBonus(this._repo);

  final CloudNodeRepo _repo;

  @override
  ResultFuture<CloudNodeProfile> call() => _repo.addTestRewardBonus();
}
