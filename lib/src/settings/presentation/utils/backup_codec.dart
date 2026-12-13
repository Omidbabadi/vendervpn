import 'dart:convert';

import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';

enum BackupErrorCode {
  invalidJson,
  unsupportedVersion,
  emptyPayload,
}

class BackupFormatException implements Exception {
  const BackupFormatException(this.code);
  final BackupErrorCode code;
}

class RoutingBackupData {
  const RoutingBackupData({
    required this.directCountry,
    required this.dnsPreset,
    required this.tlsFragmentEnabled,
    this.tlsFragmentPreset = V2rayConfigPatcher.fragmentPresetTcpSafe,
    this.tlsFragmentPackets = V2rayConfigPatcher.defaultFragmentPackets,
    this.tlsFragmentLength = V2rayConfigPatcher.defaultFragmentLength,
    this.tlsFragmentInterval = V2rayConfigPatcher.defaultFragmentInterval,
  });

  final String directCountry;
  bool get directIranEnabled =>
      directCountry == V2rayConfigPatcher.directCountryIr;
  final String dnsPreset;
  final bool tlsFragmentEnabled;
  final String tlsFragmentPreset;
  final String tlsFragmentPackets;
  final String tlsFragmentLength;
  final String tlsFragmentInterval;
}

class ParsedBackup {
  const ParsedBackup({
    required this.localConfigs,
    required this.subscriptions,
    this.routing,
  });

  final List<Map<String, String>> localConfigs;
  final List<Map<String, dynamic>> subscriptions;
  final RoutingBackupData? routing;
}

/// Versioned JSON codec for exporting and safely restoring local configs,
/// subscriptions, and VPN routing preferences.
abstract final class BackupCodec {
  static const schemaVersion = 1;

  static String encodeFromCache(CacheHelper cache) {
    final payload = <String, dynamic>{
      'v': schemaVersion,
      'app': 'vendervpn',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'routing': <String, dynamic>{
        'directCountry': cache.directCountry,
        'directIranEnabled': cache.directIranEnabled,
        'dnsPreset': cache.dnsPreset,
        'tlsFragmentEnabled': cache.tlsFragmentEnabled,
        'tlsFragmentPreset': cache.tlsFragmentPreset,
        'tlsFragmentPackets': cache.tlsFragmentPackets,
        'tlsFragmentLength': cache.tlsFragmentLength,
        'tlsFragmentInterval': cache.tlsFragmentInterval,
      },
      'localConfigs': cache.localConfigs,
      'subscriptions': cache.subscriptions,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Parses and strictly validates a JSON backup payload. Throws
  /// [BackupFormatException] on malformed input or unsupported schema version.
  static ParsedBackup parse(String raw) {
    final dynamic decoded;
    try {
      decoded = json.decode(raw.trim());
    } catch (_) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }
    if (decoded is! Map) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }

    final version = decoded['v'];
    if (version is! int) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }
    if (version != schemaVersion) {
      throw const BackupFormatException(BackupErrorCode.unsupportedVersion);
    }

    final rawConfigs = decoded['localConfigs'];
    if (rawConfigs != null && rawConfigs is! List) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }
    final parsedConfigs = <Map<String, String>>[];
    if (rawConfigs is List) {
      for (final item in rawConfigs) {
        if (item is! Map) continue;
        final uri = (item['uri']?.toString() ?? '').trim();
        if (uri.isEmpty) continue;
        final normalized = <String, String>{};
        item.forEach((key, value) {
          if (value != null) {
            normalized[key.toString()] = value.toString();
          }
        });
        normalized['uri'] = uri;
        parsedConfigs.add(normalized);
      }
    }

    final rawSubs = decoded['subscriptions'];
    if (rawSubs != null && rawSubs is! List) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }
    final parsedSubs = <Map<String, dynamic>>[];
    if (rawSubs is List) {
      for (final item in rawSubs) {
        if (item is! Map) continue;
        final url = (item['url']?.toString() ?? '').trim();
        if (!url.startsWith('http://') && !url.startsWith('https://')) {
          continue;
        }
        final copy = Map<String, dynamic>.from(item);
        copy['url'] = url;
        parsedSubs.add(copy);
      }
    }

    final rawRouting = decoded['routing'];
    if (rawRouting != null && rawRouting is! Map) {
      throw const BackupFormatException(BackupErrorCode.invalidJson);
    }
    RoutingBackupData? routing;
    if (rawRouting is Map) {
      final rawDirectCountry = rawRouting['directCountry'];
      final rawDirectIran = rawRouting['directIranEnabled'];
      final String directCountry;
      if (rawDirectCountry is String &&
          CacheHelper.validDirectCountries.contains(
            rawDirectCountry.trim().toLowerCase(),
          )) {
        directCountry = rawDirectCountry.trim().toLowerCase();
      } else if (rawDirectIran is bool && rawDirectIran) {
        directCountry = V2rayConfigPatcher.directCountryIr;
      } else {
        directCountry = V2rayConfigPatcher.directCountryOff;
      }
      final rawDns = rawRouting['dnsPreset'];
      final rawFragment = rawRouting['tlsFragmentEnabled'];
      final rawFragmentPreset = rawRouting['tlsFragmentPreset'];
      final rawFragmentPackets = rawRouting['tlsFragmentPackets'];
      final rawFragmentLength = rawRouting['tlsFragmentLength'];
      final rawFragmentInterval = rawRouting['tlsFragmentInterval'];
      final dnsPreset =
          rawDns is String && CacheHelper.validDnsPresets.contains(rawDns)
              ? rawDns
              : 'auto';
      final tlsFragmentPreset =
          rawFragmentPreset is String &&
                  CacheHelper.validTlsFragmentPresets.contains(
                    rawFragmentPreset,
                  )
              ? rawFragmentPreset
              : V2rayConfigPatcher.fragmentPresetTcpSafe;
      routing = RoutingBackupData(
        directCountry: directCountry,
        dnsPreset: dnsPreset,
        tlsFragmentEnabled: rawFragment is bool ? rawFragment : false,
        tlsFragmentPreset: tlsFragmentPreset,
        tlsFragmentPackets: V2rayConfigPatcher.sanitizeFragmentPackets(
          rawFragmentPackets is String ? rawFragmentPackets : null,
        ),
        tlsFragmentLength: V2rayConfigPatcher.sanitizeFragmentLength(
          rawFragmentLength is String ? rawFragmentLength : null,
        ),
        tlsFragmentInterval: V2rayConfigPatcher.sanitizeFragmentInterval(
          rawFragmentInterval is String ? rawFragmentInterval : null,
        ),
      );
    }

    if (parsedConfigs.isEmpty && parsedSubs.isEmpty && routing == null) {
      throw const BackupFormatException(BackupErrorCode.emptyPayload);
    }

    return ParsedBackup(
      localConfigs: parsedConfigs,
      subscriptions: parsedSubs,
      routing: routing,
    );
  }

  /// Merges [backup] into [cache] without losing existing items unless they
  /// share the same identifier or link/URL.
  static Future<void> applyToCache(
    CacheHelper cache,
    ParsedBackup backup,
  ) async {
    if (backup.localConfigs.isNotEmpty) {
      final mergedByKey = <String, Map<String, String>>{};
      for (final existing in cache.localConfigs) {
        final map = <String, String>{};
        existing.forEach((k, v) {
          if (v != null) map[k] = v.toString();
        });
        final key =
            (map['id'] ?? '').isNotEmpty ? map['id']! : (map['uri'] ?? '');
        if (key.isNotEmpty) mergedByKey[key] = map;
      }
      for (final incoming in backup.localConfigs) {
        final key =
            (incoming['id'] ?? '').isNotEmpty
                ? incoming['id']!
                : (incoming['uri'] ?? '');
        if (key.isNotEmpty) mergedByKey[key] = incoming;
      }
      await cache.cacheLocalConfigs(mergedByKey.values.toList());
    }

    if (backup.subscriptions.isNotEmpty) {
      final mergedSubs = <String, Map<String, dynamic>>{};
      for (final existing in cache.subscriptions) {
        final url = (existing['url']?.toString() ?? '').trim();
        if (url.isNotEmpty) mergedSubs[url] = existing;
      }
      for (final incoming in backup.subscriptions) {
        final url = (incoming['url']?.toString() ?? '').trim();
        if (url.isNotEmpty) mergedSubs[url] = incoming;
      }
      await cache.cacheSubscriptions(mergedSubs.values.toList());
    }

    final routing = backup.routing;
    if (routing != null) {
      await cache.setDirectCountry(routing.directCountry);
      await cache.setDnsPreset(routing.dnsPreset);
      await cache.setTlsFragmentEnabled(routing.tlsFragmentEnabled);
      await cache.setTlsFragmentPreset(routing.tlsFragmentPreset);
      await cache.setTlsFragmentPackets(routing.tlsFragmentPackets);
      await cache.setTlsFragmentLength(routing.tlsFragmentLength);
      await cache.setTlsFragmentInterval(routing.tlsFragmentInterval);
    }
  }
}
