import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/node_source.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_cidr_source.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_provider.dart';

Config _makeConfig({
  required String address,
  String? sni,
  String? host,
  String remark = 'Germany Node',
  String importedFrom = 'local',
  String? serverIp,
}) {
  final json = jsonEncode({
    'outbounds': [
      {
        'tag': 'proxy',
        'protocol': 'vless',
        'settings': {
          'vnext': [
            {'address': address, 'port': 443},
          ],
        },
        'streamSettings': {
          'security': 'tls',
          'network': 'ws',
          'tlsSettings': {'serverName': sni ?? address},
          'wsSettings': {
            'path': '/ws',
            'headers': {'Host': host ?? sni ?? address},
          },
        },
      },
    ],
  });
  return Config(
    configjson: json,
    importedFrom: importedFrom,
    remark: remark,
    port: 443,
    address: address,
    uri: 'vless://uuid@$address:443?security=tls&type=ws#$remark',
    dateAdded: '2026-12-10T00:00:00Z',
    id: 'test-node',
    isSelected: false,
    ping: -1,
    serverIp: serverIp,
  );
}

void main() {
  const provider = CloudflareProvider();

  group('BundledCdnCidrSource.isCloudflareIp', () {
    test('recognizes published Cloudflare IPv4 addresses', () {
      expect(BundledCdnCidrSource.isCloudflareIp('104.16.132.229'), isTrue);
      expect(BundledCdnCidrSource.isCloudflareIp('172.67.188.42'), isTrue);
      expect(BundledCdnCidrSource.isCloudflareIp('188.114.97.3'), isTrue);
      expect(BundledCdnCidrSource.isCloudflareIp('162.159.135.42'), isTrue);
    });

    test('rejects non-Cloudflare IPs and domains', () {
      expect(BundledCdnCidrSource.isCloudflareIp('185.199.108.153'), isFalse);
      expect(BundledCdnCidrSource.isCloudflareIp('95.216.1.10'), isFalse);
      expect(BundledCdnCidrSource.isCloudflareIp('vps.example.com'), isFalse);
      expect(BundledCdnCidrSource.isCloudflareIp(null), isFalse);
    });
  });

  group('CloudflareProvider.matchesConfig', () {
    test('does NOT hijack non-Cloudflare VPS domains using TLS+WS', () {
      final vpsDomain = _makeConfig(
        address: 'my-vps.hetzner.example.com',
        sni: 'my-vps.hetzner.example.com',
        remark: 'Germany Direct VPS',
      );
      final vpsIp = _makeConfig(
        address: '95.216.24.10',
        sni: 'private.example.org',
        remark: 'Finland Dedicated',
      );

      expect(provider.matchesConfig(vpsDomain), isFalse);
      expect(provider.matchesConfig(vpsIp), isFalse);
    });

    test('matches nodes using Cloudflare IPv4 ranges', () {
      final cfIpNode = _makeConfig(
        address: '104.16.132.229',
        sni: 'custom.mydomain.com',
        remark: 'Frankfurt',
      );
      expect(provider.matchesConfig(cfIpNode), isTrue);
    });

    test('matches nodes on Cloudflare domain suffixes', () {
      final workerNode = _makeConfig(
        address: 'edge.my-proxy.workers.dev',
        remark: 'Worker Tunnel',
      );
      final pagesNode = _makeConfig(
        address: 'tunnel.pages.dev',
        remark: 'Pages Tunnel',
      );

      expect(provider.matchesConfig(workerNode), isTrue);
      expect(provider.matchesConfig(pagesNode), isTrue);
    });

    test('matches nodes with explicit CF/CDN/Cloudflare remark markers', () {
      final cfRemark = _makeConfig(
        address: 'sub.mydomain.com',
        remark: '[CF] Germany TLS',
      );
      final cdnRemark = _makeConfig(
        address: 'sub.mydomain.com',
        remark: 'NL CDN WS',
      );

      expect(provider.matchesConfig(cfRemark), isTrue);
      expect(provider.matchesConfig(cdnRemark), isTrue);
    });

    test('matches managed VenderVPN cloud nodes', () {
      final cloudNode = _makeConfig(
        address: 'edge.vender-cloud.example',
        remark: 'Vender #1 DE',
        importedFrom: NodeSource.cloudTag,
      );

      expect(provider.matchesConfig(cloudNode), isTrue);
    });
  });
}
