import 'package:flutter/material.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/about_privacy_section.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/appearance_language_section.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/tools_settings_section.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/vpn_routing_settings_section.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});
  static const path = '/settings';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textColor = Colours.classicAdabtiveTextColor(context);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.preferences_subtitle,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colours.subtitleGrey,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.settings_title,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: textColor,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 18),
          const AppearanceLanguageSection(),
          const SizedBox(height: 14),
          const VpnRoutingSettingsSection(),
          const SizedBox(height: 14),
          const ToolsSettingsSection(),
          const SizedBox(height: 14),
          const AboutPrivacySection(),
        ],
      ),
    );
  }
}
