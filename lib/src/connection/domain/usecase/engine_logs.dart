import 'package:vendervpn/src/connection/domain/repo/connection_repo.dart';

/// The engine's recent log lines, oldest first. Empty where the platform has
/// no log support.
class GetEngineLogs {
  const GetEngineLogs(this._repo);
  final ConnectionRepo _repo;

  Future<List<String>> call() => _repo.getLogs();
}

/// Clears the engine's log buffer. False where unsupported.
class ClearEngineLogs {
  const ClearEngineLogs(this._repo);
  final ConnectionRepo _repo;

  Future<bool> call() => _repo.clearLogs();
}

/// The bundled Xray core's version string, or null if it can't be read.
class GetCoreVersion {
  const GetCoreVersion(this._repo);
  final ConnectionRepo _repo;

  Future<String?> call() => _repo.getCoreVersion();
}
