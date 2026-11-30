import 'package:equatable/equatable.dart';

/// How a `/24` subnet has performed on this network across scans, so ranges
/// the ISP blocks stop being sampled while working ones are favoured.
class SubnetHealth extends Equatable {
  const SubnetHealth({
    required this.subnet,
    this.passes = 0,
    this.failures = 0,
    this.lastFailureAt,
  });

  factory SubnetHealth.fromCache(Map<String, dynamic> json) => SubnetHealth(
    subnet: json['subnet'] as String,
    passes: (json['passes'] as num?)?.toInt() ?? 0,
    failures: (json['failures'] as num?)?.toInt() ?? 0,
    lastFailureAt: DateTime.tryParse((json['lastFailureAt'] as String?) ?? ''),
  );

  /// First three octets, e.g. `104.16.1`.
  final String subnet;
  final int passes;
  final int failures;
  final DateTime? lastFailureAt;

  /// `104.16.1` for `104.16.1.37`.
  static String subnetOf(String ip) => ip.substring(0, ip.lastIndexOf('.'));

  /// Failures in a row (no pass ever) that mark a subnet as blocked.
  static const int blockAfterFailures = 3;

  /// A blocked subnet is retried after this long, in case the ISP lifted it.
  static const Duration blockDuration = Duration(days: 2);

  /// Whether sampling should skip this subnet at [now].
  bool isBlocked([DateTime? now]) {
    final failedAt = lastFailureAt;
    if (passes > 0 || failures < blockAfterFailures || failedAt == null) {
      return false;
    }
    return (now ?? DateTime.now()).difference(failedAt) < blockDuration;
  }

  SubnetHealth recordPass() =>
      SubnetHealth(subnet: subnet, passes: passes + 1, failures: 0);

  SubnetHealth recordFailure([DateTime? now]) => SubnetHealth(
    subnet: subnet,
    passes: passes,
    failures: failures + 1,
    lastFailureAt: now ?? DateTime.now(),
  );

  Map<String, dynamic> toCache() => {
    'subnet': subnet,
    'passes': passes,
    'failures': failures,
    'lastFailureAt': lastFailureAt?.toIso8601String(),
  };

  @override
  List<Object?> get props => [subnet, passes, failures, lastFailureAt];
}
