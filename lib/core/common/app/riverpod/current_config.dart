import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/node_source.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';

import '../../../services/injection_container.dart';

part 'current_config.g.dart';

@Riverpod(keepAlive: true)
class CurrentConfig extends _$CurrentConfig {
  @override
  Config? build() {
    return null;
  }

  final cacheHelper = sl<CacheHelper>();

  void getCachedSelctedConfig(Config config) {
    state = config;
  }

  Future<void> setCurrentConfig(Config config) async {
    await cacheHelper.cacheId(config.id);
    if (state != config) state = config;
    // The Cloud Nodes location highlight and the actual selected config
    // are separate UI state; keep them mutually exclusive so picking a
    // Local node doesn't leave a stale Cloud location tile highlighted.
    if (config.source != NodeSource.cloud) {
      ref.read(selectedCloudLocationProvider.notifier).select(null);
    }
  }

  Future<void> clearCurrentConfig() async {
    await cacheHelper.clearId();
    state = null;
  }
}
