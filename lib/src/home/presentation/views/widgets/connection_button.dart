import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/riverpod/theme/current_theme.dart';
import 'package:vendervpn/core/res/styles/colors.dart';
import 'package:vendervpn/core/widgets/orb_face_widget.dart';
import 'package:vendervpn/l10n/app_localizations.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/cdn_scan_progress_provider.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';

class ConnectionButton extends ConsumerStatefulWidget {
  const ConnectionButton({super.key});

  @override
  ConsumerState<ConnectionButton> createState() => _ConnectionButtonState();
}

class _ConnectionButtonState extends ConsumerState<ConnectionButton> {
  final GlobalKey<OrbFaceWidgetState> _orbKey = GlobalKey<OrbFaceWidgetState>();

  Future<void> _toggleTunnel(
    ConnectionAdapter adapter,
    bool isConnected,
    bool isConnecting,
  ) async {
    if (isConnected) {
      // Local nodes show the preloaded interstitial before disconnecting.
      await adapter.disconnectByUser();
    } else if (isConnecting) {
      await adapter.stopConnection();
    } else {
      await adapter.startConnection();
    }
  }

  @override
  Widget build(BuildContext context) {
    final adapter = ref.watch(connectionAdapterProvider.notifier);
    final connectionState = ref.watch(connectionAdapterProvider);
    final connectionMode = ref.watch(connectionModeProvider);
    final scanProgress = ref.watch(cdnScanProgressProvider);

    ref.watch(currentThemeProvider);
    final l10n = AppLocalizations.of(context)!;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final textColor = Colours.classicAdabtiveTextColor(context);

    final isConnected = connectionState is ConnectionStateConnected;
    final isConnecting = connectionState is ConnectionStateConnecting;
    final isError = connectionState is ConnectionStateError;

    final mood =
        isConnected
            ? OrbMood.connected
            : isConnecting
            ? OrbMood.connecting
            : isError
            ? OrbMood.error
            : OrbMood.disconnected;

    final actionLabel =
        isConnected
            ? l10n.disconnect
            : isConnecting
            ? _connectingLabel(l10n, scanProgress, isFa: isFa)
            : l10n.connect;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Iridescent Liquid Orb Face — wiggles ONLY when tapped
        Semantics(
          button: true,
          label: actionLabel,
          child: Tooltip(
            message: actionLabel,
            child: OrbFaceWidget(
              key: _orbKey,
              mood: mood,
              size: 224,
              showSatellites: true,
              connectionMode: connectionMode,
              onTap: () => _toggleTunnel(adapter, isConnected, isConnecting),
            ),
          ),
        ),
        const SizedBox(height: 10),

        Semantics(
          button: true,
          label: actionLabel,
          child: Tooltip(
            message: actionLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _orbKey.currentState?.triggerWiggle();
                _toggleTunnel(adapter, isConnected, isConnecting);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  widthFactor: 1.0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colours.softChipBg(context),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colours.subtleBorder(context)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                isConnected
                                    ? Colours.orbEmerald
                                    : isConnecting
                                    ? Colours.orbViolet
                                    : Colours.orbCoral,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          actionLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: textColor.withValues(alpha: 0.85),
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _connectingLabel(
    AppLocalizations l10n,
    CdnScanProgress? progress, {
    required bool isFa,
  }) {
    if (progress == null) return l10n.connecting;
    final bestMs = progress.bestResult?.avgLatencyMs;
    final bestSuffix =
        bestMs != null && bestMs > 0 ? ' • ${bestMs.round()} ms' : '';
    return switch (progress.stage) {
      CdnScanStage.sampling =>
        isFa ? 'آماده‌سازی اسکنر CDN...' : 'Preparing CDN scan...',
      CdnScanStage.handshakeProbe =>
        isFa
            ? 'اسکن IP تمیز (${progress.scanned}/${progress.total})$bestSuffix'
            : 'Scanning IPs (${progress.scanned}/${progress.total})$bestSuffix',
      CdnScanStage.delayVerification =>
        isFa
            ? 'تست تونل (${progress.scanned}/${progress.total})$bestSuffix'
            : 'Verifying (${progress.scanned}/${progress.total})$bestSuffix',
      CdnScanStage.throughputProbe =>
        isFa
            ? 'تست سرعت (${progress.scanned}/${progress.total})'
            : 'Speed Test (${progress.scanned}/${progress.total})',
      CdnScanStage.done => l10n.connecting,
    };
  }
}
