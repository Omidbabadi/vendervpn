import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_target.dart';

/// Outcome of one stage 1 probe: full handshake+HTTP latency, failure reason,
/// and whether the failure is fatal (e.g. TCP refused/timeout) so remaining
/// rounds for this IP can bail out immediately.
typedef ProbeOutcome = ({double? latencyMs, String? failure, bool fatal});

/// Stage 1 probe of a single candidate IP: TCP connect, TLS handshake with
/// the node's SNI, then the request the real tunnel would make.
///
/// Upgrade transports (`ws`/`httpupgrade`) replay their WebSocket upgrade on
/// the node's own path and expect `101`; other transports fall back to a
/// plain `HEAD /`. Raw socket I/O only, no ranking or caching policy.
class CdnCandidateProber {
  const CdnCandidateProber();

  static const _browserUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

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
    Duration timeout, {
    CdnCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return _fail('cancelled', fatal: true);
    }
    final stopwatch = Stopwatch()..start();
    Socket? raw;
    SecureSocket? secure;
    void abortSockets() {
      try {
        secure?.destroy();
      } catch (_) {}
      try {
        raw?.destroy();
      } catch (_) {}
    }

    cancelToken?.addListener(abortSockets);
    try {
      try {
        raw = await Socket.connect(ip, target.port, timeout: timeout);
      } on TimeoutException {
        return _fail('TCP timeout', fatal: true);
      } on SocketException catch (e) {
        final refused =
            e.osError?.errorCode == 111 || e.osError?.errorCode == 61;
        return _fail(
          refused ? 'TCP refused' : 'TCP error (${e.message})',
          fatal: true,
        );
      }
      if (cancelToken?.isCancelled ?? false) {
        return _fail('cancelled', fatal: true);
      }
      try {
        secure = await SecureSocket.secure(
          raw,
          host: target.sni,
          onBadCertificate: (_) => true,
        ).timeout(timeout);
      } on TimeoutException {
        return _fail('TLS handshake timeout', fatal: true);
      } catch (e) {
        return _fail('TLS handshake error ($e)', fatal: true);
      }
      if (cancelToken?.isCancelled ?? false) {
        return _fail('cancelled', fatal: true);
      }

      final useUpgrade = target.transport.usesUpgradeHandshake;
      final status = await _statusOf(
        secure,
        useUpgrade ? _upgradeRequest(target) : _headRequest(target),
        timeout,
        cancelToken: cancelToken,
      );
      final totalRttMs = stopwatch.elapsedMilliseconds.toDouble();
      if (cancelToken?.isCancelled ?? false) {
        return _fail('cancelled', fatal: true);
      }
      if (status == null) return _fail('HTTP no response/reset');
      final acceptable = useUpgrade ? _upgradeAcceptable : _headAcceptable;
      if (!acceptable.contains(status)) {
        return _fail('HTTP status $status', fatal: status == 403 || status == 522);
      }
      return (latencyMs: totalRttMs, failure: null, fatal: false);
    } catch (e) {
      return _fail('error ($e)');
    } finally {
      cancelToken?.removeListener(abortSockets);
      unawaited(secure?.close().catchError((_) {}));
      raw?.destroy();
    }
  }

  ProbeOutcome _fail(String reason, {bool fatal = false}) =>
      (latencyMs: null, failure: reason, fatal: fatal);

  String _headRequest(CdnTarget target) =>
      'HEAD / HTTP/1.1\r\nHost: ${target.host}\r\n'
      'User-Agent: $_browserUserAgent\r\nConnection: close\r\n\r\n';

  String _upgradeRequest(CdnTarget target) {
    final key = base64.encode(List<int>.generate(16, (i) => i * 7 + 3));
    return 'GET ${target.path} HTTP/1.1\r\nHost: ${target.host}\r\n'
        'User-Agent: $_browserUserAgent\r\n'
        'Connection: Upgrade\r\nUpgrade: websocket\r\n'
        'Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: $key\r\n\r\n';
  }

  /// Writes [request] and returns the HTTP status of the reply, or null when
  /// nothing parseable comes back before [timeout].
  Future<int?> _statusOf(
    SecureSocket socket,
    String request,
    Duration timeout, {
    CdnCancelToken? cancelToken,
  }) async {
    try {
      socket.write(request);
      await socket.flush();
      final buffer = StringBuffer();
      final status = Completer<int?>();
      void onCancel() {
        if (!status.isCompleted) status.complete(null);
      }

      cancelToken?.addListener(onCancel);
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
      try {
        return await status.future.timeout(timeout, onTimeout: () => null);
      } finally {
        cancelToken?.removeListener(onCancel);
        await subscription.cancel();
      }
    } catch (_) {
      return null;
    }
  }
}
