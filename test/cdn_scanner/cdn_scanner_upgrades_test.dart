import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cache_datasrc.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_planner.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_candidate_prober.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_config_parser.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_network_fingerprint.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_scanner_engine.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_throughput_tester.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_cancel_token.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_target.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/scan_tuning.dart';

class _FakeProber extends CdnCandidateProber {
  _FakeProber(this._handler);
  final Future<ProbeOutcome> Function(String ip, CdnCancelToken? token)
  _handler;
  final Map<String, int> callsByIp = {};

  @override
  Future<ProbeOutcome> probe(
    String ip,
    CdnTarget target,
    Duration timeout, {
    CdnCancelToken? cancelToken,
  }) {
    callsByIp[ip] = (callsByIp[ip] ?? 0) + 1;
    return _handler(ip, cancelToken);
  }
}

class _FakeThroughputTester extends CdnThroughputTester {
  _FakeThroughputTester(this._speeds);
  final Map<String, double?> _speeds;

  @override
  Future<Map<String, double?>> measureSequentially(
    List<String> ips,
    CdnProvider provider, {
    void Function(int done)? onMeasured,
    CdnCancelToken? cancelToken,
  }) async {
    final result = <String, double?>{};
    for (final ip in ips) {
      if (cancelToken?.isCancelled ?? false) break;
      result[ip] = _speeds[ip];
      onMeasured?.call(result.length);
    }
    return result;
  }
}

class _TinyCidrSource extends BundledCdnCidrSource {
  const _TinyCidrSource(this._ips);
  final List<String> _ips;

  @override
  Future<List<String>> getCidrs(String providerId) async => const [
    '104.16.0.0/24',
  ];

  @override
  Future<List<String>> getSeedCidrs(String providerId) async => const [];

  @override
  List<String> sampleDistinctSubnetIps(
    List<String> cidrs,
    int count, {
    List<String> excludeIps = const [],
    Set<String> skipSubnets = const {},
    int? seed,
  }) {
    return _ips.take(count).toList();
  }
}

void main() {
  const target = CdnTarget(
    sni: 'cdn.example.com',
    host: 'cdn.example.com',
    port: 443,
    path: '/ws',
    transport: CdnTransport.ws,
  );
  const provider = CloudflareProvider();

  group('CdnCancelToken', () {
    test('notifies listeners once and immediately notifies late listeners', () {
      final token = CdnCancelToken();
      var count = 0;
      token.addListener(() => throw StateError('boom'));
      token.addListener(() => count++);

      token.cancel();
      token.cancel();
      expect(token.isCancelled, isTrue);
      expect(count, 1);

      var lateFired = false;
      token.addListener(() => lateFired = true);
      expect(lateFired, isTrue);
    });
  });

  group('CdnScannerEngine upgrades', () {
    test('fails fast on fatal warm-up error instead of wasting aggressive rounds', () async {
      final prober = _FakeProber((ip, _) async {
        if (ip == '104.16.1.10') {
          return (latencyMs: null, failure: 'TCP timeout', fatal: true);
        }
        return (latencyMs: 120.0, failure: null, fatal: false);
      });
      final engine = CdnScannerEngine(
        () => CdnCandidatePlanner(
          const _TinyCidrSource(['104.16.1.10', '104.16.2.20']),
        ),
        prober,
        _FakeThroughputTester(const {'104.16.2.20': 5000}),
      );

      final outcome = await engine.run(
        provider: provider,
        target: target,
        tuning: const ScanTuning(
          probeRounds: 3,
          minPassedRounds: 2,
          initialBatchSize: 2,
          maxBatchSize: 2,
          handshakeTimeout: Duration(milliseconds: 200),
          delayTimeout: Duration(milliseconds: 200),
          delayRounds: 1,
          delayCandidates: 2,
          earlyExitPasses: 5,
          earlyExitLatencyMs: 350,
          measuresThroughput: true,
        ),
        delayCheck: (ip, _) async => 150,
        cachedWinnerIp: null,
        knownGood: const [],
        blockedSubnets: const {},
      );

      // Dead IP bailed after 1 warm-up call instead of 1 + 3 = 4 calls.
      expect(prober.callsByIp['104.16.1.10'], 1);
      expect(outcome.winner?.ip, '104.16.2.20');
      expect(outcome.winner?.downloadKbps, 5000);
    });

    test('falls back to fastest Stage-2 winner when all Stage-3 probes fail', () async {
      final prober = _FakeProber(
        (ip, _) async => (latencyMs: 110.0, failure: null, fatal: false),
      );
      final engine = CdnScannerEngine(
        () => CdnCandidatePlanner(
          const _TinyCidrSource(['104.16.1.10', '104.16.2.20']),
        ),
        prober,
        // Simulates speed.cloudflare.com + fallback SNIs all failing/blocked.
        _FakeThroughputTester(const {'104.16.1.10': null, '104.16.2.20': null}),
      );

      final outcome = await engine.run(
        provider: provider,
        target: target,
        tuning: const ScanTuning(
          probeRounds: 1,
          minPassedRounds: 1,
          initialBatchSize: 2,
          maxBatchSize: 2,
          handshakeTimeout: Duration(milliseconds: 200),
          delayTimeout: Duration(milliseconds: 200),
          delayRounds: 1,
          delayCandidates: 2,
          earlyExitPasses: 5,
          earlyExitLatencyMs: 350,
          measuresThroughput: true,
        ),
        delayCheck: (ip, _) async => ip == '104.16.2.20' ? 95 : 220,
        cachedWinnerIp: null,
        knownGood: const [],
        blockedSubnets: const {},
      );

      expect(outcome.winner?.ip, '104.16.2.20');
      expect(outcome.winner?.avgLatencyMs, 95);
      expect(outcome.rankedResults.map((r) => r.ip).toList(), [
        '104.16.2.20',
        '104.16.1.10',
      ]);
    });

    test('aborts immediately when cancelToken is already cancelled', () async {
      final prober = _FakeProber(
        (ip, _) async => (latencyMs: 100.0, failure: null, fatal: false),
      );
      final engine = CdnScannerEngine(
        () => CdnCandidatePlanner(const _TinyCidrSource(['104.16.1.10'])),
        prober,
        _FakeThroughputTester(const {}),
      );
      final token = CdnCancelToken()..cancel();

      final outcome = await engine.run(
        provider: provider,
        target: target,
        tuning: ScanTuning.normal,
        delayCheck: (_, _) async => 100,
        cachedWinnerIp: null,
        knownGood: const [],
        blockedSubnets: const {},
        cancelToken: token,
      );

      expect(outcome.cancelled, isTrue);
      expect(outcome.winner, isNull);
      expect(prober.callsByIp, isEmpty);
    });
  });

  group('CdnNetworkFingerprint & scoped cache', () {
    test('classifies Wi-Fi ahead of cellular and ignores VPN/virtual interfaces', () {
      expect(
        CdnNetworkFingerprint.classifyInterfaceNames([
          'tun0',
          'xray0',
          'rmnet_data0',
          'wlan0',
        ]),
        CdnNetworkFingerprint.scopeWifi,
      );
      expect(
        CdnNetworkFingerprint.classifyInterfaceNames(['tun0', 'rmnet_data1']),
        CdnNetworkFingerprint.scopeCell,
      );
      expect(
        CdnNetworkFingerprint.classifyInterfaceNames(['lo', 'tun0', 'wg0']),
        CdnNetworkFingerprint.scopeDefault,
      );
    });

    test('isolates winner & subnet health across wifi and cell scopes and clears all', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = CdnCacheDatasrc(CacheHelper(prefs));

      const wifiWinner = CdnScanResult(
        ip: '104.16.1.10',
        providerId: 'cloudflare',
        avgLatencyMs: 90,
        jitterMs: 5,
        lossPercent: 0,
        score: 0.011,
      );
      const cellWinner = CdnScanResult(
        ip: '188.114.96.5',
        providerId: 'cloudflare',
        avgLatencyMs: 140,
        jitterMs: 10,
        lossPercent: 0,
        score: 0.007,
      );

      await cache.cacheWinner(wifiWinner, networkScope: 'wifi');
      await cache.cacheWinner(cellWinner, networkScope: 'cell');

      expect(cache.cachedWinner('cloudflare', networkScope: 'wifi')?.ip, '104.16.1.10');
      expect(cache.cachedWinner('cloudflare', networkScope: 'cell')?.ip, '188.114.96.5');

      await cache.clearProviderMemory('cloudflare');
      expect(cache.cachedWinner('cloudflare', networkScope: 'wifi'), isNull);
      expect(cache.cachedWinner('cloudflare', networkScope: 'cell'), isNull);
    });
  });

  group('BundledCdnCidrSource custom parsing & uniform sampling', () {
    test('parseCustomInput keeps valid public IPs/CIDRs and rejects private/invalid entries', () {
      final parsed = BundledCdnCidrSource.parseCustomInput('''
        # comment
        104.16.12.34, 188.114.96.0/24
        127.0.0.1 192.168.1.1 10.0.0.0/8 invalid-ip 172.64.5.6/32
      ''');
      expect(parsed.ips, containsAll(['104.16.12.34', '172.64.5.6']));
      expect(parsed.ips, isNot(contains('127.0.0.1')));
      expect(parsed.ips, isNot(contains('192.168.1.1')));
      expect(parsed.cidrs, equals(['188.114.96.0/24']));
    });

    test('samples uniformly across the entire /13 range including upper /24s', () {
      const source = BundledCdnCidrSource();
      final sampled = source.sampleDistinctSubnetIps(
        const ['104.16.0.0/13'],
        100,
        seed: 42,
      );
      // 104.16.0.0/13 spans 104.16.0.0 – 104.23.255.255.
      // Upper half starts at 104.20.x.x.
      final hasUpperHalf = sampled.any((ip) {
        final secondOctet = int.parse(ip.split('.')[1]);
        return secondOctet >= 20;
      });
      expect(hasUpperHalf, isTrue);
    });
  });

  group('CdnConfigParser custom outbound tag fallback', () {
    test('parses and rewrites proxy outbound even when tag is not "proxy"', () {
      const parser = CdnConfigParser();
      final cfg = Config(
        id: '1',
        uri: 'vless://test',
        remark: 'Custom',
        address: '188.114.98.0',
        port: 443,
        serverIp: '188.114.98.0',
        ping: -1,
        dateAdded: '2026-12-13',
        isSelected: false,
        importedFrom: 'manual',
        configjson: jsonEncode({
          'outbounds': [
            {'tag': 'direct', 'protocol': 'freedom'},
            {
              'tag': 'my-custom-vless',
              'protocol': 'vless',
              'settings': {
                'vnext': [
                  {'address': '188.114.98.0', 'port': 443},
                ],
              },
              'streamSettings': {
                'network': 'ws',
                'security': 'tls',
                'tlsSettings': {'serverName': 'cdn.example.com'},
                'wsSettings': {'path': '/ws', 'host': 'cdn.example.com'},
              },
            },
          ],
        }),
      );

      final targetParsed = parser.parseTarget(cfg);
      expect(targetParsed, isNotNull);
      expect(targetParsed!.sni, 'cdn.example.com');

      final rewritten = parser.withAddress(cfg, '104.16.5.5');
      expect(rewritten.serverIp, '104.16.5.5');
      final decoded = jsonDecode(rewritten.configjson) as Map<String, dynamic>;
      final vless = (decoded['outbounds'] as List)[1] as Map<String, dynamic>;
      expect(
        ((vless['settings'] as Map)['vnext'] as List).first['address'],
        '104.16.5.5',
      );
    });
  });
}
