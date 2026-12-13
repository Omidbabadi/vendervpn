import 'dart:convert';

/// Pure-Dart Xray/V2Ray JSON configuration patcher that applies user routing,
/// DNS-over-HTTPS, and anti-censorship TLS fragment preferences without
/// mutating the original persisted node config.
abstract final class V2rayConfigPatcher {
  static const directCountryOff = 'off';
  static const directCountryIr = 'ir';
  static const directCountryCn = 'cn';
  static const directCountryRu = 'ru';
  static const directCountryTr = 'tr';
  static const directCountryAe = 'ae';
  static const directCountrySa = 'sa';
  static const directCountryPk = 'pk';
  static const directCountryEg = 'eg';
  static const directCountryBy = 'by';
  static const directCountryTm = 'tm';
  static const directCountryVn = 'vn';
  static const directCountryId = 'id';

  /// Verified direct-bypass rules for high-VPN-usage countries.
  /// Every `geosite:*` and `geoip:*` tag here is verified present in the
  /// bundled `libv2ray.aar` (`geosite.dat` + `geoip.dat`) so Xray never fails
  /// to boot with an unknown geodata code.
  static const Map<String, ({List<String> domains, List<String> ips})>
  directCountryRules = {
    directCountryIr: (
      domains: <String>['geosite:category-ir', 'domain:ir'],
      ips: <String>['geoip:ir', 'geoip:private'],
    ),
    directCountryCn: (
      domains: <String>['geosite:cn', 'domain:cn'],
      ips: <String>['geoip:cn', 'geoip:private'],
    ),
    directCountryRu: (
      domains: <String>['geosite:category-ru', 'domain:ru', 'domain:su'],
      ips: <String>['geoip:ru', 'geoip:private'],
    ),
    directCountryTr: (
      domains: <String>['domain:tr'],
      ips: <String>['geoip:tr', 'geoip:private'],
    ),
    directCountryAe: (
      domains: <String>['domain:ae'],
      ips: <String>['geoip:ae', 'geoip:private'],
    ),
    directCountrySa: (
      domains: <String>['domain:sa'],
      ips: <String>['geoip:sa', 'geoip:private'],
    ),
    directCountryPk: (
      domains: <String>['domain:pk'],
      ips: <String>['geoip:pk', 'geoip:private'],
    ),
    directCountryEg: (
      domains: <String>['domain:eg'],
      ips: <String>['geoip:eg', 'geoip:private'],
    ),
    directCountryBy: (
      domains: <String>['domain:by'],
      ips: <String>['geoip:by', 'geoip:private'],
    ),
    directCountryTm: (
      domains: <String>['domain:tm'],
      ips: <String>['geoip:tm', 'geoip:private'],
    ),
    directCountryVn: (
      domains: <String>['domain:vn'],
      ips: <String>['geoip:vn', 'geoip:private'],
    ),
    directCountryId: (
      domains: <String>['domain:id'],
      ips: <String>['geoip:id', 'geoip:private'],
    ),
  };

  /// Ordered list of supported direct-bypass country codes for UI pickers.
  static const List<String> supportedDirectCountries = <String>[
    directCountryIr,
    directCountryCn,
    directCountryRu,
    directCountryTr,
    directCountryAe,
    directCountrySa,
    directCountryPk,
    directCountryEg,
    directCountryBy,
    directCountryTm,
    directCountryVn,
    directCountryId,
  ];

  static String sanitizeDirectCountry(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (directCountryRules.containsKey(normalized)) return normalized;
    return directCountryOff;
  }

  static const dnsPresetAuto = 'auto';
  static const dnsPresetCloudflare = 'cloudflare';
  static const dnsPresetQuad9 = 'quad9';
  static const dnsPresetAdguard = 'adguard';

  /// Fragment presets.
  /// - [fragmentPresetTcpSafe] (`1-3`, `10-20`, `10-20`): pure TCP-layer split;
  ///   never rewrites TLS record headers so Cloudflare Edge & strict middleboxes
  ///   do not reply with TCP RST.
  /// - [fragmentPresetTlsSmall] (`tlshello`, `10-20`, `10-20`): small TLS
  ///   ClientHello split for aggressive SNI DPI.
  /// - [fragmentPresetTlsMedium] (`tlshello`, `100-200`, `10-20`): legacy
  ///   medium TLS ClientHello split.
  /// - [fragmentPresetCustom]: user-provided `packets`, `length`, `interval`.
  static const fragmentPresetTcpSafe = 'tcp_1_3';
  static const fragmentPresetTlsSmall = 'tlshello_small';
  static const fragmentPresetTlsMedium = 'tlshello_medium';
  static const fragmentPresetCustom = 'custom';

  static const defaultFragmentPackets = '1-3';
  static const defaultFragmentLength = '10-20';
  static const defaultFragmentInterval = '10-20';

  static const Map<String, ({String packets, String length, String interval})>
  fragmentPresets = {
    fragmentPresetTcpSafe: (
      packets: '1-3',
      length: '10-20',
      interval: '10-20',
    ),
    fragmentPresetTlsSmall: (
      packets: 'tlshello',
      length: '10-20',
      interval: '10-20',
    ),
    fragmentPresetTlsMedium: (
      packets: 'tlshello',
      length: '100-200',
      interval: '10-20',
    ),
  };

  static final RegExp _rangePattern = RegExp(r'^\d+(-\d+)?$');

  /// Validates and normalizes a fragment `packets` value (`tlshello` or `N` / `N-M`).
  static String sanitizeFragmentPackets(String? raw) {
    final trimmed = (raw ?? '').trim().toLowerCase();
    if (trimmed == 'tlshello') return 'tlshello';
    if (_isValidRange(trimmed, minValue: 1, maxValue: 65535)) return trimmed;
    return defaultFragmentPackets;
  }

  /// Validates and normalizes a fragment `length` value (`N` or `N-M`, bytes >= 1).
  static String sanitizeFragmentLength(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (_isValidRange(trimmed, minValue: 1, maxValue: 65535)) return trimmed;
    return defaultFragmentLength;
  }

  /// Validates and normalizes a fragment `interval` value (`N` or `N-M`, ms >= 0).
  static String sanitizeFragmentInterval(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (_isValidRange(trimmed, minValue: 0, maxValue: 10000)) return trimmed;
    return defaultFragmentInterval;
  }

  static bool _isValidRange(
    String value, {
    required int minValue,
    required int maxValue,
  }) {
    if (!_rangePattern.hasMatch(value)) return false;
    final parts = value.split('-');
    final start = int.tryParse(parts[0]);
    if (start == null || start < minValue || start > maxValue) return false;
    if (parts.length == 1) return true;
    final end = int.tryParse(parts[1]);
    if (end == null || end < start || end > maxValue) return false;
    return true;
  }

  static ({String packets, String length, String interval})
  resolveFragmentProfile({
    String preset = fragmentPresetTcpSafe,
    String? customPackets,
    String? customLength,
    String? customInterval,
  }) {
    if (preset == fragmentPresetCustom) {
      return (
        packets: sanitizeFragmentPackets(customPackets),
        length: sanitizeFragmentLength(customLength),
        interval: sanitizeFragmentInterval(customInterval),
      );
    }
    return fragmentPresets[preset] ?? fragmentPresets[fragmentPresetTcpSafe]!;
  }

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
    String directCountry = directCountryOff,
    String dnsPreset = dnsPresetAuto,
    bool tlsFragment = false,
    String tlsFragmentPreset = fragmentPresetTcpSafe,
    String? customFragmentPackets,
    String? customFragmentLength,
    String? customFragmentInterval,
  }) {
    final resolvedCountry = sanitizeDirectCountry(
      directCountry != directCountryOff
          ? directCountry
          : (directIran ? directCountryIr : directCountryOff),
    );
    final dnsServers =
        dnsPreset != dnsPresetAuto ? dnsPresetServers[dnsPreset] : null;
    if (resolvedCountry == directCountryOff &&
        dnsServers == null &&
        !tlsFragment) {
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

    if (resolvedCountry != directCountryOff) {
      _applyDirectCountry(config, resolvedCountry);
    }
    if (dnsServers != null) {
      _applyDnsPreset(config, dnsServers);
    }
    if (tlsFragment) {
      final profile = resolveFragmentProfile(
        preset: tlsFragmentPreset,
        customPackets: customFragmentPackets,
        customLength: customFragmentLength,
        customInterval: customFragmentInterval,
      );
      _applyTlsFragment(config, profile);
    }

    return json.encode(config);
  }

  static void _applyDirectCountry(
    Map<String, dynamic> config,
    String countryCode,
  ) {
    final countryRule = directCountryRules[countryCode];
    if (countryRule == null) return;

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

    final primaryDomain = countryRule.domains.first;
    final primaryIp = countryRule.ips.first;

    final existingRules = _ensureList(routing, 'rules');
    final hasDomainRule = existingRules.any(
      (r) =>
          r is Map &&
          r['outboundTag'] == 'direct' &&
          r['domain'] is List &&
          (r['domain'] as List).contains(primaryDomain),
    );
    final hasIpRule = existingRules.any(
      (r) =>
          r is Map &&
          r['outboundTag'] == 'direct' &&
          r['ip'] is List &&
          (r['ip'] as List).contains(primaryIp),
    );

    final rulesToPrepend = <Map<String, dynamic>>[
      if (!hasDomainRule)
        <String, dynamic>{
          'type': 'field',
          'domain': List<String>.from(countryRule.domains),
          'outboundTag': 'direct',
        },
      if (!hasIpRule)
        <String, dynamic>{
          'type': 'field',
          'ip': List<String>.from(countryRule.ips),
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

  static void _applyTlsFragment(
    Map<String, dynamic> config,
    ({String packets, String length, String interval}) profile,
  ) {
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
            'packets': profile.packets,
            'length': profile.length,
            'interval': profile.interval,
          },
        },
        'streamSettings': <String, dynamic>{
          'sockopt': <String, dynamic>{
            'tcpNoDelay': true,
            'domainStrategy': 'UseIP',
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
