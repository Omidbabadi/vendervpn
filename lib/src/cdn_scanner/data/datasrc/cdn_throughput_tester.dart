import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';

/// Stage 3 speed test: a short download pinned to one candidate IP.
///
/// Callers run it for one IP at a time (see [measureSequentially]):
/// parallel downloads share the same link, so each reading would measure
/// contention instead of the IP.
///
/// Tries the provider's primary throughput probe first (e.g.
/// `speed.cloudflare.com`), then falls back to [CdnProvider.fallbackThroughputProbes]
/// (e.g. `cdnjs.cloudflare.com`) if the primary SNI is blocked by the ISP.
class CdnThroughputTester {
  const CdnThroughputTester();

  static const _browserUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Duration _connectTimeout = Duration(seconds: 3);
  static const Duration _downloadTimeout = Duration(seconds: 5);
  static const int _targetBytes = 200000;
  static const int _maxHeaderBytes = 8192;

  static final RegExp _http200StatusLine = RegExp(r'^HTTP/1\.[01]\s+200\b');

  /// Measures each of [ips] in order and returns kbps per IP (null where the
  /// download failed). [onMeasured] fires after every IP.
  Future<Map<String, double?>> measureSequentially(
    List<String> ips,
    CdnProvider provider, {
    void Function(int done)? onMeasured,
    CdnCancelToken? cancelToken,
  }) async {
    final speeds = <String, double?>{};
    // Remember which probe index succeeded first so subsequent IPs skip an
    // ISP-blocked primary SNI immediately.
    var preferredProbeIndex = 0;
    final probes = <({String host, String path})>[
      (host: provider.throughputProbeHost, path: provider.throughputProbePath),
      ...provider.fallbackThroughputProbes,
    ];

    for (final ip in ips) {
      if (cancelToken?.isCancelled ?? false) break;
      double? measured;
      for (var attempt = 0; attempt < probes.length; attempt++) {
        if (cancelToken?.isCancelled ?? false) break;
        final idx = (preferredProbeIndex + attempt) % probes.length;
        final probe = probes[idx];
        measured = await _measureEndpoint(
          ip,
          host: probe.host,
          path: probe.path,
          cancelToken: cancelToken,
        );
        if (measured != null && measured > 0) {
          preferredProbeIndex = idx;
          break;
        }
      }
      speeds[ip] = measured;
      onMeasured?.call(speeds.length);
    }
    return speeds;
  }

  /// Downloads the provider's probe file through [ip] and returns kilobits
  /// per second, or null on failure (including non-200 HTTP responses).
  Future<double?> measure(
    String ip,
    CdnProvider provider, {
    CdnCancelToken? cancelToken,
  }) async {
    final probes = <({String host, String path})>[
      (host: provider.throughputProbeHost, path: provider.throughputProbePath),
      ...provider.fallbackThroughputProbes,
    ];
    for (final probe in probes) {
      if (cancelToken?.isCancelled ?? false) return null;
      final kbps = await _measureEndpoint(
        ip,
        host: probe.host,
        path: probe.path,
        cancelToken: cancelToken,
      );
      if (kbps != null && kbps > 0) return kbps;
    }
    return null;
  }

  Future<double?> _measureEndpoint(
    String ip, {
    required String host,
    required String path,
    CdnCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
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
      raw = await Socket.connect(ip, 443, timeout: _connectTimeout);
      if (cancelToken?.isCancelled ?? false) return null;
      secure = await SecureSocket.secure(
        raw,
        host: host,
        onBadCertificate: (_) => true,
      ).timeout(_connectTimeout);
      if (cancelToken?.isCancelled ?? false) return null;

      final stopwatch = Stopwatch()..start();
      secure.write(
        'GET $path HTTP/1.1\r\n'
        'Host: $host\r\n'
        'User-Agent: $_browserUserAgent\r\n'
        'Accept-Encoding: identity\r\n'
        'Connection: close\r\n\r\n',
      );
      await secure.flush();

      var headersComplete = false;
      var statusOk = false;
      final headerBuffer = <int>[];
      var bodyBytes = 0;

      final finished = Completer<void>();
      void finish() => finished.isCompleted ? null : finished.complete();
      cancelToken?.addListener(finish);

      final subscription = secure.listen(
        (chunk) {
          if (!headersComplete) {
            headerBuffer.addAll(chunk);
            final headerEnd = _findHeaderEnd(headerBuffer);
            if (headerEnd < 0) {
              if (headerBuffer.length > _maxHeaderBytes) {
                finish();
              }
              return;
            }
            headersComplete = true;
            final headerText = ascii.decode(
              headerBuffer.sublist(0, headerEnd),
              allowInvalid: true,
            );
            final firstLineEnd = headerText.indexOf('\r\n');
            final statusLine =
                firstLineEnd >= 0
                    ? headerText.substring(0, firstLineEnd)
                    : headerText;
            statusOk = _http200StatusLine.hasMatch(statusLine.trim());
            if (!statusOk) {
              finish();
              return;
            }
            // Count only body bytes following `\r\n\r\n`.
            final remainder = headerBuffer.length - (headerEnd + 4);
            if (remainder > 0) bodyBytes += remainder;
            headerBuffer.clear();
          } else {
            bodyBytes += chunk.length;
          }

          if (bodyBytes >= _targetBytes) finish();
        },
        onDone: finish,
        onError: (_) => finish(),
      );
      try {
        await finished.future.timeout(_downloadTimeout, onTimeout: () {});
      } finally {
        cancelToken?.removeListener(finish);
        await subscription.cancel();
      }
      stopwatch.stop();

      if ((cancelToken?.isCancelled ?? false) || !headersComplete || !statusOk) {
        return null;
      }
      final seconds = stopwatch.elapsedMilliseconds / 1000;
      if (seconds <= 0 || bodyBytes <= 0) return null;
      return (bodyBytes * 8 / 1000) / seconds;
    } catch (_) {
      return null;
    } finally {
      cancelToken?.removeListener(abortSockets);
      unawaited(secure?.close().catchError((_) {}));
      raw?.destroy();
    }
  }

  /// Returns the byte offset of `\r\n\r\n` in [bytes], or -1 if not found yet.
  static int _findHeaderEnd(List<int> bytes) {
    for (var i = 0; i <= bytes.length - 4; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }
}
