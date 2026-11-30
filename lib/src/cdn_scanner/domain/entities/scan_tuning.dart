import 'package:equatable/equatable.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';

/// Every knob of a scan for one [ConnectionMode], in one place.
class ScanTuning extends Equatable {
  const ScanTuning({
    required this.probeRounds,
    required this.minPassedRounds,
    required this.initialBatchSize,
    required this.maxBatchSize,
    required this.handshakeTimeout,
    required this.delayTimeout,
    required this.delayRounds,
    required this.delayCandidates,
    required this.earlyExitPasses,
    required this.earlyExitLatencyMs,
    required this.measuresThroughput,
  });

  static const normal = ScanTuning(
    probeRounds: 1,
    minPassedRounds: 1,
    initialBatchSize: 20,
    maxBatchSize: 40,
    handshakeTimeout: Duration(milliseconds: 1200),
    delayTimeout: Duration(milliseconds: 2500),
    delayRounds: 1,
    delayCandidates: 3,
    earlyExitPasses: 4,
    earlyExitLatencyMs: 350,
    measuresThroughput: false,
  );

  static const aggressive = ScanTuning(
    probeRounds: 3,
    minPassedRounds: 2,
    initialBatchSize: 60,
    maxBatchSize: 120,
    handshakeTimeout: Duration(milliseconds: 1500),
    delayTimeout: Duration(milliseconds: 3000),
    delayRounds: 2,
    delayCandidates: 6,
    earlyExitPasses: 6,
    earlyExitLatencyMs: 350,
    measuresThroughput: true,
  );

  factory ScanTuning.forMode(ConnectionMode mode) => switch (mode) {
    ConnectionMode.normal => normal,
    ConnectionMode.aggressive => aggressive,
  };

  /// Timed stage 1 rounds per IP (after the untimed warm-up probe).
  final int probeRounds;

  /// Rounds that must succeed for an IP to pass stage 1.
  final int minPassedRounds;

  /// First batch of fresh candidates; the scan only grows toward
  /// [maxBatchSize] when too few IPs pass.
  final int initialBatchSize;
  final int maxBatchSize;

  final Duration handshakeTimeout;

  /// Limit for one end-to-end `getServerDelay` call (stage 2).
  final Duration delayTimeout;
  final int delayRounds;

  /// How many stage 1 survivors are verified end to end.
  final int delayCandidates;

  /// Stage 1 stops launching probes once this many IPs pass faster than
  /// [earlyExitLatencyMs].
  final int earlyExitPasses;
  final double earlyExitLatencyMs;

  /// Whether stage 3 (download speed test) runs.
  final bool measuresThroughput;

  /// How many stage 2 survivors reach stage 3.
  int get throughputCandidates => 3;

  @override
  List<Object?> get props => [
    probeRounds,
    minPassedRounds,
    initialBatchSize,
    maxBatchSize,
    handshakeTimeout,
    delayTimeout,
    delayRounds,
    delayCandidates,
    earlyExitPasses,
    earlyExitLatencyMs,
    measuresThroughput,
  ];
}
