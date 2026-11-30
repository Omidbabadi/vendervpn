import 'dart:async';
import 'dart:io';

import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';

/// Stage 3 speed test: a short download pinned to one candidate IP.
///
/// Callers run it for one IP at a time (see [measureSequentially]):
/// parallel downloads share the same link, so each reading would measure
/// contention instead of the IP.
class CdnThroughputTester {
  const CdnThroughputTester();

  static const Duration _connectTimeout = Duration(seconds: 3);
  static const Duration _downloadTimeout = Duration(seconds: 5);
  static const int _targetBytes = 200000;

  /// Measures each of [ips] in order and returns kbps per IP (null where the
  /// download failed). [onMeasured] fires after every IP.
  Future<Map<String, double?>> measureSequentially(
    List<String> ips,
    CdnProvider provider, {
    void Function(int done)? onMeasured,
  }) async {
    final speeds = <String, double?>{};
    for (final ip in ips) {
      speeds[ip] = await measure(ip, provider);
      onMeasured?.call(speeds.length);
    }
    return speeds;
  }

  /// Downloads the provider's probe file through [ip] and returns kilobits
  /// per second, or null on failure.
  Future<double?> measure(String ip, CdnProvider provider) async {
    Socket? raw;
    SecureSocket? secure;
    try {
      raw = await Socket.connect(ip, 443, timeout: _connectTimeout);
      secure = await SecureSocket.secure(
        raw,
        host: provider.throughputProbeHost,
        onBadCertificate: (_) => true,
      ).timeout(_connectTimeout);

      final stopwatch = Stopwatch()..start();
      secure.write(
        'GET ${provider.throughputProbePath} HTTP/1.1\r\n'
        'Host: ${provider.throughputProbeHost}\r\n'
        'User-Agent: VenderVPN-CdnScanner/1\r\n'
        'Connection: close\r\n\r\n',
      );
      await secure.flush();

      var totalBytes = 0;
      final finished = Completer<void>();
      void finish() => finished.isCompleted ? null : finished.complete();
      final subscription = secure.listen(
        (chunk) {
          totalBytes += chunk.length;
          if (totalBytes >= _targetBytes) finish();
        },
        onDone: finish,
        onError: (_) => finish(),
      );
      await finished.future.timeout(_downloadTimeout, onTimeout: () {});
      await subscription.cancel();
      stopwatch.stop();

      final seconds = stopwatch.elapsedMilliseconds / 1000;
      if (seconds <= 0 || totalBytes <= 0) return null;
      return (totalBytes * 8 / 1000) / seconds;
    } catch (_) {
      return null;
    } finally {
      unawaited(secure?.close().catchError((_) {}));
      raw?.destroy();
    }
  }
}
