import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';

void main() {
  String sampleConfig({
    String security = 'tls',
    String network = 'ws',
    Map<String, dynamic>? sockopt,
    Map<String, dynamic>? routing,
    Map<String, dynamic>? dns,
    List<Map<String, dynamic>>? extraOutbounds,
  }) {
    final streamSettings = <String, dynamic>{
      'network': network,
      'security': security,
      if (sockopt != null) 'sockopt': sockopt,
    };
    final map = <String, dynamic>{
      'outbounds': <Map<String, dynamic>>[
        <String, dynamic>{
          'tag': 'proxy',
          'protocol': 'vless',
          'streamSettings': streamSettings,
        },
        if (extraOutbounds != null) ...extraOutbounds,
      ],
      if (routing != null) 'routing': routing,
      if (dns != null) 'dns': dns,
    };
    return json.encode(map);
  }

  group('V2rayConfigPatcher passthrough & malformed inputs', () {
    test('returns rawJson unchanged when all options are disabled/auto', () {
      final raw = sampleConfig();
      expect(V2rayConfigPatcher.patch(raw), same(raw));
    });

    test('returns malformed JSON unchanged without throwing', () {
      const broken = '{not-valid-json';
      expect(
        V2rayConfigPatcher.patch(
          broken,
          directIran: true,
          dnsPreset: V2rayConfigPatcher.dnsPresetCloudflare,
          tlsFragment: true,
        ),
        broken,
      );
    });

    test('returns non-object JSON (list / scalar) unchanged', () {
      const listJson = '[1, 2, 3]';
      expect(
        V2rayConfigPatcher.patch(listJson, directIran: true),
        listJson,
      );
      const scalarJson = '"hello"';
      expect(
        V2rayConfigPatcher.patch(scalarJson, tlsFragment: true),
        scalarJson,
      );
    });
  });

  group('Direct Iran routing', () {
    test('adds direct freedom outbound, domainStrategy, and prepends IR rules', () {
      final raw = sampleConfig(
        routing: <String, dynamic>{
          'rules': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'field',
              'domain': <String>['geosite:category-ads-all'],
              'outboundTag': 'block',
            },
          ],
        },
      );

      final patched =
          json.decode(V2rayConfigPatcher.patch(raw, directIran: true))
              as Map<String, dynamic>;

      final outbounds = patched['outbounds'] as List<dynamic>;
      expect(
        outbounds.any(
          (o) => o is Map && o['tag'] == 'direct' && o['protocol'] == 'freedom',
        ),
        isTrue,
      );

      final routing = patched['routing'] as Map<String, dynamic>;
      expect(routing['domainStrategy'], 'IPIfNonMatch');

      final rules = routing['rules'] as List<dynamic>;
      expect(rules, hasLength(3));

      final domainRule = rules[0] as Map<String, dynamic>;
      expect(domainRule['outboundTag'], 'direct');
      expect(
        domainRule['domain'],
        equals(<String>[
          'geosite:category-ir',
          'domain:ir',
        ]),
      );
      expect(domainRule['domain'], isNot(contains('geosite:ir')));

      final ipRule = rules[1] as Map<String, dynamic>;
      expect(ipRule['outboundTag'], 'direct');
      expect(ipRule['ip'], equals(<String>['geoip:ir', 'geoip:private']));

      // Preserves existing rule after the prepended Iran rules.
      final preservedRule = rules[2] as Map<String, dynamic>;
      expect(preservedRule['outboundTag'], 'block');
    });

    test('preserves existing domainStrategy and avoids duplicate direct outbound', () {
      final raw = sampleConfig(
        routing: <String, dynamic>{'domainStrategy': 'AsIs'},
        extraOutbounds: <Map<String, dynamic>>[
          <String, dynamic>{'tag': 'direct', 'protocol': 'freedom'},
        ],
      );

      final patched =
          json.decode(V2rayConfigPatcher.patch(raw, directIran: true))
              as Map<String, dynamic>;

      final outbounds = patched['outbounds'] as List<dynamic>;
      final directCount =
          outbounds.where((o) => o is Map && o['tag'] == 'direct').length;
      expect(directCount, 1);

      final routing = patched['routing'] as Map<String, dynamic>;
      expect(routing['domainStrategy'], 'AsIs');
    });
  });

  group('Custom DoH DNS presets', () {
    test('applies Cloudflare DoH preset', () {
      final patched =
          json.decode(
                V2rayConfigPatcher.patch(
                  sampleConfig(),
                  dnsPreset: V2rayConfigPatcher.dnsPresetCloudflare,
                ),
              )
              as Map<String, dynamic>;
      final dns = patched['dns'] as Map<String, dynamic>;
      expect(
        dns['servers'],
        equals(<String>[
          'https://1.1.1.1/dns-query',
          '1.1.1.1',
          '1.0.0.1',
        ]),
      );
    });

    test('applies Quad9 DoH preset', () {
      final patched =
          json.decode(
                V2rayConfigPatcher.patch(
                  sampleConfig(),
                  dnsPreset: V2rayConfigPatcher.dnsPresetQuad9,
                ),
              )
              as Map<String, dynamic>;
      final dns = patched['dns'] as Map<String, dynamic>;
      expect(
        dns['servers'],
        equals(<String>[
          'https://dns.quad9.net/dns-query',
          '9.9.9.9',
          '149.112.112.112',
        ]),
      );
    });

    test('applies AdGuard DoH preset and preserves other dns fields', () {
      final raw = sampleConfig(
        dns: <String, dynamic>{
          'queryStrategy': 'UseIPv4',
          'servers': <String>['8.8.8.8'],
        },
      );
      final patched =
          json.decode(
                V2rayConfigPatcher.patch(
                  raw,
                  dnsPreset: V2rayConfigPatcher.dnsPresetAdguard,
                ),
              )
              as Map<String, dynamic>;
      final dns = patched['dns'] as Map<String, dynamic>;
      expect(dns['queryStrategy'], 'UseIPv4');
      expect(
        dns['servers'],
        equals(<String>[
          'https://dns.adguard-dns.com/dns-query',
          '94.140.14.14',
          '94.140.15.15',
        ]),
      );
    });

    test('ignores unknown dns preset gracefully', () {
      final raw = sampleConfig();
      expect(
        V2rayConfigPatcher.patch(raw, dnsPreset: 'nonexistent'),
        same(raw),
      );
    });
  });

  group('TLS Fragment anti-censorship', () {
    test('injects fragment outbound and dialerProxy on TLS + WS while preserving sockopt', () {
      final raw = sampleConfig(
        security: 'tls',
        network: 'ws',
        sockopt: <String, dynamic>{'tcpFastOpen': true, 'mark': 255},
      );

      final patched =
          json.decode(V2rayConfigPatcher.patch(raw, tlsFragment: true))
              as Map<String, dynamic>;

      final outbounds = patched['outbounds'] as List<dynamic>;
      final primary = outbounds.first as Map<String, dynamic>;
      final streamSettings = primary['streamSettings'] as Map<String, dynamic>;
      final sockopt = streamSettings['sockopt'] as Map<String, dynamic>;

      expect(sockopt['dialerProxy'], 'fragment');
      expect(sockopt['tcpFastOpen'], isTrue);
      expect(sockopt['mark'], 255);

      final fragmentOutbound =
          outbounds.firstWhere((o) => o is Map && o['tag'] == 'fragment')
              as Map<String, dynamic>;
      expect(fragmentOutbound['protocol'], 'freedom');
      final settings = fragmentOutbound['settings'] as Map<String, dynamic>;
      final fragment = settings['fragment'] as Map<String, dynamic>;
      expect(fragment['packets'], '1-3');
      expect(fragment['length'], '10-20');
      expect(fragment['interval'], '10-20');

      final fragStream =
          fragmentOutbound['streamSettings'] as Map<String, dynamic>;
      final fragSockopt = fragStream['sockopt'] as Map<String, dynamic>;
      expect(fragSockopt['tcpNoDelay'], isTrue);
      expect(fragSockopt['domainStrategy'], 'UseIP');
    });

    test('supports tlshello_small, tlshello_medium, and validated custom presets', () {
      final raw = sampleConfig(security: 'tls', network: 'ws');

      final small =
          json.decode(
                V2rayConfigPatcher.patch(
                  raw,
                  tlsFragment: true,
                  tlsFragmentPreset: V2rayConfigPatcher.fragmentPresetTlsSmall,
                ),
              )
              as Map<String, dynamic>;
      final smallFrag =
          (((small['outbounds'] as List<dynamic>).firstWhere(
                    (o) => o is Map && o['tag'] == 'fragment',
                  )
                  as Map<String, dynamic>)['settings']
              as Map<String, dynamic>)['fragment']
              as Map<String, dynamic>;
      expect(smallFrag['packets'], 'tlshello');
      expect(smallFrag['length'], '10-20');
      expect(smallFrag['interval'], '10-20');

      final medium =
          json.decode(
                V2rayConfigPatcher.patch(
                  raw,
                  tlsFragment: true,
                  tlsFragmentPreset: V2rayConfigPatcher.fragmentPresetTlsMedium,
                ),
              )
              as Map<String, dynamic>;
      final mediumFrag =
          (((medium['outbounds'] as List<dynamic>).firstWhere(
                    (o) => o is Map && o['tag'] == 'fragment',
                  )
                  as Map<String, dynamic>)['settings']
              as Map<String, dynamic>)['fragment']
              as Map<String, dynamic>;
      expect(mediumFrag['packets'], 'tlshello');
      expect(mediumFrag['length'], '100-200');
      expect(mediumFrag['interval'], '10-20');

      final custom =
          json.decode(
                V2rayConfigPatcher.patch(
                  raw,
                  tlsFragment: true,
                  tlsFragmentPreset: V2rayConfigPatcher.fragmentPresetCustom,
                  customFragmentPackets: '1-5',
                  customFragmentLength: '20-40',
                  customFragmentInterval: '5-15',
                ),
              )
              as Map<String, dynamic>;
      final customFrag =
          (((custom['outbounds'] as List<dynamic>).firstWhere(
                    (o) => o is Map && o['tag'] == 'fragment',
                  )
                  as Map<String, dynamic>)['settings']
              as Map<String, dynamic>)['fragment']
              as Map<String, dynamic>;
      expect(customFrag['packets'], '1-5');
      expect(customFrag['length'], '20-40');
      expect(customFrag['interval'], '5-15');

      // Malformed custom values fall back safely to valid defaults.
      final invalid =
          json.decode(
                V2rayConfigPatcher.patch(
                  raw,
                  tlsFragment: true,
                  tlsFragmentPreset: V2rayConfigPatcher.fragmentPresetCustom,
                  customFragmentPackets: '50-10',
                  customFragmentLength: '0',
                  customFragmentInterval: 'abc',
                ),
              )
              as Map<String, dynamic>;
      final invalidFrag =
          (((invalid['outbounds'] as List<dynamic>).firstWhere(
                    (o) => o is Map && o['tag'] == 'fragment',
                  )
                  as Map<String, dynamic>)['settings']
              as Map<String, dynamic>)['fragment']
              as Map<String, dynamic>;
      expect(invalidFrag['packets'], '1-3');
      expect(invalidFrag['length'], '10-20');
      expect(invalidFrag['interval'], '10-20');
    });

    test('supports tcp, httpupgrade, and xhttp with TLS', () {
      for (final net in const ['tcp', 'httpupgrade', 'xhttp']) {
        final raw = sampleConfig(security: 'tls', network: net);
        final patched =
            json.decode(V2rayConfigPatcher.patch(raw, tlsFragment: true))
                as Map<String, dynamic>;
        final primary =
            (patched['outbounds'] as List<dynamic>).first
                as Map<String, dynamic>;
        final sockopt =
            (primary['streamSettings'] as Map<String, dynamic>)['sockopt']
                as Map<String, dynamic>;
        expect(sockopt['dialerProxy'], 'fragment', reason: 'network=$net');
      }
    });

    test('leaves Reality, non-TLS, and non-fragmentable networks untouched', () {
      final cases = <({String security, String network})>[
        (security: 'reality', network: 'tcp'),
        (security: 'none', network: 'ws'),
        (security: 'tls', network: 'grpc'),
        (security: 'tls', network: 'kcp'),
      ];

      for (final c in cases) {
        final raw = sampleConfig(security: c.security, network: c.network);
        final patched =
            json.decode(V2rayConfigPatcher.patch(raw, tlsFragment: true))
                as Map<String, dynamic>;
        final outbounds = patched['outbounds'] as List<dynamic>;
        expect(
          outbounds.any((o) => o is Map && o['tag'] == 'fragment'),
          isFalse,
          reason: 'security=${c.security}, network=${c.network}',
        );
        final primary = outbounds.first as Map<String, dynamic>;
        final streamSettings =
            primary['streamSettings'] as Map<String, dynamic>;
        expect(streamSettings['sockopt'], isNull);
      }
    });
  });

  group('Combined options', () {
    test('applies Direct Iran + AdGuard DNS + TLS Fragment together cleanly', () {
      final raw = sampleConfig(security: 'tls', network: 'ws');
      final patchedJson = V2rayConfigPatcher.patch(
        raw,
        directIran: true,
        dnsPreset: V2rayConfigPatcher.dnsPresetAdguard,
        tlsFragment: true,
      );
      final patched = json.decode(patchedJson) as Map<String, dynamic>;

      final outbounds = patched['outbounds'] as List<dynamic>;
      expect(outbounds.map((o) => (o as Map)['tag']).toSet(), {
        'proxy',
        'direct',
        'fragment',
      });

      final dns = patched['dns'] as Map<String, dynamic>;
      expect(
        dns['servers'],
        equals(V2rayConfigPatcher.dnsPresetServers['adguard']),
      );

      final routing = patched['routing'] as Map<String, dynamic>;
      expect(routing['domainStrategy'], 'IPIfNonMatch');
      expect((routing['rules'] as List<dynamic>).length, 2);

      final primary = outbounds.first as Map<String, dynamic>;
      final sockopt =
          (primary['streamSettings'] as Map<String, dynamic>)['sockopt']
              as Map<String, dynamic>;
      expect(sockopt['dialerProxy'], 'fragment');

      // Re-patching an already patched config is idempotent.
      final repatched =
          json.decode(
                V2rayConfigPatcher.patch(
                  patchedJson,
                  directIran: true,
                  dnsPreset: V2rayConfigPatcher.dnsPresetAdguard,
                  tlsFragment: true,
                ),
              )
              as Map<String, dynamic>;
      expect((repatched['outbounds'] as List<dynamic>).length, 3);
      expect(
        ((repatched['routing'] as Map<String, dynamic>)['rules']
                as List<dynamic>)
            .length,
        2,
      );
    });
  });
}
