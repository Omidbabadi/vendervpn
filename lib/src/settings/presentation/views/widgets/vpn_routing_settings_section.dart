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
        routing.hasDirectRouting ||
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

          // Direct Local Routing country selector
          _DirectCountryRow(
            strings: s,
            selectedCountry: routing.directCountry,
            onTap: () => _showDirectCountryPicker(
              context,
              strings: s,
              selectedCountry: routing.directCountry,
              onSelect: (code) {
                HapticFeedback.selectionClick();
                notifier.setDirectCountry(code);
              },
            ),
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
          if (routing.tlsFragmentEnabled) ...[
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
                          label: s.tlsFragmentPresetTcpSafe,
                          icon: Icons.shield_outlined,
                          selected:
                              routing.tlsFragmentPreset ==
                              V2rayConfigPatcher.fragmentPresetTcpSafe,
                          activeColor: Colours.orbViolet,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setTlsFragmentPreset(
                              V2rayConfigPatcher.fragmentPresetTcpSafe,
                            );
                          },
                        ),
                      ),
                      Expanded(
                        child: SettingsOptionPill(
                          label: s.tlsFragmentPresetTlsSmall,
                          icon: Icons.bolt_rounded,
                          selected:
                              routing.tlsFragmentPreset ==
                              V2rayConfigPatcher.fragmentPresetTlsSmall,
                          activeColor: Colours.orbCyan,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setTlsFragmentPreset(
                              V2rayConfigPatcher.fragmentPresetTlsSmall,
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
                          label: s.tlsFragmentPresetTlsMedium,
                          icon: Icons.layers_outlined,
                          selected:
                              routing.tlsFragmentPreset ==
                              V2rayConfigPatcher.fragmentPresetTlsMedium,
                          activeColor: Colours.orbAzure,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setTlsFragmentPreset(
                              V2rayConfigPatcher.fragmentPresetTlsMedium,
                            );
                          },
                        ),
                      ),
                      Expanded(
                        child: SettingsOptionPill(
                          label: s.tlsFragmentPresetCustom,
                          icon: Icons.tune_rounded,
                          selected:
                              routing.tlsFragmentPreset ==
                              V2rayConfigPatcher.fragmentPresetCustom,
                          activeColor: Colours.orbEmerald,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setTlsFragmentPreset(
                              V2rayConfigPatcher.fragmentPresetCustom,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colours.softChipBg(context).withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colours.subtleBorder(context)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.tlsFragmentPresetDescription(
                        routing.tlsFragmentPreset,
                        packets: routing.tlsFragmentPackets,
                        length: routing.tlsFragmentLength,
                        interval: routing.tlsFragmentInterval,
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  if (routing.tlsFragmentPreset ==
                      V2rayConfigPatcher.fragmentPresetCustom) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _showCustomFragmentDialog(context, s, routing, notifier);
                      },
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 36,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colours.orbEmerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colours.orbEmerald.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          s.tlsFragmentEditCustom,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colours.orbEmerald,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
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
  Future<void> _showCustomFragmentDialog(
    BuildContext context,
    SettingsStrings s,
    VpnRoutingSettingsState routing,
    VpnRoutingSettingsNotifier notifier,
  ) async {
    final result = await showDialog<
      ({String packets, String length, String interval})
    >(
      context: context,
      builder:
          (_) => _CustomFragmentDialog(
            strings: s,
            initialPackets: routing.tlsFragmentPackets,
            initialLength: routing.tlsFragmentLength,
            initialInterval: routing.tlsFragmentInterval,
          ),
    );
    if (result != null) {
      await notifier.setCustomTlsFragment(
        packets: result.packets,
        length: result.length,
        interval: result.interval,
      );
    }
  }
}

class _CustomFragmentDialog extends StatefulWidget {
  const _CustomFragmentDialog({
    required this.strings,
    required this.initialPackets,
    required this.initialLength,
    required this.initialInterval,
  });

  final SettingsStrings strings;
  final String initialPackets;
  final String initialLength;
  final String initialInterval;

  @override
  State<_CustomFragmentDialog> createState() => _CustomFragmentDialogState();
}

class _CustomFragmentDialogState extends State<_CustomFragmentDialog> {
  late final TextEditingController _packetsCtrl;
  late final TextEditingController _lengthCtrl;
  late final TextEditingController _intervalCtrl;

  @override
  void initState() {
    super.initState();
    _packetsCtrl = TextEditingController(text: widget.initialPackets);
    _lengthCtrl = TextEditingController(text: widget.initialLength);
    _intervalCtrl = TextEditingController(text: widget.initialInterval);
  }

  @override
  void dispose() {
    _packetsCtrl.dispose();
    _lengthCtrl.dispose();
    _intervalCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(s.tlsFragmentDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _packetsCtrl,
              decoration: InputDecoration(
                labelText: s.tlsFragmentPacketsLabel,
                hintText: '1-3',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _lengthCtrl,
              decoration: InputDecoration(
                labelText: s.tlsFragmentLengthLabel,
                hintText: '10-20',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _intervalCtrl,
              decoration: InputDecoration(
                labelText: s.tlsFragmentIntervalLabel,
                hintText: '10-20',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.actionCancel),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop((
              packets: _packetsCtrl.text,
              length: _lengthCtrl.text,
              interval: _intervalCtrl.text,
            ));
          },
          child: Text(s.actionSave),
        ),
      ],
    );
  }
}

class _DirectCountryRow extends StatelessWidget {
  const _DirectCountryRow({
    required this.strings,
    required this.selectedCountry,
    required this.onTap,
  });

  final SettingsStrings strings;
  final String selectedCountry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = Colours.classicAdabtiveTextColor(context);
    final isActive = selectedCountry != V2rayConfigPatcher.directCountryOff;
    const accent = Colours.orbEmerald;

    final badgeLabel =
        isActive
            ? '${strings.directCountryFlag(selectedCountry)} ${strings.directCountryName(selectedCountry)}'
            : strings.directRoutingOff;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: Colours.softChipBg(context).withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color:
                isActive
                    ? accent.withValues(alpha: 0.35)
                    : Colours.subtleBorder(context),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.alt_route_rounded,
              size: 18,
              color: isActive ? accent : Colours.subtitleGrey,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.directRoutingTitle,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isActive
                        ? strings.directRoutingActiveSubtitle(selectedCountry)
                        : strings.directRoutingOffSubtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colours.subtitleGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color:
                    isActive
                        ? accent.withValues(alpha: 0.14)
                        : Colours.cardSurface(context),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color:
                      isActive
                          ? accent.withValues(alpha: 0.35)
                          : Colours.subtleBorder(context),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    badgeLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isActive ? accent : Colours.subtitleGrey,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: isActive ? accent : Colours.subtitleGrey,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showDirectCountryPicker(
  BuildContext context, {
  required SettingsStrings strings,
  required String selectedCountry,
  required ValueChanged<String> onSelect,
}) async {
  HapticFeedback.selectionClick();
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colours.cardSurface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) {
      final textColor = Colours.classicAdabtiveTextColor(sheetContext);
      final maxHeight = MediaQuery.of(sheetContext).size.height * 0.72;
      final options = <String>[
        V2rayConfigPatcher.directCountryOff,
        ...V2rayConfigPatcher.supportedDirectCountries,
      ];

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.directRoutingPickerTitle,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.directRoutingPickerSubtitle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colours.subtitleGrey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: options.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, index) {
                    final code = options[index];
                    final isSelected = code == selectedCountry;
                    final isOff = code == V2rayConfigPatcher.directCountryOff;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        onSelect(code);
                        Navigator.of(sheetContext).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isSelected
                                  ? Colours.orbEmerald.withValues(alpha: 0.12)
                                  : Colours.softChipBg(
                                    sheetContext,
                                  ).withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color:
                                isSelected
                                    ? Colours.orbEmerald.withValues(alpha: 0.45)
                                    : Colours.subtleBorder(sheetContext),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              isOff ? '🚫' : strings.directCountryFlag(code),
                              style: const TextStyle(fontSize: 18),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.directCountryName(code),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: textColor,
                                    ),
                                  ),
                                  if (!isOff) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      strings.directCountryRuleBadge(code),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colours.subtitleGrey,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (isSelected)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: Colours.orbEmerald,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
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
