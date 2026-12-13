import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/common/app/cache_helper.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/connection/data/datasrc/v2ray_config_patcher.dart';

class VpnRoutingSettingsState {
  const VpnRoutingSettingsState({
    required this.directCountry,
    required this.dnsPreset,
    required this.tlsFragmentEnabled,
    this.tlsFragmentPreset = V2rayConfigPatcher.fragmentPresetTcpSafe,
    this.tlsFragmentPackets = V2rayConfigPatcher.defaultFragmentPackets,
    this.tlsFragmentLength = V2rayConfigPatcher.defaultFragmentLength,
    this.tlsFragmentInterval = V2rayConfigPatcher.defaultFragmentInterval,
  });

  final String directCountry;
  bool get hasDirectRouting =>
      directCountry != V2rayConfigPatcher.directCountryOff;
  bool get directIranEnabled =>
      directCountry == V2rayConfigPatcher.directCountryIr;
  final String dnsPreset;
  final bool tlsFragmentEnabled;
  final String tlsFragmentPreset;
  final String tlsFragmentPackets;
  final String tlsFragmentLength;
  final String tlsFragmentInterval;

  VpnRoutingSettingsState copyWith({
    String? directCountry,
    String? dnsPreset,
    bool? tlsFragmentEnabled,
    String? tlsFragmentPreset,
    String? tlsFragmentPackets,
    String? tlsFragmentLength,
    String? tlsFragmentInterval,
  }) {
    return VpnRoutingSettingsState(
      directCountry: directCountry ?? this.directCountry,
      dnsPreset: dnsPreset ?? this.dnsPreset,
      tlsFragmentEnabled: tlsFragmentEnabled ?? this.tlsFragmentEnabled,
      tlsFragmentPreset: tlsFragmentPreset ?? this.tlsFragmentPreset,
      tlsFragmentPackets: tlsFragmentPackets ?? this.tlsFragmentPackets,
      tlsFragmentLength: tlsFragmentLength ?? this.tlsFragmentLength,
      tlsFragmentInterval: tlsFragmentInterval ?? this.tlsFragmentInterval,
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
      directCountry: _cache.directCountry,
      dnsPreset: _cache.dnsPreset,
      tlsFragmentEnabled: _cache.tlsFragmentEnabled,
      tlsFragmentPreset: _cache.tlsFragmentPreset,
      tlsFragmentPackets: _cache.tlsFragmentPackets,
      tlsFragmentLength: _cache.tlsFragmentLength,
      tlsFragmentInterval: _cache.tlsFragmentInterval,
    );
  }

  Future<void> setDirectCountry(String code) async {
    final normalized = V2rayConfigPatcher.sanitizeDirectCountry(code);
    state = state.copyWith(directCountry: normalized);
    await _cache.setDirectCountry(normalized);
  }

  Future<void> setDirectIranEnabled(bool value) => setDirectCountry(
    value
        ? V2rayConfigPatcher.directCountryIr
        : V2rayConfigPatcher.directCountryOff,
  );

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

  Future<void> setTlsFragmentPreset(String preset) async {
    final normalized =
        CacheHelper.validTlsFragmentPresets.contains(preset)
            ? preset
            : V2rayConfigPatcher.fragmentPresetTcpSafe;
    state = state.copyWith(tlsFragmentPreset: normalized);
    await _cache.setTlsFragmentPreset(normalized);
  }

  Future<void> setCustomTlsFragment({
    required String packets,
    required String length,
    required String interval,
  }) async {
    final cleanPackets = V2rayConfigPatcher.sanitizeFragmentPackets(packets);
    final cleanLength = V2rayConfigPatcher.sanitizeFragmentLength(length);
    final cleanInterval = V2rayConfigPatcher.sanitizeFragmentInterval(interval);
    state = state.copyWith(
      tlsFragmentPreset: V2rayConfigPatcher.fragmentPresetCustom,
      tlsFragmentPackets: cleanPackets,
      tlsFragmentLength: cleanLength,
      tlsFragmentInterval: cleanInterval,
    );
    await _cache.setTlsFragmentPreset(V2rayConfigPatcher.fragmentPresetCustom);
    await _cache.setTlsFragmentPackets(cleanPackets);
    await _cache.setTlsFragmentLength(cleanLength);
    await _cache.setTlsFragmentInterval(cleanInterval);
  }

  void reloadFromCache() {
    state = VpnRoutingSettingsState(
      directCountry: _cache.directCountry,
      dnsPreset: _cache.dnsPreset,
      tlsFragmentEnabled: _cache.tlsFragmentEnabled,
      tlsFragmentPreset: _cache.tlsFragmentPreset,
      tlsFragmentPackets: _cache.tlsFragmentPackets,
      tlsFragmentLength: _cache.tlsFragmentLength,
      tlsFragmentInterval: _cache.tlsFragmentInterval,
    );
  }
}
