import 'package:dartz/dartz.dart';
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

  /// Bumped on the server only when a reprovision (not just a refresh) is
  /// required. Mirrors `functions/provision-or-fetch-node`'s CONFIG_VERSION;
  /// any cached profile below this is treated as stale.
  static const _knownConfigVersion = 1;

  final CloudNodeRemoteDatasrc _remote;
  final CloudNodeLocalDatasrc _local;

  @override
  CloudNodeProfile cachedProfile() =>
      _local.snapshot ?? const CloudNodeProfile.unknown();

  @override
  ResultFuture<CloudNodeProfile> ensureProfile() => _guard(() async {
    final userId = await _remote.ensureSignedIn();
    final boundUserId = _local.boundUserId;
    final cached = _local.snapshot;

    final needsProvision =
        cached == null ||
        boundUserId != userId ||
        cached.configVersion < _knownConfigVersion;

    if (!needsProvision) {
      // Normal open: the cache is for this user and already current.
      return _fetchCachedRow(userId);
    }
    return _provision(userId);
  });

  @override
  ResultFuture<CloudNodeProfile> reprovision() =>
      _guard(() async => _provision(await _remote.ensureSignedIn()));

  Future<CloudNodeProfile> _provision(String userId) async {
    final profile = await _remote.provisionOrFetch();
    await _local.saveSnapshot(profile);
    await _local.saveBoundUserId(userId);
    return profile;
  }

  Future<CloudNodeProfile> _fetchCachedRow(String userId) async {
    try {
      final profile = await _remote.fetchCachedRow(userId);
      await _local.saveSnapshot(profile);
      return profile;
    } on ServerException {
      // The row may not exist yet, or the direct read may not be permitted
      // for this session — fall back to the one path known to provision it.
      return _provision(userId);
    }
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
