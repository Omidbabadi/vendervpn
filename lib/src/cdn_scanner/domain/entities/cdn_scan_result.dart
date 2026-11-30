import 'package:equatable/equatable.dart';

/// One candidate (or winning) IP found by the scanner for a given
/// [providerId], with the metrics used to rank it.
class CdnScanResult extends Equatable {
  const CdnScanResult({
    required this.ip,
    required this.providerId,
    required this.avgLatencyMs,
    required this.jitterMs,
    required this.lossPercent,
    required this.score,
    this.downloadKbps,
    this.foundAt,
  });

  /// The candidate IPv4 address.
  final String ip;

  /// [CdnProvider.id] this result belongs to.
  final String providerId;

  /// Mean handshake/round-trip latency across the probe rounds, in ms.
  final double avgLatencyMs;

  /// `max - min` latency across the probe rounds, in ms.
  final double jitterMs;

  /// Percentage (0-100) of probe rounds that failed outright.
  final double lossPercent;

  /// Measured download throughput from the Aggressive-mode Stage 3 burst,
  /// in kbps. Null when not measured (Normal mode, or the IP didn't reach
  /// Stage 3).
  final double? downloadKbps;

  /// Ranking score: higher is better. Normal mode uses raw latency;
  /// Aggressive mode uses `downloadKbps / (avgLatencyMs + 2 * jitterMs)`.
  final double score;

  /// When this result was produced, for the cache's TTL check.
  final DateTime? foundAt;

  CdnScanResult copyWith({DateTime? foundAt}) => CdnScanResult(
    ip: ip,
    providerId: providerId,
    avgLatencyMs: avgLatencyMs,
    jitterMs: jitterMs,
    lossPercent: lossPercent,
    score: score,
    downloadKbps: downloadKbps,
    foundAt: foundAt ?? this.foundAt,
  );

  Map<String, dynamic> toCache() => {
    'ip': ip,
    'providerId': providerId,
    'avgLatencyMs': avgLatencyMs,
    'jitterMs': jitterMs,
    'lossPercent': lossPercent,
    'score': score,
    'downloadKbps': downloadKbps,
    'foundAt': foundAt?.toIso8601String(),
  };

  factory CdnScanResult.fromCache(Map<String, dynamic> json) => CdnScanResult(
    ip: json['ip'] as String,
    providerId: json['providerId'] as String,
    avgLatencyMs: (json['avgLatencyMs'] as num).toDouble(),
    jitterMs: (json['jitterMs'] as num).toDouble(),
    lossPercent: (json['lossPercent'] as num).toDouble(),
    score: (json['score'] as num).toDouble(),
    downloadKbps: (json['downloadKbps'] as num?)?.toDouble(),
    foundAt:
        json['foundAt'] is String
            ? DateTime.tryParse(json['foundAt'] as String)
            : null,
  );

  @override
  List<Object?> get props => [
    ip,
    providerId,
    avgLatencyMs,
    jitterMs,
    lossPercent,
    downloadKbps,
    score,
    foundAt,
  ];
}
