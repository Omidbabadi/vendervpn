import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/settings/presentation/adapter/vpn_routing_settings_provider.dart';
import 'package:vendervpn/src/settings/presentation/utils/backup_codec.dart';
import 'package:vendervpn/src/settings/presentation/utils/settings_strings.dart';

class BackupRestoreSheet extends ConsumerStatefulWidget {
  const BackupRestoreSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colours.cardSurface(context),
      builder: (_) => const BackupRestoreSheet(),
    );
  }

  @override
  ConsumerState<BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends ConsumerState<BackupRestoreSheet> {
  bool _isBusy = false;

  Future<void> _exportToClipboard() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      HapticFeedback.lightImpact();
      final cache = sl<CacheHelper>();
      final configCount = cache.localConfigs.length;
      final subCount = cache.subscriptions.length;
      final payload = BackupCodec.encodeFromCache(cache);
      await Clipboard.setData(ClipboardData(text: payload));

      if (!mounted) return;
      final s = SettingsStrings.of(context);
      CoreUtils.showSnackBar(
        context,
        false,
        title: s.backupCopiedTitle,
        message: s.backupCopiedMsg(configCount, subCount),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _restoreFromClipboard() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      HapticFeedback.lightImpact();
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = clip?.text?.trim() ?? '';
      if (!mounted) return;
      final s = SettingsStrings.of(context);

      if (raw.isEmpty) {
        CoreUtils.showSnackBar(
          context,
          true,
          title: s.backupErrorTitle,
          message: s.backupClipboardEmpty,
        );
        return;
      }

      final ParsedBackup parsed;
      try {
        parsed = BackupCodec.parse(raw);
      } on BackupFormatException catch (e) {
        final msg = switch (e.code) {
          BackupErrorCode.invalidJson => s.backupInvalidJson,
          BackupErrorCode.unsupportedVersion => s.backupUnsupportedVersion,
          BackupErrorCode.emptyPayload => s.backupNothingToRestore,
        };
        CoreUtils.showSnackBar(
          context,
          true,
          title: s.backupErrorTitle,
          message: msg,
        );
        return;
      }

      final cache = sl<CacheHelper>();
      await BackupCodec.applyToCache(cache, parsed);

      // Refresh Riverpod providers so Nodes & Settings UI reflect restored data.
      ref.invalidate(subscriptionsListProvider);
      ref.invalidate(localConfigsListProvider);
      ref.read(vpnRoutingSettingsProvider.notifier).reloadFromCache();

      if (!mounted) return;
      CoreUtils.showSnackBar(
        context,
        false,
        title: s.backupRestoredTitle,
        message: s.backupRestoredMsg(
          parsed.localConfigs.length,
          parsed.subscriptions.length,
          parsed.routing != null,
        ),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SettingsStrings.of(context);
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);
    final localCount = ref.watch(localConfigsListProvider).length;
    final subCount = ref.watch(subscriptionsListProvider).length;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colours.pastelMintBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.backup_rounded,
                    size: 20,
                    color: Colours.pastelMintFg,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.backupRestoreTitle,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.backupSummaryCounts(localCount, subCount),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colours.subtitleGrey,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              s.backupDescription,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: textColor.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isBusy ? null : _exportToClipboard,
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: Text(s.backupExportBtn),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _isBusy ? null : _restoreFromClipboard,
              icon: const Icon(Icons.content_paste_rounded, size: 17),
              label: Text(s.backupImportBtn),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.quota_sheet_close),
            ),
          ],
        ),
      ),
    );
  }
}
