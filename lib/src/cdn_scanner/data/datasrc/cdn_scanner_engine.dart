import 'dart:math';

import 'package:vendervpn/core/utils/app_log.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_planner.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_prober.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_throughput_tester.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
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

/// What one scan learned, for the caller to persist and display.
class CdnScanOutcome {
  const CdnScanOutcome({
    required this.winner,
    required this.rankedResults,
    required this.probedIps,
    required this.stage1PassedIps,
    required this.confirmedIps,
    this.cancelled = false,
  });

  final CdnScanResult? winner;

  /// All end-to-end verified clean IPs from this scan, ranked best first.
  final List<CdnScanResult> rankedResults;

  /// Every IP stage 1 probed (for subnet health).
  final List<String> probedIps;

  /// IPs that survived stage 1 (their subnets count as healthy).
  final List<String> stage1PassedIps;

  /// IPs that passed the end-to-end test, best first (the known-good list).
  final List<String> confirmedIps;

  /// Whether the scan was aborted early via [CdnCancelToken].
  final bool cancelled;
}

/// The scan pipeline, identical for both modes and driven by [ScanTuning]:
///
/// 1. stage 1: fail-fast warm-up + timed probe rounds on the node's real
///    tunnel path, batch by batch, stopping early once enough fast IPs pass;
/// 2. stage 2: bounded-concurrency end-to-end `getServerDelay` on the most
///    stable survivors;
/// 3. stage 3 (aggressive): one-at-a-time download speed test with guaranteed
///    fallback to the fastest stage 2 winner if direct probe hosts are blocked.
class CdnScannerEngine {
  CdnScannerEngine(this._createPlanner, this._prober, this._throughput);

  final CdnCandidatePlanner Function() _createPlanner;
  final CdnCandidateProber _prober;
  final CdnThroughputTester _throughput;

  /// Max simultaneous stage 1 probes. Higher values starve the mobile radio
  /// and produce false TCP timeouts on healthy IPs.
  static const int _stage1Concurrency = 24;

  /// Max simultaneous stage 2 `Libv2ray.measureOutboundDelay` calls. Bounding
  /// this prevents JNI/radio contention on mid-range mobile networks.
  static const int _stage2Concurrency = 3;

  Future<CdnScanOutcome> run({
    required CdnProvider provider,
    required CdnTarget target,
    required ScanTuning tuning,
    required DelayCheck delayCheck,
    required String? cachedWinnerIp,
    required List<KnownGoodIp> knownGood,
    required Set<String> blockedSubnets,
    List<String> customIps = const [],
    List<String> customCidrs = const [],
    List<String> extraProviderCidrs = const [],
    ProgressCallback? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    final policy = Stage1Policy(tuning);
    // Fresh planner per scan so concurrent or sequential scans never share
    // mutable `_issued` state.
    final planner = _createPlanner();

    if (cancelToken?.isCancelled ?? false) {
      return _outcome(null, const [], const [], const {}, const [], cancelled: true);
    }

    onProgress?.call(
      const CdnScanProgress(stage: CdnScanStage.sampling, scanned: 0, total: 1),
    );

    final retest = planner.retestFirst(
      cachedWinnerIp: cachedWinnerIp,
      knownGood: knownGood,
      sni: target.sni,
      customIps: customIps,
    );
    final retestSet = retest.toSet();
    _log(
      'scan start: provider=${provider.id} port=${target.port} '
      'sni=${target.sni} transport=${target.transport.name} '
      'retest=${retest.length} customCidrs=${customCidrs.length} '
      'firstBatch=${tuning.initialBatchSize} maxBatch=${tuning.maxBatchSize}',
    );

    final probed = <String>[];
    final passed = <String, Stage1Sample>{};
    var batch = <String>[
      ...retest,
      ...await planner.nextBatch(
        providerId: provider.id,
        count: tuning.initialBatchSize,
        blocked: blockedSubnets,
        customCidrs: customCidrs,
        extraProviderCidrs: extraProviderCidrs,
      ),
    ];
    var freshProbed = 0;

    while (batch.isNotEmpty && !(cancelToken?.isCancelled ?? false)) {
      final batchOutcome = await _probeBatch(
        batch,
        provider,
        target,
        tuning,
        policy,
        passed,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      probed.addAll(batchOutcome.probedIps);
      freshProbed +=
          batchOutcome.probedIps.where((ip) => !retestSet.contains(ip)).length;
      if ((cancelToken?.isCancelled ?? false) ||
          batchOutcome.stopped ||
          !policy.needsMoreCandidates(passed.length)) {
        break;
      }
      final room = tuning.maxBatchSize - freshProbed;
      if (room <= 0) break;
      _log('stage1: only ${passed.length} passed, expanding by $room');
      batch = await planner.nextBatch(
        providerId: provider.id,
        count: min(room, tuning.initialBatchSize),
        blocked: blockedSubnets,
        customCidrs: customCidrs,
        extraProviderCidrs: extraProviderCidrs,
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      _log('scan cancelled during stage1 (probed=${probed.length})');
      return _outcome(null, const [], probed, passed, const [], cancelled: true);
    }

    _log('stage1 done: pass=${passed.length} of ${probed.length}');
    if (passed.isEmpty) {
      return _outcome(null, const [], probed, passed, const []);
    }

    final shortlist = policy.shortlist(passed);
    final delays = await _verifyEndToEnd(
      provider,
      shortlist,
      passed,
      tuning,
      delayCheck,
      onProgress,
      cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled ?? false) {
      _log('scan cancelled during stage2');
      return _outcome(null, const [], probed, passed, const [], cancelled: true);
    }
    if (delays.isEmpty) {
      _log('stage2: no candidate passed getServerDelay');
      return _outcome(null, const [], probed, passed, const []);
    }

    final delayRanked = _rankByDelay(provider, delays, passed);
    final confirmed = delays.keys.toList();

    final ranked =
        tuning.measuresThroughput
            ? await _rankBySpeedWithFallback(
              provider,
              delays,
              passed,
              delayRanked,
              tuning,
              onProgress,
              cancelToken: cancelToken,
            )
            : delayRanked;
    if (cancelToken?.isCancelled ?? false) {
      _log('scan cancelled during stage3');
      return _outcome(null, const [], probed, passed, const [], cancelled: true);
    }

    final winner = ranked.isNotEmpty ? ranked.first : null;
    if (winner != null) {
      _log(
        'winner=${winner.ip} latency=${winner.avgLatencyMs.toStringAsFixed(0)}ms '
        'kbps=${winner.downloadKbps?.toStringAsFixed(0) ?? "n/a"} '
        'score=${winner.score.toStringAsFixed(4)}',
      );
    }
    return _outcome(winner, ranked, probed, passed, confirmed);
  }

  CdnScanOutcome _outcome(
    CdnScanResult? winner,
    List<CdnScanResult> ranked,
    List<String> probed,
    Map<String, Stage1Sample> passed,
    List<String> confirmed, {
    bool cancelled = false,
  }) => CdnScanOutcome(
    winner: winner,
    rankedResults: ranked,
    probedIps: probed,
    stage1PassedIps: passed.keys.toList(),
    confirmedIps: confirmed,
    cancelled: cancelled,
  );

  /// Probes [batch] with bounded concurrency, recording survivors in
  /// [passed]. Returns whether the early-exit rule fired along with ONLY the
  /// IPs that were actually probed (so unprobed IPs are never recorded as
  /// subnet failures).
  Future<({bool stopped, List<String> probedIps})> _probeBatch(
    List<String> batch,
    CdnProvider provider,
    CdnTarget target,
    ScanTuning tuning,
    Stage1Policy policy,
    Map<String, Stage1Sample> passed, {
    ProgressCallback? onProgress,
    CdnCancelToken? cancelToken,
  }) async {
    var next = 0;
    var done = 0;
    var stopped = false;
    final probedInBatch = <String>[];
    CdnScanResult? bestStage1;

    Future<void> worker() async {
      while (!stopped && !(cancelToken?.isCancelled ?? false)) {
        final i = next++;
        if (i >= batch.length) return;
        final ip = batch[i];
        probedInBatch.add(ip);
        final sample = await _probeIp(
          ip,
          target,
          tuning,
          policy,
          cancelToken: cancelToken,
        );
        if (cancelToken?.isCancelled ?? false) return;
        done++;
        if (sample != null) {
          passed[ip] = sample;
          if (bestStage1 == null ||
              sample.avgLatencyMs < bestStage1!.avgLatencyMs) {
            bestStage1 = CdnScanResult(
              ip: ip,
              providerId: provider.id,
              avgLatencyMs: sample.avgLatencyMs,
              jitterMs: sample.jitterMs,
              lossPercent: sample.lossPercent,
              score: 1 / max(sample.avgLatencyMs, 1),
            );
          }
        }
        onProgress?.call(
          CdnScanProgress(
            stage: CdnScanStage.handshakeProbe,
            scanned: done,
            total: batch.length,
            bestResult: bestStage1,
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

  /// Fail-fast stage 1 probe:
  /// - Runs 1 warm-up probe first. If it fails with a fatal error (TCP
  ///   timeout/refused, TLS timeout/reset, cancelled), bails out immediately
  ///   instead of burning [ScanTuning.probeRounds] extra timeouts.
  /// - During timed rounds, aborts early if remaining rounds can no longer
  ///   satisfy [ScanTuning.minPassedRounds].
  Future<Stage1Sample?> _probeIp(
    String ip,
    CdnTarget target,
    ScanTuning tuning,
    Stage1Policy policy, {
    CdnCancelToken? cancelToken,
  }) async {
    final warmup = await _prober.probe(
      ip,
      target,
      tuning.handshakeTimeout,
      cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled ?? false) return null;
    if (warmup.latencyMs == null && warmup.fatal) {
      _log('stage1 FAST-FAIL $ip (${warmup.failure})');
      return null;
    }

    final latencies = <double>[];
    String? lastFailure = warmup.failure;
    // In 1-round Normal mode, reuse a successful warm-up measurement to cut
    // TLS handshakes per healthy IP in half.
    if (tuning.probeRounds == 1 && warmup.latencyMs != null) {
      latencies.add(warmup.latencyMs!);
    } else {
      for (var round = 0; round < tuning.probeRounds; round++) {
        if (cancelToken?.isCancelled ?? false) return null;
        final remaining = tuning.probeRounds - round;
        if (latencies.length + remaining < tuning.minPassedRounds) {
          break;
        }
        final outcome = await _prober.probe(
          ip,
          target,
          tuning.handshakeTimeout,
          cancelToken: cancelToken,
        );
        final latency = outcome.latencyMs;
        if (latency == null) {
          lastFailure = outcome.failure;
          if (outcome.fatal && latencies.isEmpty) break;
        } else {
          latencies.add(latency);
        }
      }
    }

    final sample = policy.sampleOf(latencies);
    if (sample == null) {
      _log(
        'stage1 FAIL $ip ${latencies.length}/${tuning.probeRounds} '
        '($lastFailure)',
      );
    } else {
      _log(
        'stage1 PASS $ip avg=${sample.avgLatencyMs.toStringAsFixed(0)}ms '
        'jitter=${sample.jitterMs.toStringAsFixed(0)}ms '
        'loss=${sample.lossPercent.toStringAsFixed(0)}%',
      );
    }
    return sample;
  }

  /// Stage 2: verifies [ips] through the real tunnel with bounded concurrency.
  /// Returns the average delay of each IP that answered, ordered fastest first.
  Future<Map<String, double>> _verifyEndToEnd(
    CdnProvider provider,
    List<String> ips,
    Map<String, Stage1Sample> stage1,
    ScanTuning tuning,
    DelayCheck delayCheck,
    ProgressCallback? onProgress, {
    CdnCancelToken? cancelToken,
  }) async {
    final averages = <String, double>{};
    var next = 0;
    var verified = 0;
    CdnScanResult? bestStage2;

    Future<void> worker() async {
      while (!(cancelToken?.isCancelled ?? false)) {
        final i = next++;
        if (i >= ips.length) return;
        final ip = ips[i];
        final delays = <int>[];
        for (var round = 0; round < tuning.delayRounds; round++) {
          if (cancelToken?.isCancelled ?? false) return;
          final delay = await delayCheck(ip, tuning.delayTimeout);
          if (delay > 0) {
            delays.add(delay);
          } else if (round == 0 && tuning.delayRounds > 1) {
            // Skip 2nd round if the first real tunnel check failed completely.
            break;
          }
        }
        if (cancelToken?.isCancelled ?? false) return;
        verified++;
        if (delays.isNotEmpty) {
          final avg = delays.reduce((a, b) => a + b) / delays.length;
          averages[ip] = avg;
          _log('stage2 PASS $ip delays=$delays');
          if (bestStage2 == null || avg < bestStage2!.avgLatencyMs) {
            final s1 = stage1[ip]!;
            bestStage2 = CdnScanResult(
              ip: ip,
              providerId: provider.id,
              avgLatencyMs: avg,
              jitterMs: s1.jitterMs,
              lossPercent: s1.lossPercent,
              score: 1 / max(avg, 1),
            );
          }
        } else {
          _log('stage2 DROP $ip');
        }
        onProgress?.call(
          CdnScanProgress(
            stage: CdnScanStage.delayVerification,
            scanned: verified,
            total: ips.length,
            bestResult: bestStage2,
          ),
        );
      }
    }

    await Future.wait(
      List.generate(min(_stage2Concurrency, ips.length), (_) => worker()),
    );
    final fastestFirst =
        averages.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    return {for (final entry in fastestFirst) entry.key: entry.value};
  }

  List<CdnScanResult> _rankByDelay(
    CdnProvider provider,
    Map<String, double> delays,
    Map<String, Stage1Sample> stage1,
  ) {
    return [
      for (final entry in delays.entries)
        CdnScanResult(
          ip: entry.key,
          providerId: provider.id,
          avgLatencyMs: entry.value,
          jitterMs: stage1[entry.key]!.jitterMs,
          lossPercent: stage1[entry.key]!.lossPercent,
          score: 1 / max(entry.value, 1),
        ),
    ];
  }

  /// Stage 3: speed-tests the best stage 2 IPs one at a time and ranks them
  /// by speed over stability cost. If every direct throughput probe fails
  /// (e.g. ISP blocks probe SNIs), safely falls back to [delayFallback] so
  /// verified stage 2 IPs are never thrown away.
  Future<List<CdnScanResult>> _rankBySpeedWithFallback(
    CdnProvider provider,
    Map<String, double> delays,
    Map<String, Stage1Sample> stage1,
    List<CdnScanResult> delayFallback,
    ScanTuning tuning,
    ProgressCallback? onProgress, {
    CdnCancelToken? cancelToken,
  }) async {
    final top = delays.keys.take(tuning.throughputCandidates).toList();
    final speeds = await _throughput.measureSequentially(
      top,
      provider,
      cancelToken: cancelToken,
      onMeasured:
          (done) => onProgress?.call(
            CdnScanProgress(
              stage: CdnScanStage.throughputProbe,
              scanned: done,
              total: top.length,
              bestResult: delayFallback.isNotEmpty ? delayFallback.first : null,
            ),
          ),
    );
    if (cancelToken?.isCancelled ?? false) return const [];

    final speedRanked = <CdnScanResult>[];
    for (final entry in speeds.entries) {
      final kbps = entry.value;
      if (kbps == null || kbps <= 0) {
        _log('stage3 DROP ${entry.key} download failed/throttled');
        continue;
      }
      final sample = stage1[entry.key]!;
      final avgDelay = delays[entry.key] ?? sample.avgLatencyMs;
      final score = kbps / sample.stabilityCost;
      _log(
        'stage3 ${entry.key} kbps=${kbps.toStringAsFixed(0)} '
        'score=${score.toStringAsFixed(2)}',
      );
      speedRanked.add(
        CdnScanResult(
          ip: entry.key,
          providerId: provider.id,
          avgLatencyMs: avgDelay,
          jitterMs: sample.jitterMs,
          lossPercent: sample.lossPercent,
          downloadKbps: kbps,
          score: score,
        ),
      );
    }

    if (speedRanked.isEmpty) {
      _log(
        'stage3: all direct speed probes failed/blocked; '
        'falling back to fastest stage2 winner (${delayFallback.first.ip})',
      );
      return delayFallback;
    }

    speedRanked.sort((a, b) => b.score.compareTo(a.score));
    final included = speedRanked.map((r) => r.ip).toSet();
    final remainder = delayFallback.where((r) => !included.contains(r.ip));
    return [...speedRanked, ...remainder];
  }

  void _log(String message) => appLog('[CDNScanner] $message');
}
