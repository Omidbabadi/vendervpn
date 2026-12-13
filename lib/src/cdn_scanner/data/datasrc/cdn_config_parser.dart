import 'dart:convert';

import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_target.dart';

/// Reads and rewrites the v2ray JSON inside a [Config] for the scanner.
/// Pure parsing, no networking.
class CdnConfigParser {
  const CdnConfigParser();

  static const _supportedProtocols = ['vless', 'vmess', 'trojan'];

  /// The probe target of [config], or null when it can't be routed through
  /// the scanner: VLESS/VMess/Trojan over TLS with a `httpupgrade`/`ws`/
  /// `xhttp` transport whose SNI or Host is a domain (not a raw IP).
  CdnTarget? parseTarget(Config config) {
    try {
      final proxy = _proxyOutbound(_decode(config));
      if (proxy == null) return null;
      if (!_supportedProtocols.contains(proxy['protocol'])) return null;

      final stream = proxy['streamSettings'] as Map?;
      if (stream == null || stream['security'] != 'tls') return null;

      final transport = CdnTransport.tryParse(stream['network'] as String?);
      if (transport == null) return null;

      final transportSettings = stream['${transport.name}Settings'] as Map?;
      final headers = transportSettings?['headers'] as Map?;
      final transportHost =
          (headers?['Host'] as String?) ?? transportSettings?['host'] as String?;
      final tlsSni =
          (stream['tlsSettings'] as Map?)?['serverName'] as String?;

      final sni = _firstNonEmpty(tlsSni, transportHost);
      if (sni == null || _looksLikeIpv4(sni)) return null;

      return CdnTarget(
        sni: sni,
        host: _firstNonEmpty(transportHost, sni)!,
        port: _originalPort(proxy) ?? config.port,
        path: _firstNonEmpty(transportSettings?['path'] as String?, '/')!,
        transport: transport,
      );
    } catch (_) {
      return null;
    }
  }

  /// Clones [config], swapping only the proxy outbound's connection
  /// `address` to [ip] (`vnext[]` or `servers[]`), preserving port, uuid,
  /// SNI, Host, path and transport.
  Config withAddress(Config config, String ip) {
    final parsed = _decode(config);
    final proxy = _proxyOutbound(parsed);
    final settings = proxy?['settings'] as Map<String, dynamic>?;
    for (final key in const ['vnext', 'servers']) {
      for (final entry in (settings?[key] as List?) ?? const []) {
        if (entry is Map) entry['address'] = ip;
      }
    }
    return config.copyWith(
      configjson: const JsonEncoder.withIndent('  ').convert(parsed),
      serverIp: ip,
    );
  }

  Map<String, dynamic> _decode(Config config) =>
      jsonDecode(config.configjson) as Map<String, dynamic>;

  Map<String, dynamic>? _proxyOutbound(Map<String, dynamic> parsed) {
    final outbounds = parsed['outbounds'] as List?;
    if (outbounds == null) return null;
    for (final outbound in outbounds) {
      if (outbound is Map<String, dynamic> && outbound['tag'] == 'proxy') {
        return outbound;
      }
    }
    // Fallback for imported/custom configs whose proxy outbound uses a custom tag.
    for (final outbound in outbounds) {
      if (outbound is Map<String, dynamic> &&
          _supportedProtocols.contains(outbound['protocol'])) {
        return outbound;
      }
    }
    return null;
  }

  int? _originalPort(Map<String, dynamic> proxy) {
    final settings = proxy['settings'] as Map?;
    for (final key in const ['vnext', 'servers']) {
      final entries = settings?[key] as List?;
      if (entries != null && entries.isNotEmpty) {
        return (entries.first['port'] as num?)?.toInt();
      }
    }
    return null;
  }

  String? _firstNonEmpty(String? a, String? b) =>
      (a != null && a.isNotEmpty) ? a : (b != null && b.isNotEmpty ? b : null);

  bool _looksLikeIpv4(String host) {
    final parts = host.split('.');
    return parts.length == 4 && parts.every((p) => int.tryParse(p) != null);
  }
}
