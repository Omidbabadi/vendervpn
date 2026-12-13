import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/cdn_scan_progress.dart';

/// Holds live CDN scan progress during an active connection attempt so the
/// Home connection pill can display the current stage & counter (e.g.
/// `Scanning IPs 14/40 · 142 ms`) instead of an opaque "Connecting..." label.
final cdnScanProgressProvider =
    NotifierProvider<CdnScanProgressNotifier, CdnScanProgress?>(
      CdnScanProgressNotifier.new,
    );

class CdnScanProgressNotifier extends Notifier<CdnScanProgress?> {
  @override
  CdnScanProgress? build() => null;

  void update(CdnScanProgress? progress) {
    state = progress;
  }

  void clear() {
    if (state != null) state = null;
  }
}
