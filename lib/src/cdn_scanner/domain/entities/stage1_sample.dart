import 'package:equatable/equatable.dart';

/// Stage 1 measurements for one candidate IP, taken over several probe
/// rounds.
class Stage1Sample extends Equatable {
  const Stage1Sample({
    required this.avgLatencyMs,
    required this.jitterMs,
    required this.lossPercent,
  });

  final double avgLatencyMs;
  final double jitterMs;
  final double lossPercent;

  /// Lower is better. Jitter counts double and every lost round adds a
  /// proportional penalty, so a fast but flaky IP cannot outrank a slightly
  /// slower stable one.
  double get stabilityCost =>
      (avgLatencyMs + 2 * jitterMs) / (1 - lossPercent / 100).clamp(0.1, 1.0);

  @override
  List<Object?> get props => [avgLatencyMs, jitterMs, lossPercent];
}
