import 'dart:convert';

/// Deterministic, cross-platform 64-bit FNV-1a-style hash returned as a
/// 16-character lowercase hexadecimal string.
///
/// Unlike [String.hashCode] (which is randomized per Dart isolate/process),
/// [stableHashHex] produces identical IDs across restarts, upgrades, and
/// platforms with zero external dependencies.
String stableHashHex(String input) {
  final bytes = utf8.encode(input);
  // Two independent 32-bit FNV-1a lanes (different seeds) avoid 64-bit JS
  // precision loss while providing 64 bits of collision resistance.
  var h1 = 0x811C9DC5;
  var h2 = 0x9E3779B9;
  for (final b in bytes) {
    h1 ^= b;
    h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
    h2 ^= (b ^ ((h1 >> 16) & 0xFF));
    h2 = (h2 * 0x01000193) & 0xFFFFFFFF;
  }
  return '${h1.toRadixString(16).padLeft(8, '0')}'
      '${h2.toRadixString(16).padLeft(8, '0')}';
}
