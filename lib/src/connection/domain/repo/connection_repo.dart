import 'package:vendervpn/core/common/entities/vpn_service_state.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/utils/typedefs.dart';

abstract class ConnectionRepo {
  ResultFuture<void> initialize();
  ResultFuture<void> connect(
    String config,
    String remark,
    bool proxyOnly,
    List<String>? bypassSubnets,
    List<String>? blockedApps, {
    List<String>? allowedApplications,
    bool excludeSelf = false,
    int trafficLimitBytes = 0,
  });
  Future disconnect();
  ResultFuture<int> ping(String config);
  ResultFuture<bool> requestPermission();

  /// Live session status. Events are delivered synchronously, in the order
  /// the engine reports them.
  Stream<VpnStatus> get statusStream;

  /// The last status the engine reported.
  VpnStatus get currentStatus;

  /// The real native service state, or null if it can't be asked.
  Future<VpnServiceState?> getServiceState();

  /// The engine's recent log lines, oldest first (empty where unsupported).
  Future<List<String>> getLogs();

  /// Clears the engine's log buffer. False where unsupported.
  Future<bool> clearLogs();

  /// The bundled engine's version string, or null if it can't be read.
  Future<String?> getCoreVersion();
}
