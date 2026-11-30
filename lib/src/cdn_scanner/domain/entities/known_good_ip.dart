import 'package:equatable/equatable.dart';

/// An IP that passed the end-to-end test for a given SNI, remembered so the
/// next scan can re-test it first.
class KnownGoodIp extends Equatable {
  const KnownGoodIp({
    required this.ip,
    required this.sni,
    required this.confirmedAt,
  });

  factory KnownGoodIp.fromCache(Map<String, dynamic> json) => KnownGoodIp(
    ip: json['ip'] as String,
    // Entries saved before SNI/time were tracked are treated as unscoped and
    // freshly confirmed, so upgrading never throws the old list away.
    sni: (json['sni'] as String?) ?? '',
    confirmedAt:
        DateTime.tryParse((json['at'] as String?) ?? '') ?? DateTime.now(),
  );

  final String ip;

  /// SNI/Host the IP was confirmed for; empty for entries saved before SNI
  /// tracking existed (those match any SNI).
  final String sni;

  final DateTime confirmedAt;

  bool appliesTo(String targetSni) => sni.isEmpty || sni == targetSni;

  bool isExpired(Duration ttl, [DateTime? now]) =>
      (now ?? DateTime.now()).difference(confirmedAt) > ttl;

  Map<String, dynamic> toCache() => {
    'ip': ip,
    'sni': sni,
    'at': confirmedAt.toIso8601String(),
  };

  @override
  List<Object?> get props => [ip, sni, confirmedAt];
}
