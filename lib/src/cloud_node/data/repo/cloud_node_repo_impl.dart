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
  static const int _knownConfigVersion = 1;

  /// Coalesces concurrent [ensureProfile] calls so startup / timer / connect
  /// never race to provision the same device simultaneously.
  Future<Either<Failure, CloudNodeProfile>>? _inFlightEnsure;

  @override
  CloudNodeProfile cachedProfile() =>
      _local.snapshot ?? const CloudNodeProfile.unknown();

  @override
  ResultFuture<CloudNodeProfile> ensureProfile() {
    final inFlight = _inFlightEnsure;
    if (inFlight != null) return inFlight;

    final future = _guard(_ensureProfileInternal).whenComplete(() {
      _inFlightEnsure = null;
    });
    _inFlightEnsure = future;
    return future;
  }

  Future<CloudNodeProfile> _ensureProfileInternal() async {
    final userId = await _remote.ensureSignedIn();
    final cached = _local.snapshot;
    final boundUserId = _local.boundUserId;

    // Cache-First: when this device already has a valid snapshot for the
    // signed-in user at the current configVersion, read `users_quota`
    // directly instead of invoking `provision-or-fetch-node`.
    if (cached != null &&
        cached.isKnown &&
        boundUserId == userId &&
        cached.configVersion >= _knownConfigVersion) {
      try {
        final fresh = await _remote.fetchCachedRow(userId);
        if (fresh.configVersion >= _knownConfigVersion &&
            fresh.v2rayLinks.isNotEmpty) {
          await _local.saveSnapshot(fresh);
          return fresh;
        }
        return _provision(userId);
      } on ServerException catch (e) {
        // Fall back to provisioning only when the row is missing (404).
        if (e.statusCode != 404) rethrow;
      }
    }

    return _provision(userId);
  }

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

  @override
  Future<String?> getUserId() async {
    final bound = _local.boundUserId;
    if (bound != null && bound.isNotEmpty) return bound;
    try {
      final userId = await _remote.ensureSignedIn();
      await _local.saveBoundUserId(userId);
      return userId;
    } catch (_) {
      return null;
    }
  }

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
    } on Exception catch (e) {
      return Left(ServerFailure(message: e.toString(), statusCode: 500));
    }
  }
}
