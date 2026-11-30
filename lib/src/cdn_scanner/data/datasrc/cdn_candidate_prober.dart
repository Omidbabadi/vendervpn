import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_target.dart';

/// Outcome of one stage 1 probe: the handshake latency, or why it failed.
typedef ProbeOutcome = ({double? latencyMs, String? failure});

/// Stage 1 probe of a single candidate IP: TCP connect, TLS handshake with
/// the node's SNI, then the request the real tunnel would make.
///
/// Upgrade transports (`ws`/`httpupgrade`) replay their WebSocket upgrade on
/// the node's own path and expect `101`; other transports fall back to a
/// plain `HEAD /`. Raw socket I/O only, no ranking or caching policy.
class CdnCandidateProber {
  const CdnCandidateProber();

  static final _statusLine = RegExp(r'HTTP/\d(?:\.\d)?\s+(\d{3})');

  /// Plain-`HEAD /` answers that still mean the zone is served here. `520`
  /// is the origin rejecting a bare request, which upgrade-only origins do
  /// even when the real tunnel works through this IP.
  static const _headAcceptable = {200, 204, 301, 302, 400, 404, 426, 520};

  /// Answers to a replayed upgrade that prove the tunnel path is reachable:
  /// `101` is the handshake itself; `400`/`404`/`426` show the origin was
  /// reached but disliked our throwaway key, which still beats an edge error.
  static const _upgradeAcceptable = {101, 400, 404, 426};

  Future<ProbeOutcome> probe(
    String ip,
    CdnTarget target,
    Duration timeout,
  ) async {
    final stopwatch = Stopwatch()..start();
    Socket? raw;
    SecureSocket? secure;
    try {
      try {
        raw = await Socket.connect(ip, target.port, timeout: timeout);
      } on TimeoutException {
        return _fail('TCP timeout');
      } on SocketException catch (e) {
        final refused =
            e.osError?.errorCode == 111 || e.osError?.errorCode == 61;
        return _fail(refused ? 'TCP refused' : 'TCP error (${e.message})');
      }
      try {
        secure = await SecureSocket.secure(
          raw,
          host: target.sni,
          onBadCertificate: (_) => true,
        ).timeout(timeout);
      } on TimeoutException {
        return _fail('TLS handshake timeout');
      } catch (e) {
        return _fail('TLS handshake error ($e)');
      }
      final handshakeMs = stopwatch.elapsedMilliseconds.toDouble();

      final useUpgrade = target.transport.usesUpgradeHandshake;
      final status = await _statusOf(
        secure,
        useUpgrade ? _upgradeRequest(target) : _headRequest(target),
        timeout,
      );
      if (status == null) return _fail('HTTP no response/reset');
      final acceptable = useUpgrade ? _upgradeAcceptable : _headAcceptable;
      if (!acceptable.contains(status)) return _fail('HTTP status $status');
      return (latencyMs: handshakeMs, failure: null);
    } catch (e) {
      return _fail('error ($e)');
    } finally {
      unawaited(secure?.close().catchError((_) {}));
      raw?.destroy();
    }
  }

  ProbeOutcome _fail(String reason) => (latencyMs: null, failure: reason);

  String _headRequest(CdnTarget target) =>
      'HEAD / HTTP/1.1\r\nHost: ${target.host}\r\n'
      'User-Agent: VenderVPN-CdnScanner/1\r\nConnection: close\r\n\r\n';

  String _upgradeRequest(CdnTarget target) {
    final key = base64.encode(List<int>.generate(16, (i) => i * 7 + 3));
    return 'GET ${target.path} HTTP/1.1\r\nHost: ${target.host}\r\n'
        'User-Agent: VenderVPN-CdnScanner/1\r\n'
        'Connection: Upgrade\r\nUpgrade: websocket\r\n'
        'Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: $key\r\n\r\n';
  }

  /// Writes [request] and returns the HTTP status of the reply, or null when
  /// nothing parseable comes back before [timeout].
  Future<int?> _statusOf(
    SecureSocket socket,
    String request,
    Duration timeout,
  ) async {
    try {
      socket.write(request);
      await socket.flush();
      final buffer = StringBuffer();
      final status = Completer<int?>();
      final subscription = socket.listen(
        (chunk) {
          buffer.write(latin1.decode(chunk, allowInvalid: true));
          final match = _statusLine.firstMatch(buffer.toString());
          if (match != null && !status.isCompleted) {
            status.complete(int.parse(match.group(1)!));
          }
        },
        onDone: () => status.isCompleted ? null : status.complete(null),
        onError: (_) => status.isCompleted ? null : status.complete(null),
      );
      final result = await status.future.timeout(
        timeout,
        onTimeout: () => null,
      );
      await subscription.cancel();
      return result;
    } catch (_) {
      return null;
    }
  }
}
