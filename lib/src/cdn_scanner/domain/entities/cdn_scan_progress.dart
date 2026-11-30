import 'package:equatable/equatable.dart';

import 'cdn_scan_result.dart';

/// Stage of a scan in progress, for live UI feedback.
enum CdnScanStage {
  /// Sampling candidate IPs across distinct `/24` subnets.
  sampling,

  /// Normal mode: parallel TLS+SNI handshake pass.
  /// Aggressive mode: Stage 1, 3x handshake rounds for latency/jitter/loss.
  handshakeProbe,

  /// Normal mode: verifying the top 3 via `getServerDelay()`.
  /// Aggressive mode: Stage 2, top 6 verified via 2x `getServerDelay()`.
  delayVerification,

  /// Aggressive mode only: Stage 3, download burst on the top 3.
  throughputProbe,

  /// A winner was picked (or the scan gave up).
  done,
}

/// Live progress for a scan, reported via `onProgress` callbacks so the UI
/// can show a stage label and a running "best so far" result.
class CdnScanProgress extends Equatable {
  const CdnScanProgress({
    required this.stage,
    required this.scanned,
    required this.total,
    this.bestResult,
  });

  final CdnScanStage stage;

  /// Candidates processed so far at the current stage.
  final int scanned;

  /// Candidates to process at the current stage.
  final int total;

  /// The best candidate found so far, if any.
  final CdnScanResult? bestResult;

  @override
  List<Object?> get props => [stage, scanned, total, bestResult];
}
