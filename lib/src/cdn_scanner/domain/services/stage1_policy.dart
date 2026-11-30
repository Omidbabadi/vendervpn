import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/stage1_sample.dart';

/// Pure decisions about stage 1 results: who advances, when to stop probing
/// and whether a bigger batch is needed. No I/O, so it is unit-testable.
class Stage1Policy {
  const Stage1Policy(this._tuning);
  final ScanTuning _tuning;

  /// Builds the sample of one IP from its timed rounds ([latenciesMs] holds
  /// the successful ones), or null when too few rounds succeeded.
  Stage1Sample? sampleOf(List<double> latenciesMs) {
    if (latenciesMs.length < _tuning.minPassedRounds) return null;
    final total = latenciesMs.reduce((a, b) => a + b);
    final lowest = latenciesMs.reduce((a, b) => a < b ? a : b);
    final highest = latenciesMs.reduce((a, b) => a > b ? a : b);
    final lostRounds = _tuning.probeRounds - latenciesMs.length;
    return Stage1Sample(
      avgLatencyMs: total / latenciesMs.length,
      jitterMs: highest - lowest,
      lossPercent: lostRounds / _tuning.probeRounds * 100,
    );
  }

  /// Whether [passed] already holds enough fast IPs to stop launching probes.
  bool shouldStopEarly(Iterable<Stage1Sample> passed) =>
      passed
          .where((s) => s.avgLatencyMs <= _tuning.earlyExitLatencyMs)
          .length >=
      _tuning.earlyExitPasses;

  /// Whether the passed IPs are too few to pick from, so the next batch
  /// should be probed too.
  bool needsMoreCandidates(int passedCount) =>
      passedCount < _tuning.delayCandidates;

  /// The most stable [ScanTuning.delayCandidates] IPs, best first.
  List<String> shortlist(Map<String, Stage1Sample> passed) {
    final ranked =
        passed.entries.toList()..sort(
          (a, b) => a.value.stabilityCost.compareTo(b.value.stabilityCost),
        );
    return ranked
        .take(_tuning.delayCandidates)
        .map((entry) => entry.key)
        .toList();
  }
}
