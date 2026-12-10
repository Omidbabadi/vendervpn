import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/common/app/riverpod/current_config.dart';
import 'package:vendervpn/core/common/app/riverpod/current_configs_list.dart';
import 'package:vendervpn/core/common/app/riverpod/local_configs_list.dart';
import 'package:vendervpn/core/common/entities/config.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/core/utils/core_utils.dart';
import 'package:vendervpn/src/ip/domain/entities/ip_info.dart';
import 'package:vendervpn/src/ip/domain/usecase/get_ip_info.dart';
import 'package:vendervpn/core/utils/app_log.dart';

class IpSessionState {
  const IpSessionState({
    this.beforeTun,
    this.afterTun,
    this.isLoading = false,
  });

  final IpInfo? beforeTun;
  final IpInfo? afterTun;
  final bool isLoading;

  IpInfo? activeInfo(bool isConnected) =>
      isConnected ? afterTun : beforeTun;

  IpSessionState copyWith({
    IpInfo? beforeTun,
    IpInfo? afterTun,
    bool clearAfterTun = false,
    bool? isLoading,
  }) {
    return IpSessionState(
      beforeTun: beforeTun ?? this.beforeTun,
      afterTun: clearAfterTun ? null : (afterTun ?? this.afterTun),
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

final ipSessionProvider =
    NotifierProvider<IpSessionNotifier, IpSessionState>(IpSessionNotifier.new);

class IpSessionNotifier extends Notifier<IpSessionState> {
  final _getIpInfo = sl<GetIpInfo>();
  final _cacheHelper = sl<CacheHelper>();

  /// Monotonic counter incremented on every tunnel lookup and disconnect so
  /// stale `lookupAfterTun` results arriving after `onTunDisconnected()` (or
  /// a newer connection) are cleanly discarded.
  int _generation = 0;

  @override
  IpSessionState build() {
    // After a restart with the tunnel still up, a "before TUN" lookup would go
    // through the VPN and record the exit IP as the user's real IP. The
    // connection adapter resolves the tunnel IP instead; the real IP is looked
    // up on disconnect.
    if (_cacheHelper.vpnState == 'CONNECTED') {
      return const IpSessionState();
    }
    Future.microtask(lookupBeforeTun);
    return const IpSessionState(isLoading: true);
  }

  /// Looks up the user's real IP and country BEFORE TUN is activated (or after disconnect).
  Future<void> lookupBeforeTun() async {
    final gen = _generation;
    state = state.copyWith(isLoading: true);
    final result = await _getIpInfo(const GetIpInfoParams.direct());
    if (!ref.mounted || gen != _generation) return;
    result.fold(
      (failure) {
        appLog('lookupBeforeTun failed: ${failure.message}');
        state = state.copyWith(isLoading: false);
      },
      (info) => state = state.copyWith(beforeTun: info, isLoading: false),
    );
  }

  /// Looks up the connected tunnel exit IP and country AFTER TUN is activated.
  Future<void> lookupAfterTun(Config activeConfig) async {
    final gen = ++_generation;
    state = state.copyWith(clearAfterTun: true, isLoading: true);
    try {
      // Allow the V2Ray core & local HTTP proxy inbound (`127.0.0.1:10809`) to start listening
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!ref.mounted || gen != _generation) return;
      final httpPort = _extractHttpInboundPort(activeConfig.configjson);

      IpInfo? info;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (!ref.mounted || gen != _generation) return;
        final result = await _getIpInfo(
          GetIpInfoParams(localHttpProxyPort: httpPort, isTunnel: true),
        );
        if (!ref.mounted || gen != _generation) return;
        final candidate = result.fold((failure) {
          appLog(
            'lookupAfterTun attempt ${attempt + 1} failed: ${failure.message}',
          );
          return null;
        }, (value) => value);
        // The real IP means traffic isn't going through the tunnel (yet);
        // never record it as the node's location.
        if (candidate != null &&
            (state.beforeTun == null || candidate.ip != state.beforeTun!.ip)) {
          info = candidate;
          break;
        }
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 1000));
        }
      }

      if (!ref.mounted || gen != _generation) return;

      if (info == null) {
        state = state.copyWith(isLoading: false);
        return;
      }

      final hasCountry = CoreUtils.isValidCountryCode(info.countryCode);
      if (hasCountry) {
        await _cacheHelper.cacheNodeCountry(
          activeConfig.uri.trim(),
          info.countryCode,
        );
      }
      if (!ref.mounted || gen != _generation) return;

      // Update the active Config with the verified tunnel exit IP & Country Code
      final updatedConfig = activeConfig.copyWith(
        country: hasCountry ? info.countryCode : null,
        serverIp: info.ip,
      );
      // Don't clobber the selection if the user picked another node meanwhile.
      if (ref.read(currentConfigProvider)?.id == activeConfig.id) {
        await ref
            .read(currentConfigProvider.notifier)
            .setCurrentConfig(updatedConfig);
      }
      if (!ref.mounted || gen != _generation) return;

      // Also update in cloud/local lists so node tiles display the resolved country flag & endpoint IP
      final cloudList = ref.read(currentConfigsListProvider);
      if (cloudList.any((c) => c.id == activeConfig.id)) {
        ref.read(currentConfigsListProvider.notifier).setConfigs([
          for (final c in cloudList)
            if (c.id == activeConfig.id) updatedConfig else c,
        ]);
      } else {
        final localList = ref.read(localConfigsListProvider);
        if (localList.any((c) => c.id == activeConfig.id)) {
          await ref
              .read(localConfigsListProvider.notifier)
              .updateConfigEndpoint(
                activeConfig.id,
                serverIp: info.ip,
                countryCode: hasCountry ? info.countryCode : null,
              );
        }
      }
      if (!ref.mounted || gen != _generation) return;

      state = state.copyWith(afterTun: info, isLoading: false);
    } catch (e) {
      appLog('lookupAfterTun failed: $e');
      if (!ref.mounted || gen != _generation) return;
      state = state.copyWith(isLoading: false);
    }
  }

  /// Called when TUN is deactivated so we clear the tunnel IP and re-verify the user's real IP.
  Future<void> onTunDisconnected() async {
    ++_generation;
    state = state.copyWith(clearAfterTun: true, isLoading: true);
    await lookupBeforeTun();
  }

  int? _extractHttpInboundPort(String configJson) {
    try {
      final decoded = jsonDecode(configJson) as Map<String, dynamic>;
      final inbounds = decoded['inbounds'] as List<dynamic>?;
      if (inbounds != null) {
        for (final item in inbounds) {
          if (item is Map<String, dynamic> &&
              item['protocol'] == 'http' &&
              item['port'] is int) {
            return item['port'] as int;
          }
        }
      }
    } catch (_) {}
    return 10809;
  }
}
