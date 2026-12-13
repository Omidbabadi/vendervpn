import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/entities/subscription_item.dart';
import 'package:vendervpn/core/common/entities/subscription_user_info.dart';
import 'package:vendervpn/core/utils/byte_format.dart';
import 'package:vendervpn/l10n/app_localizations.dart';

import '../../../../../core/common/app/riverpod/local_configs_list.dart';
import '../../../../../core/common/entities/config.dart';
import '../../../../../core/res/styles/colors.dart';
import '../../../../../core/utils/core_utils.dart';
import '../../../../home/presentation/views/widgets/config_tile.dart';

enum _SubCardAction { refresh, copyUrl, delete }

class SubscriptionExpansionCard extends ConsumerWidget {
  const SubscriptionExpansionCard({
    super.key,
    required this.groupKey,
    required this.name,
    required this.subscription,
    required this.nodes,
    required this.isExpanded,
    required this.isConnected,
    required this.surfaceColor,
    required this.textColor,
  });

  final String groupKey;
  final String name;
  final SubscriptionItem? subscription;
  final List<Config> nodes;
  final bool isExpanded;
  final bool isConnected;
  final Color surfaceColor;
  final Color textColor;

  Future<void> _refreshSubscription(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    bool isRefreshing,
  ) async {
    if (subscription == null || isRefreshing) return;
    HapticFeedback.lightImpact();
    final sub = subscription!;
    final uiNotifier = ref.read(nodesViewUiStateProvider.notifier);
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    uiNotifier.setSubRefreshing(sub.id, true);
    try {
      final count = await localConfigsNotifier.refreshSubscription(sub);
      if (!context.mounted) return;
      CoreUtils.showSnackBar(
        context,
        false,
        title: l10n.subscription_updated_title,
        message: '${sub.name} ($count)',
      );
    } catch (e) {
      if (!context.mounted) return;
      CoreUtils.showSnackBar(
        context,
        true,
        title: l10n.sync_failed_title,
        message: e.toString(),
      );
    } finally {
      uiNotifier.setSubRefreshing(sub.id, false);
    }
  }

  void _copySubscriptionUrl(BuildContext context, AppLocalizations l10n) {
    if (subscription == null || subscription!.url.isEmpty) return;
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: subscription!.url));
    CoreUtils.showSnackBar(
      context,
      false,
      title: l10n.succesful,
      message: subscription!.url,
    );
  }

  Future<void> _deleteSubscription(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    if (subscription == null) return;
    HapticFeedback.lightImpact();
    final sub = subscription!;
    final localConfigsNotifier = ref.read(localConfigsListProvider.notifier);
    await localConfigsNotifier.removeSubscriptionAndNodes(sub);
    if (!context.mounted) return;
    CoreUtils.showSnackBar(
      context,
      false,
      title: l10n.subscription_removed_title,
      message: sub.name,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // Only show loading for THIS subscription, not every card.
    final isRefreshing =
        subscription != null &&
        ref.watch(
          nodesViewUiStateProvider.select(
            (s) => s.refreshingSubIds.contains(subscription!.id),
          ),
        );
    final intervalLabel =
        subscription != null
            ? (subscription!.intervalHours > 0
                ? '${l10n.every_n_hours} ${subscription!.intervalHours}h'
                : l10n.manual_interval)
            : l10n.sub_url_action;
    final userInfo = subscription?.userInfo;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colours.subtleBorder(context)),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ─── Compact Expandable Group Header ───
          InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: () {
              HapticFeedback.selectionClick();
              ref
                  .read(nodesViewUiStateProvider.notifier)
                  .toggleSubExpanded(groupKey);
            },
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 6, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Colours.pastelLilacBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child:
                              isRefreshing
                                  ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: Colours.pastelLilacFg,
                                    ),
                                  )
                                  : const Icon(
                                    Icons.rss_feed_rounded,
                                    size: 16,
                                    color: Colours.pastelLilacFg,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colours.pastelLilacBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${nodes.length}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colours.pastelLilacFg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subscription != null
                                  ? '$intervalLabel • ${subscription!.url}'
                                  : '${nodes.length} node(s)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Colours.subtitleGrey,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (subscription != null)
                        PopupMenuButton<_SubCardAction>(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 160),
                          color: surfaceColor,
                          elevation: 6,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: Colours.subtleBorder(context),
                            ),
                          ),
                          icon: SizedBox(
                            width: 30,
                            height: 32,
                            child: Icon(
                              Icons.more_vert_rounded,
                              size: 18,
                              color: textColor.withValues(alpha: 0.65),
                            ),
                          ),
                          onSelected: (action) {
                            switch (action) {
                              case _SubCardAction.refresh:
                                _refreshSubscription(
                                  context,
                                  ref,
                                  l10n,
                                  isRefreshing,
                                );
                              case _SubCardAction.copyUrl:
                                _copySubscriptionUrl(context, l10n);
                              case _SubCardAction.delete:
                                _deleteSubscription(context, ref, l10n);
                            }
                          },
                          itemBuilder:
                              (_) => [
                                PopupMenuItem<_SubCardAction>(
                                  value: _SubCardAction.refresh,
                                  enabled: !isRefreshing,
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
                                if (subscription!.url.isNotEmpty)
                                  PopupMenuItem<_SubCardAction>(
                                    value: _SubCardAction.copyUrl,
                                    height: 38,
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.copy_rounded,
                                          size: 15,
                                          color: textColor.withValues(
                                            alpha: 0.75,
                                          ),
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
                                PopupMenuItem<_SubCardAction>(
                                  value: _SubCardAction.delete,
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
                                        l10n.delete,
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
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: textColor.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                  if (userInfo != null) ...[
                    const SizedBox(height: 6),
                    _SubscriptionUserInfoBanner(
                      userInfo: userInfo,
                      textColor: textColor,
                      l10n: l10n,
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ─── Expandable Nodes Body ───
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 6, 4),
              child:
                  isRefreshing && nodes.isEmpty
                      ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              color: Colours.orbViolet,
                            ),
                          ),
                        ),
                      )
                      : Column(
                        children: [
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: Colours.subtleBorder(context),
                          ),
                          const SizedBox(height: 6),
                          if (nodes.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                l10n.no_nodes_in_sub,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colours.subtitleGrey,
                                ),
                              ),
                            )
                          else
                            for (final node in nodes)
                              ConfigTile(
                                config: node,
                                isConnected: isConnected,
                                isLocal: true,
                                showSubscriptionBadge: false,
                              ),
                        ],
                      ),
            ),
            crossFadeState:
                isExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionUserInfoBanner extends StatelessWidget {
  const _SubscriptionUserInfoBanner({
    required this.userInfo,
    required this.textColor,
    required this.l10n,
  });

  final SubscriptionUserInfo userInfo;
  final Color textColor;
  final AppLocalizations l10n;

  String _formatExpiryText() {
    if (userInfo.isUnlimitedExpire) {
      return '∞ ${l10n.never_expires}';
    }
    final dt = userInfo.expireDate!;
    final now = DateTime.now();
    if (now.isAfter(dt)) {
      return l10n.expired;
    }
    final diff = dt.difference(now);
    final dateStr =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    if (diff.inDays >= 1) {
      return '${diff.inDays} ${l10n.days_left} ($dateStr)';
    }
    final hours = diff.inHours.clamp(1, 23);
    return '$hours ${l10n.hours_left}';
  }

  @override
  Widget build(BuildContext context) {
    final usedStr = formatBytes(userInfo.used);
    final totalStr =
        userInfo.isUnlimitedTraffic
            ? '∞ ${l10n.unlimited}'
            : formatBytes(userInfo.total);
    final upStr = formatBytes(userInfo.upload);
    final downStr = formatBytes(userInfo.download);
    final ratio = userInfo.usageRatio;
    final isExpired = userInfo.isExpired;
    final isHighUsage = ratio != null && ratio >= 0.85;

    final Color expireBg;
    final Color expireFg;
    if (isExpired) {
      expireBg = Colours.pastelRoseBg;
      expireFg = Colours.pastelRoseFg;
    } else if (!userInfo.isUnlimitedExpire &&
        userInfo.expireDate!.difference(DateTime.now()).inDays <= 3) {
      expireBg = Colours.pastelAmberBg;
      expireFg = Colours.pastelAmberFg;
    } else {
      expireBg = Colours.pastelMintBg;
      expireFg = Colours.pastelMintFg;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colours.softChipBg(context),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colours.subtleBorder(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (userInfo.hasTrafficData) ...[
            Row(
              children: [
                const Icon(
                  Icons.data_usage_rounded,
                  size: 12.5,
                  color: Colours.orbViolet,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${l10n.used_label}: $usedStr / $totalStr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: textColor.withValues(alpha: 0.9),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: expireBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isExpired
                            ? Icons.error_outline_rounded
                            : Icons.schedule_rounded,
                        size: 10,
                        color: expireFg,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        _formatExpiryText(),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: expireFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (ratio != null) ...[
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 3.5,
                  backgroundColor: Colours.subtleBorder(context),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isHighUsage ? Colours.pastelRoseFg : Colours.orbViolet,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(
                  Icons.arrow_upward_rounded,
                  size: 11,
                  color: Colours.orbAzure,
                ),
                const SizedBox(width: 2),
                Text(
                  upStr,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: textColor.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(width: 10),
                const Icon(
                  Icons.arrow_downward_rounded,
                  size: 11,
                  color: Colours.pastelMintFg,
                ),
                const SizedBox(width: 2),
                Text(
                  downStr,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: textColor.withValues(alpha: 0.72),
                  ),
                ),
                if (ratio != null) ...[
                  const Spacer(),
                  Text(
                    '${(ratio * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color:
                          isHighUsage
                              ? Colours.pastelRoseFg
                              : Colours.subtitleGrey,
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (userInfo.hasTrafficData && userInfo.hasAnnounce) ...[
            const SizedBox(height: 6),
            Divider(
              height: 1,
              thickness: 1,
              color: Colours.subtleBorder(context),
            ),
            const SizedBox(height: 5),
          ],
          if (userInfo.hasAnnounce)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.campaign_rounded,
                  size: 14,
                  color: Colours.pastelAmberFg,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    userInfo.announce!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.32,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.86),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: l10n.logs_copy,
                  child: Tooltip(
                    message: l10n.logs_copy,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        final urlMatch = RegExp(
                          r'https?://\S+',
                        ).firstMatch(userInfo.announce!);
                        final textToCopy =
                            urlMatch != null
                                ? urlMatch.group(0)!
                                : userInfo.announce!;
                        Clipboard.setData(ClipboardData(text: textToCopy));
                        CoreUtils.showSnackBar(
                          context,
                          false,
                          title: l10n.succesful,
                          message: textToCopy,
                        );
                      },
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: Center(
                          child: Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: textColor.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
