import 'package:equatable/equatable.dart';

/// Transports the scanner knows how to probe.
enum CdnTransport {
  httpupgrade,
  ws,
  xhttp;

  /// Transports that tunnel over an HTTP `Upgrade` handshake, so a probe can
  /// replay that handshake and expect `101 Switching Protocols`.
  bool get usesUpgradeHandshake => this != CdnTransport.xhttp;

  static CdnTransport? tryParse(String? name) {
    for (final transport in values) {
      if (transport.name == name) return transport;
    }
    return null;
  }
}

/// What the scanner needs to know about a node to probe candidate IPs for it:
/// where the tunnel really connects (SNI, Host, port, path, transport).
class CdnTarget extends Equatable {
  const CdnTarget({
    required this.sni,
    required this.host,
    required this.port,
    required this.path,
    required this.transport,
  });

  /// TLS server name presented during the handshake.
  final String sni;

  /// HTTP `Host` header the tunnel sends; falls back to [sni].
  final String host;

  final int port;

  /// Request path of the tunnel endpoint (`/` when the node sets none).
  final String path;

  final CdnTransport transport;

  @override
  List<Object?> get props => [sni, host, port, path, transport];
}
