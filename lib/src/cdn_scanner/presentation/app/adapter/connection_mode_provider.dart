import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vendervpn/core/services/injection_container.dart';
import 'package:vendervpn/src/cdn_scanner/domain/entities/connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/usecases/get_connection_mode.dart';
import 'package:vendervpn/src/cdn_scanner/domain/usecases/set_connection_mode.dart';

/// The user's chosen [ConnectionMode] for the Multi-CDN Clean IP Scanner,
/// backed by [CdnCacheDatasrc] via [GetConnectionMode]/[SetConnectionMode].
///
/// Presentation-only wiring: the scanner's domain/data layers stay
/// decoupled from Riverpod, this is just the UI-facing view of them.
final connectionModeProvider =
    NotifierProvider<ConnectionModeNotifier, ConnectionMode>(
      ConnectionModeNotifier.new,
    );

class ConnectionModeNotifier extends Notifier<ConnectionMode> {
  @override
  ConnectionMode build() => sl<GetConnectionMode>().call();

  Future<void> setMode(ConnectionMode mode) async {
    if (state == mode) return;
    await sl<SetConnectionMode>().call(mode);
    state = mode;
  }
}

/// Tracks consecutive failed connection attempts for a CDN-capable Cloud
/// Nodes location while in [ConnectionMode.normal], so the UI can suggest
/// switching to Aggressive mode after a couple of failures. Counting is
/// per-location: connecting to (or failing in) a different location resets
/// the count for the new one.
class CdnFailureState {
  const CdnFailureState({this.locationCode, this.count = 0});

  /// The [CloudLocationGroup.countryCode] the failures belong to.
  final String? locationCode;
  final int count;
}

final cdnFailureTrackerProvider =
    NotifierProvider<CdnFailureTrackerNotifier, CdnFailureState>(
      CdnFailureTrackerNotifier.new,
    );

class CdnFailureTrackerNotifier extends Notifier<CdnFailureState> {
  @override
  CdnFailureState build() => const CdnFailureState();

  void recordFailure(String locationCode) {
    state =
        state.locationCode == locationCode
            ? CdnFailureState(
              locationCode: locationCode,
              count: state.count + 1,
            )
            : CdnFailureState(locationCode: locationCode, count: 1);
  }

  void reset() {
    if (state.count != 0 || state.locationCode != null) {
      state = const CdnFailureState();
    }
  }
}
