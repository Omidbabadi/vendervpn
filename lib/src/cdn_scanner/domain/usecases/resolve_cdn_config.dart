import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

/// Rewrites a CDN-capable [Config] to its cached or freshly scanned clean
/// IP. Returns the config unchanged if it isn't CDN-capable.
class ResolveCdnConfig
    extends UsecaseWithParams<Config, ResolveCdnConfigParams> {
  const ResolveCdnConfig(this._repo);
  final CdnScannerRepo _repo;

  @override
  ResultFuture<Config> call(ResolveCdnConfigParams params) =>
      _repo.resolveConfig(params.config, params.mode);
}

class ResolveCdnConfigParams {
  const ResolveCdnConfigParams({required this.config, required this.mode});
  final Config config;
  final ConnectionMode mode;
}
