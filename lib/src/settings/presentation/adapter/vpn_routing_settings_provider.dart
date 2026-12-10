import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/services/injection_container.dart';

class VpnRoutingSettingsState {
  const VpnRoutingSettingsState({
    required this.directIranEnabled,
    required this.dnsPreset,
    required this.tlsFragmentEnabled,
  });

  final bool directIranEnabled;
  final String dnsPreset;
  final bool tlsFragmentEnabled;

  VpnRoutingSettingsState copyWith({
    bool? directIranEnabled,
    String? dnsPreset,
    bool? tlsFragmentEnabled,
  }) {
    return VpnRoutingSettingsState(
      directIranEnabled: directIranEnabled ?? this.directIranEnabled,
      dnsPreset: dnsPreset ?? this.dnsPreset,
      tlsFragmentEnabled: tlsFragmentEnabled ?? this.tlsFragmentEnabled,
    );
  }
}

final vpnRoutingSettingsProvider = NotifierProvider<
  VpnRoutingSettingsNotifier,
  VpnRoutingSettingsState
>(VpnRoutingSettingsNotifier.new);

class VpnRoutingSettingsNotifier extends Notifier<VpnRoutingSettingsState> {
  CacheHelper get _cache => sl<CacheHelper>();

  @override
  VpnRoutingSettingsState build() {
    return VpnRoutingSettingsState(
      directIranEnabled: _cache.directIranEnabled,
      dnsPreset: _cache.dnsPreset,
      tlsFragmentEnabled: _cache.tlsFragmentEnabled,
    );
  }

  Future<void> setDirectIranEnabled(bool value) async {
    state = state.copyWith(directIranEnabled: value);
    await _cache.setDirectIranEnabled(value);
  }

  Future<void> setDnsPreset(String preset) async {
    final normalized =
        CacheHelper.validDnsPresets.contains(preset) ? preset : 'auto';
    state = state.copyWith(dnsPreset: normalized);
    await _cache.setDnsPreset(normalized);
  }

  Future<void> setTlsFragmentEnabled(bool value) async {
    state = state.copyWith(tlsFragmentEnabled: value);
    await _cache.setTlsFragmentEnabled(value);
  }

  void reloadFromCache() {
    state = VpnRoutingSettingsState(
      directIranEnabled: _cache.directIranEnabled,
      dnsPreset: _cache.dnsPreset,
      tlsFragmentEnabled: _cache.tlsFragmentEnabled,
    );
  }
}
