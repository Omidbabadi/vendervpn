import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bounceable/flutter_bounceable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/theme/current_theme.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/core/utils/v2ray_import_helper.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/config_editor/presentation/views/config_editor_view.dart';
import 'package:vendervpn/src/connection/presention/adapter/ping_nodes_provider.dart';

enum _NodeTileAction { ping, copy, edit, delete }

class ConfigTile extends ConsumerWidget {
  const ConfigTile({
    super.key,
    required this.config,
    required this.isConnected,
    this.isLocal = false,
    this.isFastest = false,
    this.showSubscriptionBadge = true,
  });

  final Config config;
  final bool isConnected;
  final bool isLocal;
  final bool isFastest;
  final bool showSubscriptionBadge;

  String _subscriptionBadgeLabel(WidgetRef ref, String importedFrom) {
    final suffix = importedFrom.substring(4);
    final subs = ref.watch(subscriptionsListProvider);
    for (final sub in subs) {
      if (sub.id == suffix || sub.name == suffix) return sub.name;
    }
    return suffix;
  }

  Future<void> _testPing(WidgetRef ref) async {
    final pingingSet = ref.read(pingingNodeIdsProvider);
    if (pingingSet.contains(config.id)) return;

    ref.read(pingingNodeIdsProvider.notifier).setPinging(config.id, true);
    try {
      final delay = await ref.read(pingNodesProvider).single(config);

      if (isLocal) {
        ref
            .read(localConfigsListProvider.notifier)
            .updateConfigPing(config.id, delay);
      } else {
        ref
            .read(currentConfigsListProvider.notifier)
            .updateConfigPing(config.id, delay);
      }
      final selected = ref.read(currentConfigProvider);
      if (selected?.id == config.id) {
        await ref
            .read(currentConfigProvider.notifier)
            .setCurrentConfig(config.copyWith(ping: delay));
      }
    } finally {
      ref.read(pingingNodeIdsProvider.notifier).setPinging(config.id, false);
    }
  }

  void _copyUri(BuildContext context, AppLocalizations l10n) {
    if (config.uri.isEmpty) return;
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: config.uri));
    CoreUtils.showSnackBar(
      context,
      false,
      title: l10n.succesful,
      message: config.remark,
    );
  }

  void _openEditor(
    BuildContext context,
    AppLocalizations l10n,
    bool isSelected,
  ) {
    if (isConnected && isSelected) {
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.tunnel_active_title,
        message: l10n.tunnel_active_msg,
      );
      return;
    }
    HapticFeedback.selectionClick();
    context.push(ConfigEditorView.path, extra: config);
  }

  Future<void> _deleteWithUndo(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    bool isSelected,
  ) async {
    if (isConnected && isSelected) {
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.tunnel_active_title,
        message: l10n.delete_selected_config,
      );
      return;
    }

    HapticFeedback.lightImpact();
    final localNotifier = ref.read(localConfigsListProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final deletedConfig = config;
    final deletedMessage = l10n.node_deleted_msg(deletedConfig.remark);
    final undoLabel = l10n.undo_action;
    final canRestore =
        deletedConfig.uri.isNotEmpty &&
        !deletedConfig.uri.startsWith('http://') &&
        !deletedConfig.uri.startsWith('https://');

    await localNotifier.removeConfig(deletedConfig.id);

    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(deletedMessage),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 92),
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        action:
            canRestore
                ? SnackBarAction(
                  label: undoLabel,
                  onPressed: () {
                    localNotifier.importFromRawPayload(
                      deletedConfig.uri,
                      source: deletedConfig.importedFrom,
                    );
                  },
                )
                : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final selectedConfig = ref.watch(currentConfigProvider);
    final isSelected = selectedConfig?.id == config.id;
    final isPinging = ref.watch(pingingNodeIdsProvider).contains(config.id);
    ref.watch(currentThemeProvider);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final ping = config.ping ?? -1;
    final protocol = V2rayImportHelper.protocolOf(config.uri);

    return Bounceable(
      onTap: () {
        if (isConnected && !isSelected) {
          CoreUtils.showSnackBar(
            context,
            true,
            title: l10n.tunnel_active_title,
            message: l10n.tunnel_active_msg,
          );
          return;
        }
        HapticFeedback.selectionClick();
        ref.read(currentConfigProvider.notifier).setCurrentConfig(config);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 4, 7),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color:
                isSelected
                    ? Colours.orbEmerald.withValues(alpha: 0.65)
                    : Colours.subtleBorder(context),
            width: isSelected ? 1.5 : 1.0,
          ),
          boxShadow: Colours.softCardShadow(context),
        ),
        child: Row(
          children: [
            // Compact Country Flag Avatar
            Container(
              width: 32,
              height: 32,
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colours.softChipBg(context),
                border: Border.all(
                  color:
                      isSelected
                          ? Colours.orbEmerald
                          : Colours.subtleBorder(context),
                ),
              ),
              child:
                  CoreUtils.isValidCountryCode(config.country)
                      ? CoreUtils.getCountryFlag(config.country!)
                      : Icon(
                        Icons.public_rounded,
                        size: 16,
                        color: textColor.withValues(alpha: 0.65),
                      ),
            ),
            const SizedBox(width: 9),

            // Node Remark + Protocol Badge & Host/IP
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    config.remark,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: textColor,
                      letterSpacing: -0.15,
                    ),
                  ),
                  const SizedBox(height: 2.5),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colours.softChipBg(context),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          protocol,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color:
                                isSelected
                                    ? Colours.orbEmerald
                                    : Colours.orbViolet,
                          ),
                        ),
                      ),
                      if (showSubscriptionBadge &&
                          config.importedFrom.startsWith('sub:')) ...[
                        const SizedBox(width: 4),
                        Flexible(
                          flex: 0,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 72),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colours.pastelLilacBg,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              _subscriptionBadgeLabel(ref, config.importedFrom),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: Colours.pastelLilacFg,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (isFastest && ping > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colours.pastelMintBg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            l10n.fastest_badge,
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colours.pastelMintFg,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${config.address}:${config.port}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Colours.subtitleGrey,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),

            // Compact Ping Latency Pill
            Semantics(
              button: true,
              label: l10n.node_ping_action,
              child: Tooltip(
                message: l10n.node_ping_action,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _testPing(ref),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    child: Center(
                      widthFactor: 1.0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color:
                              ping > 0
                                  ? (ping < 350
                                      ? Colours.pastelMintBg
                                      : Colours.pastelAmberBg)
                                  : Colours.softChipBg(context),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child:
                            isPinging
                                ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.7,
                                    color: Colours.orbViolet,
                                  ),
                                )
                                : ping > 0
                                ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DotMatrixText(
                                      text: '$ping',
                                      dotSize: 1.4,
                                      dotSpacing: 0.6,
                                      charSpacing: 2.0,
                                      activeColor:
                                          ping < 350
                                              ? Colours.pastelMintFg
                                              : Colours.pastelAmberFg,
                                    ),
                                    const SizedBox(width: 2.5),
                                    Text(
                                      'ms',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color:
                                            ping < 350
                                                ? Colours.pastelMintFg
                                                : Colours.pastelAmberFg,
                                      ),
                                    ),
                                  ],
                                )
                                : const Icon(
                                  Icons.network_check_rounded,
                                  size: 14,
                                  color: Colours.subtitleGrey,
                                ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Single Dropdown Menu for Local Node actions
            if (isLocal)
              PopupMenuButton<_NodeTileAction>(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 148),
                color: surfaceColor,
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: Colours.subtleBorder(context)),
                ),
                icon: SizedBox(
                  width: 30,
                  height: 34,
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: textColor.withValues(alpha: 0.65),
                  ),
                ),
                onSelected: (action) {
                  switch (action) {
                    case _NodeTileAction.ping:
                      _testPing(ref);
                    case _NodeTileAction.copy:
                      _copyUri(context, l10n);
                    case _NodeTileAction.edit:
                      _openEditor(context, l10n, isSelected);
                    case _NodeTileAction.delete:
                      _deleteWithUndo(context, ref, l10n, isSelected);
                  }
                },
                itemBuilder:
                    (_) => [
                      PopupMenuItem<_NodeTileAction>(
                        value: _NodeTileAction.ping,
                        height: 38,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.network_check_rounded,
                              size: 16,
                              color: Colours.orbEmerald,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              l10n.node_ping_action,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (config.uri.isNotEmpty)
                        PopupMenuItem<_NodeTileAction>(
                          value: _NodeTileAction.copy,
                          height: 38,
                          child: Row(
                            children: [
                              Icon(
                                Icons.copy_rounded,
                                size: 15,
                                color: textColor.withValues(alpha: 0.75),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                l10n.logs_copy,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      PopupMenuItem<_NodeTileAction>(
                        value: _NodeTileAction.edit,
                        height: 38,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: Colours.orbViolet,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              l10n.node_edit_action,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem<_NodeTileAction>(
                        value: _NodeTileAction.delete,
                        height: 38,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: Colours.pastelRoseFg,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              l10n.node_delete_action,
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
              ),
          ],
        ),
      ),
    );
  }
}
