import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/stage1_sample.dart';
import 'package:vendervpn/src/cdn_scanner/domain/services/stage1_policy.dart';

void main() {
  const policy = Stage1Policy(ScanTuning.aggressive);

  group('sampleOf', () {
    test('averages latency and measures jitter and loss', () {
      final sample = policy.sampleOf([100, 140, 120])!;

      expect(sample.avgLatencyMs, 120);
      expect(sample.jitterMs, 40);
      expect(sample.lossPercent, 0);
    });

    test('tolerates one lost round out of three and reports the loss', () {
      final sample = policy.sampleOf([100, 110])!;

      expect(sample.lossPercent, closeTo(33.3, 0.1));
    });

    test('rejects an IP with too few passing rounds', () {
      expect(policy.sampleOf([100]), isNull);
      expect(policy.sampleOf([]), isNull);
    });
  });

  group('shouldStopEarly', () {
    Stage1Sample fast() => const Stage1Sample(
      avgLatencyMs: 100,
      jitterMs: 5,
      lossPercent: 0,
    );
    Stage1Sample slow() => const Stage1Sample(
      avgLatencyMs: 900,
      jitterMs: 5,
      lossPercent: 0,
    );

    test('stops once enough fast IPs passed', () {
      expect(policy.shouldStopEarly(List.filled(6, fast())), isTrue);
    });

    test('keeps going when passes are too few or too slow', () {
      expect(policy.shouldStopEarly(List.filled(5, fast())), isFalse);
      expect(policy.shouldStopEarly(List.filled(10, slow())), isFalse);
    });
  });

  group('shortlist', () {
    test('ranks by stability, so a flaky fast IP loses to a steady one', () {
      final shortlist = policy.shortlist({
        'flaky': const Stage1Sample(
          avgLatencyMs: 80,
          jitterMs: 90,
          lossPercent: 33,
        ),
        'steady': const Stage1Sample(
          avgLatencyMs: 120,
          jitterMs: 5,
          lossPercent: 0,
        ),
      });

      expect(shortlist, ['steady', 'flaky']);
    });

    test('keeps only as many IPs as stage 2 verifies', () {
      final passed = {
        for (var i = 0; i < 10; i++)
          'ip$i': Stage1Sample(
            avgLatencyMs: 100.0 + i,
            jitterMs: 0,
            lossPercent: 0,
          ),
      };

      expect(
        policy.shortlist(passed),
        hasLength(ScanTuning.aggressive.delayCandidates),
      );
    });
  });

  test('needsMoreCandidates only when fewer IPs passed than stage 2 needs', () {
    final needed = ScanTuning.aggressive.delayCandidates;

    expect(policy.needsMoreCandidates(needed - 1), isTrue);
    expect(policy.needsMoreCandidates(needed), isFalse);
  });
}
