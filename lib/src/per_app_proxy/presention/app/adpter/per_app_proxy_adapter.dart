import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/entities/installed_app.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/per_app_proxy/domain/repo/per_app_proxy_repo.dart';
import 'package:vendervpn/src/per_app_proxy/domain/usecases/get_installed_app.dart';
import 'package:vendervpn/core/utils/app_log.dart';

enum PerAppProxyMode {
  /// Tunnel ONLY the selected apps (all other installed apps are disallowed).
  perApp('per_app'),

  /// Selected apps bypass the VPN tunnel (selected apps are disallowed).
  bypass('bypass');

  const PerAppProxyMode(this.storageKey);
  final String storageKey;

  static PerAppProxyMode fromStorage(String? value) {
    return value == 'bypass' ? PerAppProxyMode.bypass : PerAppProxyMode.perApp;
  }
}

/// Resolved Android per-app routing parameters passed to `flutter_v2ray_client`.
class PerAppProxyVpnRouting {
  const PerAppProxyVpnRouting({
    this.blockedApps = const <String>[],
    this.allowedApplications = const <String>[],
    this.excludeSelf = false,
  });

  final List<String> blockedApps;
  final List<String> allowedApplications;
  final bool excludeSelf;
}

class PerAppProxyState {
  const PerAppProxyState({
    required this.isEnabled,
    required this.mode,
    required this.selectedPackages,
    this.proxyOnly = false,
    this.userApps = const <InstalledApp>[],
    this.allApps = const <InstalledApp>[],
    this.isLoadingApps = false,
    this.showSystemApps = false,
    this.searchQuery = '',
    this.loadError,
  });

  final bool isEnabled;
  final PerAppProxyMode mode;
  final Set<String> selectedPackages;
  final bool proxyOnly;
  final List<InstalledApp> userApps;
  final List<InstalledApp> allApps;
  final bool isLoadingApps;
  final bool showSystemApps;
  final String searchQuery;
  final String? loadError;

  List<InstalledApp> get filteredApps {
    final source =
        showSystemApps && allApps.isNotEmpty ? allApps : userApps;
    final query = searchQuery.trim().toLowerCase();

    final filtered =
        source.where((app) {
          if (app.packageName == 'com.vender.vendervpn') return false;
          if (!showSystemApps && app.isSystemApp) return false;
          if (query.isEmpty) return true;
          return app.name.toLowerCase().contains(query) ||
              app.packageName.toLowerCase().contains(query);
        }).toList();

    // Sort selected apps first, then alphabetically by display name
    filtered.sort((a, b) {
      final aSelected = selectedPackages.contains(a.packageName);
      final bSelected = selectedPackages.contains(b.packageName);
      if (aSelected != bSelected) {
        return aSelected ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return filtered;
  }

  PerAppProxyState copyWith({
    bool? isEnabled,
    PerAppProxyMode? mode,
    Set<String>? selectedPackages,
    bool? proxyOnly,
    List<InstalledApp>? userApps,
    List<InstalledApp>? allApps,
    bool? isLoadingApps,
    bool? showSystemApps,
    String? searchQuery,
    String? loadError,
    bool clearLoadError = false,
  }) {
    return PerAppProxyState(
      isEnabled: isEnabled ?? this.isEnabled,
      mode: mode ?? this.mode,
      selectedPackages: selectedPackages ?? this.selectedPackages,
      proxyOnly: proxyOnly ?? this.proxyOnly,
      userApps: userApps ?? this.userApps,
      allApps: allApps ?? this.allApps,
      isLoadingApps: isLoadingApps ?? this.isLoadingApps,
      showSystemApps: showSystemApps ?? this.showSystemApps,
      searchQuery: searchQuery ?? this.searchQuery,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
    );
  }
}

final perAppProxyProvider =
    NotifierProvider<PerAppProxyAdapter, PerAppProxyState>(
      PerAppProxyAdapter.new,
    );

class PerAppProxyAdapter extends Notifier<PerAppProxyState> {
  static const String _selfPackage = 'com.vender.vendervpn';

  late CacheHelper _cacheHelper;
  late GetInstalledApp _getInstalledApp;
  late PerAppProxyRepo _repo;

  @override
  PerAppProxyState build() {
    _cacheHelper = sl<CacheHelper>();
    _getInstalledApp = sl<GetInstalledApp>();
    _repo = sl<PerAppProxyRepo>();

    return PerAppProxyState(
      isEnabled: _cacheHelper.perAppProxyEnabled,
      mode: PerAppProxyMode.fromStorage(_cacheHelper.perAppProxyMode),
      selectedPackages: _cacheHelper.perAppProxyApps.toSet(),
      proxyOnly: Platform.isIOS ? true : _cacheHelper.proxyOnlyMode,
    );
  }

  Future<void> setProxyOnly(bool proxyOnly) async {
    final effectiveProxyOnly = Platform.isIOS ? true : proxyOnly;
    state = state.copyWith(proxyOnly: effectiveProxyOnly);
    await _cacheHelper.cacheProxyOnlyMode(effectiveProxyOnly);
  }

  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(isEnabled: enabled);
    await _cacheHelper.cachePerAppProxyEnabled(enabled);
  }

  Future<void> setMode(PerAppProxyMode mode) async {
    state = state.copyWith(mode: mode);
    await _cacheHelper.cachePerAppProxyMode(mode.storageKey);
  }

  Future<void> toggleApp(String packageName) async {
    if (packageName == _selfPackage) return;
    final updated = {...state.selectedPackages};
    if (updated.contains(packageName)) {
      updated.remove(packageName);
    } else {
      updated.add(packageName);
    }
    state = state.copyWith(selectedPackages: updated);
    await _repo.updateSelectedApps(apps: updated.toList());
  }

  Future<void> clearSelectedApps() async {
    state = state.copyWith(selectedPackages: const <String>{});
    await _repo.updateSelectedApps(apps: const <String>[]);
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  Future<void> setShowSystemApps(bool showSystem) async {
    state = state.copyWith(showSystemApps: showSystem);
    if (showSystem && state.allApps.isEmpty) {
      await loadInstalledApps(includeSystem: true);
    }
  }

  Future<void> loadInstalledApps({
    bool includeSystem = false,
    bool forceRefresh = false,
  }) async {
    if (!Platform.isAndroid) {
      // Per-app proxy is only available on Android.
      state = state.copyWith(
        isLoadingApps: false,
        userApps: const <InstalledApp>[],
        allApps: const <InstalledApp>[],
      );
      return;
    }
    if (state.isLoadingApps) return;
    if (!forceRefresh) {
      if (includeSystem && state.allApps.isNotEmpty) return;
      if (!includeSystem && state.userApps.isNotEmpty) return;
    }

    state = state.copyWith(isLoadingApps: true, clearLoadError: true);
    try {
      final result = await _getInstalledApp(
        GetInstalledAppParams(
          excludeSystemApps: !includeSystem,
          withIcon: true,
          excludeNonLaunchableApps: true,
        ),
      );
      if (!ref.mounted) return;
      result.fold(
        (failure) {
          appLog('Failed to load installed apps: ${failure.message}');
          state = state.copyWith(loadError: failure.message);
        },
        (apps) {
          final cleaned =
              apps.where((a) => a.packageName != _selfPackage).toList();
          if (includeSystem) {
            state = state.copyWith(allApps: cleaned, clearLoadError: true);
          } else {
            state = state.copyWith(userApps: cleaned, clearLoadError: true);
          }
        },
      );
    } catch (e) {
      appLog('Failed to load installed apps: $e');
      if (ref.mounted) {
        state = state.copyWith(loadError: e.toString());
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isLoadingApps: false);
      }
    }
  }

  /// Resolves Android per-app VPN routing without enumerating all installed
  /// packages (no `QUERY_ALL_PACKAGES` needed):
  /// - Disabled or empty selection: all apps route through VPN with
  ///   `excludeSelf: false` so AdMob, Appwrite, and subscription fetches work
  ///   over the tunnel on filtered networks.
  /// - [PerAppProxyMode.bypass]: selected packages are passed as `blockedApps`
  ///   (`addDisallowedApplication`) with `excludeSelf: false`.
  /// - [PerAppProxyMode.perApp]: selected packages are passed directly as
  ///   `allowedApplications` (`addAllowedApplication`) with `excludeSelf: true`.
  PerAppProxyVpnRouting resolveRoutingForVpn() {
    if (!Platform.isAndroid) {
      return const PerAppProxyVpnRouting(excludeSelf: false);
    }

    final current = state;
    if (!current.isEnabled || current.selectedPackages.isEmpty) {
      return const PerAppProxyVpnRouting(excludeSelf: false);
    }

    final packages =
        current.selectedPackages
            .map((pkg) => pkg.trim())
            .where((pkg) => pkg.isNotEmpty && pkg != _selfPackage)
            .toList();

    if (packages.isEmpty) {
      return const PerAppProxyVpnRouting(excludeSelf: false);
    }

    if (current.mode == PerAppProxyMode.bypass) {
      return PerAppProxyVpnRouting(
        blockedApps: packages,
        excludeSelf: false,
      );
    }

    // Per-App Proxy (allowlist) mode: route ONLY selected apps via
    // VpnService.Builder.addAllowedApplication without QUERY_ALL_PACKAGES.
    return PerAppProxyVpnRouting(
      allowedApplications: packages,
      excludeSelf: true,
    );
  }

  /// Legacy convenience wrapper returning only the disallowed package list.
  Future<List<String>> resolveBlockedAppsForVpn() async =>
      resolveRoutingForVpn().blockedApps;
}
