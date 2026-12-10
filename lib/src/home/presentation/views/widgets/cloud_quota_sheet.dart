import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/byte_format.dart';
import 'package:vendervpn/core/widgets/quota_progress_bar.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cloud_node/presention/adapter/cloud_node_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';

/// Shown when today's free cloud data is used up.
/// Offers a rewarded ad that asks `quota-manager` for a bonus.
class CloudQuotaSheet extends ConsumerWidget {
  const CloudQuotaSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      // The dashboard's floating nav bar is drawn above the shell's
      // navigator, so a sheet opened there sits behind it.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CloudQuotaSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(cloudNodeProvider);
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);

    final totalBytes = profile.totalBytes;
    final remainingBytes = profile.remainingBytes.clamp(0, totalBytes);
    final usedBytes = totalBytes - remainingBytes;
    final used = formatBytes(usedBytes);
    final limit = formatBytes(totalBytes);
    final progress =
        totalBytes == 0 ? 1.0 : (usedBytes / totalBytes).clamp(0.0, 1.0);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.data_usage_rounded, size: 40, color: textColor),
            const SizedBox(height: 12),
            Text(
              l10n.quota_sheet_title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.quota_sheet_used(used, limit),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Colours.subtitleGrey),
            ),
            const SizedBox(height: 16),
            QuotaProgressBar(
              value: progress,
              minHeight: 8,
              color: Colours.orbCoral,
              backgroundColor: Colours.softChipBg(context),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.quota_sheet_pitch_no_amount,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () {
                // Read the notifier before closing: this widget's ref is
                // gone once the sheet is popped.
                final connection = ref.read(
                  connectionAdapterProvider.notifier,
                );
                Navigator.of(context).pop();
                connection.startConnection(watchRewardedAd: true);
              },
              icon: const Icon(Icons.play_circle_outline_rounded),
              label: Text(l10n.quota_sheet_watch_ad_no_amount),
            ),
            const SizedBox(height: 6),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colours.subtitleGrey,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.quota_sheet_decline),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.quota_sheet_resets,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colours.subtitleGrey),
            ),
          ],
        ),
      ),
    );
  }
}
