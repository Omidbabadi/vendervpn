import 'package:dartz/dartz.dart';
import 'package:uuid/uuid.dart';
import 'package:vendervpn/core/errors/exceptions.dart';
import 'package:vendervpn/core/errors/failures.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_local_datasrc.dart';
import 'package:vendervpn/src/cloud_node/data/datasrc/cloud_node_remote_datasrc.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/repo/cloud_node_repo.dart';

/// Server is the source of truth. `provision-or-fetch-node` is only called
/// on first launch, a missing cache, or a `configVersion` bump; a normal
/// open with an up-to-date cache reads `users_quota` directly instead.
class CloudNodeRepoImpl implements CloudNodeRepo {
  CloudNodeRepoImpl(this._remote, this._local);

  final CloudNodeRemoteDatasrc _remote;
  final CloudNodeLocalDatasrc _local;

  static const _uuid = Uuid();

  @override
  CloudNodeProfile cachedProfile() =>
      _local.snapshot ?? const CloudNodeProfile.unknown();

  @override
  ResultFuture<CloudNodeProfile> ensureProfile() =>
      _guard(() async => _provision(await _remote.ensureSignedIn()));

  @override
  ResultFuture<CloudNodeProfile> reprovision() =>
      _guard(() async => _provision(await _remote.ensureSignedIn()));

  @override
  ResultFuture<CloudNodeProfile> addTestRewardBonus() => _guard(() async {
    final cached = cachedProfile();
    final profile = await _remote.grantTestBonus(
      _uuid.v4(),
      currentLinks: cached.v2rayLinks,
      currentConfigVersion: cached.configVersion,
    );
    await _local.saveSnapshot(profile);
    return profile;
  });

  Future<CloudNodeProfile> _provision(String userId) async {
    final profile = await _remote.provisionOrFetch();
    await _local.saveSnapshot(profile);
    await _local.saveBoundUserId(userId);
    return profile;
  }

  Future<Either<Failure, CloudNodeProfile>> _guard(
    Future<CloudNodeProfile> Function() run,
  ) async {
    try {
      return Right(await run());
    } on ServerException catch (e) {
      return Left(ServerFailure.fromException(e));
    } on CacheException catch (e) {
      return Left(CacheFailure.fromException(e));
    }
  }
}
