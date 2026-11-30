import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/repo/cdn_scanner_repo.dart';

class SetConnectionMode {
  const SetConnectionMode(this._repo);
  final CdnScannerRepo _repo;

  Future<void> call(ConnectionMode mode) => _repo.setConnectionMode(mode);
}
