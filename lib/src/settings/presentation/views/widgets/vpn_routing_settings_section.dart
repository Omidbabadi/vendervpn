import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/per_app_proxy/presention/app/adpter/per_app_proxy_adapter.dart';
import 'package:vendervpn/src/per_app_proxy/presention/views/per_app_proxy_sheet.dart';
import 'package:vendervpn/src/settings/presentation/adapter/vpn_routing_settings_provider.dart';
import 'package:vendervpn/src/settings/presentation/utils/settings_strings.dart';
import 'package:vendervpn/src/settings/presentation/views/widgets/settings_option_pill.dart';

class VpnRoutingSettingsSection extends ConsumerWidget {
  const VpnRoutingSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConnected =
        ref.watch(connectionAdapterProvider) is ConnectionStateConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SmartRoutingCard(isConnected: isConnected),
        const SizedBox(height: 14),
        _ConnectionModeCard(isConnected: isConnected),
        if (Platform.isAndroid) ...[
          const SizedBox(height: 14),
          _PerAppProxyCard(isConnected: isConnected),
        ],
      ],
    );
  }
}

class _SmartRoutingCard extends ConsumerWidget {
  const _SmartRoutingCard({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = SettingsStrings.of(context);
    final l10n = AppLocalizations.of(context)!;
    final routing = ref.watch(vpnRoutingSettingsProvider);
    final notifier = ref.read(vpnRoutingSettingsProvider.notifier);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);

    final hasCustomRouting =
        routing.directIranEnabled ||
        routing.dnsPreset != V2rayConfigPatcher.dnsPresetAuto ||
        routing.tlsFragmentEnabled;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color:
              hasCustomRouting
                  ? Colours.orbViolet.withValues(alpha: 0.4)
                  : Colours.subtleBorder(context),
        ),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colours.pastelLilacBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: Colours.pastelLilacFg,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.routingSectionTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.routingSectionSubtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colours.subtitleGrey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Direct Iran Routing toggle
          _ToggleRow(
            icon: Icons.alt_route_rounded,
            accent: Colours.orbEmerald,
            title: s.directIranTitle,
            subtitle: s.directIranSubtitle,
            value: routing.directIranEnabled,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              notifier.setDirectIranEnabled(v);
            },
          ),
          const SizedBox(height: 10),

          // TLS Fragment anti-censorship toggle
          _ToggleRow(
            icon: Icons.security_rounded,
            accent: Colours.orbViolet,
            title: s.tlsFragmentTitle,
            subtitle: s.tlsFragmentSubtitle,
            value: routing.tlsFragmentEnabled,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              notifier.setTlsFragmentEnabled(v);
            },
          ),
          const SizedBox(height: 14),

          // Custom DoH DNS selector
          Row(
            children: [
              const Icon(
                Icons.dns_rounded,
                size: 16,
                color: Colours.orbCyan,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.dnsPresetTitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SettingsOptionPill(
                        label: s.dnsAuto,
                        icon: Icons.auto_awesome_rounded,
                        selected:
                            routing.dnsPreset ==
                            V2rayConfigPatcher.dnsPresetAuto,
                        activeColor: Colours.orbViolet,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          notifier.setDnsPreset(
                            V2rayConfigPatcher.dnsPresetAuto,
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: SettingsOptionPill(
                        label: s.dnsCloudflare,
                        icon: Icons.public_rounded,
                        selected:
                            routing.dnsPreset ==
                            V2rayConfigPatcher.dnsPresetCloudflare,
                        activeColor: Colours.orbCyan,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          notifier.setDnsPreset(
                            V2rayConfigPatcher.dnsPresetCloudflare,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: SettingsOptionPill(
                        label: s.dnsQuad9,
                        icon: Icons.shield_outlined,
                        selected:
                            routing.dnsPreset ==
                            V2rayConfigPatcher.dnsPresetQuad9,
                        activeColor: Colours.orbAzure,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          notifier.setDnsPreset(
                            V2rayConfigPatcher.dnsPresetQuad9,
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: SettingsOptionPill(
                        label: s.dnsAdguard,
                        icon: Icons.verified_outlined,
                        selected:
                            routing.dnsPreset ==
                            V2rayConfigPatcher.dnsPresetAdguard,
                        activeColor: Colours.orbEmerald,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          notifier.setDnsPreset(
                            V2rayConfigPatcher.dnsPresetAdguard,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context).withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Text(
              s.dnsPresetDescription(routing.dnsPreset),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: textColor.withValues(alpha: 0.85),
              ),
            ),
          ),

          if (isConnected) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 13.5,
                  color: Colours.subtitleGrey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.reconnect_to_apply,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colours.subtitleGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colours.softChipBg(context).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              value
                  ? accent.withValues(alpha: 0.35)
                  : Colours.subtleBorder(context),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: value ? accent : Colours.subtitleGrey),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colours.subtitleGrey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeThumbColor: accent,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ConnectionModeCard extends ConsumerWidget {
  const _ConnectionModeCard({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final perAppState = ref.watch(perAppProxyProvider);
    final perAppNotifier = ref.read(perAppProxyProvider.notifier);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color:
              perAppState.proxyOnly
                  ? Colours.orbCyan.withValues(alpha: 0.45)
                  : Colours.subtleBorder(context),
        ),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color:
                      perAppState.proxyOnly
                          ? Colours.orbCyan.withValues(alpha: 0.14)
                          : Colours.pastelLilacBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  perAppState.proxyOnly
                      ? Icons.lan_rounded
                      : Icons.vpn_lock_rounded,
                  size: 18,
                  color:
                      perAppState.proxyOnly
                          ? Colours.orbCyan
                          : Colours.pastelLilacFg,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.connection_mode_title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.connection_mode_subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colours.subtitleGrey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                if (!Platform.isIOS)
                  Expanded(
                    child: SettingsOptionPill(
                      label: l10n.vpn_mode_label,
                      icon: Icons.vpn_lock_rounded,
                      selected: !perAppState.proxyOnly,
                      activeColor: Colours.orbViolet,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        perAppNotifier.setProxyOnly(false);
                      },
                    ),
                  ),
                if (Platform.isAndroid || Platform.isIOS)
                  Expanded(
                    child: SettingsOptionPill(
                      label: l10n.proxy_mode_label,
                      icon: Icons.lan_rounded,
                      selected: perAppState.proxyOnly,
                      activeColor: Colours.orbCyan,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        perAppNotifier.setProxyOnly(true);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context).withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Row(
              children: [
                Icon(
                  perAppState.proxyOnly
                      ? Icons.hub_outlined
                      : Icons.shield_outlined,
                  size: 15,
                  color:
                      perAppState.proxyOnly
                          ? Colours.orbCyan
                          : Colours.orbViolet,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    perAppState.proxyOnly
                        ? l10n.proxy_mode_desc
                        : l10n.vpn_mode_desc,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isConnected) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 13.5,
                  color: Colours.subtitleGrey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.reconnect_to_apply,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colours.subtitleGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PerAppProxyCard extends ConsumerWidget {
  const _PerAppProxyCard({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final perAppState = ref.watch(perAppProxyProvider);
    final perAppNotifier = ref.read(perAppProxyProvider.notifier);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final isBypass = perAppState.mode == PerAppProxyMode.bypass;
    final perAppAccent = isBypass ? Colours.pastelAmberFg : Colours.orbViolet;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color:
              perAppState.isEnabled
                  ? perAppAccent.withValues(alpha: 0.45)
                  : Colours.subtleBorder(context),
        ),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color:
                      isBypass ? Colours.pastelAmberBg : Colours.pastelLilacBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isBypass
                      ? Icons.alt_route_rounded
                      : Icons.apps_outage_rounded,
                  size: 18,
                  color: perAppAccent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.per_app_proxy_title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.per_app_proxy_subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colours.subtitleGrey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: perAppState.isEnabled,
                activeThumbColor: perAppAccent,
                onChanged: (value) {
                  HapticFeedback.selectionClick();
                  perAppNotifier.setEnabled(value);
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SettingsOptionPill(
                    label: l10n.per_app_mode_proxy,
                    icon: Icons.shield_outlined,
                    selected: perAppState.mode == PerAppProxyMode.perApp,
                    activeColor: Colours.orbViolet,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      perAppNotifier.setMode(PerAppProxyMode.perApp);
                    },
                  ),
                ),
                Expanded(
                  child: SettingsOptionPill(
                    label: l10n.per_app_mode_bypass,
                    icon: Icons.alt_route_rounded,
                    selected: perAppState.mode == PerAppProxyMode.bypass,
                    activeColor: Colours.pastelAmberFg,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      perAppNotifier.setMode(PerAppProxyMode.bypass);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context).withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colours.subtleBorder(context)),
            ),
            child: Row(
              children: [
                Icon(
                  isBypass
                      ? Icons.call_split_rounded
                      : Icons.filter_alt_outlined,
                  size: 15,
                  color: perAppAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isBypass
                        ? l10n.per_app_mode_bypass_desc
                        : l10n.per_app_mode_proxy_desc,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              HapticFeedback.lightImpact();
              PerAppProxySheet.show(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: perAppAccent.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: perAppAccent.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.checklist_rtl_rounded,
                    size: 18,
                    color: perAppAccent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.manage_apps,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: perAppAccent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${perAppState.selectedPackages.length} ${l10n.selected_apps_count}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: textColor.withValues(alpha: 0.65),
                  ),
                ],
              ),
            ),
          ),
          if (isConnected && perAppState.isEnabled) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 13.5,
                  color: Colours.subtitleGrey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.reconnect_to_apply,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colours.subtitleGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
