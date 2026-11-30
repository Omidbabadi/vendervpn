import 'package:vendervpn/core/usecase/usecase.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

class GetConnectionMode extends UsecaseWithOutParamsNotFuture<ConnectionMode> {
  const GetConnectionMode(this._repo);
  final CdnScannerRepo _repo;

  @override
  ConnectionMode call() => _repo.getConnectionMode();
}
