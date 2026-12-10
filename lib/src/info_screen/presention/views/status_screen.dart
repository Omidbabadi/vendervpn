import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/core/widgets/dot_matrix_text.dart';
import 'package:vendervpn/core/widgets/orb_face_widget.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/ip/presention/adapter/ip_provider.dart';

import '../../../../core/common/app/riverpod/theme/current_theme.dart';
import '../../../../core/res/styles/colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../home/presentation/views/home_view.dart';
import '../../../nodes/presentation/views/nodes_view.dart';
import 'utils/status_utils.dart';

enum Status { loading, success, error, idle, connecting }

class StatusScreen extends ConsumerStatefulWidget {
  const StatusScreen({super.key, this.status});
  final StatusUtils? status;

  static const path = '/info';

  @override
  ConsumerState<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends ConsumerState<StatusScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final ValueNotifier<StatusUtils> _statusNotifier;
  late final AnimationController _ringController;
  Timer? _strainCompletionTimer;
  bool _isAppResumed = true;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _statusNotifier = ValueNotifier<StatusUtils>(
      widget.status ?? StatusUtils('Establishing Tunnel...', Status.connecting),
    );
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();
    // The adapter can reach Connected before this screen's listener is
    // active (a local node connects fast), and ref.listen only sees later
    // changes. Sync once from the real state after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncWithConnectionState();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations != _reduceMotion) {
      _reduceMotion = disableAnimations;
      _syncRingAnimation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _isAppResumed) return;
    _isAppResumed = resumed;
    _syncRingAnimation();
  }

  void _syncRingAnimation() {
    final shouldAnimate = _isAppResumed && !_reduceMotion;
    if (shouldAnimate) {
      if (!_ringController.isAnimating) {
        _ringController.repeat();
      }
    } else if (_ringController.isAnimating) {
      _ringController.stop(canceled: false);
    }
  }

  /// Brings the shown status in line with the adapter's current state.
  void _syncWithConnectionState() {
    final current = ref.read(connectionAdapterProvider);
    if (current is ConnectionStateConnected &&
        _statusNotifier.value.status != Status.success) {
      final l10n = AppLocalizations.of(context)!;
      _statusNotifier.value = StatusUtils(l10n.succesful, Status.success)
        ..showBackButton = true;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _strainCompletionTimer?.cancel();
    _ringController.dispose();
    _statusNotifier.dispose();
    super.dispose();
  }

  OrbMood _moodForStatus(Status s) {
    return switch (s) {
      Status.success => OrbMood.connected,
      Status.connecting || Status.loading => OrbMood.connecting,
      Status.error => OrbMood.error,
      Status.idle => OrbMood.disconnected,
    };
  }

  String _dotMatrixHeadline(Status s) {
    return switch (s) {
      Status.success => 'ONLINE',
      Status.connecting || Status.loading => 'LINKING',
      Status.error => 'ERROR',
      Status.idle => 'IDLE',
    };
  }

  void _copyExitIp(BuildContext context, AppLocalizations l10n, String ip) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: ip));
    CoreUtils.showSnackBar(
      context,
      false,
      title: l10n.ip_copied_title,
      message: ip,
    );
  }

  void _listenConnectionChanges(AppLocalizations l10n) {
    final texts = <Status, String>{
      Status.loading: l10n.loading_title,
      Status.success: l10n.succesful,
      Status.error: l10n.error,
      Status.connecting: l10n.connecting,
      Status.idle: l10n.idle,
    };

    ref.listen(connectionAdapterProvider, (p, next) {
      _strainCompletionTimer?.cancel();
      if (next is ConnectionStateConnecting) {
        _statusNotifier.value = StatusUtils(
          texts[Status.connecting]!,
          Status.connecting,
        )..showBackButton = false;
      } else if (next is ConnectionStateConnected) {
        final remaining = OrbFaceWidget.remainingStrainDuration;
        if (remaining > Duration.zero) {
          _strainCompletionTimer = Timer(remaining, () {
            if (!mounted) return;
            _statusNotifier.value = StatusUtils(
              texts[Status.success]!,
              Status.success,
            )..showBackButton = true;
          });
        } else {
          _statusNotifier.value = StatusUtils(
            texts[Status.success]!,
            Status.success,
          )..showBackButton = true;
        }
      } else if (next is ConnectionStateError) {
        _statusNotifier.value = StatusUtils(
          connectionErrorText(l10n, next.code, detail: next.detail) ??
              texts[Status.error]!,
          Status.error,
        )..showBackButton = true;
      } else if (next is ConnectionStateInitial ||
          next is ConnectionStateDisconnected ||
          next is ConnectionStateQuotaExceeded) {
        context.go(HomeView.path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ref.watch(currentThemeProvider);
    final connectedConfig = ref.watch(currentConfigProvider);
    final ipSession = ref.watch(ipSessionProvider);
    final connectionMode = ref.watch(connectionModeProvider);

    final scaffoldBg = Colours.scaffoldBg(context);
    final surfaceColor = Colours.cardSurface(context);
    final textColor = Colours.classicAdabtiveTextColor(context);

    _listenConnectionChanges(l10n);

    return ValueListenableBuilder<StatusUtils>(
      valueListenable: _statusNotifier,
      builder: (context, status, _) {
        final isError = status.status == Status.error;
        final isSuccess = status.status == Status.success;
        final isConnecting =
            status.status == Status.connecting ||
            status.status == Status.loading;
        final mood = _moodForStatus(status.status);

        final targetAccentColor =
            isSuccess
                ? Colours.orbCyan
                : isError
                ? Colours.orbRose
                : Colours.orbViolet;

        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: targetAccentColor),
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeInOutCubic,
          builder: (context, animatedAccent, _) {
            final accentColor = animatedAccent ?? targetAccentColor;

            return Scaffold(
              backgroundColor: scaffoldBg,
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(22, 12, 22, 24),
                  child: Column(
                    children: [
                      _buildTopBar(
                        context: context,
                        l10n: l10n,
                        isConnecting: isConnecting,
                        connectionMode: connectionMode,
                        surfaceColor: surfaceColor,
                        textColor: textColor,
                        accentColor: accentColor,
                      ),
                      const Spacer(),
                      _buildHeroSection(
                        l10n: l10n,
                        status: status,
                        mood: mood,
                        isConnecting: isConnecting,
                        connectionMode: connectionMode,
                        textColor: textColor,
                        accentColor: accentColor,
                      ),
                      const Spacer(),
                      if (connectedConfig != null)
                        _buildTelemetryCard(
                          context: context,
                          l10n: l10n,
                          connectedConfig: connectedConfig,
                          ipSession: ipSession,
                          surfaceColor: surfaceColor,
                          textColor: textColor,
                          accentColor: accentColor,
                        ),
                      const SizedBox(height: 16),
                      _buildBottomActions(
                        context: context,
                        l10n: l10n,
                        isError: isError,
                        isConnecting: isConnecting,
                        textColor: textColor,
                        accentColor: accentColor,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTopBar({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isConnecting,
    required ConnectionMode connectionMode,
    required Color surfaceColor,
    required Color textColor,
    required Color accentColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          transitionBuilder:
              (child, anim) => ScaleTransition(
                scale: anim,
                child: FadeTransition(opacity: anim, child: child),
              ),
          child:
              !isConnecting
                  ? Semantics(
                    key: const ValueKey('back_btn'),
                    button: true,
                    label: l10n.back_to_home,
                    child: Tooltip(
                      message: l10n.back_to_home,
                      child: GestureDetector(
                        onTap: () => context.go(HomeView.path),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: surfaceColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colours.subtleBorder(context),
                            ),
                            boxShadow: Colours.softCardShadow(context),
                          ),
                          child: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 17,
                            color: textColor,
                          ),
                        ),
                      ),
                    ),
                  )
                  : const SizedBox(
                    key: ValueKey('back_placeholder'),
                    width: 44,
                    height: 44,
                  ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colours.subtleBorder(context)),
            boxShadow: Colours.softCardShadow(context),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                l10n.vpn_state_badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: textColor.withValues(alpha: 0.8),
                ),
              ),
              if (isConnecting &&
                  connectionMode == ConnectionMode.aggressive) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colours.orbRose.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    l10n.aggressive_mode_badge,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colours.orbRose,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 44, height: 44),
      ],
    );
  }

  Widget _buildHeroSection({
    required AppLocalizations l10n,
    required StatusUtils status,
    required OrbMood mood,
    required bool isConnecting,
    required ConnectionMode connectionMode,
    required Color textColor,
    required Color accentColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          child: FittedBox(
            key: ValueKey(_dotMatrixHeadline(status.status)),
            fit: BoxFit.scaleDown,
            child: DotMatrixText(
              text: _dotMatrixHeadline(status.status),
              dotSize: 3.4,
              dotSpacing: 1.5,
              charSpacing: 6.5,
              activeColor: textColor,
              inactiveColor: textColor.withValues(alpha: 0.08),
            ),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          child: Text(
            status.message,
            key: ValueKey(status.message),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colours.subtitleGrey,
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOutCubic,
          child:
              isConnecting
                  ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colours.pastelAmberBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: Colours.pastelAmberFg,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              l10n.stay_until_ad_loads,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colours.pastelAmberFg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  : const SizedBox.shrink(),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: 250,
          height: 250,
          child: AnimatedBuilder(
            animation: _ringController,
            builder: (context, child) {
              final p = _ringController.value;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (!_reduceMotion) ...[
                    Container(
                      width: 170 + (p * 75),
                      height: 170 + (p * 75),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accentColor.withValues(
                            alpha: (1.0 - p) * 0.28,
                          ),
                          width: 1.5,
                        ),
                      ),
                    ),
                    Container(
                      width: 170 + (((p + 0.5) % 1.0) * 75),
                      height: 170 + (((p + 0.5) % 1.0) * 75),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accentColor.withValues(
                            alpha: (1.0 - ((p + 0.5) % 1.0)) * 0.22,
                          ),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ],
                  child!,
                ],
              );
            },
            child: RepaintBoundary(
              child: OrbFaceWidget(
                mood: mood,
                size: 210,
                showSatellites: true,
                connectionMode: connectionMode,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTelemetryCard({
    required BuildContext context,
    required AppLocalizations l10n,
    required Config connectedConfig,
    required IpSessionState ipSession,
    required Color surfaceColor,
    required Color textColor,
    required Color accentColor,
  }) {
    final exitIp = ipSession.afterTun?.ip ?? connectedConfig.serverIp;
    final exitCountry = ipSession.afterTun?.countryCode;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colours.subtleBorder(context)),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.6),
                  ),
                ),
                child:
                    CoreUtils.isValidCountryCode(exitCountry)
                        ? CoreUtils.getCountryFlag(exitCountry!)
                        : Icon(
                          Icons.public_rounded,
                          size: 20,
                          color: textColor,
                        ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ipSession.afterTun?.displayLocation ??
                          (ipSession.isLoading
                              ? l10n.resolving_vpn_location
                              : connectedConfig.remark),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.connected_ip_label}: ${exitIp ?? l10n.resolving_endpoint}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colours.subtitleGrey,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if ((connectedConfig.ping ?? -1) > 0)
                DotMatrixText(
                  text: '${connectedConfig.ping}',
                  dotSize: 2.0,
                  dotSpacing: 1.0,
                  charSpacing: 3.4,
                  activeColor: Colours.orbEmerald,
                ),
            ],
          ),
          if (ipSession.beforeTun != null || exitIp != null) ...[
            const SizedBox(height: 12),
            _buildIpRouteChips(
              context: context,
              l10n: l10n,
              ipSession: ipSession,
              exitIp: exitIp,
              exitCountry: exitCountry,
              textColor: textColor,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildIpRouteChips({
    required BuildContext context,
    required AppLocalizations l10n,
    required IpSessionState ipSession,
    required String? exitIp,
    required String? exitCountry,
    required Color textColor,
  }) {
    final before = ipSession.beforeTun;
    final exitDisplay =
        exitIp != null
            ? (CoreUtils.isValidCountryCode(exitCountry)
                ? '$exitIp ($exitCountry)'
                : exitIp)
            : l10n.resolving;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (before != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colours.softChipBg(context),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${l10n.real_ip_label}: ',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colours.subtitleGrey,
                  ),
                ),
                Text(
                  '${before.ip} (${before.countryCode})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                    color: textColor.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        if (before != null)
          const Icon(
            Icons.arrow_forward_rounded,
            size: 16,
            color: Colours.orbViolet,
          ),
        Semantics(
          button: exitIp != null,
          label: exitIp != null ? '${l10n.tap_to_copy_ip}: $exitIp' : exitDisplay,
          child: Tooltip(
            message: exitIp != null ? l10n.tap_to_copy_ip : exitDisplay,
            child: InkWell(
              onTap:
                  exitIp != null
                      ? () => _copyExitIp(context, l10n, exitIp)
                      : null,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colours.orbEmerald.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colours.orbEmerald.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${l10n.connected_route_label}: ',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colours.pastelMintFg,
                        ),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            exitDisplay,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: textColor,
                            ),
                          ),
                        ),
                      ),
                      if (exitIp != null) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: Colours.orbEmerald,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomActions({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isError,
    required bool isConnecting,
    required Color textColor,
    required Color accentColor,
  }) {
    if (isError) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: textColor,
                side: BorderSide(color: Colours.subtleBorder(context)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: () => context.go(NodesView.path),
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: Text(
                l10n.local_nodes_btn,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colours.orbCoral,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: () {
                ref.read(connectionAdapterProvider.notifier).startConnection();
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                l10n.retry,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      );
    }

    if (!isConnecting) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          onPressed: () => context.go(HomeView.path),
          child: Text(
            l10n.continue_to_home,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
