import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/subscription_item.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/v2ray_import_helper.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/home/presentation/views/widgets/config_tile.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/subscription_expansion_card.dart';

class LocalNodesGroupedList extends ConsumerWidget {
  const LocalNodesGroupedList({
    super.key,
    required this.localConfigs,
    required this.subscriptions,
    required this.isConnected,
    required this.collapsedSubKeys,
    this.searchQuery = '',
    this.sortByFastest = false,
  });

  final List<Config> localConfigs;
  final List<SubscriptionItem> subscriptions;
  final bool isConnected;
  final Set<String> collapsedSubKeys;
  final String searchQuery;
  final bool sortByFastest;

  bool _matchesQuery(Config config, String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final protocol = V2rayImportHelper.protocolOf(config.uri).toLowerCase();
    final country = (config.country ?? '').toLowerCase();
    return config.remark.toLowerCase().contains(normalizedQuery) ||
        country.contains(normalizedQuery) ||
        protocol.contains(normalizedQuery) ||
        config.address.toLowerCase().contains(normalizedQuery);
  }

  List<Config> _sortNodes(List<Config> nodes) {
    if (!sortByFastest) return nodes;
    final copy = [...nodes];
    copy.sort((a, b) {
      final pa = (a.ping ?? -1) > 0 ? a.ping! : 1 << 30;
      final pb = (b.ping ?? -1) > 0 ? b.ping! : 1 << 30;
      return pa.compareTo(pb);
    });
    return copy;
  }

  String? _fastestNodeId(List<Config> nodes) {
    String? bestId;
    var bestPing = 1 << 30;
    for (final node in nodes) {
      final p = node.ping ?? -1;
      if (p > 0 && p < bestPing) {
        bestPing = p;
        bestId = node.id;
      }
    }
    return bestId;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final normalizedQuery = searchQuery.trim().toLowerCase();
    final isFiltering = normalizedQuery.isNotEmpty;

    final filteredConfigs =
        isFiltering
            ? localConfigs.where((c) => _matchesQuery(c, normalizedQuery)).toList()
            : localConfigs;
    final fastestId = _fastestNodeId(filteredConfigs);

    // Group subscription configs by their `importedFrom` tag (e.g. `sub:<id>`)
    final subGroups = <String, List<Config>>{};
    final directNodes = <Config>[];

    for (final config in filteredConfigs) {
      if (config.importedFrom.startsWith('sub:')) {
        subGroups.putIfAbsent(config.importedFrom, () => []).add(config);
      } else {
        directNodes.add(config);
      }
    }

    final groupEntries =
        <
          ({String key, String name, SubscriptionItem? sub, List<Config> nodes})
        >[];
    final handledKeys = <String>{};

    for (final sub in subscriptions) {
      final idKey = 'sub:${sub.id}';
      final legacyNameKey = 'sub:${sub.name}';
      handledKeys.add(idKey);
      handledKeys.add(legacyNameKey);
      final nodes = _sortNodes(<Config>[
        ...(subGroups[idKey] ?? const <Config>[]),
        if (legacyNameKey != idKey)
          ...(subGroups[legacyNameKey] ?? const <Config>[]),
      ]);
      if (isFiltering && nodes.isEmpty) continue;
      groupEntries.add((
        key: idKey,
        name: sub.name,
        sub: sub,
        nodes: nodes,
      ));
    }

    for (final entry in subGroups.entries) {
      if (!handledKeys.contains(entry.key)) {
        final name = entry.key.substring(4);
        groupEntries.add((
          key: entry.key,
          name: name.isNotEmpty ? name : l10n.sub_url_action,
          sub: null,
          nodes: _sortNodes(entry.value),
        ));
      }
    }

    final sortedDirectNodes = _sortNodes(directNodes);

    if (isFiltering && groupEntries.isEmpty && sortedDirectNodes.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(top: 48, bottom: 120),
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 40,
            color: Colours.subtitleGrey.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.no_matching_nodes,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: textColor.withValues(alpha: 0.75),
            ),
          ),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        // ─── Expandable Subscription Groups ───
        for (final group in groupEntries)
          SubscriptionExpansionCard(
            groupKey: group.key,
            name: group.name,
            subscription: group.sub,
            nodes: group.nodes,
            isExpanded: isFiltering || !collapsedSubKeys.contains(group.key),
            isConnected: isConnected,
            surfaceColor: surfaceColor,
            textColor: textColor,
          ),

        // ─── Standalone / Direct Nodes (Clipboard / QR Code) ───
        if (sortedDirectNodes.isNotEmpty) ...[
          if (groupEntries.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 4, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.link_rounded,
                    size: 14,
                    color: Colours.subtitleGrey,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${l10n.direct_imports} (${sortedDirectNodes.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colours.subtitleGrey,
                    ),
                  ),
                ],
              ),
            ),
          for (final config in sortedDirectNodes)
            ConfigTile(
              config: config,
              isConnected: isConnected,
              isLocal: true,
              isFastest: fastestId == config.id,
            ),
        ],
      ],
    );
  }
}
