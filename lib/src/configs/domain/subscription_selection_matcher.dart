import 'dart:convert';

import 'package:vendervpn/core/common/entities/config.dart';

/// Pure non-UUID matching helpers for keeping the user's selected node stable
/// across subscription refreshes.
///
/// Many V2Ray/Xray subscriptions assign the exact same account UUID to every
/// server in the list (and often share the same CDN edge IP/port too), so
/// matching must NEVER rely on UUID alone.
class SubscriptionSelectionMatcher {
  const SubscriptionSelectionMatcher._();

  /// Returns the protocol scheme (lowercase, e.g. `vless`, `vmess`, `trojan`,
  /// `ss`) or an empty string if the URI has no scheme.
  static String protocolOf(String uri) {
    final idx = uri.indexOf('://');
    if (idx <= 0) return '';
    return uri.substring(0, idx).trim().toLowerCase();
  }

  /// Returns a canonical representation of [uri] with its remark stripped so
  /// remark-only upstream edits (e.g. dynamic quota/expiry tags in `#...` or
  /// `vmess://` base64 `ps`) still match the exact same server config.
  static String stripRemark(String uri) {
    final trimmed = uri.trim();
    if (trimmed.isEmpty) return '';

    if (trimmed.toLowerCase().startsWith('vmess://')) {
      final rawPayload = trimmed.substring(8).trim();
      final hashIdx = rawPayload.indexOf('#');
      final b64 = hashIdx >= 0 ? rawPayload.substring(0, hashIdx) : rawPayload;
      try {
        final normalized = base64.normalize(b64);
        final decoded = utf8.decode(base64.decode(normalized));
        final jsonMap = json.decode(decoded);
        if (jsonMap is Map) {
          final entries =
              jsonMap.entries
                  .where((e) => e.key.toString() != 'ps')
                  .map((e) => MapEntry(e.key.toString(), e.value))
                  .toList()
                ..sort((a, b) => a.key.compareTo(b.key));
          final canonical = <String, dynamic>{
            for (final entry in entries) entry.key: entry.value,
          };
          return 'vmess://${json.encode(canonical)}';
        }
      } catch (_) {
        // Fall through to generic fragment stripping for non-JSON vmess URIs.
      }
    }

    final hashIdx = trimmed.indexOf('#');
    return hashIdx >= 0 ? trimmed.substring(0, hashIdx).trim() : trimmed;
  }

  /// Finds the best refreshed replacement for [previous] inside [candidates]
  /// (the refreshed nodes of the same subscription) without ever matching by
  /// UUID:
  /// 1. Exact `id`
  /// 2. Exact `uri`
  /// 3. Same `uri` ignoring remark (tie-broken by exact remark)
  /// 4. Unique exact `remark` (or remark + endpoint tie-breaker)
  /// 5. Unique `address:port` + protocol
  /// 6. First node in the same subscription (`candidates.first`)
  ///
  /// Returns `null` only when [candidates] is empty.
  static Config? matchRefreshedNode(Config previous, List<Config> candidates) {
    if (candidates.isEmpty) return null;

    // 1. Exact ID
    for (final c in candidates) {
      if (c.id == previous.id) return c;
    }

    // 2. Exact raw URI (e.g. legacy ID migration)
    for (final c in candidates) {
      if (c.uri == previous.uri) return c;
    }

    // 3. Same URI ignoring remark (#fragment or vmess `ps`)
    final prevCore = stripRemark(previous.uri);
    if (prevCore.isNotEmpty) {
      final coreMatches = [
        for (final c in candidates)
          if (stripRemark(c.uri) == prevCore) c,
      ];
      if (coreMatches.length == 1) return coreMatches.first;
      if (coreMatches.length > 1) {
        final prevRemark = previous.remark.trim().toLowerCase();
        for (final c in coreMatches) {
          if (c.remark.trim().toLowerCase() == prevRemark) return c;
        }
        return coreMatches.first;
      }
    }

    // 4. Unique exact remark (handles IP/domain rotation behind same server name)
    final prevRemark = previous.remark.trim().toLowerCase();
    final prevAddr = previous.address.trim().toLowerCase();
    final prevProto = protocolOf(previous.uri);
    if (prevRemark.isNotEmpty) {
      final remarkMatches = [
        for (final c in candidates)
          if (c.remark.trim().toLowerCase() == prevRemark) c,
      ];
      if (remarkMatches.length == 1) return remarkMatches.first;
      if (remarkMatches.length > 1) {
        final endpointTieBreak = [
          for (final c in remarkMatches)
            if (c.address.trim().toLowerCase() == prevAddr &&
                c.port == previous.port &&
                protocolOf(c.uri) == prevProto)
              c,
        ];
        if (endpointTieBreak.length == 1) return endpointTieBreak.first;
      }
    }

    // 5. Unique address + port + protocol (only when unambiguous; skips shared CDN edges)
    if (prevAddr.isNotEmpty && previous.port > 0) {
      final endpointMatches = [
        for (final c in candidates)
          if (c.address.trim().toLowerCase() == prevAddr &&
              c.port == previous.port &&
              protocolOf(c.uri) == prevProto)
            c,
      ];
      if (endpointMatches.length == 1) return endpointMatches.first;
    }

    // 6. Stay inside the same subscription instead of jumping to another source
    return candidates.first;
  }

  /// Preserves previously measured pings (and verified server IP when host is
  /// unchanged) on refreshed subscription nodes so refreshing doesn't wipe all
  /// latency badges back to `-1`.
  static List<Config> carryOverPings(
    List<Config> oldSubNodes,
    List<Config> newModels,
  ) {
    if (oldSubNodes.isEmpty || newModels.isEmpty) return newModels;

    final byId = <String, Config>{};
    final byUri = <String, Config>{};
    final byCore = <String, Config?>{};

    for (final old in oldSubNodes) {
      if ((old.ping ?? -1) <= 0 && old.serverIp == null) continue;
      byId[old.id] = old;
      byUri[old.uri] = old;
      final core = stripRemark(old.uri);
      if (core.isNotEmpty) {
        // Mark ambiguous cores as null so shared endpoints never borrow wrong pings.
        byCore[core] = byCore.containsKey(core) ? null : old;
      }
    }

    return [
      for (final model in newModels)
        _mergeMeasuredFields(
          model,
          byId[model.id] ?? byUri[model.uri] ?? byCore[stripRemark(model.uri)],
        ),
    ];
  }

  static Config _mergeMeasuredFields(Config fresh, Config? previous) {
    if (previous == null) return fresh;
    final prevPing = previous.ping ?? -1;
    final freshPing = fresh.ping ?? -1;
    final keepPing = freshPing <= 0 && prevPing > 0;
    final keepServerIp =
        fresh.serverIp == null &&
        previous.serverIp != null &&
        fresh.address.trim().toLowerCase() ==
            previous.address.trim().toLowerCase();
    if (!keepPing && !keepServerIp) return fresh;
    return fresh.copyWith(
      ping: keepPing ? prevPing : fresh.ping,
      serverIp: keepServerIp ? previous.serverIp : fresh.serverIp,
    );
  }
}
