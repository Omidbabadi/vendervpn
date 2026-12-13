import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/theme/current_theme.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/subscription_item.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/views/cdn_scanner_sheet.dart';
import 'package:vendervpn/src/configs/presention/app/adapter/configs_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/ping_nodes_provider.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/cloud_location_tile.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/fastest_server_card.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/import_action_card.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/local_nodes_grouped_list.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/qr_scanner_sheet.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/tab_pill_button.dart';

enum _LocalImportAction { clipboard, qrCode, subUrl }

enum _LocalToolsAction { refreshSubs, cleanDead }

class NodesView extends ConsumerStatefulWidget {
  const NodesView({super.key});
  static const path = '/nodes';

  @override
  ConsumerState<NodesView> createState() => _NodesViewState();
}

class _NodesViewState extends ConsumerState<NodesView> {
  final TextEditingController _localSearchController = TextEditingController();
  String _localSearchQuery = '';
  bool _sortByFastest = false;

  @override
  void dispose() {
    _localSearchController.dispose();
    super.dispose();
  }

  Future<void> _showSubscriptionDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final nameController = TextEditingController();
    final urlController = TextEditingController();
    ref.read(nodesViewUiStateProvider.notifier).setSubIntervalHours(6);
    const intervalOptions = [1, 6, 12, 24, 0]; // 0 = Manual only
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);

    final ({String name, String url, int intervalHours})? result;
    try {
      result = await showModalBottomSheet<
        ({String name, String url, int intervalHours})
      >(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          final modalL10n = AppLocalizations.of(ctx)!;
          return Consumer(
            builder: (ctx, modalRef, _) {
              final selectedIntervalHours =
                  modalRef.watch(nodesViewUiStateProvider).subIntervalHours;
              return Padding(
                padding: EdgeInsetsDirectional.only(
                  bottom:
                      MediaQuery.viewInsetsOf(ctx).bottom +
                      MediaQuery.paddingOf(ctx).bottom +
                      12,
                  start: 16,
                  end: 16,
                  top: 16,
                ),
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(30),
                      bottom: Radius.circular(30),
                    ),
                    border: Border.all(color: Colours.subtleBorder(ctx)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: Colours.pastelLilacBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.rss_feed_rounded,
                              color: Colours.pastelLilacFg,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  modalL10n.add_subscription_url,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  modalL10n.auto_syncs_subtitle,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Colours.subtitleGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: nameController,
                        textInputAction: TextInputAction.next,
                        style: TextStyle(color: textColor, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: modalL10n.subscription_name_label,
                          labelStyle: const TextStyle(
                            color: Colours.subtitleGrey,
                            fontSize: 12,
                          ),
                          hintText: modalL10n.subscription_name_hint,
                          hintStyle: const TextStyle(
                            color: Colours.subtitleGrey,
                          ),
                          prefixIcon: const Icon(
                            Icons.label_outline_rounded,
                            size: 18,
                            color: Colours.orbViolet,
                          ),
                          filled: true,
                          fillColor: Colours.softChipBg(ctx),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: urlController,
                        autofocus: true,
                        style: TextStyle(color: textColor, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: modalL10n.subscription_url_label,
                          labelStyle: const TextStyle(
                            color: Colours.subtitleGrey,
                            fontSize: 12,
                          ),
                          hintText: 'https://example.com/sub/...',
                          hintStyle: const TextStyle(
                            color: Colours.subtitleGrey,
                          ),
                          prefixIcon: const Icon(
                            Icons.link_rounded,
                            size: 18,
                            color: Colours.orbViolet,
                          ),
                          filled: true,
                          fillColor: Colours.softChipBg(ctx),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                          suffixIcon: IconButton(
                            tooltip: modalL10n.clipboard_action,
                            icon: const Icon(
                              Icons.content_paste_rounded,
                              size: 18,
                            ),
                            onPressed: () async {
                              final clip = await Clipboard.getData(
                                Clipboard.kTextPlain,
                              );
                              if (clip?.text != null) {
                                urlController.text = clip!.text!.trim();
                                if (nameController.text.trim().isEmpty) {
                                  final uri = Uri.tryParse(urlController.text);
                                  if (uri != null && uri.host.isNotEmpty) {
                                    nameController.text = uri.host;
                                  }
                                }
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 15,
                            color: Colours.subtitleGrey,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            modalL10n.auto_update_interval,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: textColor.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _SubscriptionIntervalSelector(
                        options: intervalOptions,
                        selectedHours: selectedIntervalHours,
                        textColor: textColor,
                        l10n: modalL10n,
                        onSelect: (hours) {
                          HapticFeedback.selectionClick();
                          modalRef
                              .read(nodesViewUiStateProvider.notifier)
                              .setSubIntervalHours(hours);
                        },
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colours.orbViolet,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed:
                            () => Navigator.of(ctx).pop((
                              name: nameController.text.trim(),
                              url: urlController.text.trim(),
                              intervalHours: selectedIntervalHours,
                            )),
                        child: Text(
                          modalL10n.save_and_fetch_configs,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      nameController.dispose();
      urlController.dispose();
    }

    if (result == null || result.url.isEmpty || !context.mounted) return;
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    uiNotifier.setImporting(true);
    try {
      final rawUrl = result.url;
      final int count;
      if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
        count = await localConfigsNotifier.importSubscriptionUrl(
          rawUrl,
          name: result.name,
          intervalHours: result.intervalHours,
        );
      } else {
        count = await localConfigsNotifier.importFromRawPayload(
          rawUrl,
          source:
              result.name.isNotEmpty ? 'sub:${result.name}' : 'subscription',
        );
      }
      if (!context.mounted) return;
      if (count > 0) {
        final intervalText =
            result.intervalHours > 0
                ? '${l10n.every_n_hours} ${result.intervalHours}h'
                : l10n.manual_interval;
        CoreUtils.showSnackBar(
          context,
          false,
          title: l10n.subscription_synced_title,
          message: '($count) • $intervalText',
        );
      } else {
        CoreUtils.showSnackBar(
          context,
          true,
          title: l10n.no_nodes_found_title,
          message: l10n.no_nodes_found_msg,
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.subscription_error_title,
        message: e.toString(),
      );
    } finally {
      uiNotifier.setImporting(false);
    }
  }

  Future<void> _showQrScannerSheet(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final qrPayload = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QrScannerSheet(),
    );

    if (qrPayload == null || qrPayload.isEmpty || !context.mounted) return;
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    uiNotifier.setImporting(true);
    try {
      final count = await localConfigsNotifier.importFromRawPayload(
        qrPayload,
        source: 'qrcode',
      );
      if (!context.mounted) return;
      if (count > 0) {
        CoreUtils.showSnackBar(
          context,
          false,
          title: l10n.qr_node_added_title,
          message: '${l10n.qr_node_added_msg} ($count)',
        );
      } else {
        CoreUtils.showSnackBar(
          context,
          true,
          title: l10n.invalid_qr_title,
          message: l10n.invalid_qr_msg,
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.qr_scan_error_title,
        message: e.toString(),
      );
    } finally {
      uiNotifier.setImporting(false);
    }
  }

  Future<void> _connectToFastestServer(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.isAutoConnectingFastest || uiState.isPingingAll) return;

    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final cloudConfigsNotifier = ref.read(currentConfigsListProvider.notifier);
    final configsAdapter = ref.read(configsAdapterProvider.notifier);
    final connAdapter = ref.read(connectionAdapterProvider.notifier);
    final currentConfigNotifier = ref.read(currentConfigProvider.notifier);
    final selectedLocationNotifier = ref.read(
      selectedCloudLocationProvider.notifier,
    );
    final pingNodes = ref.read(pingNodesProvider);

    uiNotifier.setAutoConnectingFastest(true);

    try {
      var cloudNodes = ref.read(currentConfigsListProvider);
      if (cloudNodes.isEmpty) {
        await configsAdapter.getConfigs();
        if (!context.mounted) return;
        cloudNodes = ref.read(currentConfigsListProvider);
      }

      if (cloudNodes.isEmpty) {
        if (context.mounted) {
          CoreUtils.showSnackBar(
            context,
            true,
            title: l10n.server_issue,
            message: l10n.no_cloud_nodes,
          );
        }
        return;
      }

      final measuredPings = await pingNodes(
        cloudNodes,
        onResult: cloudConfigsNotifier.updateConfigPing,
      );

      final updatedList = [
        for (final node in cloudNodes)
          node.copyWith(ping: measuredPings[node.id] ?? node.ping),
      ];
      final reachable = updatedList.where((c) => (c.ping ?? -1) > 0).toList();

      if (reachable.isEmpty) {
        if (context.mounted) {
          CoreUtils.showSnackBar(
            context,
            true,
            title: l10n.server_issue,
            message: l10n.no_reachable_servers,
          );
        }
        return;
      }

      reachable.sort((a, b) => a.ping!.compareTo(b.ping!));
      final fastestNode = reachable.first;

      uiNotifier.setAutoConnectingFastest(false);

      if (!context.mounted) return;

      final connectionState = ref.read(connectionAdapterProvider);
      final isConnected = connectionState is ConnectionStateConnected;
      final currentConfig = ref.read(currentConfigProvider);

      if (isConnected && currentConfig?.id == fastestNode.id) {
        CoreUtils.showSnackBar(
          context,
          false,
          title: l10n.fastest_server,
          message:
              '${l10n.fastest_server_connected} (${fastestNode.remark} • ${fastestNode.ping} ms)',
        );
        return;
      }

      if (isConnected) {
        await connAdapter.stopConnection();
        await Future.delayed(const Duration(milliseconds: 250));
      }

      selectedLocationNotifier.select(null);
      await currentConfigNotifier.setCurrentConfig(fastestNode);

      if (context.mounted) {
        CoreUtils.showSnackBar(
          context,
          false,
          title: l10n.fastest_server_found_title,
          message: '${fastestNode.remark} • ${fastestNode.ping} ms',
        );
      }

      await connAdapter.startConnection();
    } catch (e) {
      if (context.mounted) {
        CoreUtils.showSnackBar(
          context,
          true,
          title: l10n.error,
          message: e.toString(),
        );
      }
    } finally {
      uiNotifier.setAutoConnectingFastest(false);
    }
  }

  Future<void> _selectLocation(CloudLocationGroup group) async {
    HapticFeedback.selectionClick();
    if (group.nodes.isEmpty) return;

    final best = [...group.nodes]..sort((a, b) {
      final pa = (a.ping ?? -1) > 0 ? a.ping! : 1 << 30;
      final pb = (b.ping ?? -1) > 0 ? b.ping! : 1 << 30;
      return pa.compareTo(pb);
    });

    await ref.read(currentConfigProvider.notifier).setCurrentConfig(best.first);
    ref.read(selectedCloudLocationProvider.notifier).select(group.countryCode);
  }

  Future<void> _testLocationPing(CloudLocationGroup group) async {
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.testingLocationCode != null ||
        uiState.isAutoConnectingFastest) {
      return;
    }
    HapticFeedback.selectionClick();
    final listNotifier = ref.read(currentConfigsListProvider.notifier);
    final ping = ref.read(pingNodesProvider);
    uiNotifier.setTestingLocationCode(group.countryCode);
    try {
      await ping(group.nodes, onResult: listNotifier.updateConfigPing);
    } finally {
      uiNotifier.setTestingLocationCode(null);
    }
  }

  void _showModeSelector(BuildContext context) {
    HapticFeedback.selectionClick();
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (sheetContext, sheetRef, _) {
            final mode = sheetRef.watch(connectionModeProvider);
            return SafeArea(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.cdn_mode_sheet_title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.cdn_mode_sheet_subtitle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colours.subtitleGrey,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _ModeOptionTile(
                      icon: Icons.bolt_rounded,
                      label: l10n.cdn_mode_normal_label,
                      description: l10n.cdn_mode_normal_desc,
                      selected: mode == ConnectionMode.normal,
                      activeColor: Colours.orbEmerald,
                      onTap: () {
                        sheetRef
                            .read(connectionModeProvider.notifier)
                            .setMode(ConnectionMode.normal);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                    const SizedBox(height: 10),
                    _ModeOptionTile(
                      icon: Icons.security_rounded,
                      label: l10n.cdn_mode_aggressive_label,
                      description: l10n.cdn_mode_aggressive_desc,
                      selected: mode == ConnectionMode.aggressive,
                      activeColor: Colours.orbRose,
                      onTap: () {
                        sheetRef
                            .read(connectionModeProvider.notifier)
                            .setMode(ConnectionMode.aggressive);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color: Colours.orbViolet.withValues(alpha: 0.45),
                          ),
                        ),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          CdnScannerSheet.show(context);
                        },
                        icon: const Icon(
                          Icons.radar_rounded,
                          size: 18,
                          color: Colours.orbViolet,
                        ),
                        label: Text(
                          Localizations.localeOf(sheetContext).languageCode ==
                                  'fa'
                              ? 'باز کردن اسکنر IP تمیز'
                              : 'Open Clean IP Scanner',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pingAllActiveTab() async {
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.isPingingAll || uiState.isAutoConnectingFastest) return;
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final cloudConfigsNotifier = ref.read(currentConfigsListProvider.notifier);
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    final pingNodes = ref.read(pingNodesProvider);
    final isCloudTab = uiState.selectedTab == 0;
    final list =
        isCloudTab
            ? ref.read(currentConfigsListProvider)
            : ref.read(localConfigsListProvider);

    uiNotifier.setPingingAll(true);
    try {
      await pingNodes(
        list,
        onResult:
            isCloudTab
                ? cloudConfigsNotifier.updateConfigPing
                : localConfigsNotifier.updateConfigPing,
      );
    } finally {
      uiNotifier.setPingingAll(false);
    }
  }

  Future<void> _refreshLocalTab() async {
    final localNotifier = ref.read(localConfigsListProvider.notifier);
    await localNotifier.checkAndRefreshDueSubscriptions();
    if (!mounted) return;
    await _pingAllActiveTab();
  }

  Future<void> _confirmCleanDeadNodes(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final localConfigs = ref.read(localConfigsListProvider);
    final isConnected =
        ref.read(connectionAdapterProvider) is ConnectionStateConnected;
    final selectedId = ref.read(currentConfigProvider)?.id;

    final deadNodes =
        localConfigs
            .where(
              (c) =>
                  (c.ping ?? -1) <= 0 && !(isConnected && c.id == selectedId),
            )
            .toList();

    if (deadNodes.isEmpty) {
      CoreUtils.showSnackBar(
        context,
        false,
        title: l10n.clean_dead_nodes,
        message: l10n.no_dead_nodes_msg,
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final dialogL10n = AppLocalizations.of(dialogCtx)!;
        return AlertDialog(
          title: Text(dialogL10n.clean_dead_nodes_title),
          content: Text(dialogL10n.clean_dead_nodes_msg('${deadNodes.length}')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text(dialogL10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colours.pastelRoseFg,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text(dialogL10n.delete),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;
    final localNotifier = ref.read(localConfigsListProvider.notifier);
    for (final node in deadNodes) {
      await localNotifier.removeConfig(node.id);
    }
    if (!context.mounted) return;
    CoreUtils.showSnackBar(
      context,
      false,
      title: l10n.dead_nodes_cleaned_title,
      message: '${deadNodes.length}',
    );
  }

  Config? _findFastestNode(List<Config> nodes) {
    Config? fastest;
    var minPing = 999999;
    for (final node in nodes) {
      if (node.ping != null && node.ping! > 0 && node.ping! < minPing) {
        minPing = node.ping!;
        fastest = node;
      }
    }
    return fastest;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ref.watch(currentThemeProvider);
    final uiState = ref.watch(nodesViewUiStateProvider);
    final selectedTab = uiState.selectedTab;
    final isImporting = uiState.isImporting;
    final isPingingAll = uiState.isPingingAll;

    final cloudConfigs = ref.watch(currentConfigsListProvider);
    final localConfigs = ref.watch(localConfigsListProvider);
    final subscriptions = ref.watch(subscriptionsListProvider);
    final configsState = ref.watch(configsAdapterProvider);
    final isCloudSyncing = configsState is ConfigsLoading;
    final connectionState = ref.watch(connectionAdapterProvider);
    final isConnected = connectionState is ConnectionStateConnected;
    final selectedConfig = ref.watch(currentConfigProvider);

    final fastestCloudNode = _findFastestNode(cloudConfigs);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final activeList = selectedTab == 0 ? cloudConfigs : localConfigs;
    final cloudLocationGroups = CloudLocationGroup.groupByCountry(cloudConfigs);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 2, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCompactTopBar(
            context: context,
            l10n: l10n,
            selectedTab: selectedTab,
            cloudCount: cloudConfigs.length,
            localCount: localConfigs.length,
            isPingingAll: isPingingAll,
            isCloudSyncing: isCloudSyncing,
            textColor: textColor,
            surfaceColor: surfaceColor,
          ),
          const SizedBox(height: 8),
          if (selectedTab == 1 && localConfigs.isNotEmpty) ...[
            _buildLocalSearchAndToolsBar(
              context: context,
              l10n: l10n,
              hasSubscriptions: subscriptions.isNotEmpty,
              textColor: textColor,
              surfaceColor: surfaceColor,
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: _buildBodyContent(
              context: context,
              l10n: l10n,
              uiState: uiState,
              selectedTab: selectedTab,
              isImporting: isImporting,
              activeList: activeList,
              cloudLocationGroups: cloudLocationGroups,
              fastestCloudNode: fastestCloudNode,
              localConfigs: localConfigs,
              subscriptions: subscriptions,
              isConnected: isConnected,
              selectedConfig: selectedConfig,
              textColor: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactTopBar({
    required BuildContext context,
    required AppLocalizations l10n,
    required int selectedTab,
    required int cloudCount,
    required int localCount,
    required bool isPingingAll,
    required bool isCloudSyncing,
    required Color textColor,
    required Color surfaceColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TabPillButton(
                    title: '${l10n.cloud_nodes_tab} ($cloudCount)',
                    icon: Icons.cloud_done_outlined,
                    selected: selectedTab == 0,
                    onTap:
                        () => ref
                            .read(nodesViewUiStateProvider.notifier)
                            .setSelectedTab(0),
                  ),
                ),
                Expanded(
                  child: TabPillButton(
                    title: '${l10n.local_nodes_tab} ($localCount)',
                    icon: Icons.folder_special_outlined,
                    selected: selectedTab == 1,
                    onTap:
                        () => ref
                            .read(nodesViewUiStateProvider.notifier)
                            .setSelectedTab(1),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          label: l10n.ping_all,
          child: Tooltip(
            message: l10n.ping_all,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pingAllActiveTab,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: surfaceColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colours.subtleBorder(context)),
                  boxShadow: Colours.softCardShadow(context),
                ),
                child: Center(
                  child:
                      isPingingAll
                          ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: Colours.orbEmerald,
                            ),
                          )
                          : const Icon(
                            Icons.bolt_rounded,
                            size: 17,
                            color: Colours.orbEmerald,
                          ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (selectedTab == 0)
          Semantics(
            button: true,
            label: l10n.sync_cloud_nodes,
            child: Tooltip(
              message: l10n.sync_cloud_nodes,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap:
                    isCloudSyncing
                        ? null
                        : () => ref
                            .read(configsAdapterProvider.notifier)
                            .getConfigs(isManualRefresh: true),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colours.subtleBorder(context)),
                    boxShadow: Colours.softCardShadow(context),
                  ),
                  child: Center(
                    child:
                        isCloudSyncing
                            ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: Colours.orbViolet,
                              ),
                            )
                            : Icon(
                              Icons.sync_rounded,
                              size: 17,
                              color: textColor,
                            ),
                  ),
                ),
              ),
            ),
          )
        else
          PopupMenuButton<_LocalImportAction>(
            padding: EdgeInsets.zero,
            tooltip: l10n.import_from_clipboard,
            color: surfaceColor,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colours.subtleBorder(context)),
            ),
            onSelected: (action) {
              switch (action) {
                case _LocalImportAction.clipboard:
                  ref
                      .read(configsAdapterProvider.notifier)
                      .importFromClipboard(context);
                case _LocalImportAction.qrCode:
                  _showQrScannerSheet(context);
                case _LocalImportAction.subUrl:
                  _showSubscriptionDialog(context);
              }
            },
            itemBuilder:
                (_) => [
                  PopupMenuItem<_LocalImportAction>(
                    value: _LocalImportAction.clipboard,
                    height: 38,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.content_paste_go_rounded,
                          size: 16,
                          color: Colours.orbEmerald,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.clipboard_action,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem<_LocalImportAction>(
                    value: _LocalImportAction.qrCode,
                    height: 38,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 16,
                          color: Colours.orbCoral,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.qr_code_action,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem<_LocalImportAction>(
                    value: _LocalImportAction.subUrl,
                    height: 38,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.rss_feed_rounded,
                          size: 16,
                          color: Colours.orbViolet,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.sub_url_action,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colours.orbViolet,
                shape: BoxShape.circle,
                boxShadow: Colours.softCardShadow(context),
              ),
              child: const Center(
                child: Icon(Icons.add_rounded, size: 20, color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLocalSearchAndToolsBar({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool hasSubscriptions,
    required Color textColor,
    required Color surfaceColor,
  }) {
    final sortLabel = _sortByFastest ? l10n.sort_fastest : l10n.sort_default;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 36,
            child: TextField(
              controller: _localSearchController,
              onChanged: (v) => setState(() => _localSearchQuery = v),
              style: TextStyle(color: textColor, fontSize: 12),
              decoration: InputDecoration(
                hintText: l10n.search_local_nodes_hint,
                hintStyle: const TextStyle(
                  color: Colours.subtitleGrey,
                  fontSize: 11.5,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 16,
                  color: Colours.subtitleGrey,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                suffixIcon:
                    _localSearchQuery.isNotEmpty
                        ? IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: l10n.clear_selection,
                          icon: const Icon(Icons.clear_rounded, size: 15),
                          onPressed: () {
                            _localSearchController.clear();
                            setState(() => _localSearchQuery = '');
                          },
                        )
                        : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                filled: true,
                fillColor: Colours.softChipBg(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          label: sortLabel,
          child: Tooltip(
            message: sortLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _sortByFastest = !_sortByFastest);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color:
                      _sortByFastest
                          ? Colours.orbEmerald.withValues(alpha: 0.14)
                          : surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color:
                        _sortByFastest
                            ? Colours.orbEmerald
                            : Colours.subtleBorder(context),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.sort_rounded,
                      size: 15,
                      color:
                          _sortByFastest
                              ? Colours.orbEmerald
                              : Colours.subtitleGrey,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      sortLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color:
                            _sortByFastest
                                ? Colours.orbEmerald
                                : textColor.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        PopupMenuButton<_LocalToolsAction>(
          padding: EdgeInsets.zero,
          color: surfaceColor,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colours.subtleBorder(context)),
          ),
          onSelected: (action) {
            switch (action) {
              case _LocalToolsAction.refreshSubs:
                _refreshLocalTab();
              case _LocalToolsAction.cleanDead:
                _confirmCleanDeadNodes(context);
            }
          },
          itemBuilder:
              (_) => [
                if (hasSubscriptions)
                  PopupMenuItem<_LocalToolsAction>(
                    value: _LocalToolsAction.refreshSubs,
                    height: 38,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: Colours.orbViolet,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.update_subscription,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                PopupMenuItem<_LocalToolsAction>(
                  value: _LocalToolsAction.cleanDead,
                  height: 38,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cleaning_services_rounded,
                        size: 16,
                        color: Colours.pastelRoseFg,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        l10n.clean_dead_nodes,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colours.pastelRoseFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Icon(
              Icons.more_vert_rounded,
              size: 17,
              color: textColor.withValues(alpha: 0.75),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBodyContent({
    required BuildContext context,
    required AppLocalizations l10n,
    required NodesViewUiState uiState,
    required int selectedTab,
    required bool isImporting,
    required List<Config> activeList,
    required List<CloudLocationGroup> cloudLocationGroups,
    required Config? fastestCloudNode,
    required List<Config> localConfigs,
    required List<SubscriptionItem> subscriptions,
    required bool isConnected,
    required Config? selectedConfig,
    required Color textColor,
  }) {
    if (isImporting && activeList.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colours.orbViolet),
      );
    }

    if (selectedTab == 0) {
      return RefreshIndicator(
        color: Colours.orbViolet,
        onRefresh:
            () => ref
                .read(configsAdapterProvider.notifier)
                .getConfigs(isManualRefresh: true),
        child:
            activeList.isEmpty
                ? _buildEmptyState(
                  context: context,
                  selectedTab: 0,
                  l10n: l10n,
                  textColor: textColor,
                )
                : _buildCloudNodesList(
                  context: context,
                  uiState: uiState,
                  cloudLocationGroups: cloudLocationGroups,
                  fastestCloudNode: fastestCloudNode,
                  isConnected: isConnected,
                  selectedConfig: selectedConfig,
                ),
      );
    }

    return RefreshIndicator(
      color: Colours.orbEmerald,
      onRefresh: _refreshLocalTab,
      child:
          activeList.isEmpty && subscriptions.isEmpty
              ? _buildEmptyState(
                context: context,
                selectedTab: 1,
                l10n: l10n,
                textColor: textColor,
              )
              : LocalNodesGroupedList(
                localConfigs: localConfigs,
                subscriptions: subscriptions,
                isConnected: isConnected,
                collapsedSubKeys: uiState.collapsedSubKeys,
                searchQuery: _localSearchQuery,
                sortByFastest: _sortByFastest,
              ),
    );
  }

  Widget _buildEmptyState({
    required BuildContext context,
    required int selectedTab,
    required AppLocalizations l10n,
    required Color textColor,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(top: 56, bottom: 104),
      children: [
        Icon(
          selectedTab == 0 ? Icons.cloud_off_rounded : Icons.add_link_rounded,
          size: 40,
          color: Colours.subtitleGrey.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 10),
        Text(
          selectedTab == 0 ? l10n.no_cloud_nodes : l10n.no_local_nodes,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: textColor.withValues(alpha: 0.75),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          selectedTab == 0
              ? l10n.no_cloud_nodes_hint
              : l10n.no_local_nodes_hint,
          style: const TextStyle(fontSize: 11.5, color: Colours.subtitleGrey),
          textAlign: TextAlign.center,
        ),
        if (selectedTab == 1) ...[
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              ImportActionCard(
                icon: Icons.content_paste_go_rounded,
                label: l10n.clipboard_action,
                accent: Colours.orbEmerald,
                onTap:
                    () => ref
                        .read(configsAdapterProvider.notifier)
                        .importFromClipboard(context),
              ),
              ImportActionCard(
                icon: Icons.qr_code_scanner_rounded,
                label: l10n.qr_code_action,
                accent: Colours.orbCoral,
                onTap: () => _showQrScannerSheet(context),
              ),
              ImportActionCard(
                icon: Icons.rss_feed_rounded,
                label: l10n.sub_url_action,
                accent: Colours.orbViolet,
                onTap: () => _showSubscriptionDialog(context),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCloudNodesList({
    required BuildContext context,
    required NodesViewUiState uiState,
    required List<CloudLocationGroup> cloudLocationGroups,
    required Config? fastestCloudNode,
    required bool isConnected,
    required Config? selectedConfig,
  }) {
    final tappedLocation = ref.watch(selectedCloudLocationProvider);
    final isAggressive =
        ref.watch(connectionModeProvider) == ConnectionMode.aggressive;

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(bottom: 104),
      itemCount: cloudLocationGroups.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return FastestServerCard(
            fastestNode: fastestCloudNode,
            isAutoConnecting: uiState.isAutoConnectingFastest,
            isConnected: isConnected,
            isSelected:
                fastestCloudNode != null &&
                selectedConfig?.id == fastestCloudNode.id,
            onTap: () => _connectToFastestServer(context),
          );
        }
        final group = cloudLocationGroups[index - 1];
        final isConnectedHere =
            isConnected &&
            selectedConfig != null &&
            CloudLocationGroup.keyFor(selectedConfig) == group.countryCode;
        final isSelectedLocation =
            tappedLocation != null
                ? tappedLocation == group.countryCode
                : (selectedConfig != null &&
                    selectedConfig.isCloud &&
                    CloudLocationGroup.keyFor(selectedConfig) ==
                        group.countryCode);

        return CloudLocationTile(
          group: group,
          isConnectedHere: isConnectedHere,
          isSelected: isSelectedLocation,
          isTesting: uiState.testingLocationCode == group.countryCode,
          isBusy:
              uiState.testingLocationCode != null ||
              uiState.isAutoConnectingFastest,
          onTap: () => _selectLocation(group),
          onTestPing: () => _testLocationPing(group),
          onLongPress:
              group.hasCdnConfig ? () => _showModeSelector(context) : null,
          isAggressiveMode: group.hasCdnConfig && isAggressive,
        );
      },
    );
  }
}

class _SubscriptionIntervalSelector extends StatelessWidget {
  const _SubscriptionIntervalSelector({
    required this.options,
    required this.selectedHours,
    required this.textColor,
    required this.l10n,
    required this.onSelect,
  });

  final List<int> options;
  final int selectedHours;
  final Color textColor;
  final AppLocalizations l10n;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children:
          options.map((hours) {
            final isSelected = selectedHours == hours;
            final label =
                hours == 0
                    ? l10n.manual_interval
                    : '${l10n.every_n_hours} ${hours}h';
            return Expanded(
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  end: hours == options.last ? 0 : 6,
                ),
                child: Semantics(
                  button: true,
                  selected: isSelected,
                  label: label,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(hours),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color:
                              isSelected
                                  ? Colours.orbViolet
                                  : Colours.softChipBg(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                isSelected
                                    ? Colours.orbViolet
                                    : Colours.subtleBorder(context),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color:
                                isSelected
                                    ? Colors.white
                                    : textColor.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.icon,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
    required this.activeColor,
  });

  final IconData icon;
  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colours.cardSurface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color:
                  selected
                      ? activeColor.withValues(alpha: 0.7)
                      : Colours.subtleBorder(context),
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: activeColor.withValues(alpha: 0.14),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 19, color: activeColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colours.subtitleGrey,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_rounded, size: 18, color: activeColor),
            ],
          ),
        ),
      ),
    );
  }
}
