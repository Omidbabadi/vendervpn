import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

class GetCloudNodeUserId {
  const GetCloudNodeUserId(this._repo);
  final CloudNodeRepo _repo;

  Future<String?> call() => _repo.getUserId();
}
