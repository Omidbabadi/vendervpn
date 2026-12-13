import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/views/cdn_scanner_sheet.dart';
import 'package:vendervpn/src/logs/presentation/views/logs_view.dart';
import 'package:vendervpn/src/settings/presentation/utils/settings_strings.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/backup_restore_sheet.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/network_diagnostics_sheet.dart';

class ToolsSettingsSection extends StatelessWidget {
  const ToolsSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SettingsStrings.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ActionCard(
          icon: Icons.radar_rounded,
          iconBg: Colours.pastelMintBg,
          iconFg: Colours.pastelMintFg,
          title: s.cdnScannerTitle,
          subtitle: s.cdnScannerSubtitle,
          onTap: () {
            HapticFeedback.lightImpact();
            CdnScannerSheet.show(context);
          },
        ),
        const SizedBox(height: 14),
        _ActionCard(
          icon: Icons.network_check_rounded,
          iconBg: Colours.pastelLilacBg,
          iconFg: Colours.pastelLilacFg,
          title: s.diagnosticsTitle,
          subtitle: s.diagnosticsSubtitle,
          onTap: () {
            HapticFeedback.lightImpact();
            NetworkDiagnosticsSheet.show(context);
          },
        ),
        const SizedBox(height: 14),
        _ActionCard(
          icon: Icons.backup_rounded,
          iconBg: Colours.pastelMintBg,
          iconFg: Colours.pastelMintFg,
          title: s.backupRestoreTitle,
          subtitle: s.backupRestoreSubtitle,
          onTap: () {
            HapticFeedback.lightImpact();
            BackupRestoreSheet.show(context);
          },
        ),
        if (Platform.isAndroid) ...[
          const SizedBox(height: 14),
          _ActionCard(
            icon: Icons.terminal_rounded,
            iconBg: Colours.pastelAmberBg,
            iconFg: Colours.pastelAmberFg,
            title: l10n.logs_title,
            subtitle: l10n.logs_subtitle,
            onTap: () {
              HapticFeedback.lightImpact();
              context.push(LogsView.path);
            },
          ),
        ],
      ],
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);

    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colours.subtleBorder(context)),
          boxShadow: Colours.softCardShadow(context),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 18, color: iconFg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colours.subtitleGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: textColor.withValues(alpha: 0.65),
            ),
          ],
        ),
      ),
    );
  }
}
