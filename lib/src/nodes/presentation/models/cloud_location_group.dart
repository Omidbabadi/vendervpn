import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/utils/country_names.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_probe_datasrc.dart';

/// Presentation-only grouping of Cloud Nodes (`NodeSource.cloudTag`
/// [Config]s) by country, for the Cloud Nodes tab. Built purely in the UI
/// layer from whatever [Config] list is currently loaded — it never touches
/// `CacheHelper` or any repository, so the underlying per-node models stay
/// intact. Local Nodes are never grouped this way.
class CloudLocationGroup {
  const CloudLocationGroup({
    required this.countryCode,
    required this.countryName,
    required this.flagEmoji,
    required this.nodes,
    this.bestPingMs,
  });

  /// ISO 3166-1 alpha-2 code (e.g. `'US'`, `'DE'`), or `'OTHER'` when the
  /// node has no usable country code.
  final String countryCode;

  final String countryName;

  /// The flag emoji for [countryCode]; empty for `'OTHER'`.
  final String flagEmoji;

  final List<Config> nodes;

  /// Lowest positive measured ping (ms) among [nodes], if any.
  final int? bestPingMs;

  bool get isOther => countryCode == 'OTHER';

  /// Whether any node in this location is CDN-capable, i.e. eligible for
  /// the Multi-CDN Clean IP Scanner. Drives the long-press mode selector
  /// and the Aggressive-mode badge on [CloudLocationTile].
  bool get hasCdnConfig => nodes.any(sl<CdnProbeDatasrc>().isCdnCapable);

  /// The grouping key a single [config] belongs to, matching the key used
  /// by [groupByCountry].
  static String keyFor(Config config) {
    final code = config.country?.toUpperCase().trim();
    return (code != null && code.length == 2) ? code : 'OTHER';
  }

  /// Groups cloud [configs] by `config.country?.toUpperCase() ?? 'OTHER'`.
  /// Callers should pass only `NodeSource.cloudTag` configs; Local Nodes are
  /// never grouped.
  static List<CloudLocationGroup> groupByCountry(List<Config> configs) {
    final byCode = <String, List<Config>>{};
    for (final config in configs) {
      byCode.putIfAbsent(keyFor(config), () => []).add(config);
    }

    final groups = [
      for (final entry in byCode.entries)
        CloudLocationGroup(
          countryCode: entry.key,
          countryName: CountryNames.nameFor(entry.key),
          flagEmoji: _flagEmojiFor(entry.key),
          nodes: entry.value,
          bestPingMs: _bestPing(entry.value),
        ),
    ];

    // 'OTHER' always last; everything else alphabetically by display name.
    groups.sort((a, b) {
      if (a.isOther != b.isOther) return a.isOther ? 1 : -1;
      return a.countryName.compareTo(b.countryName);
    });
    return groups;
  }

  static int? _bestPing(List<Config> nodes) {
    int? best;
    for (final node in nodes) {
      final ping = node.ping;
      if (ping != null && ping > 0 && (best == null || ping < best)) {
        best = ping;
      }
    }
    return best;
  }

  /// The flag emoji built from the two regional-indicator symbols for
  /// [code] (e.g. `'US'` → 🇺🇸), or empty for `'OTHER'`/invalid codes.
  static String _flagEmojiFor(String code) {
    if (code == 'OTHER' || code.length != 2) return '';
    const base = 0x1F1E6;
    const aCode = 65; // 'A'
    final first = code.codeUnitAt(0) - aCode + base;
    final second = code.codeUnitAt(1) - aCode + base;
    if (first < base || second < base) return '';
    return String.fromCharCodes([first, second]);
  }
}
