import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

/// Forces a fresh scan for [Config] and returns it rewritten to the
/// winning IP, ignoring any cached winner.
class ScanCdnIps extends UsecaseWithParams<Config, ScanCdnIpsParams> {
  const ScanCdnIps(this._repo);
  final CdnScannerRepo _repo;

  @override
  ResultFuture<Config> call(ScanCdnIpsParams params) => _repo.scanBestIp(
    params.config,
    params.mode,
    onProgress: params.onProgress,
    cancelToken: params.cancelToken,
  );
}

class ScanCdnIpsParams {
  const ScanCdnIpsParams({
    required this.config,
    required this.mode,
    this.onProgress,
    this.cancelToken,
  });
  final Config config;
  final ConnectionMode mode;
  final void Function(CdnScanProgress progress)? onProgress;
  final CdnCancelToken? cancelToken;
}
