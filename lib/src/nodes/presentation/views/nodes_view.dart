import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toastification/toastification.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/theme/current_theme.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/configs/presention/app/adapter/configs_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/ping_nodes_provider.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/fastest_server_card.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/import_action_card.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/local_nodes_grouped_list.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/qr_scanner_sheet.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/tab_pill_button.dart';
import 'package:vendervpn/src/nodes/presentation/models/cloud_location_group.dart';
import 'package:vendervpn/src/nodes/presentation/views/widgets/cloud_location_tile.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/cdn_scanner/data/datasrc/cdn_probe_datasrc.dart';
import 'package:vendervpn/core/services/injection_container.dart';

class NodesView extends ConsumerWidget {
  const NodesView({super.key});
  static const path = '/nodes';

  Future<void> _showSubscriptionDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final nameController = TextEditingController();
    final urlController = TextEditingController();
    ref.read(nodesViewUiStateProvider.notifier).setSubIntervalHours(6);
    const intervalOptions = [1, 6, 12, 24, 0]; // 0 = Manual only
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);

    final result = await showModalBottomSheet<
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
              padding: EdgeInsets.only(
                bottom:
                    MediaQuery.viewInsetsOf(ctx).bottom +
                    MediaQuery.paddingOf(ctx).bottom +
                    12,
                left: 16,
                right: 16,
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

                    // 1. Subscription Name Input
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
                        hintStyle: const TextStyle(color: Colours.subtitleGrey),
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

                    // 2. Subscription URL Input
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
                        hintStyle: const TextStyle(color: Colours.subtitleGrey),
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

                    // 3. Auto-Update Interval Selector (1h, 6h, 12h, 24h, Manual)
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
                    Row(
                      children:
                          intervalOptions.map((hours) {
                            final isSelected = selectedIntervalHours == hours;
                            final label =
                                hours == 0
                                    ? modalL10n.manual_interval
                                    : '${modalL10n.every_n_hours} ${hours}h';
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: hours == intervalOptions.last ? 0 : 6,
                                ),
                                child: GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    modalRef
                                        .read(nodesViewUiStateProvider.notifier)
                                        .setSubIntervalHours(hours);
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          isSelected
                                              ? Colours.orbViolet
                                              : Colours.softChipBg(ctx),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color:
                                            isSelected
                                                ? Colours.orbViolet
                                                : Colours.subtleBorder(ctx),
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
                                                : textColor.withValues(
                                                  alpha: 0.75,
                                                ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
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

  Future<void> _showQrScannerSheet(BuildContext context, WidgetRef ref) async {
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

  Future<void> _connectToFastestServer(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.isAutoConnectingFastest || uiState.isPingingAll) return;

    // Capture all notifiers before any await gaps so they remain valid even if
    // DashboardScreen/NodesView unmounts when navigating to StatusScreen.
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final cloudConfigsNotifier = ref.read(currentConfigsListProvider.notifier);
    final configsAdapter = ref.read(configsAdapterProvider.notifier);
    final connAdapter = ref.read(connectionAdapterProvider.notifier);
    final currentConfigNotifier = ref.read(currentConfigProvider.notifier);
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

      // Clear the "finding fastest server" flag as soon as we found the node,
      // before startConnection() navigates away from NodesView.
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

  /// Tapping a [CloudLocationGroup] tile only selects that location. Pinging
  /// and connecting happen when the user presses the orb / nav bar button.
  ///
  /// It also makes the location's best known node the current config, so a
  /// previously selected Local node is replaced (exactly like tapping a node
  /// tile). The connect button re-probes the location and may swap in a
  /// faster node.
  Future<void> _selectLocation(WidgetRef ref, CloudLocationGroup group) async {
    HapticFeedback.selectionClick();
    if (group.nodes.isEmpty) return;

    final best = [...group.nodes]..sort((a, b) {
      final pa = (a.ping ?? -1) > 0 ? a.ping! : 1 << 30;
      final pb = (b.ping ?? -1) > 0 ? b.ping! : 1 << 30;
      return pa.compareTo(pb);
    });

    // setCurrentConfig clears the location highlight for non-cloud nodes and
    // leaves it alone for cloud ones, so select the location afterwards.
    await ref.read(currentConfigProvider.notifier).setCurrentConfig(best.first);
    ref.read(selectedCloudLocationProvider.notifier).select(group.countryCode);
  }

  /// Network icon on a [CloudLocationTile]: re-pings this location's nodes
  /// to refresh the shown latency, without selecting or connecting.
  Future<void> _testLocationPing(WidgetRef ref, CloudLocationGroup group) async {
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final uiState = ref.read(nodesViewUiStateProvider);
    if (uiState.testingLocationCode != null || uiState.isAutoConnectingFastest) {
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

  /// Long-press on a CDN-capable [CloudLocationTile]: lets the user switch
  /// between Normal (fast scan) and Aggressive (deep 3-stage anti-throttling
  /// scan) for this location's Multi-CDN Clean IP Scanner.
  void _showModeSelector(BuildContext context, WidgetRef ref) {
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
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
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
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// After 2 consecutive failed connects to a CDN-capable location while in
  /// Normal mode, offer to switch to Aggressive and immediately retry.
  void _showAggressiveModePrompt(
    BuildContext context,
    WidgetRef ref,
    String locationCode,
  ) {
    final l10n = AppLocalizations.of(context)!;
    toastification.show(
      context: context,
      title: Text(l10n.cdn_mode_aggressive_label),
      description: Text(
        '${l10n.cdn_failure_prompt_message} ${l10n.cdn_failure_prompt_action} ›',
      ),
      type: ToastificationType.info,
      style: ToastificationStyle.fillColored,
      alignment: Alignment.topCenter,
      autoCloseDuration: const Duration(seconds: 6),
      borderRadius: BorderRadius.circular(12),
      showProgressBar: true,
      dragToClose: true,
      onHoverMouseCursor: SystemMouseCursors.click,
      callbacks: ToastificationCallbacks(
        onTap: (_) {
          ref
              .read(connectionModeProvider.notifier)
              .setMode(ConnectionMode.aggressive);
          ref.read(cdnFailureTrackerProvider.notifier).reset();
          ref.read(connectionAdapterProvider.notifier).startConnection();
        },
      ),
    );
  }

  Future<void> _pingAllActiveTab(WidgetRef ref) async {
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    // Track consecutive failures on a CDN-capable Cloud location while in
    // Normal mode, and suggest switching to Aggressive after 2 in a row.
    ref.listen(connectionAdapterProvider, (previous, next) {
      final config = ref.read(currentConfigProvider);
      if (config == null || !config.isCloud) return;
      final locationCode = CloudLocationGroup.keyFor(config);
      final hasCdn = sl<CdnProbeDatasrc>().isCdnCapable(config);
      if (!hasCdn) return;

      final failureNotifier = ref.read(cdnFailureTrackerProvider.notifier);
      if (next is ConnectionStateError) {
        final mode = ref.read(connectionModeProvider);
        if (mode != ConnectionMode.normal) return;
        failureNotifier.recordFailure(locationCode);
        final count = ref.read(cdnFailureTrackerProvider).count;
        if (count >= 2 && context.mounted) {
          _showAggressiveModePrompt(context, ref, locationCode);
        }
      } else if (next is ConnectionStateConnected) {
        failureNotifier.reset();
      }
    });

    Config? fastestCloudNode;
    var minPing = 999999;
    for (final node in cloudConfigs) {
      if (node.ping != null && node.ping! > 0 && node.ping! < minPing) {
        minPing = node.ping!;
        fastestCloudNode = node;
      }
    }

    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final activeList = selectedTab == 0 ? cloudConfigs : localConfigs;
    final cloudLocationGroups = CloudLocationGroup.groupByCountry(cloudConfigs);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ─── Header + Dot-Matrix Counter + Ping All / Sync ───
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.tunnel_endpoints_subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colours.subtitleGrey,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        l10n.nodes_title,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: DotMatrixText(
                          text: activeList.length.toString().padLeft(2, '0'),
                          dotSize: 2.2,
                          dotSpacing: 1.0,
                          charSpacing: 3.8,
                          activeColor: Colours.orbEmerald,
                          inactiveColor: textColor.withValues(alpha: 0.08),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              // Ping All Pill
              GestureDetector(
                onTap: () => _pingAllActiveTab(ref),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colours.subtleBorder(context)),
                    boxShadow: Colours.softCardShadow(context),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isPingingAll)
                        const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: Colours.orbEmerald,
                          ),
                        )
                      else
                        const Icon(
                          Icons.bolt_rounded,
                          size: 16,
                          color: Colours.orbEmerald,
                        ),
                      const SizedBox(width: 5),
                      Text(
                        l10n.ping_all,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selectedTab == 0) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap:
                      isCloudSyncing
                          ? null
                          : () =>
                              ref
                                  .read(configsAdapterProvider.notifier)
                                  .getConfigs(),
                  child: Container(
                    width: 38,
                    height: 38,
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
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: Colours.orbViolet,
                                ),
                              )
                              : Icon(
                                Icons.sync_rounded,
                                size: 18,
                                color: textColor,
                              ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),

          // ─── Segmented Two-Tab Switcher (Cloud Nodes vs Local Nodes) ───
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TabPillButton(
                    title: '${l10n.cloud_nodes_tab} (${cloudConfigs.length})',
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
                    title: '${l10n.local_nodes_tab} (${localConfigs.length})',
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
          const SizedBox(height: 14),

          // ─── Local Nodes Import Toolbar (Clipboard, QR Code, Subscription) ───
          if (selectedTab == 1) ...[
            Row(
              children: [
                Expanded(
                  child: ImportActionCard(
                    icon: Icons.content_paste_go_rounded,
                    label: l10n.clipboard_action,
                    accent: Colours.orbEmerald,
                    onTap:
                        () => ref
                            .read(configsAdapterProvider.notifier)
                            .importFromClipboard(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ImportActionCard(
                    icon: Icons.qr_code_scanner_rounded,
                    label: l10n.qr_code_action,
                    accent: Colours.orbCoral,
                    onTap: () => _showQrScannerSheet(context, ref),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ImportActionCard(
                    icon: Icons.rss_feed_rounded,
                    label: l10n.sub_url_action,
                    accent: Colours.orbViolet,
                    onTap: () => _showSubscriptionDialog(context, ref),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],

          // ─── Nodes List ───
          Expanded(
            child:
                isImporting && activeList.isEmpty
                    ? const Center(
                      child: CircularProgressIndicator(
                        color: Colours.orbViolet,
                      ),
                    )
                    : activeList.isEmpty &&
                        (selectedTab == 0 || subscriptions.isEmpty)
                    ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            selectedTab == 0
                                ? Icons.cloud_off_rounded
                                : Icons.add_link_rounded,
                            size: 44,
                            color: Colours.subtitleGrey.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            selectedTab == 0
                                ? l10n.no_cloud_nodes
                                : l10n.no_local_nodes,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: textColor.withValues(alpha: 0.75),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            selectedTab == 0
                                ? l10n.no_cloud_nodes_hint
                                : l10n.no_local_nodes_hint,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colours.subtitleGrey,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                    : selectedTab == 0
                    ? ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 120),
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
                            onTap: () => _connectToFastestServer(context, ref),
                          );
                        }
                        final group = cloudLocationGroups[index - 1];
                        final isConnectedHere =
                            isConnected &&
                            selectedConfig != null &&
                            CloudLocationGroup.keyFor(selectedConfig) ==
                                group.countryCode;
                        return CloudLocationTile(
                          group: group,
                          isConnectedHere: isConnectedHere,
                          isSelected: () {
                            final tapped = ref.watch(
                              selectedCloudLocationProvider,
                            );
                            if (tapped != null) {
                              return tapped == group.countryCode;
                            }
                            // Nothing tapped this session (e.g. after a
                            // restart): fall back to the restored cloud
                            // config's own location.
                            return selectedConfig != null &&
                                selectedConfig.isCloud &&
                                CloudLocationGroup.keyFor(selectedConfig) ==
                                    group.countryCode;
                          }(),
                          isTesting:
                              uiState.testingLocationCode == group.countryCode,
                          isBusy:
                              uiState.testingLocationCode != null ||
                              uiState.isAutoConnectingFastest,
                          onTap: () => _selectLocation(ref, group),
                          onTestPing: () => _testLocationPing(ref, group),
                          onLongPress:
                              group.hasCdnConfig
                                  ? () => _showModeSelector(context, ref)
                                  : null,
                          isAggressiveMode:
                              group.hasCdnConfig &&
                              ref.watch(connectionModeProvider) ==
                                  ConnectionMode.aggressive,
                        );
                      },
                    )
                    : LocalNodesGroupedList(
                      localConfigs: localConfigs,
                      subscriptions: subscriptions,
                      isConnected: isConnected,
                      collapsedSubKeys: uiState.collapsedSubKeys,
                    ),
          ),
        ],
      ),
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
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colours.cardSurface(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? activeColor.withValues(alpha: 0.7) : Colours.subtleBorder(context),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: activeColor.withValues(alpha: 0.14),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 17, color: activeColor),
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
    );
  }
}
