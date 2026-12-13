import 'package:equatable/equatable.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_result.dart';

/// Complete result of an on-demand CDN clean IP scan for the Scanner UI.
class CdnScanReport extends Equatable {
  const CdnScanReport({
    required this.providerId,
    required this.networkScope,
    required this.results,
    required this.probedCount,
    required this.stage1PassedCount,
    this.cancelled = false,
  });

  final String providerId;
  final String networkScope;
  final List<CdnScanResult> results;
  final int probedCount;
  final int stage1PassedCount;
  final bool cancelled;

  CdnScanResult? get winner => results.isNotEmpty ? results.first : null;

  @override
  List<Object?> get props => [
    providerId,
    networkScope,
    results,
    probedCount,
    stage1PassedCount,
    cancelled,
  ];
}
