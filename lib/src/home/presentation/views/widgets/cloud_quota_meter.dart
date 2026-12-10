import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/byte_format.dart';
import 'package:vendervpn/core/widgets/quota_progress_bar.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cloud_node/presention/adapter/cloud_node_adapter.dart';
import 'package:vendervpn/src/home/presentation/views/widgets/cloud_quota_sheet.dart';

/// Today's cloud-node data allowance (server free data + ad bonuses):
/// used / limit, a progress bar, and how much is left. Updates live while
/// connected: the connection strategy adds counted bytes to the profile's
/// remaining total on every status tick, between the periodic server syncs.
/// Every amount comes from the quota server; nothing is hardcoded here.
class CloudQuotaMeter extends ConsumerWidget {
  const CloudQuotaMeter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(cloudNodeProvider);
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);

    final isKnown = profile.isKnown;
    final totalBytes = profile.totalBytes;
    final remainingBytes = profile.remainingBytes.clamp(0, totalBytes);
    final usedBytes = totalBytes - remainingBytes;
    final isExhausted = isKnown && remainingBytes <= 0;

    final ratio =
        !isKnown
            ? 0.0
            : totalBytes == 0
            ? 1.0
            : (usedBytes / totalBytes).clamp(0.0, 1.0);
    final barColor =
        isExhausted
            ? Colours.orbCoral
            : ratio >= 0.8
            ? Colours.pastelAmberFg
            : Colours.orbViolet;

    final used = formatBytes(usedBytes);
    final limit = formatBytes(totalBytes);
    final left = formatBytes(remainingBytes);
    final hasBonus = profile.bonusQuotaBytes > 0;

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colours.softChipBg(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_outlined, size: 15, color: barColor),
              const SizedBox(width: 8),
              Text(
                l10n.quota_meter_title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: textColor.withValues(alpha: 0.85),
                ),
              ),
              const Spacer(),
              Text(
                '$used / $limit',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          QuotaProgressBar(
            value: ratio,
            color: barColor,
            backgroundColor: Colours.subtleBorder(context),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  isExhausted
                      ? l10n.quota_meter_used_up
                      : hasBonus
                      ? l10n.quota_meter_left_with_bonus(left)
                      : l10n.quota_meter_left(left),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color:
                        isExhausted
                            ? Colours.orbCoral
                            : Colours.subtitleGrey,
                  ),
                ),
              ),
              if (isExhausted)
                GestureDetector(
                  onTap: () => CloudQuotaSheet.show(context),
                  child: Text(
                    l10n.quota_meter_watch_ad_no_amount,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colours.orbViolet,
                    ),
                  ),
                )
              else
                Text(
                  l10n.quota_meter_resets,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Colours.subtitleGrey,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
