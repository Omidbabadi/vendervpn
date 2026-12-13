import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vendervpn/core/common/app/riverpod/banner_ad.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/theme/current_theme.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/common/entities/vpn_status.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/admob/presention/widgets/banner_ad_view.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/cdn_scan_progress_provider.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/home/presentation/views/widgets/connection_status.dart';
import 'package:vendervpn/src/nodes/presentation/views/nodes_view.dart';

import 'widgets/connection_button.dart';

class HomeView extends ConsumerWidget {
  const HomeView({super.key});
  static const path = '/home';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(currentThemeProvider);
    final l10n = AppLocalizations.of(context)!;
    final selectedConfig = ref.watch(currentConfigProvider);
    final cloudConfigs = ref.watch(currentConfigsListProvider);
    final localConfigs = ref.watch(localConfigsListProvider);
    final bannerAd = ref.watch(loadedBannerAdProvider);
    final connectionState = ref.watch(connectionAdapterProvider);
    final scanProgress = ref.watch(cdnScanProgressProvider);
    final statusNotifier = ref.watch(connectionAdapterProvider.notifier).status;

    final textColor = Colours.classicAdabtiveTextColor(context);
    final surfaceColor = Colours.cardSurface(context);
    final totalNodes = cloudConfigs.length + localConfigs.length;
    final isConnected = connectionState is ConnectionStateConnected;
    final isConnecting = connectionState is ConnectionStateConnecting;
    final isScanningCdn =
        isConnecting &&
        scanProgress != null &&
        scanProgress.stage != CdnScanStage.done;
    final ping = selectedConfig?.ping ?? -1;

    final headerLabel =
        isConnected
            ? l10n.session_duration
            : (isScanningCdn
                ? (Localizations.localeOf(context).languageCode == 'fa'
                    ? 'اسکنر آی‌پی تمیز CDN'
                    : 'CDN Clean IP Scanner')
                : (ping > 0
                    ? l10n.node_latency_ms
                    : (selectedConfig != null
                        ? l10n.target_node_label
                        : l10n.available_nodes)));

    final disconnectedHeroText =
        isScanningCdn
            ? 'SCANNING'
            : (ping > 0
                ? '$ping MS'
                : (selectedConfig != null
                    ? 'READY'
                    : (totalNodes > 0 ? '$totalNodes NODES' : 'OFFLINE')));

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsetsDirectional.fromSTEB(22, 6, 22, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ─── 1. TOP SCORE / SESSION HEADER ───
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      isConnected
                          ? Colours.orbEmerald
                          : Colours.orbViolet.withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                headerLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colours.subtitleGrey,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Isolated 1-second timer ticker: ONLY DotMatrixText rebuilds when connected
          if (isConnected)
            ValueListenableBuilder<VpnStatus>(
              valueListenable: statusNotifier,
              builder: (context, status, _) {
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DotMatrixText(
                    text: status.duration,
                    dotSize: 3.2,
                    dotSpacing: 1.5,
                    charSpacing: 6.0,
                    activeColor: textColor,
                    inactiveColor: textColor.withValues(alpha: 0.08),
                  ),
                );
              },
            )
          else ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DotMatrixText(
                text: disconnectedHeroText,
                dotSize: 3.4,
                dotSpacing: 1.6,
                charSpacing: 6.5,
                activeColor: textColor,
                inactiveColor: textColor.withValues(alpha: 0.08),
              ),
            ),
            const SizedBox(height: 10),
            _SelectedServerChip(
              selectedConfig: selectedConfig,
              totalNodes: totalNodes,
              textColor: textColor,
              surfaceColor: surfaceColor,
              onTap: () {
                HapticFeedback.selectionClick();
                context.go(NodesView.path);
              },
            ),
          ],
          const SizedBox(height: 16),

          // ─── 2. CENTER IRIDESCENT FACE ORB + CAPSULE PILL ───
          const RepaintBoundary(child: ConnectionButton()),
          const SizedBox(height: 22),

          // ─── 3. PRIMARY FLOATING TELEMETRY & NODE CARD ───
          const ConnectionStatus(),

          // ─── 4. NON-OVERLAPPING BANNER AD CARD ───
          if (bannerAd != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colours.subtleBorder(context)),
                boxShadow: Colours.softCardShadow(context),
              ),
              alignment: Alignment.center,
              child: BannerAdView(handle: bannerAd),
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectedServerChip extends StatelessWidget {
  const _SelectedServerChip({
    required this.selectedConfig,
    required this.totalNodes,
    required this.textColor,
    required this.surfaceColor,
    required this.onTap,
  });

  final Config? selectedConfig;
  final int totalNodes;
  final Color textColor;
  final Color surfaceColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasConfig = selectedConfig != null;
    final country = selectedConfig?.country;
    final label =
        hasConfig
            ? selectedConfig!.remark
            : (totalNodes > 0
                ? '${l10n.tap_to_choose_node} ($totalNodes)'
                : l10n.tap_to_choose_node);

    return Semantics(
      button: true,
      label: '${l10n.switch_node}: $label',
      child: Tooltip(
        message: l10n.switch_node,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colours.subtleBorder(context)),
                boxShadow: Colours.softCardShadow(context),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child:
                        hasConfig && CoreUtils.isValidCountryCode(country)
                            ? CoreUtils.getCountryFlag(country!)
                            : Icon(
                              hasConfig
                                  ? Icons.dns_outlined
                                  : Icons.public_rounded,
                              size: 16,
                              color: Colours.orbViolet,
                            ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: Colours.orbViolet,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
