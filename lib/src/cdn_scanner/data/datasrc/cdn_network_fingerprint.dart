import 'dart:io';

/// Lightweight, dependency-free network scope detector (`wifi`, `cell`, or
/// `default`) used to partition CDN scanner memory (cached winner, known-good
/// IPs, and blocked `/24` subnets) across Wi-Fi and mobile data so switching
/// ISPs never poisons clean IP selection.
class CdnNetworkFingerprint {
  const CdnNetworkFingerprint({Future<String> Function()? detector})
    : _detector = detector;

  static const scopeWifi = 'wifi';
  static const scopeCell = 'cell';
  static const scopeDefault = 'default';

  static const List<String> allScopes = [scopeWifi, scopeCell, scopeDefault];

  final Future<String> Function()? _detector;

  Future<String> currentScope() async {
    final custom = _detector;
    if (custom != null) {
      try {
        final value = (await custom()).trim().toLowerCase();
        return value.isEmpty ? scopeDefault : value;
      } catch (_) {
        return scopeDefault;
      }
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return classifyInterfaceNames(interfaces.map((i) => i.name));
    } catch (_) {
      return scopeDefault;
    }
  }

  /// Pure classification helper (unit-testable without OS interfaces).
  /// Checks Wi-Fi/wired interfaces before cellular because Android often keeps
  /// a carrier `rmnet` interface up for VoLTE/MMS while Wi-Fi is active.
  static String classifyInterfaceNames(Iterable<String> names) {
    var hasWifi = false;
    var hasCell = false;
    for (final raw in names) {
      final name = raw.trim().toLowerCase();
      if (name.isEmpty || _isVirtualOrTunnel(name)) continue;
      if (_isWifiOrWired(name)) {
        hasWifi = true;
      } else if (_isCellular(name)) {
        hasCell = true;
      }
    }
    if (hasWifi) return scopeWifi;
    if (hasCell) return scopeCell;
    return scopeDefault;
  }

  static bool _isVirtualOrTunnel(String name) =>
      name.startsWith('tun') ||
      name.startsWith('utun') ||
      name.startsWith('ppp') ||
      name.startsWith('wg') ||
      name.startsWith('xray') ||
      name.startsWith('lo') ||
      name.startsWith('dummy') ||
      name.startsWith('docker') ||
      name.startsWith('veth') ||
      name.startsWith('br-');

  static bool _isWifiOrWired(String name) =>
      name.startsWith('wlan') ||
      name.startsWith('wifi') ||
      name.startsWith('ap') ||
      name.startsWith('en') ||
      name.startsWith('eth');

  static bool _isCellular(String name) =>
      name.startsWith('rmnet') ||
      name.startsWith('ccmni') ||
      name.startsWith('pdp_ip') ||
      name.startsWith('wwan') ||
      name.startsWith('ril') ||
      name.startsWith('cellular') ||
      name.startsWith('seth_lte');
}
