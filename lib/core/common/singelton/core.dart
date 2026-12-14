import 'package:flutter/material.dart';

class Cache {
  Cache._internal();

  static final instance = Cache._internal();

  final themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
  bool _isVpnDisconnected = true;
  bool _isAppTrafficTunneled = false;

  bool get isVpnDisconnected => _isVpnDisconnected;

  /// True ONLY when a real VPN TUN interface is confirmed running AND
  /// VenderVPN itself is routed inside the tunnel (never when disconnected,
  /// starting up, in Proxy-Only mode, or in Per-App allowlist `excludeSelf`
  /// mode). Used to guarantee AdMob/UMP never leak on a user's direct ISP IP.
  bool get isAppTrafficTunneled => !_isVpnDisconnected && _isAppTrafficTunneled;

  void setVpnDisconnected(bool value) {
    _isVpnDisconnected = value;
    if (value) _isAppTrafficTunneled = false;
  }

  void setAppTrafficTunneled(bool value) {
    _isAppTrafficTunneled = value && !_isVpnDisconnected;
  }

  void setThemeMode(ThemeMode theme) {
    themeModeNotifier.value = theme;
  }
}
