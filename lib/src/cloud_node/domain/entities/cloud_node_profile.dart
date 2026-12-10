import 'package:equatable/equatable.dart';

/// The server's current node-provisioning profile for this device: the
/// v2ray links it should connect through and the quota tied to them.
///
/// Fetched from `provision-or-fetch-node` on first launch, a missing cache,
/// or a [configVersion] bump; otherwise read straight from `users_quota`.
class CloudNodeProfile extends Equatable {
  const CloudNodeProfile({
    required this.remainingBytes,
    required this.totalBytes,
    required this.v2rayLinks,
    required this.configVersion,
    required this.fetchedAt,
    this.bonusQuotaBytes = 0,
    this.lastResetAt,
  });

  const CloudNodeProfile.unknown()
    : remainingBytes = 0,
      totalBytes = 0,
      v2rayLinks = const <String>[],
      configVersion = 0,
      fetchedAt = null,
      bonusQuotaBytes = 0,
      lastResetAt = null;

  final int remainingBytes;
  final int totalBytes;
  final List<String> v2rayLinks;
  final int configVersion;

  /// Sum of rewarded-ad bonuses granted so far (part of [totalBytes]).
  final int bonusQuotaBytes;

  /// Timestamp of the last daily quota reset reported by the server, if any.
  final DateTime? lastResetAt;

  /// The device clock when this snapshot arrived; null if never fetched.
  final DateTime? fetchedAt;

  bool get isKnown => fetchedAt != null && v2rayLinks.isNotEmpty;

  /// True once the server's quota for these links is used up.
  bool get isExhausted => isKnown && remainingBytes <= 0;

  CloudNodeProfile withRemainingBytes(int bytes) => CloudNodeProfile(
    remainingBytes: bytes.clamp(0, totalBytes),
    totalBytes: totalBytes,
    v2rayLinks: v2rayLinks,
    configVersion: configVersion,
    fetchedAt: fetchedAt,
    bonusQuotaBytes: bonusQuotaBytes,
    lastResetAt: lastResetAt,
  );

  Map<String, dynamic> toCache() => {
    'remainingBytes': remainingBytes,
    'totalBytes': totalBytes,
    'v2rayLinks': v2rayLinks,
    'configVersion': configVersion,
    'fetchedAt': fetchedAt?.toIso8601String(),
    'bonusQuotaBytes': bonusQuotaBytes,
    if (lastResetAt != null) 'lastResetAt': lastResetAt!.toIso8601String(),
  };

  factory CloudNodeProfile.fromCache(Map<String, dynamic> json) {
    final fetchedAtRaw = json['fetchedAt'];
    final lastResetAtRaw = json['lastResetAt'];
    return CloudNodeProfile(
      remainingBytes: (json['remainingBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      v2rayLinks: List<String>.from(json['v2rayLinks'] as List? ?? const []),
      configVersion: (json['configVersion'] as num?)?.toInt() ?? 0,
      fetchedAt:
          fetchedAtRaw is String ? DateTime.tryParse(fetchedAtRaw) : null,
      bonusQuotaBytes: (json['bonusQuotaBytes'] as num?)?.toInt() ?? 0,
      lastResetAt:
          lastResetAtRaw is String ? DateTime.tryParse(lastResetAtRaw) : null,
    );
  }

  /// From the server response: `provision-or-fetch-node`'s
  /// `{ remainingBytes, totalBytes, bonusQuotaBytes, v2rayLinks, configVersion, lastResetAt }`,
  /// or a direct `users_quota` row view with the same shape.
  factory CloudNodeProfile.fromServer(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    final lastResetAtRaw = json['lastResetAt'];
    return CloudNodeProfile(
      remainingBytes: (json['remainingBytes'] as num).toInt(),
      totalBytes: (json['totalBytes'] as num).toInt(),
      v2rayLinks: List<String>.from(json['v2rayLinks'] as List),
      configVersion: (json['configVersion'] as num).toInt(),
      fetchedAt: fetchedAt,
      bonusQuotaBytes: (json['bonusQuotaBytes'] as num?)?.toInt() ?? 0,
      lastResetAt:
          lastResetAtRaw is String ? DateTime.tryParse(lastResetAtRaw) : null,
    );
  }

  @override
  List<Object?> get props => [
    remainingBytes,
    totalBytes,
    v2rayLinks,
    configVersion,
    fetchedAt,
    bonusQuotaBytes,
    lastResetAt,
  ];
}
