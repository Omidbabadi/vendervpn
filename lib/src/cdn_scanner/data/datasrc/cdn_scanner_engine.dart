import 'dart:math';

import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_planner.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_prober.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_throughput_tester.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_target.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/known_good_ip.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/stage1_sample.dart';
import 'package:vendervpn/src/cdn_scanner/domain/services/stage1_policy.dart';

/// End-to-end check of one IP: the `getServerDelay` of the node rewritten to
/// that IP, in ms, or a value <= 0 on failure. Injected so the engine never
/// touches the v2ray plugin or the `Config` format.
typedef DelayCheck = Future<int> Function(String ip, Duration timeout);

typedef ProgressCallback = void Function(CdnScanProgress progress);

/// What one scan learned, for the caller to persist.
class CdnScanOutcome {
  const CdnScanOutcome({
    required this.winner,
    required this.probedIps,
    required this.stage1PassedIps,
    required this.confirmedIps,
  });

  final CdnScanResult? winner;

  /// Every IP stage 1 probed (for subnet health).
  final List<String> probedIps;

  /// IPs that survived stage 1 (their subnets count as healthy).
  final List<String> stage1PassedIps;

  /// IPs that passed the end-to-end test, best first (the known-good list).
  final List<String> confirmedIps;
}

/// The scan pipeline, identical for both modes and driven by [ScanTuning]:
///
/// 1. stage 1: warm-up + timed probe rounds on the node's real tunnel path,
///    batch by batch, stopping early once enough fast IPs pass;
/// 2. stage 2: end-to-end `getServerDelay` on the most stable survivors;
/// 3. stage 3 (aggressive): one-at-a-time download speed test.
class CdnScannerEngine {
  CdnScannerEngine(this._createPlanner, this._prober, this._throughput);

  final CdnCandidatePlanner Function() _createPlanner;
  final CdnCandidateProber _prober;
  final CdnThroughputTester _throughput;

  /// Max simultaneous stage 1 probes. Higher values starve the mobile radio
  /// and produce false TCP timeouts on healthy IPs.
  static const int _stage1Concurrency = 30;

  Future<CdnScanOutcome> run({
    required CdnProvider provider,
    required CdnTarget target,
    required ScanTuning tuning,
    required DelayCheck delayCheck,
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required Set<String> blockedSubnets,
    ProgressCallback? onProgress,
  }) async {
    final policy = Stage1Policy(tuning);
    // Fresh planner per scan so concurrent or sequential scans never share
    // mutable `_issued` state.
    final planner = _createPlanner();

    final retest = planner.retestFirst(
      cachedWinnerIp: cachedWinnerIp,
      knownGood: knownGood,
      sni: target.sni,
    );
    final retestSet = retest.toSet();
    _log(
      'scan start: provider=${provider.id} port=${target.port} '
      'sni=${target.sni} transport=${target.transport.name} '
      'retest=${retest.length} firstBatch=${tuning.initialBatchSize} '
      'maxBatch=${tuning.maxBatchSize}',
    );

    final probed = <String>[];
    final passed = <String, Stage1Sample>{};
    var batch = <String>[
      ...retest,
      ...await planner.nextBatch(
        providerId: provider.id,
        count: tuning.initialBatchSize,
        blocked: blockedSubnets,
      ),
    ];
    var freshProbed = 0;

    while (batch.isNotEmpty) {
      final batchOutcome = await _probeBatch(
        batch,
        target,
        tuning,
        policy,
        passed,
        onProgress: onProgress,
      );
      probed.addAll(batchOutcome.probedIps);
      freshProbed +=
          batchOutcome.probedIps.where((ip) => !retestSet.contains(ip)).length;
      if (batchOutcome.stopped || !policy.needsMoreCandidates(passed.length)) {
        break;
      }
      final room = tuning.maxBatchSize - freshProbed;
      if (room <= 0) break;
      _log('stage1: only ${passed.length} passed, expanding by $room');
      batch = await planner.nextBatch(
        providerId: provider.id,
        count: min(room, tuning.initialBatchSize),
        blocked: blockedSubnets,
      );
    }
    _log('stage1 done: pass=${passed.length} of ${probed.length}');
    if (passed.isEmpty) return _outcome(null, probed, passed, const []);

    final shortlist = policy.shortlist(passed);
    final delays = await _verifyEndToEnd(
      shortlist,
      tuning,
      delayCheck,
      onProgress,
    );
    if (delays.isEmpty) {
      _log('stage2: no candidate passed getServerDelay');
      return _outcome(null, probed, passed, const []);
    }
    final confirmed = delays.keys.toList();

    final winner =
        tuning.measuresThroughput
            ? await _pickBySpeed(
              provider,
              delays,
              passed,
              tuning,
              onProgress,
            )
            : _pickByDelay(provider, delays, passed);
    if (winner != null) _log('winner=${winner.ip} score=${winner.score}');
    return _outcome(winner, probed, passed, confirmed);
  }

  CdnScanOutcome _outcome(
    CdnScanResult? winner,
    List<String> probed,
    Map<String, Stage1Sample> passed,
    List<String> confirmed,
  ) => CdnScanOutcome(
    winner: winner,
    probedIps: probed,
    stage1PassedIps: passed.keys.toList(),
    confirmedIps: confirmed,
  );

  /// Probes [batch] with bounded concurrency, recording survivors in
  /// [passed]. Returns whether the early-exit rule fired along with ONLY the
  /// IPs that were actually probed (so unprobed IPs are never recorded as
  /// subnet failures).
  Future<({bool stopped, List<String> probedIps})> _probeBatch(
    List<String> batch,
    CdnTarget target,
    ScanTuning tuning,
    Stage1Policy policy,
    Map<String, Stage1Sample> passed, {
    ProgressCallback? onProgress,
  }) async {
    var next = 0;
    var done = 0;
    var stopped = false;
    final probedInBatch = <String>[];

    Future<void> worker() async {
      while (!stopped) {
        final i = next++;
        if (i >= batch.length) return;
        final ip = batch[i];
        probedInBatch.add(ip);
        final sample = await _probeIp(ip, target, tuning, policy);
        done++;
        if (sample != null) passed[ip] = sample;
        onProgress?.call(
          CdnScanProgress(
            stage: CdnScanStage.handshakeProbe,
            scanned: done,
            total: batch.length,
          ),
        );
        if (policy.shouldStopEarly(passed.values)) stopped = true;
      }
    }

    await Future.wait(
      List.generate(min(_stage1Concurrency, batch.length), (_) => worker()),
    );
    return (stopped: stopped, probedIps: probedInBatch);
  }

  /// One untimed warm-up probe (the first contact pays for a cold radio and
  /// DNS/route setup and would otherwise read as loss), then the timed
  /// rounds that feed the sample.
  Future<Stage1Sample?> _probeIp(
    String ip,
    CdnTarget target,
    ScanTuning tuning,
    Stage1Policy policy,
  ) async {
    await _prober.probe(ip, target, tuning.handshakeTimeout);
    final latencies = <double>[];
    String? lastFailure;
    for (var round = 0; round < tuning.probeRounds; round++) {
      final outcome = await _prober.probe(ip, target, tuning.handshakeTimeout);
      final latency = outcome.latencyMs;
      if (latency == null) {
        lastFailure = outcome.failure;
      } else {
        latencies.add(latency);
      }
    }
    final sample = policy.sampleOf(latencies);
    if (sample == null) {
      _log('stage1 FAIL $ip ${latencies.length}/${tuning.probeRounds} '
          '($lastFailure)');
    } else {
      _log('stage1 PASS $ip avg=${sample.avgLatencyMs.toStringAsFixed(0)}ms '
          'jitter=${sample.jitterMs.toStringAsFixed(0)}ms '
          'loss=${sample.lossPercent.toStringAsFixed(0)}%');
    }
    return sample;
  }

  /// Stage 2: verifies [ips] through the real tunnel. Returns the average
  /// delay of each IP that answered, ordered fastest first.
  Future<Map<String, double>> _verifyEndToEnd(
    List<String> ips,
    ScanTuning tuning,
    DelayCheck delayCheck,
    ProgressCallback? onProgress,
  ) async {
    final averages = <String, double>{};
    var verified = 0;
    await Future.wait(
      ips.map((ip) async {
        final delays = <int>[];
        for (var round = 0; round < tuning.delayRounds; round++) {
          final delay = await delayCheck(ip, tuning.delayTimeout);
          if (delay > 0) delays.add(delay);
        }
        verified++;
        onProgress?.call(
          CdnScanProgress(
            stage: CdnScanStage.delayVerification,
            scanned: verified,
            total: ips.length,
          ),
        );
        if (delays.isEmpty) {
          _log('stage2 DROP $ip');
          return;
        }
        averages[ip] = delays.reduce((a, b) => a + b) / delays.length;
        _log('stage2 PASS $ip delays=$delays');
      }),
    );
    final fastestFirst =
        averages.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return {for (final entry in fastestFirst) entry.key: entry.value};
  }

  CdnScanResult _pickByDelay(
    CdnProvider provider,
    Map<String, double> delays,
    Map<String, Stage1Sample> stage1,
  ) {
    final best = delays.entries.first;
    final sample = stage1[best.key]!;
    return CdnScanResult(
      ip: best.key,
      providerId: provider.id,
      avgLatencyMs: best.value,
      jitterMs: sample.jitterMs,
      lossPercent: sample.lossPercent,
      score: 1 / best.value,
    );
  }

  /// Stage 3: speed-tests the best stage 2 IPs one at a time and ranks them
  /// by speed over stability cost.
  Future<CdnScanResult?> _pickBySpeed(
    CdnProvider provider,
    Map<String, double> delays,
    Map<String, Stage1Sample> stage1,
    ScanTuning tuning,
    ProgressCallback? onProgress,
  ) async {
    final top = delays.keys.take(tuning.throughputCandidates).toList();
    final speeds = await _throughput.measureSequentially(
      top,
      provider,
      onMeasured:
          (done) => onProgress?.call(
            CdnScanProgress(
              stage: CdnScanStage.throughputProbe,
              scanned: done,
              total: top.length,
            ),
          ),
    );

    CdnScanResult? best;
    for (final entry in speeds.entries) {
      final kbps = entry.value;
      if (kbps == null || kbps <= 0) {
        _log('stage3 DROP ${entry.key} download failed/throttled');
        continue;
      }
      final sample = stage1[entry.key]!;
      final score = kbps / sample.stabilityCost;
      _log('stage3 ${entry.key} kbps=${kbps.toStringAsFixed(0)} '
          'score=${score.toStringAsFixed(2)}');
      if (best == null || score > best.score) {
        best = CdnScanResult(
          ip: entry.key,
          providerId: provider.id,
          avgLatencyMs: sample.avgLatencyMs,
          jitterMs: sample.jitterMs,
          lossPercent: sample.lossPercent,
          downloadKbps: kbps,
          score: score,
        );
      }
    }
    return best;
  }

  void _log(String message) => appLog('[CDNScanner] $message');
}
