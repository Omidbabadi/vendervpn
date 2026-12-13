import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/core/utils/typedefs.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

/// Resolves every cloud node of one location into an ordered connect list:
/// CDN-capable nodes rewritten to the best clean IP first, then CDN nodes
/// whose scan failed, then non-CDN nodes as fallbacks.
class ResolveCdnLocation
    extends UsecaseWithParams<List<Config>, ResolveCdnLocationParams> {
  const ResolveCdnLocation(this._repo);
  final CdnScannerRepo _repo;

  @override
  ResultFuture<List<Config>> call(ResolveCdnLocationParams params) =>
      _repo.resolveLocation(
        params.nodes,
        params.mode,
        onProgress: params.onProgress,
        cancelToken: params.cancelToken,
      );
}

class ResolveCdnLocationParams {
  const ResolveCdnLocationParams({
    required this.nodes,
    required this.mode,
    this.onProgress,
    this.cancelToken,
  });
  final List<Config> nodes;
  final ConnectionMode mode;
  final void Function(CdnScanProgress progress)? onProgress;
  final CdnCancelToken? cancelToken;
}
