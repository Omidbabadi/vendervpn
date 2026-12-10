import 'dart:convert';

/// Pure-Dart Xray/V2Ray JSON configuration patcher that applies user routing,
/// DNS-over-HTTPS, and anti-censorship TLS fragment preferences without
/// mutating the original persisted node config.
abstract final class V2rayConfigPatcher {
  static const dnsPresetAuto = 'auto';
  static const dnsPresetCloudflare = 'cloudflare';
  static const dnsPresetQuad9 = 'quad9';
  static const dnsPresetAdguard = 'adguard';

  static const Map<String, List<String>> dnsPresetServers = {
    dnsPresetCloudflare: [
      'https://1.1.1.1/dns-query',
      '1.1.1.1',
      '1.0.0.1',
    ],
    dnsPresetQuad9: [
      'https://dns.quad9.net/dns-query',
      '9.9.9.9',
      '149.112.112.112',
    ],
    dnsPresetAdguard: [
      'https://dns.adguard-dns.com/dns-query',
      '94.140.14.14',
      '94.140.15.15',
    ],
  };

  static const Set<String> _fragmentableNetworks = {
    'tcp',
    'ws',
    'httpupgrade',
    'xhttp',
  };

  /// Applies the requested routing, DNS, and TLS fragment overrides to
  /// [rawJson]. Returns [rawJson] unchanged if no patch is requested or if
  /// [rawJson] is not a valid JSON object.
  static String patch(
    String rawJson, {
    bool directIran = false,
    String dnsPreset = dnsPresetAuto,
    bool tlsFragment = false,
  }) {
    final dnsServers =
        dnsPreset != dnsPresetAuto ? dnsPresetServers[dnsPreset] : null;
    if (!directIran && dnsServers == null && !tlsFragment) {
      return rawJson;
    }

    final dynamic decoded;
    try {
      decoded = json.decode(rawJson);
    } catch (_) {
      return rawJson;
    }
    if (decoded is! Map) {
      return rawJson;
    }

    final config = _deepCopyMap(decoded);

    if (directIran) {
      _applyDirectIran(config);
    }
    if (dnsServers != null) {
      _applyDnsPreset(config, dnsServers);
    }
    if (tlsFragment) {
      _applyTlsFragment(config);
    }

    return json.encode(config);
  }

  static void _applyDirectIran(Map<String, dynamic> config) {
    final outbounds = _ensureList(config, 'outbounds');
    final hasDirect = outbounds.any(
      (o) => o is Map && o['tag'] == 'direct',
    );
    if (!hasDirect) {
      outbounds.add(<String, dynamic>{
        'tag': 'direct',
        'protocol': 'freedom',
      });
    }

    final routing = _ensureMap(config, 'routing');
    final existingStrategy = routing['domainStrategy'];
    if (existingStrategy is! String || existingStrategy.trim().isEmpty) {
      routing['domainStrategy'] = 'IPIfNonMatch';
    }

    final existingRules = _ensureList(routing, 'rules');
    final hasIranDomainRule = existingRules.any(
      (r) =>
          r is Map &&
          r['outboundTag'] == 'direct' &&
          r['domain'] is List &&
          (r['domain'] as List).contains('geosite:ir'),
    );
    final hasIranIpRule = existingRules.any(
      (r) =>
          r is Map &&
          r['outboundTag'] == 'direct' &&
          r['ip'] is List &&
          (r['ip'] as List).contains('geoip:ir'),
    );

    final rulesToPrepend = <Map<String, dynamic>>[
      if (!hasIranDomainRule)
        <String, dynamic>{
          'type': 'field',
          'domain': <String>[
            'geosite:ir',
            'geosite:category-ir',
            r'regexp:.*\.ir$',
          ],
          'outboundTag': 'direct',
        },
      if (!hasIranIpRule)
        <String, dynamic>{
          'type': 'field',
          'ip': <String>['geoip:ir', 'geoip:private'],
          'outboundTag': 'direct',
        },
    ];

    if (rulesToPrepend.isNotEmpty) {
      routing['rules'] = <dynamic>[...rulesToPrepend, ...existingRules];
    }
  }

  static void _applyDnsPreset(
    Map<String, dynamic> config,
    List<String> servers,
  ) {
    final dns = _ensureMap(config, 'dns');
    dns['servers'] = List<String>.from(servers);
  }

  static void _applyTlsFragment(Map<String, dynamic> config) {
    final rawOutbounds = config['outbounds'];
    if (rawOutbounds is! List || rawOutbounds.isEmpty) return;

    final firstOutbound = rawOutbounds.first;
    if (firstOutbound is! Map<String, dynamic>) return;

    final rawStreamSettings = firstOutbound['streamSettings'];
    if (rawStreamSettings is! Map<String, dynamic>) return;

    final security = (rawStreamSettings['security'] as String?)?.toLowerCase();
    if (security != 'tls') return;

    final network =
        ((rawStreamSettings['network'] as String?) ?? 'tcp').toLowerCase();
    if (!_fragmentableNetworks.contains(network)) return;

    final hasFragmentOutbound = rawOutbounds.any(
      (o) => o is Map && o['tag'] == 'fragment',
    );
    if (!hasFragmentOutbound) {
      rawOutbounds.add(<String, dynamic>{
        'tag': 'fragment',
        'protocol': 'freedom',
        'settings': <String, dynamic>{
          'fragment': <String, dynamic>{
            'packets': 'tlshello',
            'length': '100-200',
            'interval': '10-20',
          },
        },
      });
    }

    final sockopt = _ensureMap(rawStreamSettings, 'sockopt');
    sockopt['dialerProxy'] = 'fragment';
  }

  static Map<String, dynamic> _ensureMap(
    Map<String, dynamic> parent,
    String key,
  ) {
    final existing = parent[key];
    if (existing is Map<String, dynamic>) return existing;
    if (existing is Map) {
      final copy = _deepCopyMap(existing);
      parent[key] = copy;
      return copy;
    }
    final created = <String, dynamic>{};
    parent[key] = created;
    return created;
  }

  static List<dynamic> _ensureList(
    Map<String, dynamic> parent,
    String key,
  ) {
    final existing = parent[key];
    if (existing is List<dynamic>) return existing;
    final created = <dynamic>[];
    parent[key] = created;
    return created;
  }

  static Map<String, dynamic> _deepCopyMap(Map<dynamic, dynamic> source) {
    final result = <String, dynamic>{};
    source.forEach((key, value) {
      result[key.toString()] = _deepCopyValue(value);
    });
    return result;
  }

  static dynamic _deepCopyValue(dynamic value) {
    if (value is Map) return _deepCopyMap(value);
    if (value is List) return value.map(_deepCopyValue).toList();
    return value;
  }
}
