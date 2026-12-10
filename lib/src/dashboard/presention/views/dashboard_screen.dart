import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:toastification/toastification.dart';
import 'package:vendervpn/core/common/app/riverpod/banner_ad.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/src/admob/presention/app/adapter/admob_adapter.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/presentation/app/adapter/connection_mode_provider.dart';
import 'package:vendervpn/src/configs/presention/app/adapter/configs_adapter.dart';
import 'package:vendervpn/src/connection/presention/adapter/connection_adapter.dart';
import 'package:vendervpn/src/dashboard/presention/widgets/custom_bottom_nav_bar.dart';
import 'package:vendervpn/src/home/presentation/views/home_view.dart';
import 'package:vendervpn/src/home/presentation/views/widgets/cloud_quota_sheet.dart';
import 'package:vendervpn/src/info_screen/presention/views/utils/status_utils.dart';
import 'package:vendervpn/src/nodes/presentation/views/nodes_view.dart';
import 'package:vendervpn/src/settings/presentation/views/settings_view.dart';

import '../../../../core/common/app/riverpod/theme/current_theme.dart';
import '../../../../core/res/styles/colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../info_screen/presention/views/status_screen.dart';
import '../utils/dashboard_utils.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.state, required this.child});
  final GoRouterState state;
  final Widget child;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  /// Prevents `showBannerAd` from being called more than once per connected
  /// session (guards both the mount-while-connected path and the listener path).
  bool _bannerRequested = false;

  /// Tracks the last quota-exceeded timestamp shown so returning from
  /// `StatusScreen` opens the sheet once without duplicating.
  DateTime? _lastQuotaSheetAt;

  /// Tracks the last CDN failure prompt `(locationCode, count)` shown so
  /// returning from `StatusScreen` prompts once per failure streak.
  String? _lastAggressivePromptKey;

  /// Tracks the last backend config error notice ID shown via SnackBar so
  /// startup / manual sync failures notify once without altering routing.
  int? _lastConfigErrorId;

  void _showConfigErrorOnce(ConfigErrorNotice notice) {
    if (_lastConfigErrorId == notice.id) return;
    _lastConfigErrorId = notice.id;
    final l10n = AppLocalizations.of(context)!;
    CoreUtils.showSnackBar(
      context,
      true,
      title: l10n.failed_to_load_configs,
      message: notice.message,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(configErrorNoticeProvider.notifier).clear(notice.id);
      }
    });
  }

  void _showQuotaSheetOnce(DateTime at) {
    if (_lastQuotaSheetAt == at) return;
    _lastQuotaSheetAt = at;
    CloudQuotaSheet.show(context);
  }

  void _showAggressiveModePromptOnce(CdnFailureState failureState) {
    if (failureState.count < 2 || failureState.locationCode == null) return;
    if (ref.read(connectionModeProvider) != ConnectionMode.normal) return;
    final key = '${failureState.locationCode}:${failureState.count}';
    if (_lastAggressivePromptKey == key) return;
    _lastAggressivePromptKey = key;

    final l10n = AppLocalizations.of(context)!;
    toastification.show(
      context: context,
      title: Text(l10n.cdn_mode_aggressive_label),
      description: Text(
        '${l10n.cdn_failure_prompt_message} ${l10n.cdn_failure_prompt_action} ›',
      ),
      type: ToastificationType.info,
      style: ToastificationStyle.fillColored,
      alignment: Alignment.topCenter,
      autoCloseDuration: const Duration(seconds: 6),
      borderRadius: BorderRadius.circular(12),
      showProgressBar: true,
      dragToClose: true,
      onHoverMouseCursor: SystemMouseCursors.click,
      callbacks: ToastificationCallbacks(
        onTap: (_) {
          ref
              .read(connectionModeProvider.notifier)
              .setMode(ConnectionMode.aggressive);
          ref.read(cdnFailureTrackerProvider.notifier).reset();
          ref.read(connectionAdapterProvider.notifier).startConnection();
        },
      ),
    );
  }

  IconData _getThemeIcon(ThemeMode theme) {
    return switch (theme) {
      ThemeMode.light => Icons.light_mode_rounded,
      ThemeMode.dark => Icons.dark_mode_rounded,
      ThemeMode.system => Icons.auto_awesome_rounded,
    };
  }

  int _activeIndex(String location) {
    if (location.startsWith(NodesView.path)) return 1;
    if (location.startsWith(SettingsView.path)) return 2;
    return 0;
  }

  void _requestBannerAd() {
    if (_bannerRequested) return;
    _bannerRequested = true;
    final width = MediaQuery.sizeOf(context).width;
    ref.read(admobAdapterProvider.notifier).showBannerAd(width);
  }

  void _schedulePostFrameEffects({
    required ConfigErrorNotice? pendingConfigError,
    required bool isConnected,
    required DateTime? quotaExceededAt,
    required CdnFailureState cdnFailures,
  }) {
    if (pendingConfigError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showConfigErrorOnce(pendingConfigError);
      });
    }
    if (isConnected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _requestBannerAd();
      });
    } else if (quotaExceededAt != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showQuotaSheetOnce(quotaExceededAt);
      });
    }
    if (cdnFailures.count >= 2 &&
        ref.read(connectionModeProvider) == ConnectionMode.normal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAggressiveModePromptOnce(cdnFailures);
      });
    }
  }

  void _registerListeners() {
    ref.listen(configErrorNoticeProvider, (previous, next) {
      if (next != null && mounted) {
        _showConfigErrorOnce(next);
      }
    });

    ref.listen(cdnFailureTrackerProvider, (previous, next) {
      if (next.count == 0) {
        _lastAggressivePromptKey = null;
      } else if (next.count >= 2 && mounted) {
        _showAggressiveModePromptOnce(next);
      }
    });

    ref.listen(connectionAdapterProvider, (p, next) {
      if (next is ConnectionStateConnecting) {
        context.go(
          StatusScreen.path,
          extra: StatusUtils(
            AppLocalizations.of(context)!.connecting,
            Status.connecting,
          ),
        );
      } else if (next is ConnectionStateConnected) {
        _requestBannerAd();
      } else if (next is ConnectionStateDisconnected ||
          next is ConnectionStateError ||
          next is ConnectionStateQuotaExceeded) {
        _bannerRequested = false;
        ref.read(loadedBannerAdProvider.notifier).clearBannerAd();
        if (next is ConnectionStateQuotaExceeded) {
          _showQuotaSheetOnce(next.at);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final currentTheme = ref.watch(currentThemeProvider);
    final connectionState = ref.watch(connectionAdapterProvider);
    final isConnected = connectionState is ConnectionStateConnected;
    final currentIndex = _activeIndex(widget.state.uri.path);
    final scaffoldBg = Colours.scaffoldBg(context);
    final surfaceColor = Colours.cardSurface(context);
    final textColor = Colours.classicAdabtiveTextColor(context);
    final cdnFailures = ref.watch(cdnFailureTrackerProvider);
    final pendingConfigError = ref.watch(configErrorNoticeProvider);

    _schedulePostFrameEffects(
      pendingConfigError: pendingConfigError,
      isConnected: isConnected,
      quotaExceededAt:
          connectionState is ConnectionStateQuotaExceeded
              ? connectionState.at
              : null,
      cdnFailures: cdnFailures,
    );
    _registerListeners();

    return Scaffold(
      key: DashboardUtils.scaffoldKey,
      backgroundColor: scaffoldBg,
      extendBody: true,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildTopHeader(
                  context: context,
                  l10n: l10n,
                  isConnected: isConnected,
                  currentTheme: currentTheme,
                  surfaceColor: surfaceColor,
                  textColor: textColor,
                ),
                Expanded(child: widget.child),
              ],
            ),
          ),
          _buildBottomNavBar(context, currentIndex),
        ],
      ),
    );
  }

  Widget _buildTopHeader({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isConnected,
    required ThemeMode currentTheme,
    required Color surfaceColor,
    required Color textColor,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(22, 10, 22, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildStatusButton(
            context: context,
            l10n: l10n,
            isConnected: isConnected,
            surfaceColor: surfaceColor,
            textColor: textColor,
          ),
          _buildBrandBadge(
            context: context,
            surfaceColor: surfaceColor,
            textColor: textColor,
          ),
          _buildThemeButton(
            context: context,
            l10n: l10n,
            currentTheme: currentTheme,
            surfaceColor: surfaceColor,
            textColor: textColor,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusButton({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isConnected,
    required Color surfaceColor,
    required Color textColor,
  }) {
    return Semantics(
      button: true,
      label: l10n.open_vpn_status,
      child: Tooltip(
        message: l10n.open_vpn_status,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            context.go(
              StatusScreen.path,
              extra: StatusUtils(
                isConnected ? l10n.succesful : l10n.idle,
                isConnected ? Status.success : Status.idle,
              ),
            );
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: surfaceColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colours.subtleBorder(context)),
                  boxShadow: Colours.softCardShadow(context),
                ),
                child: Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: textColor.withValues(alpha: 0.8),
                ),
              ),
              PositionedDirectional(
                top: 1,
                end: 1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: isConnected ? Colours.orbEmerald : Colours.orbCoral,
                    shape: BoxShape.circle,
                    border: Border.all(color: surfaceColor, width: 1.8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrandBadge({
    required BuildContext context,
    required Color surfaceColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colours.subtleBorder(context)),
        boxShadow: Colours.softCardShadow(context),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'VenderVPN',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: textColor,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: Colours.pastelLilacBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              'BETA',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w900,
                color: Colours.pastelLilacFg,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThemeButton({
    required BuildContext context,
    required AppLocalizations l10n,
    required ThemeMode currentTheme,
    required Color surfaceColor,
    required Color textColor,
  }) {
    return Semantics(
      button: true,
      label: l10n.change_theme,
      child: Tooltip(
        message: l10n.change_theme,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            ref.read(currentThemeProvider.notifier).toggleTheme(currentTheme);
          },
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: surfaceColor,
              shape: BoxShape.circle,
              border: Border.all(color: Colours.subtleBorder(context)),
              boxShadow: Colours.softCardShadow(context),
            ),
            child: Icon(
              _getThemeIcon(currentTheme),
              size: 20,
              color: textColor.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavBar(BuildContext context, int currentIndex) {
    return PositionedDirectional(
      start: 24,
      end: 24,
      bottom: MediaQuery.paddingOf(context).bottom + 16,
      child: CustomBottomNavBar(
        currentIndex: currentIndex,
        onSelect: (idx) {
          HapticFeedback.selectionClick();
          switch (idx) {
            case 0:
              context.go(HomeView.path);
            case 1:
              context.go(NodesView.path);
            case 2:
              context.go(SettingsView.path);
          }
        },
      ),
    );
  }
}
