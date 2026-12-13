import 'package:equatable/equatable.dart';
import 'package:vendervpn/src/cloud_node/domain/entities/cloud_node_profile.dart';

/// Client-side high-water mark of cloud quota usage for the current
/// `Asia/Tehran` quota day.
///
/// Prevents disconnect/periodic refreshes from resetting displayed (and
/// locally enforced) usage back to a stale or fallback server value, while
/// never adding to or interfering with 3x-ui's server-side accounting:
/// - `effectiveUsed = max(serverUsed, localUsedToday)`
/// - When `sync-traffic-cron` catches up and `serverUsed` rises above
///   `localUsedToday`, the watermark snaps up to `serverUsed` so future live
///   deltas continue from the server value without double-counting.
/// - Resets cleanly to `0` on Tehran midnight (`UTC+03:30`) rollover, when
///   `lastResetAt` advances on a live 3x-ui profile (`configVersion >= 1`),
///   or when the bound Appwrite user ID changes.
class LocalQuotaLedger extends Equatable {
  const LocalQuotaLedger({
    required this.tehranDay,
    required this.usedBytes,
    this.lastServerResetAt,
    this.boundUserId,
  });

  factory LocalQuotaLedger.empty(
    DateTime now, {
    DateTime? lastServerResetAt,
    String? boundUserId,
  }) => LocalQuotaLedger(
    tehranDay: tehranDayKey(now),
    usedBytes: 0,
    lastServerResetAt: lastServerResetAt,
    boundUserId: boundUserId,
  );

  /// Iran abolished DST permanently in 2022; `Asia/Tehran` is fixed UTC+03:30.
  static const Duration tehranOffset = Duration(hours: 3, minutes: 30);

  /// `YYYY-MM-DD` calendar date in `Asia/Tehran`.
  final String tehranDay;

  /// Monotonic high-water mark of bytes used in [tehranDay] (`>= 0`).
  final int usedBytes;

  /// Last observed `lastResetAt` from a live 3x-ui profile (`configVersion >= 1`).
  final DateTime? lastServerResetAt;

  /// Appwrite user ID this ledger belongs to, if known.
  final String? boundUserId;

  /// Returns `YYYY-MM-DD` for [instant] in `Asia/Tehran` (`UTC+03:30`).
  static String tehranDayKey(DateTime instant) {
    final tehran = instant.toUtc().add(tehranOffset);
    final y = tehran.year.toString().padLeft(4, '0');
    final m = tehran.month.toString().padLeft(2, '0');
    final d = tehran.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Reconciles an incoming cached or server [CloudNodeProfile] with this
  /// daily watermark, returning the reconciled profile and updated ledger.
  ({CloudNodeProfile profile, LocalQuotaLedger ledger}) reconcileServer(
    CloudNodeProfile server, {
    required DateTime now,
    String? userId,
  }) {
    final today = tehranDayKey(now);
    final dayChanged = tehranDay != today;
    final userChanged =
        userId != null &&
        userId.isNotEmpty &&
        boundUserId != null &&
        boundUserId!.isNotEmpty &&
        boundUserId != userId;

    if (!server.isKnown) {
      if (dayChanged || userChanged) {
        return (
          profile: server,
          ledger: LocalQuotaLedger.empty(now, boundUserId: userId),
        );
      }
      return (profile: server, ledger: this);
    }

    // Only treat `lastResetAt` advances as authoritative resets on real 3x-ui
    // rows (`configVersion >= 1`). Fallback rows (`configVersion == 0`) emit
    // `now()` on every call and must rely on the Tehran day rollover instead.
    final serverResetAdvanced =
        server.configVersion >= 1 &&
        server.lastResetAt != null &&
        lastServerResetAt != null &&
        server.lastResetAt!.isAfter(lastServerResetAt!);

    final shouldReset = dayChanged || userChanged || serverResetAdvanced;
    final baseLocalUsed = shouldReset ? 0 : (usedBytes < 0 ? 0 : usedBytes);

    final serverRemaining = server.remainingBytes.clamp(0, server.totalBytes);
    final serverUsed = (server.totalBytes - serverRemaining).clamp(
      0,
      server.totalBytes,
    );

    final effectiveUsed =
        serverUsed >= baseLocalUsed ? serverUsed : baseLocalUsed;
    final reconciledRemaining = (server.totalBytes - effectiveUsed).clamp(
      0,
      server.totalBytes,
    );

    final nextServerResetAt =
        server.configVersion >= 1 && server.lastResetAt != null
            ? server.lastResetAt
            : shouldReset
            ? null
            : lastServerResetAt;

    final nextBoundUserId =
        (userId != null && userId.isNotEmpty)
            ? userId
            : shouldReset
            ? null
            : boundUserId;

    return (
      profile: server.withRemainingBytes(reconciledRemaining),
      ledger: LocalQuotaLedger(
        tehranDay: today,
        usedBytes: effectiveUsed,
        lastServerResetAt: nextServerResetAt,
        boundUserId: nextBoundUserId,
      ),
    );
  }

  /// Applies an incremental live traffic delta ([deltaBytes] > 0) during an
  /// active cloud session, clamping to [current.totalBytes] so overshoot on a
  /// final tick never steals from a later rewarded-ad bonus.
  ({CloudNodeProfile profile, LocalQuotaLedger ledger}) recordDelta(
    CloudNodeProfile current,
    int deltaBytes, {
    required DateTime now,
    String? userId,
  }) {
    if (!current.isKnown || deltaBytes <= 0) {
      return (profile: current, ledger: this);
    }

    final today = tehranDayKey(now);
    final dayChanged = tehranDay != today;
    final currentDisplayedUsed =
        (current.totalBytes - current.remainingBytes.clamp(0, current.totalBytes))
            .clamp(0, current.totalBytes);

    final int baseUsed;
    if (dayChanged) {
      baseUsed = 0;
    } else {
      final safeLedgerUsed = usedBytes < 0 ? 0 : usedBytes;
      baseUsed =
          safeLedgerUsed >= currentDisplayedUsed
              ? safeLedgerUsed
              : currentDisplayedUsed;
    }

    final nextUsed = (baseUsed + deltaBytes).clamp(0, current.totalBytes);
    final nextRemaining = (current.totalBytes - nextUsed).clamp(
      0,
      current.totalBytes,
    );

    return (
      profile: current.withRemainingBytes(nextRemaining),
      ledger: LocalQuotaLedger(
        tehranDay: today,
        usedBytes: nextUsed,
        lastServerResetAt: dayChanged ? null : lastServerResetAt,
        boundUserId:
            (userId != null && userId.isNotEmpty) ? userId : boundUserId,
      ),
    );
  }

  Map<String, dynamic> toCache() => {
    'tehranDay': tehranDay,
    'usedBytes': usedBytes,
    if (lastServerResetAt != null)
      'lastServerResetAt': lastServerResetAt!.toIso8601String(),
    if (boundUserId != null && boundUserId!.isNotEmpty)
      'boundUserId': boundUserId,
  };

  static LocalQuotaLedger? fromCache(Map<String, dynamic> json) {
    final day = json['tehranDay'];
    final used = json['usedBytes'];
    if (day is! String || day.isEmpty || used is! num) return null;
    final usedInt = used.toInt();
    if (usedInt < 0) return null;
    final resetRaw = json['lastServerResetAt'];
    final userRaw = json['boundUserId'];
    return LocalQuotaLedger(
      tehranDay: day,
      usedBytes: usedInt,
      lastServerResetAt:
          resetRaw is String ? DateTime.tryParse(resetRaw) : null,
      boundUserId: userRaw is String && userRaw.isNotEmpty ? userRaw : null,
    );
  }

  @override
  List<Object?> get props => [
    tehranDay,
    usedBytes,
    lastServerResetAt,
    boundUserId,
  ];
}
