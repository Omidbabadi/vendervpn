import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/ensure_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/get_cached_cloud_node_profile.dart';
import 'package:vendervpn/src/cloud_node/domain/usecase/reprovision_cloud_node.dart';

final cloudNodeProvider =
    NotifierProvider<CloudNodeAdapter, CloudNodeProfile>(CloudNodeAdapter.new);

/// Holds the server-managed v2ray links and their quota for the UI and the
/// connection flow. Cache-first: [build] seeds from the on-device cache and
/// refreshes in the background, calling `provision-or-fetch-node` only when
/// the cache is missing, unbound, or its `configVersion` is stale — see
/// `CloudNodeRepoImpl`.
class CloudNodeAdapter extends Notifier<CloudNodeProfile> {
  final _getCachedProfile = sl<GetCachedCloudNodeProfile>();
  final _ensureProfile = sl<EnsureCloudNodeProfile>();
  final _reprovision = sl<ReprovisionCloudNode>();

  @override
  CloudNodeProfile build() {
    Future.microtask(refresh);
    return _getCachedProfile.call();
  }

  /// Ensures a current profile is loaded, provisioning only if needed.
  Future<bool> refresh() async => _apply(await _ensureProfile.call());

  /// Forces a fresh `provision-or-fetch-node` call.
  Future<bool> forceReprovision() async => _apply(await _reprovision.call());

  bool _apply(Result<CloudNodeProfile> result) {
    return result.fold(
      (failure) {
        appLog('Cloud node profile error: ${failure.errorMessage}');
        return false;
      },
      (profile) {
        if (!ref.mounted) return true;
        state = profile;
        return true;
      },
    );
  }
}
